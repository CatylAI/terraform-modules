# A root whose deploy pipeline owns the image. tests/image_owner.tftest.hcl applies it with a mock provider.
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
  image           = "us-east1-docker.pkg.dev/acme-uat/apps/orders:1.0.0"
  service_account = "acme-uat-orders-cleanup@acme-uat.iam.gserviceaccount.com"
}

# Computed by the provider at creation, so it survives an update and not a replacement.
output "id" {
  value = module.job.id
}
