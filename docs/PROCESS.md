# Terraform Security Scan, Plan Review and Approval Process

This document explains the gated workflow this repository demonstrates: every
change is **security-scanned**, **planned** (a simulation), the plan is
**reviewed**, an approver gives a **manual approval**, and only then is the
reviewed plan **applied**. Pull requests are simulation-only, and every tool is
free and open source.

## The pipeline

```
 open PR ──► terraform-ci.yml
        │
        ├─ scan   Checkov + tfsec + Trivy; findings posted on PR; check FAILS on any finding
        │
        └─ plan   fmt + validate + plan (simulation) posted on PR for review ──► merge
                                                                                  │
 workflow_dispatch ──► terraform-plan-apply.yml  (manual only, never from a PR)   │
        │                                                                         │
        ├─ 1. plan      generate + upload a saved plan, render summary
        │
        ├─ 2. approval  GitHub Environment "Required reviewers" pauses here
        │               (reviewer reads the plan, then Approve / Reject)
        │
        └─ 3. apply     terraform apply <saved plan>  (exactly what was approved)
```

## 1. Security scan (the gate in the PR review)

Three independent, free/OSS static analyzers run on every pull request, and the
check **fails** if any of them finds a problem:

- **[Checkov](https://www.checkov.io/)** (`checkov -d .`) — policy-as-code with a
  large built-in library (CIS benchmarks, cloud provider best practice, secret
  detection, and more). Configured by [`.checkov.yaml`](../.checkov.yaml).
- **[tfsec](https://github.com/aquasecurity/tfsec)** (`tfsec .`) — Terraform-focused
  static security scanner. Configured by [`.tfsec/config.yml`](../.tfsec/config.yml).
- **[Trivy](https://trivy.dev/)** (`trivy config .`) — Aqua's all-in-one scanner
  in misconfiguration mode (the engine that now supersedes tfsec). Configured by
  [`trivy.yaml`](../trivy.yaml).

Running three tools gives overlapping-but-distinct coverage: a rule missing from
one scanner is often present in another. All three results are posted back onto
the PR as a single comment and to the Actions job summary, so a reviewer sees
exactly what to fix.

These are **static analyzers** — they read the Terraform source and never touch a
cloud API, so the scan needs no credentials, provisions nothing, and is free.

Run the exact same checks locally before pushing:

```bash
bash scripts/scan-local.sh
# or individually:
checkov -d . --output cli
tfsec . --concise-output
trivy config . --exit-code 1
```

### Suppressing an accepted finding

Keep the gate trustworthy by documenting any suppression:

- **Checkov**: add the check ID to `skip-check:` in `.checkov.yaml`, or inline
  with `# checkov:skip=CKV_AWS_XX: reason`.
- **tfsec**: add the rule to `exclude:` in `.tfsec/config.yml`, or inline with
  `# tfsec:ignore:rule-id`.
- **Trivy**: use a `.trivyignore` file or inline `# trivy:ignore:AVD-XXX`.

## 2. Format

```bash
terraform fmt -recursive
```

## 3. Initialize

```bash
terraform init -backend=false
```

## 4. Validate

```bash
terraform validate
```

## 5. Plan (the change to review — a simulation)

```bash
terraform plan -var-file="terraform.tfvars" -out=tfplan
terraform show -no-color tfplan   # human-readable rendering used for review
```

`terraform plan` is a dry run: it computes the change set and applies nothing.
Saving it to a file (`-out=tfplan`) is what makes review meaningful — the apply
step consumes this exact file, so a reviewer approves precisely what will run,
with no drift between "what I reviewed" and "what applied".

## 6. Review

- On a pull request, `terraform-ci.yml` posts the scan findings and the plan
  output as PR comments and to the Actions job summary. Reviewers read the
  proposed changes there.
- In the apply pipeline, the `plan` job renders the same plan to the job summary
  so the approver can read it before approving.

## 7. Approval (the gate before apply)

The approval stage is enforced by a **GitHub Environment protection rule**, not
by custom code. The `apply` job declares `environment: dev` (or `prod`); if that
environment has **Required reviewers** configured, GitHub holds the job in a
`Waiting` state and requests approval.

One-time setup, per environment:

1. Repo **Settings → Environments → New environment**.
2. Name it `dev` (repeat for `prod`).
3. Enable **Required reviewers** and add yourself or your team.
4. (Optional) Add a **Wait timer** or restrict deployment branches to `main`.
5. Save.

Now running **Actions → Terraform Plan, Review and Apply → Run workflow** will:

1. Run `plan` and upload the saved plan.
2. Stop at `apply` with a "Review pending" prompt.
3. Apply only after a reviewer clicks **Approve**.

> Without required reviewers configured, the environment simply imposes no gate
> and the apply runs immediately — so configuring reviewers is what turns this
> into an approval workflow. This apply workflow is **manual only** and never
> runs from a pull request, keeping PRs simulation-only.

## 8. Apply (the reviewed plan)

```bash
terraform apply tfplan
```

Applying the saved plan file (rather than re-planning) guarantees the applied
changes match what was reviewed and approved.

## Safety note

This is a demo. It uses only the `random` and `local` providers, so it creates
no cloud resources and incurs no cost — pull requests are simulation-only, and
even the manual `apply` merely writes a local JSON file. Safe to run end to end
while showcasing the scan / review / approval gates.

## Secret management guidance

Do not commit secrets to Terraform code or tfvars files. For real projects use
GitHub Actions secrets, a cloud secret manager, Terraform Cloud / backend
variables, or Vault. (Checkov and Trivy also include secret-detection policies
that will flag committed credentials in the PR scan.)
