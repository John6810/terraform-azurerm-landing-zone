"""Require successful Azure Pipelines validation of the tree about to be published."""
import argparse
import json
import os
import re
import urllib.parse
import urllib.request

MAIN = "refs/heads/main"


class AzureRepos:
    def __init__(self):
        self.project = os.environ["SYSTEM_TEAMPROJECTID"]
        self.repo = os.environ["BUILD_REPOSITORY_ID"]
        self.url = os.environ["SYSTEM_COLLECTIONURI"].rstrip("/") + "/" + self.project + "/_apis/"
        self.token = os.environ["SYSTEM_TOKEN"]

    def request(self, path, params=None, data=None):
        query = urllib.parse.urlencode({"api-version": "7.1", **(params or {})})
        req = urllib.request.Request(self.url + path + "?" + query,
                                     headers={"Authorization": "Bearer " + self.token,
                                              "Content-Type": "application/json"},
                                     data=None if data is None else json.dumps(data).encode())
        with urllib.request.urlopen(req, timeout=30) as result:
            return json.load(result)

    def main_head(self):
        refs = self.request(f"git/repositories/{self.repo}/refs", {"filter": "heads/main"})["value"]
        return next(ref["objectId"] for ref in refs if ref["name"] == MAIN)

    def tree(self, sha):
        return self.request(f"git/repositories/{self.repo}/commits/{sha}")["treeId"]

    def direct_build(self, definition, sha):
        query = {"definitions": definition, "branchName": MAIN, "queryOrder": "queueTimeDescending",
                 "$top": 100, "repositoryId": self.repo, "repositoryType": "TfsGit"}
        runs = self.request("build/builds", query)["value"]
        return next((b for b in runs if b["sourceVersion"] == sha and b["sourceBranch"] == MAIN
                     and b["repository"]["id"] == self.repo and b["definition"]["id"] == definition), None)

    def pr_builds(self, sha, definitions):
        lookup = self.request(f"git/repositories/{self.repo}/pullrequestquery",
                              data={"queries": [{"type": "lastMergeCommit", "items": [sha]}]})
        prs = [p for p in lookup["results"][0].get(sha, [])
               if p["status"] == "completed" and p["targetRefName"] == MAIN
               and p["lastMergeCommit"]["commitId"] == sha]
        if len(prs) != 1:
            return {}
        number = prs[0]["pullRequestId"]
        policies = self.request("policy/evaluations", {
            "api-version": "7.1-preview.1", "artifactId": f"vstfs:///CodeReview/CodeReviewId/{self.project}/{number}"
        })["value"]
        expected = self.tree(sha)
        trees = {}
        verified = {}
        for policy in policies:
            definition = policy["configuration"]["settings"].get("buildDefinitionId")
            if definition not in definitions or policy["status"] != "approved":
                continue
            build_id = (policy.get("context") or {}).get("buildId")
            if not build_id:
                continue
            run = self.request(f"build/builds/{int(build_id)}")
            if (run["repository"]["id"] != self.repo or run["definition"]["id"] != definition
                    or run["sourceBranch"] != f"refs/pull/{number}/merge" or not green(run)):
                continue
            revision = run["sourceVersion"]
            if revision not in trees:
                trees[revision] = self.tree(revision)
            if trees[revision] == expected:
                verified[definition] = run["id"]
        return verified

    def queue(self, definition, sha):
        run = self.request("build/builds", data={
            "definition": {"id": definition}, "sourceBranch": MAIN, "sourceVersion": sha
        })
        print(f"Queued validation build {run['id']} for pipeline {definition}", flush=True)


def green(run):
    return run["status"] == "completed" and run.get("result") == "succeeded"


def ready(api, sha, definitions, enqueue):
    if api.main_head() != sha:
        print("A newer main revision owns publication")
        return False
    runs = {d: api.direct_build(d, sha) for d in definitions}
    missing = {d for d, run in runs.items() if run is None}
    from_pr = api.pr_builds(sha, missing) if missing else {}
    pending = False
    for definition, run in runs.items():
        if run is None:
            if definition in from_pr:
                print(f"{definitions[definition]} passed in PR build {from_pr[definition]} (same Git tree)")
            else:
                if enqueue:
                    api.queue(definition, sha)
                pending = True
        elif green(run):
            print(f"{definitions[definition]} passed in main build {run['id']}")
        elif run["status"] == "completed":
            raise SystemExit(f"Publication blocked: {definitions[definition]} build {run['id']} is {run.get('result')}")
        else:
            print(f"Waiting for {definitions[definition]} build {run['id']}")
            pending = True
    return not pending


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--enqueue-missing", action="store_true")
    args = parser.parse_args()
    definitions = {int(os.environ[key]): label for key, label in (
        ("CI_ID", "CI Modules"), ("DRIFT_ID", "Drift Lint"), ("SECURITY_ID", "IaC Security Scan"))}
    sha = os.environ["BUILD_SOURCEVERSION"]
    if len(definitions) != 3 or not re.fullmatch("[a-fA-F0-9]{40}", sha):
        raise SystemExit("Invalid validation pipelines or source revision")
    enqueue = args.enqueue_missing and os.environ["BUILD_REASON"] in ("Manual", "IndividualCI", "BatchedCI")
    approved = ready(AzureRepos(), sha, definitions, enqueue)
    print(f"##vso[task.setvariable variable=publishGreen]{str(approved).lower()}")


if __name__ == "__main__":
    main()
