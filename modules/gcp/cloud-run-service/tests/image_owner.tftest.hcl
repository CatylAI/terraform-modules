# Changing image_owner on a live service moves it to the other resource block (ADR-0035). The mock
# provider makes up a random id when a service is created, so an unchanged id proves the moved block
# kept the service instead of replacing it.
mock_provider "google" {}

run "pipeline_owns_the_image" {
  state_key = "service"

  module {
    source = "./tests/fixtures/pipeline-owner"
  }
}

run "moves_to_terraform_without_replacing_the_service" {
  command   = plan
  state_key = "service"

  module {
    source = "./tests/fixtures/terraform-owner"
  }

  assert {
    condition     = output.id == run.pipeline_owns_the_image.id
    error_message = "with the moved block, handing the image to Terraform must keep the service."
  }
}
