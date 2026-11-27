provider "aws" {
  # Credentials come from the local AWS CLI login (aws configure / AWS_PROFILE).
  region = var.aws_region

  # Added to every resource this provider creates.
  default_tags {
    tags = {
      project    = var.project_name
      managed_by = "terraform"
    }
  }
}
