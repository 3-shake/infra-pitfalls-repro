terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.64.0"
    }
  }

  # broken/ and fixed/ share one state.
  backend "local" {
    path = "../terraform.tfstate"
  }
}

provider "aws" {
  # Refuse to run against anything but the emulator account.
  allowed_account_ids = ["000000000000"]
}

# The hosted zone outlives this configuration, so Terraform only reads it.
data "aws_route53_zone" "this" {
  name = "example.test"
}

resource "aws_acm_certificate" "wildcard" {
  domain_name       = "*.example.test"
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

# Fails while the zone already holds a record with the same name that
# Terraform does not manage. ACM hands out the same validation CNAME for
# example.test and *.example.test.
resource "aws_route53_record" "validation" {
  for_each = {
    for o in aws_acm_certificate.wildcard.domain_validation_options : o.domain_name => o
  }

  zone_id = data.aws_route53_zone.this.zone_id
  name    = each.value.resource_record_name
  type    = each.value.resource_record_type
  ttl     = 60
  records = [each.value.resource_record_value]
}

resource "aws_acm_certificate_validation" "wildcard" {
  certificate_arn         = aws_acm_certificate.wildcard.arn
  validation_record_fqdns = [for r in aws_route53_record.validation : r.fqdn]
}
