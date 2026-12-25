# NOTE (2026-12-25): the app tier moved to Azure Container Apps
# (container_app.tf). Databricks Apps has no idle auto-stop — an idle
# Medium app bills ~$150/month — while ACA scales to zero inside a
# free grant. The Databricks bundle in zug-devs-hq remains as a
# Free Edition experiment only; no databricks_app resource is managed
# here. If code-first Databricks Apps gains scale-to-zero (today it
# exists only in Beta for Genie App Builder micro-apps), revisit.
