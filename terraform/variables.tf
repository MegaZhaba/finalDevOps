# Variant values (see ../variant.env) are the defaults, so `terraform apply`
# with no tfvars builds exactly the variant.

variable "prefix" {
  description = "Variant resource_prefix: the start of every resource name."
  type        = string
  default     = "dv-islam-uzakov-3435"
}

variable "region" {
  description = "AWS region. Learner Lab allows us-east-1."
  type        = string
  default     = "us-east-1"
}

variable "vpc_cidr" {
  description = "Variant vpc_cidr."
  type        = string
  default     = "10.31.0.0/16"
}

variable "admin_cidr" {
  description = "Your public IP as x.x.x.x/32 for SSH. null = no SSH at all (use SSM Session Manager)."
  type        = string
  default     = null
}

variable "ssh_key_name" {
  description = "Existing EC2 key pair name (only used together with admin_cidr). Learner Lab: vockey."
  type        = string
  default     = null
}

variable "server_instance_type" {
  description = "k3s server: Traefik, Prometheus/Grafana, ESO, Fluent Bit, NAT, CI runner. Needs ~4 GB."
  type        = string
  default     = "t3.medium"
}

variable "agent_instance_type" {
  description = "k3s agent in the private subnet: MySQL + app replicas."
  type        = string
  default     = "t3.small"
}

variable "k3s_version" {
  description = "Pinned k3s release (same on both nodes)."
  type        = string
  default     = "v1.34.13+k3s1"
}

variable "use_lab_instance_profile" {
  description = "true for AWS Academy Learner Lab (cannot create IAM roles): attach LabInstanceProfile. false: create a least-privilege role."
  type        = bool
  default     = true
}

variable "lab_instance_profile_name" {
  description = "Existing instance profile used when use_lab_instance_profile = true."
  type        = string
  default     = "LabInstanceProfile"
}

variable "backup_retention_days" {
  description = "Variant backup_retention_days: lifecycle expiry on the backup bucket."
  type        = number
  default     = 30
}

variable "log_retention_days" {
  description = "CloudWatch Logs retention for pod logs (cost: 5 GB free tier)."
  type        = number
  default     = 14
}

variable "budget_email" {
  description = "If set (and the account allows Budgets), creates a monthly cost budget with alerts."
  type        = string
  default     = null
}

variable "budget_limit_usd" {
  description = "Monthly budget limit."
  type        = number
  default     = 10
}
