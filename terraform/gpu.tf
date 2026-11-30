# Newest official AWS Deep Learning Base GPU AMI (Ubuntu 22.04). It ships with the
# NVIDIA driver, the NVIDIA container toolkit and Docker, so the GPU instance needs
# no driver setup. Read-only lookup: it creates nothing.
data "aws_ami" "gpu" {
  most_recent = true
  owners      = ["amazon"] # official AWS images only

  filter {
    name   = "name"
    values = ["Deep Learning Base OSS Nvidia Driver GPU AMI (Ubuntu 22.04)*"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"] # g5 instances are x86
  }

  filter {
    name   = "state"
    values = ["available"]
  }
}

# GPU instance that runs vLLM. No public port is open (see the gpu security group),
# and there is no SSH key, so there is no shell access.
resource "aws_instance" "gpu" {
  ami                    = data.aws_ami.gpu.id
  instance_type          = var.gpu_instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.gpu.id]
  iam_instance_profile   = aws_iam_instance_profile.gpu.name # lets it read the HF token

  # Require IMDSv2 (session tokens) for the instance metadata service, which hands
  # out the IAM role's credentials. Blocks the older, easier-to-abuse IMDSv1.
  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  # OS + Docker images + model weights (~4 GB) + HF cache. The AMI needs at least 75 GB.
  root_block_device {
    volume_type = "gp3"
    volume_size = var.gpu_disk_size_gb
    encrypted   = true
  }

  tags = {
    Name = "${var.project_name}-gpu"
  }

  lifecycle {
    # The AMI lookup returns a newer image every few days; don't replace the
    # running instance just because of that.
    ignore_changes = [ami]
  }
}
