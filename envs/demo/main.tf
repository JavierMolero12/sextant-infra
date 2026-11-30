data "aws_caller_identity" "current" {}

data "aws_vpc" "default" {
  default = true
}

# Explicit empty ingress/egress: Terraform then owns the rule set, so any rule added
# by hand shows up as drift. Omitting the blocks would leave the rules unmanaged.
resource "aws_security_group" "web" {
  name        = "web"
  description = "sextant demo: no instances attached"
  vpc_id      = data.aws_vpc.default.id

  ingress = []
  egress  = []

  tags = {
    project = "sextant-demo"
  }
}

resource "aws_s3_bucket" "datos" {
  bucket        = "sextant-demo-datos-${data.aws_caller_identity.current.account_id}"
  force_destroy = true

  tags = {
    owner   = "equipo-a"
    project = "sextant-demo"
  }
}

# Starts Suspended on purpose: the demo drifts it by enabling versioning by hand.
resource "aws_s3_bucket_versioning" "datos" {
  bucket = aws_s3_bucket.datos.id

  versioning_configuration {
    status = "Suspended"
  }
}

resource "aws_s3_bucket_public_access_block" "datos" {
  bucket                  = aws_s3_bucket.datos.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
