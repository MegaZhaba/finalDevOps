# Secret PLACEHOLDERS in SSM Parameter Store (SecureString, standard tier = free).
# Terraform creates the names only; real values are set outside Terraform by
# ops/secrets-bootstrap.sh, so they never land in the state file or in git.
# ignore_changes keeps Terraform from resetting them on the next apply.

locals {
  secret_names = {
    secret_key     = "app/secret-key"
    mysql_root     = "mysql/root-password"
    mysql_admin    = "mysql/admin-password"
    mysql_app_rw   = "mysql/app-rw-password"
    mysql_app_ro   = "mysql/app-ro-password"
    mysql_exporter = "mysql/exporter-password"
    grafana_admin  = "grafana/admin-password"
  }
}

#trivy:ignore:AVD-AWS-0098 aws/ssm managed key is used; a customer KMS key would cost $1/month
resource "aws_ssm_parameter" "secrets" {
  for_each    = local.secret_names
  name        = "${local.ssm_prefix}/${each.value}"
  description = "Set by ops/secrets-bootstrap.sh, never by Terraform"
  type        = "SecureString"
  value       = "PLACEHOLDER-set-outside-terraform"

  lifecycle {
    ignore_changes = [value]
  }
}

# The k3s server writes its join token here on first boot; the agent reads it.
#trivy:ignore:AVD-AWS-0098 aws/ssm managed key is used; a customer KMS key would cost $1/month
resource "aws_ssm_parameter" "k3s_token" {
  name        = "${local.ssm_prefix}/k3s/node-token"
  description = "Written by the k3s server bootstrap"
  type        = "SecureString"
  value       = "PLACEHOLDER-set-outside-terraform"

  lifecycle {
    ignore_changes = [value]
  }
}
