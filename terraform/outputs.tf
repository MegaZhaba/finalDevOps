output "vpc_id" {
  value = aws_vpc.main.id
}

output "subnets" {
  description = "Public and private subnets inside the variant CIDR."
  value = {
    public  = "${aws_subnet.public.id} ${aws_subnet.public.cidr_block}"
    private = "${aws_subnet.private.id} ${aws_subnet.private.cidr_block}"
  }
}

output "server_public_ip" {
  description = "Elastic IP of the k3s server (only 80/443 open)."
  value       = aws_eip.server.public_ip
}

output "server_private_ip" {
  value = aws_instance.server.private_ip
}

output "agent_private_ip" {
  description = "Agent has no public IP: MySQL lives here."
  value       = aws_instance.agent.private_ip
}

output "app_url" {
  value = "http://app.${aws_eip.server.public_ip}.nip.io"
}

output "grafana_url" {
  value = "http://grafana.${aws_eip.server.public_ip}.nip.io"
}

output "ecr_repository_url" {
  value = aws_ecr_repository.app.repository_url
}

output "backups_bucket" {
  value = aws_s3_bucket.backups.id
}

output "files_bucket" {
  value = aws_s3_bucket.files.id
}

output "ssm_prefix" {
  value = local.ssm_prefix
}

output "log_group" {
  value = aws_cloudwatch_log_group.pods.name
}

output "ssm_session_server" {
  description = "Shell on the server without SSH."
  value       = "aws ssm start-session --target ${aws_instance.server.id} --region ${var.region}"
}

output "ssm_session_agent" {
  value = "aws ssm start-session --target ${aws_instance.agent.id} --region ${var.region}"
}
