# Firewall for the app instance.
resource "aws_security_group" "app" {
  name        = "${var.project_name}-app"
  description = "App instance: API port from ingress_cidr only"
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = "${var.project_name}-app"
  }
}

# Inbound: only ingress_cidr may call the API.
resource "aws_vpc_security_group_ingress_rule" "app_ingress" {
  security_group_id = aws_security_group.app.id
  description       = "API from ingress_cidr"
  ip_protocol       = "tcp"
  from_port         = var.app_port
  to_port           = var.app_port
  cidr_ipv4         = var.ingress_cidr
}

# Outbound: anything (Docker images, Auth0 signing keys, calls to the GPU instance).
resource "aws_vpc_security_group_egress_rule" "app_egress" {
  security_group_id = aws_security_group.app.id
  description       = "All outbound traffic"
  ip_protocol       = "-1"
  cidr_ipv4         = var.egress_cidr
}

# Firewall for the GPU instance.
resource "aws_security_group" "gpu" {
  name        = "${var.project_name}-gpu"
  description = "GPU instance: vLLM port from the app security group only"
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = "${var.project_name}-gpu"
  }
}

# Inbound: only instances in the app security group may call vLLM.
# No IP range here, so vLLM is never reachable from the internet.
resource "aws_vpc_security_group_ingress_rule" "gpu_ingress" {
  security_group_id            = aws_security_group.gpu.id
  description                  = "vLLM from the app instance"
  ip_protocol                  = "tcp"
  from_port                    = var.vllm_port
  to_port                      = var.vllm_port
  referenced_security_group_id = aws_security_group.app.id
}

# Outbound: anything (vLLM image from Docker Hub, model weights from Hugging Face).
resource "aws_vpc_security_group_egress_rule" "gpu_egress" {
  security_group_id = aws_security_group.gpu.id
  description       = "All outbound traffic"
  ip_protocol       = "-1"
  cidr_ipv4         = var.egress_cidr
}
