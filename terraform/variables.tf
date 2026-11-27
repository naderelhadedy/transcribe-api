variable "aws_region" {
  description = "AWS region for all resources. Must have approved G and VT (GPU) quota."
  type        = string
  default     = "us-east-1"
}

variable "vpc_cidr" {
  description = "Private IP address range of the VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "project_name" {
  description = "Project name, used in resource names and the project tag."
  type        = string
  default     = "transcribe-api"
}
