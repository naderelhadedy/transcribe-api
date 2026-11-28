# Newest official Ubuntu 24.04 LTS image from Canonical, for the app instance.
# It includes the SSM Agent. No GPU drivers are needed here. Read-only lookup.
data "aws_ami" "app" {
  most_recent = true
  owners      = ["099720109477"] # Canonical, the publisher of official Ubuntu images

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "state"
    values = ["available"]
  }
}

# App instance that runs the FastAPI container. Port 8000 is open to ingress_cidr
# (see the app security group). There is no SSH key; deploys arrive through SSM.
resource "aws_instance" "app" {
  ami                    = data.aws_ami.app.id
  instance_type          = var.app_instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.app.id]
  iam_instance_profile   = aws_iam_instance_profile.app.name # SSM access only

  # Require IMDSv2 (session tokens) for the instance metadata service.
  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  # OS + Docker + the API image. The Ubuntu AMI needs at least 8 GB.
  root_block_device {
    volume_type = "gp3"
    volume_size = var.app_disk_size_gb
    encrypted   = true
  }

  tags = {
    Name = "${var.project_name}-app"
  }

  lifecycle {
    # The AMI lookup returns a newer image regularly; don't replace the running
    # instance just because of that.
    ignore_changes = [ami]
  }
}
