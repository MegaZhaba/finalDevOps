# Variant logging_stack = cloud-logging-fluentbit:
# Fluent Bit (DaemonSet) ships every pod's stdout to this log group.
#trivy:ignore:AVD-AWS-0017 AWS-managed encryption; a customer KMS key would cost $1/month
resource "aws_cloudwatch_log_group" "pods" {
  name              = "/${var.prefix}/k8s/pods"
  retention_in_days = var.log_retention_days
}
