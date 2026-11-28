# Identity for the GPU instance. On its own it grants no permissions;
# the trust policy below only says EC2 instances may use (assume) this role.
resource "aws_iam_role" "gpu" {
  name        = "${var.project_name}-gpu"
  description = "Role for the GPU instance: read the HF token from Parameter Store, managed through SSM"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# Lets the role read the HF token parameter. (The SSM managed policy below also
# allows reading parameters in general; this one states the token access explicitly.)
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

# AWS-managed policy that lets the SSM Agent on the instance register with Systems
# Manager and receive Run Commands and Session Manager sessions. This is how deploys
# (and debugging) reach the instance, with no SSH key and no open inbound port.
resource "aws_iam_role_policy_attachment" "gpu_ssm" {
  role       = aws_iam_role.gpu.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# Wrapper that lets an EC2 instance wear the role. The GPU instance will reference this.
resource "aws_iam_instance_profile" "gpu" {
  name = "${var.project_name}-gpu"
  role = aws_iam_role.gpu.name
}

# Identity for the app instance. It is only meant to be managed through SSM, so
# deploys and debugging can reach it.
resource "aws_iam_role" "app" {
  name        = "${var.project_name}-app"
  description = "Role for the app instance: managed through SSM"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# Same AWS-managed SSM policy as the GPU role: SSM Agent registration, Run Command
# and Session Manager.
resource "aws_iam_role_policy_attachment" "app_ssm" {
  role       = aws_iam_role.app.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# Wrapper that lets the app instance wear the role.
resource "aws_iam_instance_profile" "app" {
  name = "${var.project_name}-app"
  role = aws_iam_role.app.name
}
