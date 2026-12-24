#!/usr/bin/env bash
# Compatibility entry point: advisory by default, --strict fails on findings.
set -euo pipefail
exec python3 "$(dirname "${BASH_SOURCE[0]}")/check_composition.py" "$@"
