variable "databricks_host" {
  description = "Databricks workspace URL. In CI this comes from the DATABRICKS_HOST secret (TF_VAR_databricks_host)."
  type        = string
  default     = ""
}

variable "app_name" {
  description = "Name of the Databricks App for the platform."
  type        = string
  default     = "zug-devs-hq"
}
