terraform {
  required_version = ">= 1.9"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.50"
    }
  }

  cloud {
    organization = "Katta"

    workspaces {
      name = "gcp-week-18"

      # Without this, `terraform init` creates the workspace in HCP's DEFAULT
      # project, which does not inherit the gcp-wif-credentials variable set,
      # and the run fails with a Google application-default-credentials error
      # that points nowhere near the real cause. Requires Terraform 1.6+.
      project = "GCP Platform Lab"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}
