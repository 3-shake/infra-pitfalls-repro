#!/usr/bin/env bash
# Helm 4 upgrades with server-side apply and cannot switch a Deployment to
# Recreate while the defaulted rollingUpdate stays. Helm 3 can. Patching
# type and rollingUpdate together lets the Helm 4 upgrade pass.
source "$(dirname "$0")/../../scripts/lib.sh"

NS=strategy
CHART="$CASE_DIR/chart"
HELM3=(mise exec helm@3.22.2 -- helm)

strategy_of() {
  kubectl get deployment "$1" -n "$NS" -o jsonpath='{.spec.strategy}'
}

# expect_strategy <deployment> <json>
expect_strategy() {
  local got
  got=$(strategy_of "$1")
  [ "$got" = "$2" ] || fail "strategy of $1 is $got, expected $2"
  echo "ok: strategy of $1 is $2"
}

cleanup() {
  kubectl delete namespace "$NS" --ignore-not-found >/dev/null
}

k8s_case_start
cleanup

log "Helm 4: install with the default strategy, then upgrade to Recreate"
expect_success helm4-install helm install demo "$CHART" -n "$NS" --create-namespace
expect_strategy demo '{"rollingUpdate":{"maxSurge":"25%","maxUnavailable":"25%"},"type":"RollingUpdate"}'
expect_error helm4-upgrade \
  "spec.strategy.rollingUpdate: Forbidden: may not be specified when strategy" \
  helm upgrade demo "$CHART" -n "$NS" -f "$CASE_DIR/broken/values.yaml"

log "Helm 3: the same steps pass"
"${HELM3[@]}" version --short
expect_success helm3-install "${HELM3[@]}" install demo3 "$CHART" -n "$NS"
expect_success helm3-upgrade "${HELM3[@]}" upgrade demo3 "$CHART" -n "$NS" -f "$CASE_DIR/broken/values.yaml"
expect_strategy demo3 '{"type":"Recreate"}'

log "fixed: patch type and rollingUpdate in one go, then upgrade with Helm 4"
expect_success patch kubectl patch deployment demo -n "$NS" --type=json \
  --patch-file "$CASE_DIR/fixed/strategy-patch.json"
expect_success helm4-upgrade-fixed helm upgrade demo "$CHART" -n "$NS" -f "$CASE_DIR/fixed/values.yaml"
expect_strategy demo '{"type":"Recreate"}'

cleanup
log "passed"
