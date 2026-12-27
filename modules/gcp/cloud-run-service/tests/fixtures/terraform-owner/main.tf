# The pipeline-owner root after it hands the image to Terraform: the moved block from the README, and a new tag.
module "api" {
  source = "../../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name            = "api"
  project_id      = "acme-uat"
  region          = "us-east1"
  image           = "us-east1-docker.pkg.dev/acme-uat/apps/orders:1.1.0"
  service_account = "acme-uat-orders-api@acme-uat.iam.gserviceaccount.com"
  image_owner     = "terraform"
}

# Computed by the provider at creation, so it survives an update and not a replacement.
output "id" {
  value = module.api.id
}

moved {
  from = module.api.google_cloud_run_v2_service.this[0]
  to   = module.api.google_cloud_run_v2_service.terraform_image[0]
}
