# Own VPC with the variant CIDR: one public and one private subnet.
#
#   10.31.0.0/16
#   ├── 10.31.1.0/24  public   k3s server (Traefik ingress, NAT for the private subnet)
#   └── 10.31.2.0/24  private  k3s agent (MySQL StatefulSet + app pods), no public IP
#
# No NAT Gateway ($0.045/h): the server doubles as a NAT instance
# (docs/adr/0002-nat-instance.md).

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  az                  = data.aws_availability_zones.available.names[0]
  public_subnet_cidr  = cidrsubnet(var.vpc_cidr, 8, 1) # 10.31.1.0/24
  private_subnet_cidr = cidrsubnet(var.vpc_cidr, 8, 2) # 10.31.2.0/24
}

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${var.prefix}-vpc" }
}

# Lock down the default SG: nothing may use it by accident.
resource "aws_default_security_group" "default" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${var.prefix}-default-locked" }
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${var.prefix}-igw" }
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = local.public_subnet_cidr
  availability_zone       = local.az
  map_public_ip_on_launch = false # the server gets an Elastic IP explicitly
  tags                    = { Name = "${var.prefix}-public-a", Tier = "public" }
}

resource "aws_subnet" "private" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = local.private_subnet_cidr
  availability_zone       = local.az
  map_public_ip_on_launch = false
  tags                    = { Name = "${var.prefix}-private-a", Tier = "private" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }
  tags = { Name = "${var.prefix}-rt-public" }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# Private subnet: egress (image pulls, AWS APIs) goes through the server's ENI.
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block           = "0.0.0.0/0"
    network_interface_id = aws_instance.server.primary_network_interface_id
  }
  tags = { Name = "${var.prefix}-rt-private" }
}

resource "aws_route_table_association" "private" {
  subnet_id      = aws_subnet.private.id
  route_table_id = aws_route_table.private.id
}
