terraform {
  required_version = ">= 1.9"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
  }

  cloud {
    organization = "Katta"

    workspaces {
      name = "gcp-week-15"

      # Without this, `terraform init` creates the workspace in HCP's DEFAULT
      # project, which does not inherit the gcp-wif-credentials variable set -
      # and the run then fails with a Google "application default credentials"
      # error that points nowhere near the real cause. Weeks 14 and 15 both
      # lost time to it before anyone noticed the lever existed.
      # Requires Terraform 1.6+.
      project = "GCP Platform Lab"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}
