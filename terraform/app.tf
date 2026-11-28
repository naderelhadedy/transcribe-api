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
