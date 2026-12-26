# AGENTS.md — zug-devs-infra

## This repo is PUBLIC

It is a portfolio piece. **Never commit personal info or anything
sensitive:**

- No real financial or health values, ever.
- No real sample data — any example values or dates must be
  entirely invented.
- No home addresses or home geography.
- No secrets, credentials, tokens, tenant/client/subscription IDs,
  or connection strings — variables, secret stores, and GitHub
  secrets only. No tfstate or tfvars with real values.
- No private family details beyond what is already intentionally
  public in the repo.
- When in doubt, ask Martin before committing.

## What this repo is

Terraform + GitHub Actions for The Zug Devs platform: Azure
Container Apps (scale-to-zero) hosting `zug-devs-hq`, Azure
Databricks paid Lakebase for data, Log Analytics. State in ADLS
Gen2, outside Terraform (bootstrap script owns the resource group).

## Rules

- **Terraform gate is literal:** plan → show Martin → his approval →
  apply that exact plan. Never apply an unreviewed plan.
- Fail closed: required variables (e.g. Entra IDs) have no defaults;
  a plan without them must fail rather than deploy open.
- Never change the repo description.
- The Muse GitHub App has no workflows permission: do not attempt
  to push `.github/workflows/*`, and never work around it with a
  PAT, SSH key, or `gh auth`. Workflow files are pasted by Martin
  in the GitHub UI.
- Verify with `terraform fmt` + `terraform validate` before
  proposing any change.
