#!/usr/bin/env bash
set -euo pipefail

# Mirrors the CI plan stage locally: format-check, validate, and produce a saved
# plan per environment. `plan` is a simulation — it applies nothing. The saved
# plan (.tfplan) is exactly what the apply stage would consume after approval.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

terraform -chdir="$ROOT_DIR" fmt -check -recursive

for env in dev prod; do
  echo "==> Validating $env"
  terraform -chdir="$ROOT_DIR/environments/$env" init -backend=false
  terraform -chdir="$ROOT_DIR/environments/$env" validate
  terraform -chdir="$ROOT_DIR/environments/$env" plan -var-file="terraform.tfvars" -out="$env.tfplan"

  echo "==> Plan summary for $env"
  terraform -chdir="$ROOT_DIR/environments/$env" show -no-color "$env.tfplan"
done

echo
echo "Plans saved. In CI these plans are reviewed and gated by a required-reviewer"
echo "approval before 'terraform apply <plan>' runs. To apply a saved plan locally:"
echo "  terraform -chdir=environments/dev apply dev.tfplan"
