#!/usr/bin/env bash
# Three things keep the WordPress PVCs Pending: gp2 is not the default
# StorageClass, the EBS CSI driver is missing, and an old PVC is left.
source "$(dirname "$0")/../../scripts/lib.sh"

NS=wordpress
CHART=oci://registry-1.docker.io/bitnamicharts/wordpress
VERSION=33.0.9
DRIVER_REPO=https://kubernetes-sigs.github.io/aws-ebs-csi-driver
DRIVER_VERSION=2.69.0
NO_CLASS="no persistent volumes available for this claim and no storage class is set"
NO_DRIVER="Waiting for a volume to be created either by the external provisioner 'ebs.csi.aws.com'"

install_wordpress() {
  helm install wordpress "$CHART" --version "$VERSION" -n "$NS" --create-namespace "$@"
}

# The driver's controller calls EC2 on Floci. A pod reaches Floci at its
# address on the Docker network. Floci takes any access key, so the
# secret holds the dummy pair test / test.
install_driver() {
  local ip
  ip=$(docker inspect pitfalls-floci \
    --format '{{(index .NetworkSettings.Networks "pitfalls").IPAddress}}')
  kubectl create secret generic aws-secret -n kube-system \
    --from-literal=key_id=test --from-literal=access_key=test
  helm install aws-ebs-csi-driver aws-ebs-csi-driver --repo "$DRIVER_REPO" \
    --version "$DRIVER_VERSION" -n kube-system -f "$CASE_DIR/ebs-csi-driver-values.yaml" \
    --set "controller.env[0].name=AWS_ENDPOINT_URL" \
    --set "controller.env[0].value=http://$ip:4566"
}

# pvc_state <name>: prints <phase>/<storageClassName>
pvc_state() {
  kubectl get pvc "$1" -n "$NS" -o jsonpath='{.status.phase}/{.spec.storageClassName}'
}

pvc_is() { [ "$(pvc_state "$1")" = "$2" ]; }

# pvc_event <name> <reason> <text>
pvc_event() {
  kubectl get events -n "$NS" --field-selector "reason=$2,involvedObject.name=$1" \
    -o jsonpath='{.items[*].message}' | grep -qF "$3"
}

# expect_pvc <name> <phase>/<class> <seconds>
# A node taint such as disk-pressure keeps the pods, and so the PVCs, waiting.
expect_pvc() {
  wait_for "$3" pvc_is "$1" "$2" ||
    fail "PVC $1 is $(pvc_state "$1"), expected $2 (node taints: $(kubectl get node \
      -o jsonpath='{.items[*].spec.taints[*].key}'))"
  echo "ok: PVC $1 is $2"
}

no_volumes() { [ -z "$(kubectl get pv -o name)" ]; }

# Put the cluster back as make up made it. The driver deletes the EBS
# volumes, so wait for the PVs to go before removing it.
cleanup() {
  helm uninstall wordpress -n "$NS" >/dev/null 2>&1 || true
  kubectl delete namespace "$NS" --ignore-not-found >/dev/null
  wait_for 60 no_volumes || true
  helm uninstall aws-ebs-csi-driver -n kube-system >/dev/null 2>&1 || true
  kubectl delete secret aws-secret -n kube-system --ignore-not-found >/dev/null
  kubectl delete -f "$CASE_DIR/gp2-storageclass.yaml" --ignore-not-found >/dev/null
}

k8s_case_start
cleanup

log "setup: gp2 without the default mark, as on EKS 1.30 and later"
kubectl apply -f "$CASE_DIR/gp2-storageclass.yaml" >/dev/null
kubectl get storageclass

log "broken: install WordPress without naming a StorageClass"
expect_success broken-install install_wordpress -f "$CASE_DIR/broken/values.yaml"
for pvc in wordpress data-wordpress-mariadb-0; do
  wait_for 90 pvc_event "$pvc" FailedBinding "$NO_CLASS" || fail "no FailedBinding event for $pvc"
  expect_pvc "$pvc" "Pending/" 1
done
echo "ok: both PVCs have no StorageClass and no storage class is set"

log "half fix 1: name gp2, without the EBS CSI driver"
expect_success broken-uninstall helm uninstall wordpress -n "$NS"
expect_pvc data-wordpress-mariadb-0 "Pending/" 1
expect_success half-fix-install install_wordpress -f "$CASE_DIR/fixed/values.yaml"
wait_for 90 pvc_event wordpress ExternalProvisioning "$NO_DRIVER" ||
  fail "PVC wordpress does not wait for ebs.csi.aws.com"
expect_pvc wordpress "Pending/gp2" 1
echo "ok: PVC wordpress waits for ebs.csi.aws.com"

log "half fix 2: install the driver, but keep the PVC that the StatefulSet left"
expect_success driver-install install_driver
expect_pvc wordpress "Bound/gp2" 240
expect_pvc data-wordpress-mariadb-0 "Pending/" 1

log "fixed: delete the leftover PVC and install again"
expect_success half-fix-uninstall helm uninstall wordpress -n "$NS"
expect_success delete-pvc kubectl delete pvc --all -n "$NS"
expect_success fixed-install install_wordpress -f "$CASE_DIR/fixed/values.yaml"
expect_pvc wordpress "Bound/gp2" 120
expect_pvc data-wordpress-mariadb-0 "Bound/gp2" 120

cleanup
log "passed"
