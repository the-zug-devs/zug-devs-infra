# ACA Easy Auth (Entra ID) — decided 2026-12-25.
#
# Humans: Entra-gated browser surface, unauthenticated requests
# redirect to login. Agent: /api/wealth/* is exempted at the edge
# so Muse can read/write metrics with the API key; the app itself
# authorizes those routes (principal header OR X-API-Key — see
# zug-devs-hq app/auth.py). /api/health is exempt for probes.
# Gym/food reads stay behind Easy Auth; their POSTs are API-key
# gated in-app but NOT edge-exempt, so machine writes there would
# need the same exemption + dual-auth treatment later.
#
# azurerm (~> 4.0, checked 4.81.0) has no container app auth config
# resource, so this uses azapi against the ARM child resource
# Microsoft.App/containerApps/authConfigs (always named "current").
#
# Fail-closed: the Entra variables have no defaults — a plan without
# them fails rather than deploying an open app. Registration steps
# and order of operations: docs/entra-easy-auth.md.


# Shared by prod (below) and dev (dev.tf): same Entra registration,
# same edge exemptions.
locals {
  easy_auth_body = {
    properties = {
      platform = {
        enabled = true
      }
      httpSettings = {
        requireHttps = true
      }
      globalValidation = {
        unauthenticatedClientAction = "RedirectToLoginPage"
        redirectToProvider          = "azureactivedirectory"
        excludedPaths = [
          "/api/health",
          "/api/wealth/*",
        ]
      }
      identityProviders = {
        azureActiveDirectory = {
          enabled = true
          registration = {
            clientId                = var.entra_client_id
            clientSecretSettingName = "entra-client-secret"
            openIdIssuer            = "https://login.microsoftonline.com/${var.entra_tenant_id}/v2.0"
          }
          validation = {
            # ID-token audience is the client ID; api:// form covers
            # an Application ID URI set on the registration.
            allowedAudiences = [
              var.entra_client_id,
              "api://${var.entra_client_id}",
            ]
          }
          login = {
            disableWWWAuthenticate = false
          }
        }
      }
      login = {
        tokenStore = {
          enabled = true
        }
      }
    }
  }
}

resource "azapi_resource" "hq_auth" {
  type      = "Microsoft.App/containerApps/authConfigs@2024-03-01"
  name      = "current"
  parent_id = azurerm_container_app.hq.id

  body = local.easy_auth_body
}
