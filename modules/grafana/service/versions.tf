terraform {
  required_version = ">= 1.14, < 2.0"

  required_providers {
    # Used through _internal/grafana-board, declared here so a consumer sees it.
    # tflint-ignore: terraform_unused_required_providers
    grafana = {
      source  = "grafana/grafana"
      version = ">= 5.0, < 6.0"
    }
  }
}
