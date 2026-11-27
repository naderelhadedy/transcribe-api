# Identity for the GPU instance. On its own it grants no permissions;
# the trust policy below only says EC2 instances may use (assume) this role.
resource "aws_iam_role" "gpu" {
  name        = "${var.project_name}-gpu"
  description = "Role for the GPU instance: read the HF token from Parameter Store"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# What the role may do: read exactly one parameter, the HF token. Nothing else.
# No kms:Decrypt needed: the parameter uses the AWS-managed key (aws/ssm), whose key
# policy already lets account principals decrypt through SSM.
resource "aws_iam_role_policy" "gpu_read_hf_token" {
  name = "read-hf-token"
  role = aws_iam_role.gpu.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "ssm:GetParameter"
      Resource = aws_ssm_parameter.hf_token.arn
    }]
  })
}

# Wrapper that lets an EC2 instance wear the role. The GPU instance will reference this.
resource "aws_iam_instance_profile" "gpu" {
  name = "${var.project_name}-gpu"
  role = aws_iam_role.gpu.name
}
