# GitHub Actions OIDC identity provider.
# Lets AWS trust the short-lived tokens GitHub issues to workflow runs,
# so the pipeline needs no stored access keys.
# AWS allows one provider per URL per account.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]

  lifecycle {
    prevent_destroy = true
  }
}
