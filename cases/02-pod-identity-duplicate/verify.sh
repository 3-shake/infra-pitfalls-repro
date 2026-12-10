#!/usr/bin/env bash
# A leftover association blocks a new one for the same service account.
# Importing it lets Terraform switch its role in place.
source "$(dirname "$0")/../../scripts/lib.sh"

CLUSTER=pitfalls-pod-identity
NAMESPACE=kube-system
SA=ebs-csi-controller-sa

association_id() {
  aws eks list-pod-identity-associations --cluster-name "$CLUSTER" \
    --namespace "$NAMESPACE" --service-account "$SA" \
    --query 'associations[0].associationId' --output text
}

case_start
reset_local_state -var association_id=unused

log "setup: create the cluster and the old role"
expect_success setup-apply tf broken apply -auto-approve \
  -target=aws_eks_cluster.this -target=aws_iam_role.ebs_csi_old

log "setup: leave an association that Terraform does not manage"
aws eks create-pod-identity-association --cluster-name "$CLUSTER" \
  --namespace "$NAMESPACE" --service-account "$SA" \
  --role-arn arn:aws:iam::000000000000:role/pod-identity-ebs-csi-old >/dev/null
echo "ok: leftover association $(association_id)"

log "broken: a new association for the same service account is rejected"
expect_error broken-apply \
  "ResourceInUseException: Association already exists" \
  tf broken apply -auto-approve

log "fixed: import the leftover, switch its role, and the next plan is clean"
id=$(association_id)
expect_success fixed-apply tf fixed apply -auto-approve -var "association_id=$id"
expect_no_changes fixed-plan fixed -var "association_id=$id"
role=$(aws eks describe-pod-identity-association --cluster-name "$CLUSTER" \
  --association-id "$id" --query association.roleArn --output text)
[ "$role" = "arn:aws:iam::000000000000:role/pod-identity-ebs-csi" ] || fail "role is $role"
echo "ok: the association now uses $role"

case_end -var association_id=unused
