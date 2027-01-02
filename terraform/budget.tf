# Cost guardrail: monthly budget alert on the platform resource group.
#
# Expected spend is ~$2-5/month (ACA inside its free grant, Lakebase
# pinned at 0.5 CU with 60s scale-to-zero, Databricks workspace with
# no_public_ip=false so no SCC NAT gateway — see databricks.tf; the
# NAT gateway alone was ~$36/month before that fix). A $10 budget
# with alerts at
# 50/80/100% actual and 100% forecast catches a misconfiguration — a
# scale-to-zero timeout reset, an ingestion loop — within about a day
# (Azure cost data lags up to ~24h). Budgets only notify; they never
# stop spend.
#
# Contact emails come from var.budget_contact_emails, supplied at apply
# time (TF_VAR_budget_contact_emails) and never committed — this repo
# is public. With no emails set, the budget is not created at all
# (Azure requires at least one contact), so the first apply can run
# before the variable is wired; set it to activate the guardrail.

resource "azurerm_consumption_budget_resource_group" "platform" {
  count = length(var.budget_contact_emails) > 0 ? 1 : 0

  name              = "budget-zug-devs-monthly"
  resource_group_id = local.resource_group_id
  amount            = var.budget_amount
  time_grain        = "Monthly"

  time_period {
    # Azure requires the first of a month, not earlier than the current
    # month. Default to the first of the apply month; override with
    # var.budget_start_date if ever needed. ignore_changes below keeps
    # the computed date from churning (and forcing replacement) on
    # every later plan.
    start_date = var.budget_start_date != "" ? var.budget_start_date : formatdate("YYYY-MM-01'T'00:00:00Z", timestamp())
  }

  notification {
    enabled        = true
    threshold      = 50
    operator       = "GreaterThan"
    threshold_type = "Actual"
    contact_emails = var.budget_contact_emails
  }

  notification {
    enabled        = true
    threshold      = 80
    operator       = "GreaterThan"
    threshold_type = "Actual"
    contact_emails = var.budget_contact_emails
  }

  notification {
    enabled        = true
    threshold      = 100
    operator       = "GreaterThan"
    threshold_type = "Actual"
    contact_emails = var.budget_contact_emails
  }

  notification {
    enabled        = true
    threshold      = 100
    operator       = "GreaterThan"
    threshold_type = "Forecasted"
    contact_emails = var.budget_contact_emails
  }

  lifecycle {
    ignore_changes = [time_period]
  }
}

# Second budget on the Databricks MANAGED resource group. The
# platform budget above cannot see it — which is exactly how the
# SCC NAT gateway (~$36/month, Dec 2026 actuals) hid from the
# guardrail. Expected spend here is ~$0 (no classic compute, no
# NAT gateway); same $10 amount/alerts as the platform budget, so
# any hourly-billed resource appearing in the managed group trips
# the 50% alert within about a day.
resource "azurerm_consumption_budget_resource_group" "databricks_managed" {
  count = length(var.budget_contact_emails) > 0 ? 1 : 0

  name = "budget-zug-devs-databricks-managed-monthly"
  resource_group_id = join("", [
    "/subscriptions/", data.azurerm_client_config.current.subscription_id,
    "/resourceGroups/rg-zug-devs-databricks-managed",
  ])
  amount     = var.budget_amount
  time_grain = "Monthly"

  time_period {
    start_date = var.budget_start_date != "" ? var.budget_start_date : formatdate("YYYY-MM-01'T'00:00:00Z", timestamp())
  }

  notification {
    enabled        = true
    threshold      = 50
    operator       = "GreaterThan"
    threshold_type = "Actual"
    contact_emails = var.budget_contact_emails
  }

  notification {
    enabled        = true
    threshold      = 80
    operator       = "GreaterThan"
    threshold_type = "Actual"
    contact_emails = var.budget_contact_emails
  }

  notification {
    enabled        = true
    threshold      = 100
    operator       = "GreaterThan"
    threshold_type = "Actual"
    contact_emails = var.budget_contact_emails
  }

  notification {
    enabled        = true
    threshold      = 100
    operator       = "GreaterThan"
    threshold_type = "Forecasted"
    contact_emails = var.budget_contact_emails
  }

  lifecycle {
    ignore_changes = [time_period]
  }

  # The managed group exists only once the workspace does.
  depends_on = [azurerm_databricks_workspace.platform]
}
