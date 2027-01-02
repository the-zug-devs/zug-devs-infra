# ACA Easy Auth (Entra ID) — decided 2026-12-25.
#
# Humans: Entra-gated browser surface, unauthenticated requests
# redirect to login; /api/wealth/* sits behind Easy Auth so the
# principal header is injected for the browser. Agent: only
# /api/agent/* is exempted at the edge so Muse can read/write
# metrics with the API key (API-key only there; exempt paths get
# no principal header and one could be spoofed — see zug-devs-hq
# app/auth.py). /api/health is exempt for probes.
# Gym/food reads stay behind Easy Auth; their POSTs are API-key
# gated in-app but NOT edge-exempt, so machine writes there would
# need the same exemption + dual-auth treatment later.
#
# azurerm (~> 4.0, checked 4.81.0) has no container app auth config
# resource, so this uses azapi against the ARM child resource
# Microsoft.App/containerApps/authConfigs (always named "current").
#
# The app registration itself is Terraform-managed (entra.tf);
# only the GitHub OIDC deploy identity is manual bootstrap.
# Fail-closed: var.owner_entra_object_id has no default.
# Details: docs/entra-easy-auth.md.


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
          "/api/agent/*",
        ]
      }
      identityProviders = {
        azureActiveDirectory = {
          enabled = true
          registration = {
            clientId                = azuread_application.easy_auth.client_id
            clientSecretSettingName = "entra-client-secret"
            openIdIssuer            = "https://login.microsoftonline.com/${data.azuread_client_config.current.tenant_id}/v2.0"
          }
          validation = {
            # ID-token audience is the client ID; api:// form covers
            # an Application ID URI set on the registration.
            allowedAudiences = [
              azuread_application.easy_auth.client_id,
              "api://${azuread_application.easy_auth.client_id}",
            ]
          }
          login = {
            disableWWWAuthenticate = false
          }
        }
      }
      login = {
        # Token store off: API requires a blob SAS URL
        # setting to enable it, and the app reads identity from
        # Easy Auth headers, never stored tokens.
        tokenStore = {
          enabled = false
        }
      }
    }
  }
}

resource "azapi_resource" "hq_auth" {
  type      = "Microsoft.App/containerApps/authConfigs@2026-01-01"
  name      = "current"
  parent_id = azurerm_container_app.hq.id

  body = local.easy_auth_body
}
