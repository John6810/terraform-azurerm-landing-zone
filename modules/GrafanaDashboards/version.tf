terraform {
  required_version = ">= 1.12.0"
  required_providers {
    grafana = {
      source  = "grafana/grafana"
      version = "~> 5.0"
    }
  }
}
