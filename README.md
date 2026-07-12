# Terraform IaC Security Scan, Plan Review & Approval Gate

A safe, GitHub-ready Terraform demo that showcases an **IaC-security-scan → plan
→ review → manual approval → apply** workflow. It **scans** the Terraform for
security misconfigurations with **three independent, free scanners** on every
pull request (blocking the check on findings), reviews the plan changes, and
requires a human approval before `terraform apply` runs.

It creates **no cloud resources** and needs **no cloud credentials** — it uses
only the `random` and `local` providers, and the scanners are static analyzers —
so the full pipeline is **simulation-only on pull requests** and **100% free** to
run for portfolio demos and interviews.

> Adapted from the companion
> [terraform-lint](https://github.com/BozyBonifacio/terraform-lint) project,
> swapping the **TFLint** style/lint gate for an **IaC security gate** built from
> [Checkov](https://www.checkov.io/), [tfsec](https://github.com/aquasecurity/tfsec),
> and [Trivy](https://trivy.dev/) — all free and open source.

## What this demonstrates

- **Security-scanning the Terraform in the PR review** — Checkov, tfsec, and
  Trivy each run static analysis on every PR, post consolidated findings as a PR
  comment, and **fail the check** if any scanner finds an issue
- **Three scanners, three perspectives** — overlapping-but-different policy sets,
  so a misconfiguration missed by one is likely caught by another
- **Simulation only on PRs** — `terraform plan` (a dry run) plus static scans;
  nothing is provisioned, no credentials are used, no cost is incurred
- Reviewing the Terraform **plan** before anything is applied
- A **saved plan** as the contract between review and apply (apply runs the exact
  reviewed plan — no drift)
- A **manual approval stage** before `apply`, enforced by GitHub Environment
  required reviewers
- Environment separation for `dev` and `prod`
- Reusable module design, variable validation, pinned providers, and outputs

## Repository structure

```text
.
├── .github/workflows/
│   ├── terraform-ci.yml            # PR: SECURITY SCAN (Checkov+tfsec+Trivy) + validate + plan, posts results
│   └── terraform-plan-apply.yml    # manual: plan → approval gate → apply (saved plan)
├── .checkov.yaml                   # Checkov config (Terraform framework, offline)
├── trivy.yaml                      # Trivy config (misconfiguration scanning)
├── .tfsec/config.yml               # tfsec config (minimum severity)
├── environments/
│   ├── dev/
│   └── prod/
├── modules/
│   └── deployment-metadata/
├── docs/
│   └── PROCESS.md
├── scripts/
│   ├── scan-local.sh               # run the same Checkov + tfsec + Trivy scans locally
│   └── validate-local.sh           # run fmt + validate + plan locally
├── .gitignore
└── README.md
```

## How the security gate works

`terraform-ci.yml` has two jobs that run on every pull request:

1. **scan** — installs and runs three free/OSS scanners over the Terraform:
   - **Checkov** (`checkov -d .`) — policy-as-code with a large built-in library
     (CIS, cloud best practice, secrets, and more).
   - **tfsec** (`tfsec .`) — Terraform-focused static security scanner.
   - **Trivy** (`trivy config .`) — Aqua's all-in-one scanner in misconfiguration
     mode (the engine that now supersedes tfsec).

   All three outputs are written to the job summary and posted as a single
   (updated-in-place) PR comment, and then the job **fails** if any scanner
   reported a finding. This is the required PR check that keeps insecure
   Terraform out of the branch.
2. **plan** — runs `fmt`/`validate`/`plan` for `dev` and `prod` and posts each
   plan as a PR comment. `plan` is a **simulation**: it computes the change set
   but applies nothing.

Each scanner is installed at pinned/latest OSS versions into a user-writable
directory in the runner — no sudo, no system packages, no external SaaS, no
tokens beyond the built-in `GITHUB_TOKEN` (used only to avoid API rate limits).

### Why these findings are usually clean here

The demo provisions only `random_id` and `local_file`, which have no cloud
attack surface, so the scanners typically report **no issues** and the gate
passes green. That is the point: the pipeline proves the gate runs on every PR.
To see the gate **catch** something — with zero cost and nothing applied, since
static analysis needs no credentials — add an insecure cloud resource on a
branch, e.g.:

```hcl
# Add to a .tf file on a branch to watch the scanners flag it.
resource "aws_s3_bucket" "demo" {
  bucket = "insecure-demo-bucket"
  # no encryption, no logging, no public-access block -> all three scanners flag it
}
```

Open a PR with that change and the security check fails with the findings
explained in the PR comment. Delete the resource and the check goes green again.
No AWS account, credentials, or `apply` required — the scanners read the code.

## How the approval gate works

`terraform-plan-apply.yml` runs **only on manual dispatch** (never from a PR) and
has three stages:

1. **plan** — runs `terraform plan -out=tfplan`, renders the plan to the job
   summary for review, and uploads the saved plan as an artifact.
2. **approval** — the `apply` job targets a GitHub **Environment** (`dev`/`prod`).
   When that environment has **Required reviewers** configured, GitHub pauses the
   job and requests approval. Nothing applies until a reviewer approves.
3. **apply** — downloads the saved plan and runs `terraform apply tfplan`, so the
   applied changes are exactly what was reviewed. (Still free: it only writes a
   local JSON metadata file.)

### One-time setup (enables the approval gate)

1. **Settings → Environments → New environment** → name it `dev` (repeat for `prod`).
2. Enable **Required reviewers** and add yourself or your team. Save.

Then go to **Actions → Terraform Plan, Review and Apply → Run workflow**, pick an
environment, and the run will stop at the apply step until you approve it. Full
walkthrough in [docs/PROCESS.md](docs/PROCESS.md).

> If no required reviewers are configured, the environment imposes no gate and
> apply runs immediately. Configuring reviewers is what makes it an approval flow.

## Quick start (local)

Install [Terraform](https://developer.hashicorp.com/terraform/install),
[Checkov](https://www.checkov.io/2.Basics/Installing%20Checkov.html),
[tfsec](https://github.com/aquasecurity/tfsec#installation), and
[Trivy](https://trivy.dev/latest/getting-started/installation/), then:

```bash
# Security-scan exactly like CI does (Checkov + tfsec + Trivy)
bash scripts/scan-local.sh

# Or run the pieces yourself
checkov -d . --output cli
tfsec . --concise-output
trivy config . --exit-code 1

cd environments/dev
terraform init -backend=false
terraform validate
terraform plan -var-file="terraform.tfvars" -out=tfplan   # simulation
terraform show tfplan                                      # review
terraform apply tfplan                                     # apply exactly what you reviewed
```

Or validate and plan both environments at once:

```bash
bash scripts/validate-local.sh
```

## Try the review flow

1. Open a pull request that changes a value — e.g. set `replicas = 2` in
   [environments/dev/terraform.tfvars](environments/dev/terraform.tfvars).
2. `terraform-ci.yml` runs the **scan** job (Checkov + tfsec + Trivy) and posts
   the consolidated results as a PR comment; the check fails on any finding.
3. It also runs `validate`/`plan` and posts the plan (a simulation) as a PR
   comment for review.
4. Merge, then run the **Terraform Plan, Review and Apply** workflow and approve
   the apply when prompted.

To see the security gate catch something, add an insecure resource on a branch
(see the S3 example above) and watch the check fail with an explanatory comment —
no credentials and no `apply` needed.

## No real cloud cost

This project never provisions real infrastructure. It uses `random_id` to
simulate a generated deployment ID and `local_file` to write deployment metadata,
and the scanners are static analyzers. Pull requests run **simulation only**, and
all tooling is free and open source. Safe for public demos and interviews.

## Talking points for interviews

- I run **three independent IaC security scanners** (Checkov, tfsec, Trivy) in CI
  and make them a **required, blocking** PR check, with findings surfaced directly
  on the pull request.
- PRs are **simulation-only** — static security scans plus `terraform plan`;
  nothing is provisioned and no credentials are exposed.
- The whole pipeline is **free and open source** — no paid SaaS, no cloud account.
- I never apply un-reviewed Terraform; the plan is reviewed first.
- I apply a **saved plan** so what ships equals what was approved.
- I gate apply behind a manual approval using GitHub Environments.
- I separate environments and keep environment values in tfvars.
- I pin `required_providers`, document variables/outputs, and keep secrets out of
  Terraform code.
- Static IaC scanning finds misconfigurations **before** anything is deployed —
  shifting security left at zero infrastructure cost.
