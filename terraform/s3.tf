# Two private buckets: MySQL backups (expire after the variant's 30 days)
# and app attachments (STORAGE_BACKEND=s3).

locals {
  buckets = {
    backups = "${var.prefix}-backups"
    files   = "${var.prefix}-files"
  }
}

# The buckets are created through Cloud Control (awscc) instead of aws_s3_bucket:
# the AWS Academy Learner Lab SCP denies s3:GetBucketObjectLockConfiguration, and
# every hashicorp/aws version (4.x, 5.x, 6.x tested) reads it on refresh, so
# aws_s3_bucket fails with AccessDenied. Encryption, versioning, public access
# block, ownership and lifecycle stay in the aws_s3_bucket_* resources below.
# No force_destroy in awscc: empty the buckets before destroy (docs/COST.md).
#trivy:ignore:AVD-AWS-0089 access logging would need a third bucket; CloudTrail covers API access in this project
resource "awscc_s3_bucket" "backups" {
  bucket_name = local.buckets.backups
  tags        = local.bucket_tags
}

#trivy:ignore:AVD-AWS-0089 access logging would need a third bucket; CloudTrail covers API access in this project
resource "awscc_s3_bucket" "files" {
  bucket_name = local.buckets.files
  tags        = local.bucket_tags
}

locals {
  bucket_tags = [for k, v in { Project = "css4003-final", Owner = var.prefix, Managed = "terraform" } : { key = k, value = v }]
  bucket_ids  = { backups = awscc_s3_bucket.backups.bucket_name, files = awscc_s3_bucket.files.bucket_name }
  bucket_arns = [awscc_s3_bucket.backups.arn, awscc_s3_bucket.files.arn]
}

resource "aws_s3_bucket_public_access_block" "all" {
  for_each                = local.bucket_ids
  bucket                  = each.value
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

#trivy:ignore:AVD-AWS-0132 SSE-S3 (AES256) instead of a customer KMS key: same at-rest protection, no $1/month key cost
resource "aws_s3_bucket_server_side_encryption_configuration" "all" {
  for_each = local.bucket_ids
  bucket   = each.value
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "all" {
  for_each = local.bucket_ids
  bucket   = each.value
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_ownership_controls" "all" {
  for_each = local.bucket_ids
  bucket   = each.value
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Variant backup_retention_days = 30: backups older than that are deleted.
resource "aws_s3_bucket_lifecycle_configuration" "backups" {
  bucket = local.bucket_ids.backups

  rule {
    id     = "expire-mysql-backups-after-${var.backup_retention_days}-days"
    status = "Enabled"
    filter {
      prefix = "mysql/"
    }
    expiration {
      days = var.backup_retention_days
    }
    noncurrent_version_expiration {
      noncurrent_days = 1
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "files" {
  bucket = local.bucket_ids.files
  rule {
    id     = "cleanup-old-versions"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration {
      noncurrent_days = 7
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }
}
