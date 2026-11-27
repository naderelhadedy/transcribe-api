variable "aws_region" {
  description = "AWS region for all resources. Must have approved G and VT (GPU) quota."
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Project name, used in resource names and the project tag."
  type        = string
  default     = "transcribe-api"
}
