#!/usr/bin/env bash
# A validation record made by hand blocks the record for a new certificate.
# allow_overwrite lets Terraform take the record over.
source "$(dirname "$0")/../../scripts/lib.sh"

ZONE=example.test

zone_id() {
  aws route53 list-hosted-zones-by-name --dns-name "$ZONE" \
    --query "HostedZones[?Name=='$ZONE.'] | [0].Id" --output text | sed 's|^/hostedzone/||'
}

# validation_record <certificate arn> <Name|Value>
validation_record() {
  aws acm describe-certificate --certificate-arn "$1" \
    --query "Certificate.DomainValidationOptions[0].ResourceRecord.$2" --output text
}

record_ttl() {
  aws route53 list-resource-record-sets --hosted-zone-id "$(zone_id)" \
    --query "ResourceRecordSets[?Type=='CNAME'] | [0].TTL" --output text
}

# record_change <CREATE|DELETE> <name> <ttl> <value>
record_change() {
  printf '{"Changes":[{"Action":"%s","ResourceRecordSet":{"Name":"%s","Type":"CNAME","TTL":%s,"ResourceRecords":[{"Value":"%s"}]}}]}' "$@"
}

# remove_leftovers: drop the zone and the certificates of an earlier run.
remove_leftovers() {
  local id arn name ttl value
  for arn in $(aws acm list-certificates --query \
    "CertificateSummaryList[?ends_with(DomainName, '$ZONE')].CertificateArn" --output text); do
    aws acm delete-certificate --certificate-arn "$arn"
  done
  id=$(zone_id)
  [ "$id" != None ] || return 0
  aws route53 list-resource-record-sets --hosted-zone-id "$id" --output text \
    --query "ResourceRecordSets[?Type=='CNAME'].[Name,TTL,ResourceRecords[0].Value]" |
    while read -r name ttl value; do
      aws route53 change-resource-record-sets --hosted-zone-id "$id" \
        --change-batch "$(record_change DELETE "$name" "$ttl" "$value")" >/dev/null
    done
  aws route53 delete-hosted-zone --id "$id" >/dev/null
}

case_start
reset_local_state
remove_leftovers

log "setup: keep a hosted zone outside Terraform"
aws route53 create-hosted-zone --name "$ZONE" --caller-reference "pitfalls-$(date +%s)" >/dev/null
echo "ok: hosted zone $(zone_id)"

log "setup: validate a certificate for $ZONE by hand"
old=$(aws acm request-certificate --domain-name "$ZONE" --validation-method DNS \
  --query CertificateArn --output text)
wait_for 30 test "$(validation_record "$old" Name)" != None || fail "no validation record for $old"
name=$(validation_record "$old" Name)
value=$(validation_record "$old" Value)
aws route53 change-resource-record-sets --hosted-zone-id "$(zone_id)" \
  --change-batch "$(record_change CREATE "$name" 300 "$value")" >/dev/null
echo "ok: hand-made record $name (TTL $(record_ttl))"

log "broken: the record for the wildcard certificate has the same name and is rejected"
expect_error broken-apply "but it already exists" tf broken apply -auto-approve

log "fixed: allow_overwrite takes the record over, and the next plan is clean"
expect_success fixed-apply tf fixed apply -auto-approve
expect_no_changes fixed-plan fixed
[ "$(record_ttl)" = 60 ] || fail "TTL is $(record_ttl)"
echo "ok: the record is now managed by Terraform (TTL $(record_ttl))"

expect_success destroy tf fixed destroy -auto-approve
rm -f "$CASE_DIR"/terraform.tfstate*
remove_leftovers
log "passed"
