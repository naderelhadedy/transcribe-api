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
    values = ["x86_64"] # g6 instances are x86
  }

  filter {
    name   = "state"
    values = ["available"]
  }
}
