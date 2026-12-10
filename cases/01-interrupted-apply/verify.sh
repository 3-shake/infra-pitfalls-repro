#!/usr/bin/env bash
# Kill an apply midway: the lock stays and the created IP set is missing
# from the state. force-unlock and import bring the state back.
source "$(dirname "$0")/../../scripts/lib.sh"

BUCKET=pitfalls-tfstate
KEY=01-interrupted-apply/terraform.tfstate
IP_SET=pitfalls-allowlist

ip_set_id() {
  aws wafv2 list-ip-sets --scope REGIONAL \
    --query "IPSets[?Name=='$IP_SET'].Id" --output text
}

# Remove what an earlier run left: the state, the lock and the IP set.
cleanup() {
  local id token
  aws s3 rm "s3://$BUCKET/$KEY" >/dev/null 2>&1 || true
  aws s3 rm "s3://$BUCKET/$KEY.tflock" >/dev/null 2>&1 || true
  id=$(ip_set_id)
  if [ -n "$id" ]; then
    token=$(aws wafv2 get-ip-set --scope REGIONAL --name "$IP_SET" --id "$id" \
      --query LockToken --output text)
    aws wafv2 delete-ip-set --scope REGIONAL --name "$IP_SET" --id "$id" \
      --lock-token "$token"
  fi
}

case_start
cleanup

log "broken: start the apply and kill it once the IP set exists"
tf broken apply -auto-approve >"$LOG_DIR/broken-apply-killed.log" 2>&1 &
pid=$!
for _ in $(seq 1 120); do
  [ -n "$(ip_set_id)" ] && break
  sleep 0.5
done
[ -n "$(ip_set_id)" ] || { kill -9 "$pid" 2>/dev/null; fail "the IP set did not appear"; }
kill -9 "$pid"
wait "$pid" 2>/dev/null || true
echo "ok: killed the apply after the IP set $(ip_set_id) was created"

# Terraform saves the state to S3 every 20 seconds at the earliest, and
# kill -9 gives it no chance to save or unlock.
aws s3api head-object --bucket "$BUCKET" --key "$KEY.tflock" >/dev/null ||
  fail "the lock file is not there"
if aws s3 cp "s3://$BUCKET/$KEY" - 2>/dev/null | grep -q aws_wafv2_ip_set; then
  fail "the IP set reached the state; the kill came too late"
fi
echo "ok: the lock is left and the state has no IP set"

log "broken: the next plan cannot take the lock"
expect_error broken-plan-locked "Error acquiring the state lock" tf broken plan

log "unlock: remove the lock with its ID"
lock_id=$(aws s3 cp "s3://$BUCKET/$KEY.tflock" - | sed -E 's/.*"ID":"([^"]+)".*/\1/')
expect_success force-unlock tf broken force-unlock -force "$lock_id"

log "broken: apply again collides with the IP set that already exists"
expect_error broken-apply-duplicate "WAFDuplicateItemException" tf broken apply -auto-approve

log "fixed: import the IP set and the next plan is clean"
id=$(ip_set_id)
expect_success fixed-apply tf fixed apply -auto-approve -var "ip_set_id=$id"
expect_no_changes fixed-plan fixed -var "ip_set_id=$id"

case_end -var ip_set_id=unused
aws s3 rm "s3://$BUCKET/$KEY" >/dev/null
