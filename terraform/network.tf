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

# Connects the VPC to the internet, in both directions: clients reach the app
# instance through it, and both instances download images and model weights through it.
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project_name}-igw"
  }
}

# Routing rules for the public subnet. Traffic inside the VPC (10.0.0.0/16) stays
# local automatically; everything else is sent to the internet gateway.
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name = "${var.project_name}-public-rt"
  }
}

# Attaches the route table to the subnet, which makes the subnet public.
resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}
