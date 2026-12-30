# Every input group exercised, for a page that also uses Firestore, Storage and App Check. In a
# root, these values live in envs/<env>.tfvars, not here.
module "web_app" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "storefront"
    repo        = "storefront"
  }
  name       = "site"
  project_id = "acme-uat"

  authorized_domains = [
    "localhost", # development sign-ins; never in production
    "acme-uat.firebaseapp.com",
    "uat.example.com",
  ]

  browser_key = {
    key_id       = "00000000-1111-2222-3333-444444444444"
    display_name = "Storefront browser key"
    allowed_referrers = [
      "https://uat.example.com/*",
      "https://acme-uat.firebaseapp.com/*",
      "http://localhost:3000/*",
    ]
    allowed_apis = [
      "firebaseappcheck.googleapis.com",
      "firebasestorage.googleapis.com",
      "firestore.googleapis.com",
      "identitytoolkit.googleapis.com",
      "securetoken.googleapis.com",
    ]
  }

  deletion_protection = { enabled = true }
}
