# --- GitHub Actions OIDC: lets this repo's CI push to ECR without long-lived keys ---

# AWS validates GitHub's OIDC tokens against its own trusted CA list, so the thumbprint
# is not actually checked; the provider still requires a value.
data "tls_certificate" "github" {
  url = "https://token.actions.githubusercontent.com"
}

resource "aws_iam_openid_connect_provider" "github" {
  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = [data.tls_certificate.github.certificates[0].sha1_fingerprint]
}

data "aws_iam_policy_document" "github_ecr_assume" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    # This repo was created after 2026-07-15, so GitHub forces the immutable sub format
    # (repo:OWNER@OWNER_ID/REPO@REPO_ID:...) with no opt-out. A name-only
    # "repo:Interludeal/BB_Modernized-EKS-Architecture:*" never matches and AssumeRole is denied.
    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_repository}:*"]
    }
  }
}

resource "aws_iam_role" "github_ecr_push" {
  name               = "${local.name}-github-ecr-push"
  assume_role_policy = data.aws_iam_policy_document.github_ecr_assume.json
}

data "aws_iam_policy_document" "github_ecr_push" {
  statement {
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage", # docker push HEADs the manifest; 403 without this
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
    ]
    resources = [aws_ecr_repository.frontend.arn, aws_ecr_repository.backend.arn]
  }
}

resource "aws_iam_role_policy" "github_ecr_push" {
  name   = "${local.name}-github-ecr-push"
  role   = aws_iam_role.github_ecr_push.id
  policy = data.aws_iam_policy_document.github_ecr_push.json
}
