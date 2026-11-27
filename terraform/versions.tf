terraform {
  required_version = "~> 1.15"

  # Terraform state is stored in HCP Terraform. Plan and apply run on this machine
  # (the workspace's Execution Mode must be "Local"), using the local AWS CLI credentials.
  cloud {
    organization = "nader-elhadedy-workspace"

    workspaces {
      name = "transcribe-api"
    }
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}
