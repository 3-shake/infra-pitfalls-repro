terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.64.0"
    }
  }

  # broken/ and fixed/ share one state. `make up` creates the bucket.
  backend "s3" {
    bucket                      = "pitfalls-tfstate"
    key                         = "01-interrupted-apply/terraform.tfstate"
    region                      = "us-east-1"
    use_lockfile                = true
    use_path_style              = true
    endpoints                   = { s3 = "http://127.0.0.1:4566" }
    skip_credentials_validation = true
    skip_requesting_account_id  = true
  }
}

provider "aws" {
  # Refuse to run against anything but the emulator account.
  allowed_account_ids = ["000000000000"]
}

resource "aws_wafv2_ip_set" "allowlist" {
  name               = "pitfalls-allowlist"
  scope              = "REGIONAL"
  ip_address_version = "IPV4"
  addresses          = ["192.0.2.0/24"]
}

# Stands in for the node group update that kept the apply running for
# over 28 minutes. The apply gets killed while this is still running.
resource "terraform_data" "long_running" {
  input = "v1"

  provisioner "local-exec" {
    command = "sleep 30"
  }
}
