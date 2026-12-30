# The smallest correct call: Google sign-in for one site, and a browser key that works on that site
# only. A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/firebase-web-app?ref=gcp-firebase-web-app-v0.1.0" # x-release-please-version
module "web_app" {
  source = "../.."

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
