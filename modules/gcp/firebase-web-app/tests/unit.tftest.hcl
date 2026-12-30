mock_provider "google" {}

variables {
  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "storefront"
    repo        = "storefront"
  }
  name               = "site"
  project_id         = "acme-uat"
  authorized_domains = ["acme-uat.firebaseapp.com", "www.example.com"]
  browser_key = {
    key_id            = "00000000-1111-2222-3333-444444444444"
    allowed_referrers = ["https://www.example.com/*", "https://acme-uat.firebaseapp.com/*"]
  }
}

run "secure_defaults" {
  command = plan

  assert {
    condition     = google_identity_platform_config.this[0].project == "acme-uat" && google_identity_platform_config.this[0].authorized_domains == tolist(["acme-uat.firebaseapp.com", "www.example.com"])
    error_message = "authorized domains must be exactly the caller's, in order, with nothing added."
  }
  assert {
    condition     = google_identity_platform_config.this[0].sign_in[0].email[0].enabled == false && google_identity_platform_config.this[0].sign_in[0].phone_number[0].enabled == false
    error_message = "email and phone sign-in must be off."
  }
  assert {
    condition     = google_identity_platform_config.this[0].sign_in[0].allow_duplicate_emails == false && google_identity_platform_config.this[0].autodelete_anonymous_users == true
    error_message = "one account per email address, and anonymous users must expire."
  }
  assert {
    condition     = google_apikeys_key.browser[0].restrictions[0].browser_key_restrictions[0].allowed_referrers == tolist(["https://www.example.com/*", "https://acme-uat.firebaseapp.com/*"])
    error_message = "the key must be held to the caller's pages."
  }
  assert {
    condition     = google_apikeys_key.browser[0].restrictions[0].api_targets[*].service == tolist(["identitytoolkit.googleapis.com", "securetoken.googleapis.com"])
    error_message = "the key must call sign-in and token refresh only by default."
  }
  assert {
    condition     = google_apikeys_key.browser[0].name == "00000000-1111-2222-3333-444444444444" && google_apikeys_key.browser[0].display_name == "Browser key (auto created by Firebase)"
    error_message = "the key must be the one Firebase created, under the name Firebase gave it."
  }
  assert {
    condition     = google_apikeys_key.browser[0].deletion_policy == "PREVENT"
    error_message = "Terraform must refuse to destroy the key by default."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables { enabled = false }

  assert {
    condition     = length(google_identity_platform_config.this) == 0 && length(google_apikeys_key.browser) == 0
    error_message = "enabled = false must create nothing."
  }
  assert {
    condition     = output.auth_config_id == null && output.browser_key_id == null
    error_message = "outputs must be null when disabled."
  }
}

run "null_key_leaves_it_unmanaged" {
  command = plan
  variables { browser_key = null }

  assert {
    condition     = length(google_apikeys_key.browser) == 0 && length(google_identity_platform_config.this) == 1
    error_message = "browser_key = null must manage the sign-in configuration only."
  }
}

run "complete_configuration" {
  command = plan
  variables {
    browser_key = {
      key_id            = "00000000-1111-2222-3333-444444444444"
      display_name      = "Storefront browser key"
      allowed_referrers = ["https://*.example.com/*", "http://localhost:3000/*"]
      allowed_apis      = ["securetoken.googleapis.com", "firestore.googleapis.com", "identitytoolkit.googleapis.com"]
    }
    deletion_protection = { enabled = false }
  }

  assert {
    condition     = google_apikeys_key.browser[0].restrictions[0].api_targets[*].service == tolist(["firestore.googleapis.com", "identitytoolkit.googleapis.com", "securetoken.googleapis.com"])
    error_message = "allowed_apis must replace the default set, in a stable order."
  }
  assert {
    condition     = google_apikeys_key.browser[0].display_name == "Storefront browser key" && google_apikeys_key.browser[0].deletion_policy == "DELETE"
    error_message = "the display name and deletion protection must be overridable."
  }
}

run "rejects_no_authorized_domains" {
  command = plan
  variables { authorized_domains = [] }
  expect_failures = [var.authorized_domains]
}

run "rejects_domain_with_scheme" {
  command = plan
  variables { authorized_domains = ["https://www.example.com"] }
  expect_failures = [var.authorized_domains]
}

run "rejects_full_key_name" {
  command = plan
  variables { browser_key = { key_id = "projects/acme-uat/locations/global/keys/abc", allowed_referrers = ["https://www.example.com/*"] } }
  expect_failures = [var.browser_key]
}

run "rejects_unrestricted_referrers" {
  command = plan
  variables { browser_key = { key_id = "abc", allowed_referrers = [] } }
  expect_failures = [var.browser_key]
}

run "rejects_unrestricted_apis" {
  command = plan
  variables { browser_key = { key_id = "abc", allowed_referrers = ["https://www.example.com/*"], allowed_apis = [] } }
  expect_failures = [var.browser_key]
}

run "rejects_wildcard_referrer" {
  command = plan
  variables { browser_key = { key_id = "abc", allowed_referrers = ["*"] } }
  expect_failures = [var.browser_key]
}

run "rejects_plain_http_referrer" {
  command = plan
  variables { browser_key = { key_id = "abc", allowed_referrers = ["http://www.example.com/*"] } }
  expect_failures = [var.browser_key]
}

run "rejects_short_api_name" {
  command = plan
  variables { browser_key = { key_id = "abc", allowed_referrers = ["https://www.example.com/*"], allowed_apis = ["firestore"] } }
  expect_failures = [var.browser_key]
}

run "rejects_bad_project_id" {
  command = plan
  variables { project_id = "Acme_UAT" }
  expect_failures = [var.project_id]
}
