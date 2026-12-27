variable "location" {
  description = "Azure region for all resources."
  type        = string
  default     = "centralus"
}

variable "resource_group_name" {
  description = "Resource group holding the platform. Created by scripts/bootstrap-state.sh (it also holds the state storage account, which must live outside Terraform)."
  type        = string
  default     = "rg-zug-devs"
}

variable "manage_resource_group" {
  description = "Set true only if Terraform should own the resource group itself. Default false: bootstrap creates it, Terraform reads it as a data source, so state storage is never at risk from an apply."
  type        = bool
  default     = false
}

variable "app_name" {
  description = "Name of the zug-devs-hq Container App."
  type        = string
  default     = "zug-devs-hq"
}

variable "container_image" {
  description = "Container image for zug-devs-hq. Placeholder until the first GHCR push from the hq deploy workflow; CI updates the revision image on each deploy."
  type        = string
  default     = "ghcr.io/the-zug-devs/zug-devs-hq:latest"
}

variable "container_cpu" {
  description = "vCPU for the Container App replica. 0.25 is the Consumption minimum and plenty for a personal tool."
  type        = number
  default     = 0.25
}

variable "container_memory" {
  description = "Memory for the Container App replica."
  type        = string
  default     = "0.5Gi"
}

variable "database_url" {
  description = "Lakebase Postgres connection string, stored as a Container Apps secret. Empty until Lakebase exists; the app runs without a database (DB endpoints 503) until set. Supply via TF_VAR_database_url from a secret store, never commit."
  type        = string
  default     = ""
  sensitive   = true
}

variable "zug_api_key" {
  description = "API key required on all POST endpoints, stored as a Container Apps secret. Empty means writes fail closed (503). Supply via TF_VAR_zug_api_key from a secret store, never commit."
  type        = string
  default     = ""
  sensitive   = true
}

variable "databricks_workspace_name" {
  description = "Name of the Azure Databricks workspace hosting paid Lakebase."
  type        = string
  default     = "dbw-zug-devs"
}

variable "databricks_host" {
  description = "Databricks workspace URL for the workspace-level provider. In CI this comes from the DATABRICKS_HOST secret (TF_VAR_databricks_host). Empty until the workspace exists."
  type        = string
  default     = ""
}

variable "tags" {
  description = "Extra tags merged onto all resources."
  type        = map(string)
  default     = {}
}

variable "entra_tenant_id" {
  description = "Entra tenant ID for Easy Auth (single-tenant app registration). Required, no default: a plan without the Entra variables fails rather than deploying an open app. See docs/entra-easy-auth.md."
  type        = string

  validation {
    condition     = length(trimspace(var.entra_tenant_id)) > 0
    error_message = "entra_tenant_id must be set (Easy Auth is fail-closed)."
  }
}

variable "entra_client_id" {
  description = "Application (client) ID of the Entra app registration used by ACA Easy Auth. Required, no default. See docs/entra-easy-auth.md."
  type        = string

  validation {
    condition     = length(trimspace(var.entra_client_id)) > 0
    error_message = "entra_client_id must be set (Easy Auth is fail-closed)."
  }
}

variable "entra_client_secret" {
  description = "Client secret for the Entra Easy Auth app registration, stored as a Container Apps secret and referenced by the auth config. Required, no default. Supply via TF_VAR_entra_client_secret from a secret store, never commit."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.entra_client_secret) > 0
    error_message = "entra_client_secret must be set (Easy Auth is fail-closed)."
  }
}

variable "enable_lakebase" {
  description = "Phase-2 gate: create the Lakebase project/branch/endpoint. Requires var.databricks_host set to the live workspace. Leave false for the first apply that creates the workspace."
  type        = bool
  default     = false
}

variable "lakebase_project_id" {
  description = "Lakebase Autoscaling project ID (lowercase, hyphens)."
  type        = string
  default     = "zug-devs"
}

variable "lakebase_min_cu" {
  description = "Lakebase minimum compute units. 0.5 is the platform minimum; keep it there for cost."
  type        = number
  default     = 0.5

  validation {
    condition     = var.lakebase_min_cu >= 0.5
    error_message = "lakebase_min_cu minimum is 0.5 CU."
  }
}

variable "lakebase_max_cu" {
  description = "Lakebase maximum compute units (autoscaling ceiling). Defaults to 0.5 = the minimum: a single-user app does not need to scale up, and a fixed floor keeps cost predictable (~$2-5/mo). Raise deliberately only if real load ever demands it."
  type        = number
  default     = 0.5

  validation {
    condition     = var.lakebase_max_cu >= var.lakebase_min_cu
    error_message = "lakebase_max_cu must be at least lakebase_min_cu."
  }
}

variable "lakebase_suspend_timeout" {
  description = "Scale-to-zero idle timeout. 60s is the platform minimum and the cost-control setting: the 24h default would keep compute always-on with daily use. Valid range 60s-604800s."
  type        = string
  default     = "60s"

  validation {
    condition     = can(regex("^[0-9]+s$", var.lakebase_suspend_timeout))
    error_message = "lakebase_suspend_timeout must be whole seconds, e.g. \"60s\"."
  }
}

variable "log_analytics_daily_quota_gb" {
  description = "Daily Log Analytics ingestion cap in GB. Normal volume is megabytes (inside the 5 GB/month free ingestion); 0.5 caps a logging-loop or attack-traffic worst case at roughly $1.15/day beyond the free grant. Tradeoff: once tripped, ingestion stops and logs go blind for the rest of the day."
  type        = number
  default     = 0.5

  validation {
    condition     = var.log_analytics_daily_quota_gb > 0
    error_message = "log_analytics_daily_quota_gb must be positive (the cap is the guardrail; do not disable it)."
  }
}

variable "budget_amount" {
  description = "Monthly budget amount (billing currency) for the platform resource group. Expected spend is ~$2-5/month; $10 alerts well before anything hurts. Budgets notify only, never stop spend."
  type        = number
  default     = 10

  validation {
    condition     = var.budget_amount > 0
    error_message = "budget_amount must be positive."
  }
}

variable "budget_contact_emails" {
  description = "Email addresses for budget alert notifications. Supply via TF_VAR_budget_contact_emails at apply time, never commit (public repo). Empty list (default) means the budget resource is not created; set at least one address to activate it."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for e in var.budget_contact_emails : can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", e))])
    error_message = "budget_contact_emails entries must be email addresses."
  }
}

variable "budget_start_date" {
  description = "Budget start date override, RFC3339 first-of-month (e.g. \"2027-01-01T00:00:00Z\"). Empty (default) uses the first of the apply month, frozen by ignore_changes so later plans do not churn."
  type        = string
  default     = ""

  validation {
    condition     = var.budget_start_date == "" || can(regex("^[0-9]{4}-[0-9]{2}-01T00:00:00Z$", var.budget_start_date))
    error_message = "budget_start_date must be empty or a first-of-month RFC3339 timestamp like \"2027-01-01T00:00:00Z\"."
  }
}
