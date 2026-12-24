#!/usr/bin/env bash
# Idempotently upsert an Azure DevOps work item from a pipeline.
#
# Creates a ticket if no item in any state matches the title and tag.
#
# Usage:  ado-upsert-workitem.sh [--required] "<title>" "<tag>" "<description-html>"
# Env (all auto-provided by Azure Pipelines except the token, which the calling
#      step MUST map via `env: SYSTEM_ACCESSTOKEN: $(System.AccessToken)`):
#   SYSTEM_ACCESSTOKEN   - pipeline OAuth token (needs work-item write on the project)
#   SYSTEM_COLLECTIONURI - e.g. https://dev.azure.com/contoso-example/
#   SYSTEM_TEAMPROJECTID - project GUID (avoids URL-encoding the project name)
#
# --required makes an unconfirmed ticket a build error. Advisor is advisory by default.
set -uo pipefail

required=false
if [[ ${1:-} == --required ]]; then
  required=true
  shift
fi
title="${1:?title required}"
tag="${2:?tag required}"
desc="${3:-}"

unconfirmed() {
  if [[ $required == true ]]; then
    echo "##vso[task.logissue type=error]ado-upsert: $*"
    exit 1
  fi
  echo "##vso[task.logissue type=warning]ado-upsert: $*"
  exit 0
}

if [ -z "${SYSTEM_ACCESSTOKEN:-}" ]; then
  unconfirmed "SYSTEM_ACCESSTOKEN is missing for '${title}'."
fi

org="${SYSTEM_COLLECTIONURI%/}"
proj="${SYSTEM_TEAMPROJECTID}"
auth="Authorization: Bearer ${SYSTEM_ACCESSTOKEN}"
body=$(mktemp) || unconfirmed "Could not prepare the Boards request."
trap 'rm -f "$body"' EXIT

# Log only the HTTP status and the ADO error type, never the response body.
ado_post() {
  local operation=$1 url=$2 content_type=$3 data=$4 status error_type
  status=$(curl -sS -o "$body" -w '%{http_code}' -H "$auth" -H "Content-Type: $content_type" \
    --data "$data" "$url") || unconfirmed "$operation failed in transit for '${title}'."
  if [[ ! $status =~ ^2[0-9][0-9]$ ]]; then
    error_type=$(jq -r '.typeKey // empty' "$body" 2>/dev/null) || error_type=
    [[ $error_type =~ ^[a-zA-Z0-9_.]+$ ]] || error_type=unknown
    unconfirmed "$operation failed for '${title}' (HTTP $status, $error_type)."
  fi
}

# WIQL string-literals escape single quotes by doubling them.
esc_title=${title//\'/\'\'}
esc_tag=${tag//\'/\'\'}
# Dedup against ALL states (incl. Done/Removed): once a finding has been
# ticketed, never recreate it — right for one-shot retirements, and lets you
# close/dismiss a ticket without it reappearing each weekly scan.
wiql="SELECT [System.Id] FROM WorkItems WHERE [System.TeamProject] = @project \
AND [System.Title] = '${esc_title}' \
AND [System.Tags] CONTAINS '${esc_tag}'"

ado_post "Boards deduplication" "${org}/${proj}/_apis/wit/wiql?api-version=7.1" \
  application/json "$(jq -nc --arg q "$wiql" '{query:$q}')"
existing=$(jq -er '.workItems | arrays | length' "$body") || unconfirmed "Invalid deduplication response for '${title}'."
if [ "$existing" -gt 0 ]; then
  echo "skip (already ticketed): ${title}"
  exit 0
fi

# Optional placement: parent Epic (rollup) and/or area path (isolation).
# Unset pipeline vars arrive as the literal '$(...)' macro — treat as empty.
epic="${TICKET_PARENT_EPIC:-}"; [[ "$epic" == '$('* ]] && epic=""
area="${TICKET_AREA_PATH:-}";   [[ "$area" == '$('* ]] && area=""
epic_url=""
[ -n "$epic" ] && epic_url="${org}/${proj}/_apis/wit/workItems/${epic}"

patch=$(jq -nc --arg t "$title" --arg tags "${tag}; auto-generated" --arg d "$desc" \
  --arg area "$area" --arg epicurl "$epic_url" '
  [ {op:"add", path:"/fields/System.Title", value:$t},
    {op:"add", path:"/fields/System.Tags",  value:$tags},
    {op:"add", path:"/fields/System.Description", value:$d} ]
  + (if $area    != "" then [ {op:"add", path:"/fields/System.AreaPath", value:$area} ] else [] end)
  + (if $epicurl != "" then [ {op:"add", path:"/relations/-", value:{rel:"System.LinkTypes.Hierarchy-Reverse", url:$epicurl}} ] else [] end)
')

item_type=$(jq -rn --arg t "${TICKET_WORK_ITEM_TYPE:-Product Backlog Item}" '$t | @uri')
ado_post "Boards creation" "${org}/${proj}/_apis/wit/workitems/\$${item_type}?api-version=7.1" \
  application/json-patch+json "$patch"
item_id=$(jq -er '.id | numbers | select(. > 0)' "$body") || unconfirmed "Invalid creation response for '${title}'."
echo "created #${item_id}: ${title}"
