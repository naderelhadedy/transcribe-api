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

# Subnet for both instances. Public: it will route to the internet gateway, and
# instances launched here get a public IP for outbound internet (no NAT gateway).
resource "aws_subnet" "public" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.public_subnet_cidr
  availability_zone = var.availability_zone

  map_public_ip_on_launch = true

  tags = {
    Name = "${var.project_name}-public"
  }
}
