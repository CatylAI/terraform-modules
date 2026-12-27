# The pipeline-owner root after it hands the image to Terraform: the moved block from the README, and a new tag.
module "job" {
  source = "../../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name            = "cleanup"
  project_id      = "acme-uat"
  region          = "us-east1"
  image           = "us-east1-docker.pkg.dev/acme-uat/apps/orders:1.1.0"
  image_owner     = "terraform"
  service_account = "acme-uat-orders-cleanup@acme-uat.iam.gserviceaccount.com"
}

# Computed by the provider at creation, so it survives an update and not a replacement.
output "id" {
  value = module.job.id
}

moved {
  from = module.job.google_cloud_run_v2_job.this[0]
  to   = module.job.google_cloud_run_v2_job.terraform_image[0]
}
