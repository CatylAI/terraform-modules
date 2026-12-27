# Neither resource takes labels or a computed name. The context call still validates the inputs and
# identifies the module (MS-3.1).
module "context" {
  source = "../../_internal/context"

  context = var.context
  name    = var.name
  module  = "gcp-firebase-web-app"
}

# One per project. People sign in through an identity provider such as Google, whose OAuth client
# has no API and is switched on in the Firebase console.
resource "google_identity_platform_config" "this" {
  count = var.enabled ? 1 : 0

  project                    = var.project_id
  autodelete_anonymous_users = true
  authorized_domains         = var.authorized_domains

  sign_in {
    allow_duplicate_emails = false

    # Both declared, because the API always returns them: left out, every plan shows a removal.
    email {
      enabled = false
    }

    phone_number {
      enabled = false
    }
  }
}

# A browser key is public by design: it names the project and authorizes nothing. What it can do is
# spend the project's quota, so it is held to the app's own pages and the APIs they call.
resource "google_apikeys_key" "browser" {
  count = var.enabled && var.browser_key != null ? 1 : 0

  project         = var.project_id
  name            = var.browser_key.key_id
  display_name    = var.browser_key.display_name
  deletion_policy = var.deletion_protection.enabled ? "PREVENT" : "DELETE"

  restrictions {
    browser_key_restrictions {
      allowed_referrers = var.browser_key.allowed_referrers
    }

    dynamic "api_targets" {
      for_each = var.browser_key.allowed_apis
      content {
        service = api_targets.value
      }
    }
  }
}
