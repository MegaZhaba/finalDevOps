resource "aws_ecr_repository" "app" {
  name                 = "${var.prefix}-campus-app"
  image_tag_mutability = "IMMUTABLE" # a tag (git SHA / semver) always means the same image
  force_delete         = true        # lets `terraform destroy` remove it with images inside

  image_scanning_configuration {
    scan_on_push = true
  }

  #trivy:ignore:AVD-AWS-0033 AES256 (AWS-managed) is enough here; a customer KMS key costs $1/month
  encryption_configuration {
    encryption_type = "AES256"
  }
}

# Keep the registry inside the 500 MB free tier.
resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name
  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "keep semver release images (v*) - last 20"
        selection    = { tagStatus = "tagged", tagPrefixList = ["v"], countType = "imageCountMoreThan", countNumber = 20 }
        action       = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "keep the last 30 images of any other tag (git SHAs)"
        selection    = { tagStatus = "any", countType = "imageCountMoreThan", countNumber = 30 }
        action       = { type = "expire" }
      },
    ]
  })
}
