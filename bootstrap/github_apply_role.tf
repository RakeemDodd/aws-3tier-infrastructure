locals {
  account_id = data.aws_caller_identity.current.account_id
}

# Who may assume this role: only jobs running in this repo's "prod"
# environment, which GitHub holds until a reviewer approves them.
data "aws_iam_policy_document" "github_apply_trust" {
  statement {
    sid     = "GitHubOidcApply"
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
      values   = ["repo:${local.github_repo}:environment:prod"]
    }
  }
}

resource "aws_iam_role" "github_apply" {
  name               = "github-actions-terraform-apply"
  description        = "Applies approved prod changes from GitHub Actions"
  assume_role_policy = data.aws_iam_policy_document.github_apply_trust.json
}

# Builds the stack: VPC, EC2, RDS, load balancer. Excludes managing IAM.
resource "aws_iam_role_policy_attachment" "github_apply_poweruser" {
  role       = aws_iam_role.github_apply.name
  policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
}

data "aws_iam_policy_document" "github_apply_limits" {
  # IAM access covers only the prod stack's own role and instance profile.
  statement {
    sid = "ManageProdStackIam"

    actions = [
      "iam:AddRoleToInstanceProfile",
      "iam:CreateInstanceProfile",
      "iam:CreateRole",
      "iam:DeleteInstanceProfile",
      "iam:DeleteRole",
      "iam:GetInstanceProfile",
      "iam:GetRole",
      "iam:ListAttachedRolePolicies",
      "iam:ListInstanceProfilesForRole",
      "iam:ListRolePolicies",
      "iam:RemoveRoleFromInstanceProfile",
      "iam:TagInstanceProfile",
      "iam:TagRole",
      "iam:UntagInstanceProfile",
      "iam:UntagRole",
    ]

    resources = [
      "arn:aws:iam::${local.account_id}:role/prod-3tier-*",
      "arn:aws:iam::${local.account_id}:instance-profile/prod-3tier-*",
    ]
  }

  # The SSM policy is the only one the pipeline may attach, so it can't
  # create a role with more power than it has itself.
  statement {
    sid       = "AttachSsmPolicyOnly"
    actions   = ["iam:AttachRolePolicy", "iam:DetachRolePolicy"]
    resources = ["arn:aws:iam::${local.account_id}:role/prod-3tier-*"]

    condition {
      test     = "ArnEquals"
      variable = "iam:PolicyARN"
      values   = ["arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"]
    }
  }

  statement {
    sid       = "PassRoleToEc2Only"
    actions   = ["iam:PassRole"]
    resources = ["arn:aws:iam::${local.account_id}:role/prod-3tier-*"]

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ec2.amazonaws.com"]
    }
  }

  # A deny beats any allow: bootstrap and dev state are off limits.
  statement {
    sid     = "DenyOtherState"
    effect  = "Deny"
    actions = ["s3:*"]

    resources = [
      "${aws_s3_bucket.tfstate.arn}/bootstrap/*",
      "${aws_s3_bucket.tfstate.arn}/envs/dev/*",
    ]
  }

  # The pipeline can't weaken or delete the state bucket, or erase history.
  statement {
    sid    = "ProtectStateBucket"
    effect = "Deny"

    actions = [
      "s3:DeleteBucket*",
      "s3:DeleteObjectVersion",
      "s3:PutBucket*",
      "s3:PutEncryptionConfiguration",
      "s3:PutLifecycleConfiguration",
    ]

    resources = [
      aws_s3_bucket.tfstate.arn,
      "${aws_s3_bucket.tfstate.arn}/*",
    ]
  }
}

resource "aws_iam_role_policy" "github_apply_limits" {
  name   = "prod-stack-limits"
  role   = aws_iam_role.github_apply.id
  policy = data.aws_iam_policy_document.github_apply_limits.json
}
