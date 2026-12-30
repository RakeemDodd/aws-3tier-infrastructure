# GitHub's permanent owner and repo IDs are part of the token subject for
# repos created after July 15, 2026, so a reused name can't match this role.
locals {
  github_repo = "RakeemDodd@209167599/aws-3tier-infrastructure@1369302820"
}

# Who may assume this role: only tokens GitHub issues to this repo's
# pull requests or its main branch, and only when meant for AWS STS.
data "aws_iam_policy_document" "github_plan_trust" {
  statement {
    sid     = "GitHubOidcPlan"
    effect  = "Allow"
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

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values = [
        "repo:${local.github_repo}:pull_request",
        "repo:${local.github_repo}:ref:refs/heads/main",
      ]
    }
  }
}

resource "aws_iam_role" "github_plan" {
  name               = "github-actions-terraform-plan"
  description        = "Read-only role for terraform plan in GitHub Actions"
  assume_role_policy = data.aws_iam_policy_document.github_plan_trust.json
}

# Lets plan read every resource type it refreshes.
resource "aws_iam_role_policy_attachment" "github_plan_readonly" {
  role       = aws_iam_role.github_plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

# Remote state access for dev and prod only. Lock files are the only
# objects this role may write or delete; it can never write state.
data "aws_iam_policy_document" "github_plan_state" {
  statement {
    sid       = "ListStateBucket"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.tfstate.arn]
  }

  statement {
    sid       = "ReadEnvironmentState"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.tfstate.arn}/envs/*"]
  }

  statement {
    sid       = "ManageLockFiles"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.tfstate.arn}/envs/*/terraform.tfstate.tflock"]
  }
}

resource "aws_iam_role_policy" "github_plan_state" {
  name   = "terraform-state-access"
  role   = aws_iam_role.github_plan.id
  policy = data.aws_iam_policy_document.github_plan_state.json
}
