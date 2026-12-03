# Bootstrap: state bucket, GitHub OIDC provider and the three roles.
# Its own state stays LOCAL (bootstrap/terraform.tfstate, git-ignored) on the admin's laptop.

terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

data "aws_caller_identity" "current" {}

# The admin identity is a role (console login), not an IAM user.
data "aws_iam_role" "admin" {
  name = var.admin_role_name
}

locals {
  account_id   = data.aws_caller_identity.current.account_id
  state_bucket = "sextant-tfstate-${local.account_id}"
  demo_bucket  = "sextant-demo-datos-${local.account_id}"
  state_key    = "demo/terraform.tfstate"
  oidc_host    = "token.actions.githubusercontent.com"
}

# ---------------------------------------------------------------- state bucket

resource "aws_s3_bucket" "state" {
  bucket = local.state_bucket

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256" # SSE-S3
    }
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

data "aws_iam_policy_document" "state_tls_only" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.state.arn, "${aws_s3_bucket.state.arn}/*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "state" {
  bucket = aws_s3_bucket.state.id
  policy = data.aws_iam_policy_document.state_tls_only.json

  depends_on = [aws_s3_bucket_public_access_block.state]
}

# ------------------------------------------------------------- GitHub OIDC

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://${local.oidc_host}"
  client_id_list = ["sts.amazonaws.com"]
}

# ------------------------------------------------------------ trust policies

# sextant-readonly: only the admin role may assume it.
data "aws_iam_policy_document" "readonly_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = [data.aws_iam_role.admin.arn]
    }
  }
}

# CI roles: only this repo, and only the exact workflow context, via OIDC.
# The sub claim must match exactly: pull_request for plan, main branch for apply.
data "aws_iam_policy_document" "ci_plan_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:sub"
      values   = ["${var.github_sub_prefix}:pull_request"]
    }
  }
}

data "aws_iam_policy_document" "ci_apply_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:sub"
      values   = ["${var.github_sub_prefix}:ref:refs/heads/main"]
    }
  }
}

# ------------------------------------------------------------ permissions

# Read-only: no write action anywhere. It cannot even take the state lock
# (the lock is a PutObject on demo/terraform.tfstate.tflock), so plans use -lock=false.
data "aws_iam_policy_document" "read" {
  statement {
    sid       = "Ec2Describe"
    actions   = ["ec2:Describe*"]
    resources = ["*"]
  }

  statement {
    sid = "DemoBucketRead"
    actions = [
      "s3:ListBucket",
      "s3:GetBucket*",
      "s3:GetEncryptionConfiguration",
      "s3:GetLifecycleConfiguration",
      "s3:GetReplicationConfiguration",
      "s3:GetAccelerateConfiguration",
    ]
    resources = ["arn:aws:s3:::${local.demo_bucket}"]
  }

  statement {
    sid       = "StateList"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.state.arn]
  }

  statement {
    sid       = "StateRead"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.state.arn}/${local.state_key}"]
  }

  statement {
    sid       = "CloudTrailLookup"
    actions   = ["cloudtrail:LookupEvents"]
    resources = ["*"]
  }
}

# Apply: the read policy plus scoped writes on the demo resources and state.
data "aws_iam_policy_document" "apply" {
  source_policy_documents = [data.aws_iam_policy_document.read.json]

  # Create (and tag on create) cannot carry the tag condition: the tag does not exist yet.
  statement {
    sid     = "SecurityGroupCreate"
    actions = ["ec2:CreateSecurityGroup"]
    resources = [
      "arn:aws:ec2:${var.aws_region}:${local.account_id}:security-group/*",
      "arn:aws:ec2:${var.aws_region}:${local.account_id}:vpc/*",
    ]
  }

  statement {
    sid       = "SecurityGroupCreateTags"
    actions   = ["ec2:CreateTags"]
    resources = ["arn:aws:ec2:${var.aws_region}:${local.account_id}:security-group/*"]

    # Tag only while creating the group: never retag an existing one to gain access to it.
    condition {
      test     = "StringEquals"
      variable = "ec2:CreateAction"
      values   = ["CreateSecurityGroup"]
    }
  }

  # Everything else only on security groups already tagged project=sextant-demo.
  statement {
    sid = "SecurityGroupModifyTagged"
    actions = [
      "ec2:DeleteSecurityGroup",
      "ec2:AuthorizeSecurityGroupIngress",
      "ec2:RevokeSecurityGroupIngress",
      "ec2:AuthorizeSecurityGroupEgress",
      "ec2:RevokeSecurityGroupEgress",
      "ec2:DeleteTags",
    ]
    resources = ["arn:aws:ec2:${var.aws_region}:${local.account_id}:security-group/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/project"
      values   = ["sextant-demo"]
    }
  }

  # Rule ARNs can be part of the authorization of the calls above; the tagged
  # security group itself is still required by the statement above.
  statement {
    sid = "SecurityGroupRules"
    actions = [
      "ec2:AuthorizeSecurityGroupIngress",
      "ec2:RevokeSecurityGroupIngress",
      "ec2:AuthorizeSecurityGroupEgress",
      "ec2:RevokeSecurityGroupEgress",
    ]
    resources = ["arn:aws:ec2:${var.aws_region}:${local.account_id}:security-group-rule/*"]
  }

  statement {
    sid = "DemoBucketWrite"
    actions = [
      "s3:CreateBucket",
      "s3:DeleteBucket",
      "s3:PutBucket*",
      "s3:DeleteBucket*",
    ]
    resources = ["arn:aws:s3:::${local.demo_bucket}"]
  }

  statement {
    sid     = "StateWrite"
    actions = ["s3:PutObject", "s3:DeleteObject"]
    resources = [
      "${aws_s3_bucket.state.arn}/${local.state_key}",
      "${aws_s3_bucket.state.arn}/${local.state_key}.tflock",
    ]
  }

  # Terraform reads the lock file back when the lock is contended.
  statement {
    sid       = "StateLockRead"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.state.arn}/${local.state_key}.tflock"]
  }
}

# ----------------------------------------------------------------- roles

resource "aws_iam_role" "readonly" {
  name               = "sextant-readonly"
  assume_role_policy = data.aws_iam_policy_document.readonly_trust.json
}

resource "aws_iam_role_policy" "readonly" {
  name   = "read"
  role   = aws_iam_role.readonly.id
  policy = data.aws_iam_policy_document.read.json
}

resource "aws_iam_role" "ci_plan" {
  name               = "sextant-ci-plan"
  assume_role_policy = data.aws_iam_policy_document.ci_plan_trust.json
}

resource "aws_iam_role_policy" "ci_plan" {
  name   = "read"
  role   = aws_iam_role.ci_plan.id
  policy = data.aws_iam_policy_document.read.json
}

resource "aws_iam_role" "ci_apply" {
  name               = "sextant-ci-apply"
  assume_role_policy = data.aws_iam_policy_document.ci_apply_trust.json
}

resource "aws_iam_role_policy" "ci_apply" {
  name   = "apply"
  role   = aws_iam_role.ci_apply.id
  policy = data.aws_iam_policy_document.apply.json
}
