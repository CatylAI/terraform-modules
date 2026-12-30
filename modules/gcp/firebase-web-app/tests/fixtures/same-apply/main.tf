# A root that creates the service hosting the page in the same apply. Its URL is unknown at plan
# time, as in a first real apply.
resource "google_cloud_run_v2_service" "web" {
  project  = "acme-uat"
  name     = "acme-uat-web"
  location = "us-east1"

  template {
    containers {
      image = "us-docker.pkg.dev/cloudrun/container/hello"
    }
  }
}

module "web_app" {
  source = "../../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "storefront"
    repo        = "storefront"
  }
  name               = "site"
  project_id         = "acme-uat"
  authorized_domains = [trimprefix(google_cloud_run_v2_service.web.uri, "https://")]
  browser_key = {
    key_id            = "00000000-1111-2222-3333-444444444444"
    allowed_referrers = ["${google_cloud_run_v2_service.web.uri}/*"]
  }
}

output "name" {
  description = "Service name, for the test to assert on."
  value       = google_cloud_run_v2_service.web.name
}
