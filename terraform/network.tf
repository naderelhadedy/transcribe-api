# Private network that holds the app and GPU instances.
resource "aws_vpc" "main" {
  cidr_block = var.vpc_cidr

  # Let instances resolve names (Hugging Face, Docker Hub) through AWS DNS,
  # and give each instance a DNS hostname.
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.project_name}-vpc"
  }
}
