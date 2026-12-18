# Two Ubuntu 24.04 VMs, bootstrapped only by user data (no manual steps):
#   server: public subnet + Elastic IP, k3s server, NAT for the private subnet
#   agent : private subnet, no public IP, k3s agent labelled for the database

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

locals {
  bootstrap_vars = {
    prefix              = var.prefix
    region              = var.region
    k3s_version         = var.k3s_version
    vpc_cidr            = var.vpc_cidr
    private_subnet_cidr = local.private_subnet_cidr
    token_param         = aws_ssm_parameter.k3s_token.name
  }
}

resource "aws_instance" "server" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.server_instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.server.id]
  iam_instance_profile   = local.instance_profile_name
  key_name               = var.admin_cidr == null ? null : var.ssh_key_name
  ebs_optimized          = true
  source_dest_check      = false # it forwards the private subnet's traffic (NAT instance)

  user_data                   = templatefile("${path.module}/templates/server.sh", local.bootstrap_vars)
  user_data_replace_on_change = true

  metadata_options {
    http_tokens                 = "required" # IMDSv2 only
    http_put_response_hop_limit = 2          # pods (ESO, Fluent Bit) reach IMDS via one extra hop
    http_endpoint               = "enabled"
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 30
    encrypted             = true
    delete_on_termination = true
  }

  tags = { Name = "${var.prefix}-k3s-server", Role = "server" }
}

resource "aws_eip" "server" {
  domain   = "vpc"
  instance = aws_instance.server.id
  tags     = { Name = "${var.prefix}-eip-server" }
}

resource "aws_instance" "agent" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.agent_instance_type
  subnet_id              = aws_subnet.private.id
  vpc_security_group_ids = [aws_security_group.agent.id]
  iam_instance_profile   = local.instance_profile_name
  ebs_optimized          = true
  key_name               = var.admin_cidr == null ? null : var.ssh_key_name

  user_data = templatefile("${path.module}/templates/agent.sh", merge(local.bootstrap_vars, {
    server_private_ip = aws_instance.server.private_ip
  }))
  user_data_replace_on_change = true

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
    http_endpoint               = "enabled"
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 20
    encrypted             = true
    delete_on_termination = true
  }

  # needs the NAT route to reach the internet during bootstrap
  depends_on = [aws_route_table_association.private]

  tags = { Name = "${var.prefix}-k3s-agent", Role = "agent" }
}
