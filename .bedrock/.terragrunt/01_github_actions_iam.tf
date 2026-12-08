################################################################################
# GITHUB ACTIONS IAM ROLE AND POLICIES
################################################################################

# If the OIDC provider doesn't exist, create it
# Run this once manually if needed:
# aws iam create-open-id-connect-provider \
#   --url https://token.actions.githubusercontent.com \
#   --client-id-list sts.amazonaws.com \
#   --thumbprint-list 6938fd4d98bab03faadb97b34396831e3780aea1 1b511abead59c6ce207077c0bf0e0043b1382612 \
#   --profile titanio-stg
#
# Note: Two thumbprints are recommended by GitHub for compatibility:
# - 6938fd4d98bab03faadb97b34396831e3780aea1 (legacy)
# - 1b511abead59c6ce207077c0bf0e0043b1382612 (current as of 2023)

################################################################################
# OIDC PROVIDER FOR GITHUB
################################################################################
data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

################################################################################
# Local Variables for GitHub Actions CI/CD
################################################################################
locals {
  # Name-only form (older repos). Transferred repos default to immutable
  # subjects (`org@id/repo@id`) — see github_org_repo_oidc. Trust both so
  # toggling GitHub's "use_immutable_subject" does not break
  # AssumeRoleWithWebIdentity.
  github_org_repo = "hashpower-io/hashprice-oracle"

  # From GET /repos/hashpower-io/hashprice-oracle/actions/oidc/customization/sub
  #   use_immutable_subject=true
  #   sub_claim_prefix=repo:hashpower-io@360758335/hashprice-oracle@1133649746
  github_org_repo_oidc = "hashpower-io@360758335/hashprice-oracle@1133649746"

  github_org_repo_trust = [
    local.github_org_repo_oidc,
    local.github_org_repo,
  ]

  # Branch-scoped OIDC subjects — used when the workflow runs WITHOUT an
  # `environment:` declaration (e.g. cicd/** branches, ad-hoc pushes).
  github_branch_filter = var.account_lifecycle == "dev" ? [
    "ref:refs/heads/dev",
    "ref:refs/heads/cicd/*"
    ] : (
    var.account_lifecycle == "stg" ? ["ref:refs/heads/stg"] : ["ref:refs/heads/main"]
  )

  # Environment-scoped OIDC subjects — used when the workflow declares
  # `environment: <name>` so per-env GH variables/secrets resolve correctly.
  # Lifecycle "prd" maps to GitHub environment name "main" (gated on the
  # main branch on the GitHub side).
  github_environment_filter = var.account_lifecycle == "dev" ? ["environment:dev"] : (
    var.account_lifecycle == "stg" ? ["environment:stg"] : ["environment:main"]
  )
}

################################################################################
# IAM ROLE FOR GITHUB ACTIONS
################################################################################
resource "aws_iam_role" "github_actions_hashprice_oracle" {
  count = var.core_resources.create ? 1 : 0
  name  = "github-actions-hashprice-oracle-v3-${substr(var.account_shortname, 8, 3)}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = data.aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          }
          StringLike = {
            # Allow BOTH branch-scoped and environment-scoped OIDC subjects.
            # Branch subs keep cicd/** + ad-hoc branch pushes working; env
            # subs are required for the workflow's `environment:` declaration
            # to resolve per-env GH vars/secrets (e.g. env-scoped PRIVATE_KEY).
            # Filters are auto-derived from var.account_lifecycle.
            "token.actions.githubusercontent.com:sub" = flatten([
              for repo in local.github_org_repo_trust : concat(
                [for f in local.github_branch_filter : "repo:${repo}:${f}"],
                [for f in local.github_environment_filter : "repo:${repo}:${f}"],
              )
            ])
          }
        }
      }
    ]
  })
  tags = merge(var.default_tags, var.foundation_tags, {
    Name       = "GitHub Actions - Hashprice Oracle"
    Capability = "CI/CD"
  })
}

################################################################################
# ECS UPDATE POLICY - Oracle relay service (deploy-keeper.yml, N64)
################################################################################
resource "aws_iam_role_policy" "github_ecs_update_oracle_relay" {
  count = var.core_resources.create && local.create_oracle_relay ? 1 : 0
  name  = "ecs-update-oracle-relay"
  role  = aws_iam_role.github_actions_hashprice_oracle[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "UpdateOracleRelayECSService"
        Effect   = "Allow"
        Action   = ["ecs:UpdateService", "ecs:DescribeServices"]
        Resource = [aws_ecs_service.oracle_relay_use1[0].id]
      },
      {
        Sid      = "TaskDefinitionOperations"
        Effect   = "Allow"
        Action   = ["ecs:DescribeTaskDefinition", "ecs:RegisterTaskDefinition"]
        Resource = "*"
      },
      {
        Sid      = "PassRoleToECS"
        Effect   = "Allow"
        Action   = "iam:PassRole"
        Resource = [local.titanio_role_arn]
        Condition = {
          StringEquals = {
            "iam:PassedToService" = "ecs-tasks.amazonaws.com"
          }
        }
      }
    ]
  })
}




