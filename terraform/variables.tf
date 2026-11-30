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

variable "public_subnet_cidr" {
  description = "IP address range of the public subnet. Must sit inside vpc_cidr."
  type        = string
  default     = "10.0.1.0/24"
}

variable "availability_zone" {
  description = "Availability zone for the subnet, and so for both instances. Must offer the GPU instance type."
  type        = string
  default     = "us-east-1a"
}

variable "ingress_cidr" {
  description = "IP range allowed to call the app on port 8000. 0.0.0.0/0 = anyone (short-lived testing over plain HTTP); use \"x.x.x.x/32\" to allow a single IP."
  type        = string
  default     = "0.0.0.0/0"
}

variable "egress_cidr" {
  description = "Where instances may connect outbound. Keep 0.0.0.0/0 unless you add a proxy."
  type        = string
  default     = "0.0.0.0/0"
}

variable "app_port" {
  description = "Port the FastAPI app listens on."
  type        = number
  default     = 8000
}

variable "vllm_port" {
  description = "Port the vLLM server listens on, on the GPU instance."
  type        = number
  default     = 8000
}

variable "gpu_instance_type" {
  description = "Instance type for vLLM. Needs an Ampere-or-newer GPU for BF16 and must fit the G and VT vCPU quota (4)."
  type        = string
  default     = "g5.xlarge" # NVIDIA A10G 24 GB; g6.xlarge had no capacity in us-east-1a/1b on 2026-11-30
}

variable "gpu_disk_size_gb" {
  description = "Root disk size of the GPU instance, in GB. The Deep Learning AMI needs at least 75."
  type        = number
  default     = 100
}

variable "app_instance_type" {
  description = "Instance type for the FastAPI app. CPU only; must fit the Standard vCPU quota."
  type        = string
  default     = "t3.small"
}

variable "app_disk_size_gb" {
  description = "Root disk size of the app instance, in GB. The Ubuntu AMI needs at least 8."
  type        = number
  default     = 20
}

variable "hf_token" {
  description = "Hugging Face read-only token for the gated model. Set it with the TF_VAR_hf_token environment variable; never in a file."
  type        = string
  sensitive   = true # hidden in plan/apply output
  ephemeral   = true # never saved in the plan or the state
}

variable "hf_token_version" {
  description = "Bump this (1 -> 2 -> ...) to push a new hf_token to Parameter Store. Terraform cannot see the stored value, so it only re-sends it when this number changes."
  type        = number
  default     = 1
}

variable "project_name" {
  description = "Project name, used in resource names and the project tag."
  type        = string
  default     = "transcribe-api"
}
