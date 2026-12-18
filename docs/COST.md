# Cost estimate (us-east-1, on-demand, December 2026)

Check against the [AWS Pricing Calculator](https://calculator.aws/) before relying on it;
paste your calculator link here: _<link>_.

| Resource | Size | Price | 24/7 per month | 8 h/day × 30 |
|---|---|---|---|---|
| EC2 server | t3.medium | $0.0416/h | $30.37 | $9.98 |
| EC2 agent | t3.small | $0.0208/h | $15.18 | $4.99 |
| EBS gp3 | 30 + 20 GB | $0.08/GB-month | $4.00 | $4.00 (billed while it exists) |
| Public IPv4 (Elastic IP) | 1 | $0.005/h | $3.65 | $3.65 (billed even when stopped) |
| S3 backups + files | < 1 GB | $0.023/GB | ~$0.05 | ~$0.05 |
| ECR | ~0.5 GB (lifecycle keeps 30 images) | $0.10/GB | ~$0.05 | ~$0.05 |
| CloudWatch Logs | ~1 GB ingest, 14 days | $0.50/GB | ~$0.50 | ~$0.20 |
| SSM Parameter Store | 8 standard params | free | $0 | $0 |
| Data transfer out | < 1 GB | first 100 GB free | $0 | $0 |
| **Total** | | | **≈ $53.8** | **≈ $22.9** |

What was avoided on purpose (see ADRs): NAT Gateway (~$33/month), EKS control plane
($73/month), ALB (~$16/month), Secrets Manager ($0.40/secret), KMS customer keys ($1/key).

## Teardown

```bash
terraform -chdir=terraform destroy        # VMs, EIP, EBS, VPC, ECR (force_delete), S3 (force_destroy), SSM, logs
aws ec2 describe-volumes --filters Name=tag:Owner,Values=dv-islam-uzakov-3435 --query 'Volumes[].VolumeId'
aws ec2 describe-addresses --query 'Addresses[?AssociationId==null].PublicIp'   # no leftover IPs
```
Record the destroy output and the date in docs/REPORT.md §15.
