resource "aws_ecr_repository" "frontend" {
  name                 = "${local.name}-frontend"
  image_tag_mutability = "IMMUTABLE"
  # Tags are immutable and CI pushes on every run; without this, destroy fails on a non-empty repo.
  force_delete = true

  image_scanning_configuration {
    scan_on_push = true
  }
}

resource "aws_ecr_repository" "backend" {
  name                 = "${local.name}-backend"
  image_tag_mutability = "IMMUTABLE"
  # Tags are immutable and CI pushes on every run; without this, destroy fails on a non-empty repo.
  force_delete = true

  image_scanning_configuration {
    scan_on_push = true
  }
}

# Keep only the newest 10 images per repo (CI tags every image with the commit SHA, so they never get overwritten).
resource "aws_ecr_lifecycle_policy" "keep_last_10" {
  for_each   = { frontend = aws_ecr_repository.frontend.name, backend = aws_ecr_repository.backend.name }
  repository = each.value

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep last 10 images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 10
      }
      action = { type = "expire" }
    }]
  })
}
