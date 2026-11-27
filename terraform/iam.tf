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
