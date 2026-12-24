# zug-devs-infra

Terraform + GitHub Actions for The Zug Devs' personal platform. This repo
manages the infrastructure underneath
[zug-devs-hq](https://github.com/the-zug-devs/zug-devs-hq) — the Databricks
App resource, Lakebase project, SQL warehouse configuration, and workspace
permissions — the same app-repo / infra-repo split used at work.

## How changes flow

- **Pull request** → GitHub Actions runs `terraform fmt -check`,
  `terraform validate`, and `terraform plan`, posting the plan for review.
- **Merge to `main`** → `terraform apply`, gated by a GitHub Environment
  approval. Nothing applies silently.
- Until the Databricks secrets are configured, the workflow skips with a
  notice so the repo stays green pre-setup.

Required GitHub secrets (same pair as the app repo):
`DATABRICKS_HOST` and `DATABRICKS_TOKEN`. Databricks Free Edition has no
account console or account-level APIs, so OIDC federation cannot be
configured; a stored credential with an explicit lifetime is used instead.

## State backend — decision pending

Terraform state needs a home. Not picked yet, deliberately:

| Option | Pros | Cons |
| --- | --- | --- |
| Terraform Cloud (free tier) | Managed state, locking, run history; zero infra to run | Another account; free-tier limits |
| Azure Blob Storage | Cheap, standard `azurerm` backend, state locking via lease | Needs an Azure subscription + storage account to bootstrap |
| S3 + DynamoDB | The classic AWS pattern | Needs an AWS account; more moving parts |

The backend block in `terraform/main.tf` is commented out until this is
decided. Local state is fine for the first experiments; do not commit
`.tfstate` files (see `.gitignore`).

## The Free Edition IaC boundary

A goal of this repo is documenting, empirically, what infrastructure as
code can and cannot reach on Databricks Free Edition:

- **No account console, no account-level APIs.** Account-level resources
  (account service principals, federation policies, metastore assignment)
  are out of Terraform's reach here.
- **Workspace-level resources** (apps, Lakebase projects, warehouses,
  workspace permissions) should be manageable — each one gets verified
  against the live workspace before its resource block is uncommented.
- One workspace, one metastore, serverless only, daily fair-use quota.

Findings get recorded here as they are confirmed, including failures.
That boundary map is part of the portfolio value.

## Layout

```text
terraform/
  main.tf        provider + backend (pending decision)
  variables.tf   workspace host, app name
  outputs.tf
  app.tf         databricks_app skeleton (verify schema before enabling)
.github/workflows/terraform.yml
```
