# Hugging Face token, stored encrypted in SSM Parameter Store.
# value_wo is write-only: Terraform sends the value to AWS but never saves it in state.
# The GPU instance reads it at boot through its IAM role.
resource "aws_ssm_parameter" "hf_token" {
  name        = "/${var.project_name}/hf-token"
  description = "Hugging Face read-only token used by vLLM on the GPU instance"
  type        = "SecureString" # encrypted with the AWS-managed KMS key (free)

  value_wo         = var.hf_token
  value_wo_version = var.hf_token_version
}
