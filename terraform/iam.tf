# Workload identity for the nodes: no cloud keys on any VM or pod.
# Pods (ESO, Fluent Bit, backup CronJob, image pulls) use the node's
# instance profile through IMDSv2 (hop limit 2 so pods can reach it).

data "aws_iam_instance_profile" "lab" {
  count = var.use_lab_instance_profile ? 1 : 0
  name  = var.lab_instance_profile_name
}

data "aws_caller_identity" "current" {}

locals {
  ssm_prefix = "/${var.prefix}"
  instance_profile_name = (var.use_lab_instance_profile
    ? data.aws_iam_instance_profile.lab[0].name
  : aws_iam_instance_profile.node[0].name)
}

data "aws_iam_policy_document" "assume_ec2" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "node" {
  count              = var.use_lab_instance_profile ? 0 : 1
  name               = "${var.prefix}-node-role"
  assume_role_policy = data.aws_iam_policy_document.assume_ec2.json
}

data "aws_iam_policy_document" "node" {
  statement {
    sid       = "EcrAuth"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    sid = "EcrPullPush"
    actions = [
      "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer", "ecr:BatchCheckLayerAvailability",
      "ecr:DescribeImages", "ecr:ListImages",
      "ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage",
    ]
    resources = [aws_ecr_repository.app.arn]
  }
  statement {
    sid       = "SecretsReadAndK3sToken"
    actions   = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath", "ssm:PutParameter"]
    resources = ["arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter${local.ssm_prefix}/*"]
  }
  statement {
    sid       = "Buckets"
    actions   = ["s3:ListBucket", "s3:GetObject", "s3:PutObject"]
    resources = [aws_s3_bucket.backups.arn, "${aws_s3_bucket.backups.arn}/*", aws_s3_bucket.files.arn, "${aws_s3_bucket.files.arn}/*"]
  }
  statement {
    sid       = "PodLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
    resources = ["${aws_cloudwatch_log_group.pods.arn}:*"]
  }
}

resource "aws_iam_role_policy" "node" {
  count  = var.use_lab_instance_profile ? 0 : 1
  name   = "${var.prefix}-node-policy"
  role   = aws_iam_role.node[0].id
  policy = data.aws_iam_policy_document.node.json
}

resource "aws_iam_role_policy_attachment" "ssm_core" {
  count      = var.use_lab_instance_profile ? 0 : 1
  role       = aws_iam_role.node[0].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "node" {
  count = var.use_lab_instance_profile ? 0 : 1
  name  = "${var.prefix}-node-profile"
  role  = aws_iam_role.node[0].name
}
