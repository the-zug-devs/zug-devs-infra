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
