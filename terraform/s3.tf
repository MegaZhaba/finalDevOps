# Two private buckets: MySQL backups (expire after the variant's 30 days)
# and app attachments (STORAGE_BACKEND=s3).

locals {
  buckets = {
    backups = "${var.prefix}-backups"
    files   = "${var.prefix}-files"
  }
}

#trivy:ignore:AVD-AWS-0089 access logging would need a third bucket; CloudTrail covers API access in this project
resource "aws_s3_bucket" "backups" {
  bucket        = local.buckets.backups
  force_destroy = true # teardown proof: terraform destroy removes it
}

#trivy:ignore:AVD-AWS-0089 access logging would need a third bucket; CloudTrail covers API access in this project
resource "aws_s3_bucket" "files" {
  bucket        = local.buckets.files
  force_destroy = true
}

locals {
  bucket_ids = { backups = aws_s3_bucket.backups.id, files = aws_s3_bucket.files.id }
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
  bucket = aws_s3_bucket.backups.id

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
  bucket = aws_s3_bucket.files.id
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
