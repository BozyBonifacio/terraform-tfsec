#!/usr/bin/env bash
set -uo pipefail

# Mirrors the CI security-scan stage locally: runs Checkov, tfsec, and Trivy
# (config mode) over the Terraform in this repo. All three are free, open-source
# static analyzers — this scans the code and provisions nothing. Run it before
# opening a PR so the security check passes on the first push.
#
# Install the tools once:
#   Checkov: pip install checkov            (https://www.checkov.io/)
#   tfsec:   brew install tfsec  / download (https://github.com/aquasecurity/tfsec)
#   Trivy:   brew install trivy  / download (https://trivy.dev/)

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

status=0

run() {
  local name="$1"
  shift
  echo "==> $name"
  if command -v "$1" >/dev/null 2>&1; then
    if ! "$@"; then
      echo "    $name reported issues (see above)."
      status=1
    fi
  else
    echo "    $1 not found on PATH — skipping. Install it to run this check."
  fi
  echo
}

run "Checkov" checkov -d . --output cli
run "tfsec" tfsec . --no-color --concise-output
run "Trivy config scan" trivy config . --no-progress --exit-code 1

if [ "$status" -eq 0 ]; then
  echo "Security scan passed (or skipped). ✅"
else
  echo "Security scan found issues. ❌  Fix or document the findings before opening a PR."
fi
exit "$status"
