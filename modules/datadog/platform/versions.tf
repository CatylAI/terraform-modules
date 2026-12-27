terraform {
  required_version = ">= 1.14, < 2.0"

  required_providers {
    datadog = {
      source  = "DataDog/datadog"
      version = ">= 4.34, < 5.0"
    }
  }
}
