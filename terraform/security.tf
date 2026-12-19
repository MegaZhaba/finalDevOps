# Least-privilege firewall. Only 80/443 on the server are public.
# MySQL (3306) is not opened anywhere: it is a ClusterIP service on the
# private node, reachable only from pods inside the cluster.

resource "aws_security_group" "server" {
  name        = "${var.prefix}-sg-server"
  description = "k3s server: public ingress 80/443, cluster traffic from the agent"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${var.prefix}-sg-server" }
}

resource "aws_security_group" "agent" {
  name        = "${var.prefix}-sg-agent"
  description = "k3s agent (private): only cluster traffic from the server"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${var.prefix}-sg-agent" }
}

# --- server ingress ---------------------------------------------------------

#trivy:ignore:AVD-AWS-0107 public HTTP is the purpose of the ingress node (Traefik)
resource "aws_vpc_security_group_ingress_rule" "server_http" {
  security_group_id = aws_security_group.server.id
  description       = "HTTP to Traefik ingress"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
}

#trivy:ignore:AVD-AWS-0107 public HTTPS is the purpose of the ingress node (Traefik)
resource "aws_vpc_security_group_ingress_rule" "server_https" {
  security_group_id = aws_security_group.server.id
  description       = "HTTPS to Traefik ingress"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_ingress_rule" "server_ssh_admin" {
  count             = var.admin_cidr == null ? 0 : 1
  security_group_id = aws_security_group.server.id
  description       = "SSH only from the admin IP"
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  cidr_ipv4         = var.admin_cidr
}

# Everything from the agent: k3s API (6443), kubelet (10250), flannel VXLAN
# (8472/udp) AND the agent's internet-bound packets that the server forwards
# as a NAT instance (any port, so this rule cannot be narrower).
resource "aws_vpc_security_group_ingress_rule" "server_from_agent" {
  security_group_id            = aws_security_group.server.id
  description                  = "cluster + NAT traffic from the private agent"
  ip_protocol                  = "-1"
  referenced_security_group_id = aws_security_group.agent.id
}

# --- agent ingress: only what the server needs ------------------------------

resource "aws_vpc_security_group_ingress_rule" "agent_kubelet" {
  security_group_id            = aws_security_group.agent.id
  description                  = "kubelet API (logs, exec, metrics-server)"
  ip_protocol                  = "tcp"
  from_port                    = 10250
  to_port                      = 10250
  referenced_security_group_id = aws_security_group.server.id
}

# node-exporter runs with hostNetwork on :9100; Prometheus (server) scrapes the
# agent's node IP, so without this rule the agent's node metrics (memory, disk)
# were never collected and NodeMemoryHigh could not fire for the agent.
resource "aws_vpc_security_group_ingress_rule" "agent_node_exporter" {
  security_group_id            = aws_security_group.agent.id
  description                  = "node-exporter metrics for Prometheus"
  ip_protocol                  = "tcp"
  from_port                    = 9100
  to_port                      = 9100
  referenced_security_group_id = aws_security_group.server.id
}

resource "aws_vpc_security_group_ingress_rule" "agent_flannel" {
  security_group_id            = aws_security_group.agent.id
  description                  = "flannel VXLAN pod network"
  ip_protocol                  = "udp"
  from_port                    = 8472
  to_port                      = 8472
  referenced_security_group_id = aws_security_group.server.id
}

# --- egress -----------------------------------------------------------------

#trivy:ignore:AVD-AWS-0104 nodes pull images (ECR, Docker Hub, ghcr) and call AWS APIs; the server also NATs the agent
resource "aws_vpc_security_group_egress_rule" "server_all" {
  security_group_id = aws_security_group.server.id
  description       = "egress: package/image pulls, AWS APIs, NAT"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

#trivy:ignore:AVD-AWS-0104 egress via the NAT instance for image pulls and AWS APIs (S3 backups, SSM)
resource "aws_vpc_security_group_egress_rule" "agent_all" {
  security_group_id = aws_security_group.agent.id
  description       = "egress via NAT: image pulls, AWS APIs"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}
