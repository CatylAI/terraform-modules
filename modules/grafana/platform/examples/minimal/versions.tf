terraform {
  required_version = ">= 1.14, < 2.0"

  required_providers {
    grafana = {
      source  = "grafana/grafana"
      version = ">= 5.3, < 6.0"
    }
  }
}

# Address and credential come from GRAFANA_URL and GRAFANA_AUTH.
provider "grafana" {}
