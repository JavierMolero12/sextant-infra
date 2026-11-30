# Partial backend configuration: the bucket is NOT hardcoded (it contains the account id).
# Pass it at init: terraform init -backend-config="bucket=<state_bucket>"
terraform {
  backend "s3" {
    key          = "demo/terraform.tfstate"
    region       = "eu-north-1"
    use_lockfile = true
  }
}
