# Helpers for cases/*/verify.sh. Run the scripts through `make verify`,
# which loads the tool versions and the Floci settings from mise.toml.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CASE_DIR="$(cd "$(dirname "$0")" && pwd)"
CASE="$(basename "$CASE_DIR")"
LOG_DIR="$ROOT/.logs/$CASE"

export TF_INPUT=0
export TF_IN_AUTOMATION=1
# Use the committed lock files as they are and never rewrite them.
export TF_CLI_ARGS_init="-no-color -lockfile=readonly"
export TF_CLI_ARGS_plan="-no-color"
export TF_CLI_ARGS_apply="-no-color"
export TF_CLI_ARGS_destroy="-no-color"
export TF_PLUGIN_CACHE_DIR="$ROOT/.terraform.d/plugin-cache"

log() { printf '\n==> [%s] %s\n' "$CASE" "$*"; }
fail() { printf 'FAIL [%s]: %s\n' "$CASE" "$*" >&2; exit 1; }

# tf <broken|fixed> <args...>
tf() {
  local dir=$1
  shift
  terraform -chdir="$CASE_DIR/$dir" "$@"
}

# run_logged <name> <command...>: keep the output in .logs/ and return
# the command's exit code without stopping the script.
run_logged() {
  local name=$1
  shift
  local rc=0
  "$@" >"$LOG_DIR/$name.log" 2>&1 || rc=$?
  return "$rc"
}

# expect_error <name> <text> <command...>: the command must fail and its
# output must contain the text. Line breaks inside the message are ignored.
expect_error() {
  local name=$1 text=$2
  shift 2
  if run_logged "$name" "$@"; then
    fail "$name: expected an error, but the command succeeded (see .logs/$CASE/$name.log)"
  fi
  if ! tr -s ' \n' ' ' <"$LOG_DIR/$name.log" | grep -qF -- "$text"; then
    fail "$name: the error is not the expected one (see .logs/$CASE/$name.log)"
  fi
  echo "ok: $name failed with: $text"
}

# expect_success <name> <command...>
expect_success() {
  local name=$1
  shift
  run_logged "$name" "$@" || fail "$name: failed (see .logs/$CASE/$name.log)"
  echo "ok: $name"
}

# expect_no_changes <name> <broken|fixed> [plan args...]
expect_no_changes() {
  local name=$1 dir=$2
  shift 2
  local rc=0
  run_logged "$name" tf "$dir" plan -detailed-exitcode "$@" || rc=$?
  [ "$rc" -eq 0 ] || fail "$name: plan is not clean, exit code $rc (see .logs/$CASE/$name.log)"
  echo "ok: $name shows No changes"
}

# case_start: check Floci, then init broken/ and fixed/.
case_start() {
  mkdir -p "$LOG_DIR" "$TF_PLUGIN_CACHE_DIR"
  log "start"
  # Without mise exec, the aws calls would go to a real account.
  [ "${AWS_ENDPOINT_URL:-}" = "http://127.0.0.1:4566" ] ||
    fail "AWS_ENDPOINT_URL does not point at Floci. Run make verify"
  aws sts get-caller-identity --query Account --output text 2>/dev/null | grep -qx 000000000000 ||
    fail "Floci does not answer. Run make up first"
  terraform version | head -n 1
  expect_success init-broken tf broken init
  expect_success init-fixed tf fixed init
}

# k8s_case_start: check that kubectl and helm see only the EKS cluster on Floci.
k8s_case_start() {
  mkdir -p "$LOG_DIR"
  log "start"
  [ "${KUBECONFIG:-}" = "$ROOT/.kube/config" ] ||
    fail "KUBECONFIG does not point at the EKS cluster. Run make verify"
  [ "$(kubectl config current-context 2>/dev/null)" = pitfalls ] ||
    fail "the EKS cluster does not answer. Run make up first"
  kubectl version | grep -i server
  helm version --short
}

# wait_for <seconds> <command...>: retry every second until it succeeds.
wait_for() {
  local seconds=$1
  shift
  for _ in $(seq 1 "$seconds"); do
    "$@" >/dev/null 2>&1 && return 0
    sleep 1
  done
  return 1
}

# reset_local_state <destroy args...>: remove what an earlier run left.
reset_local_state() {
  if [ -f "$CASE_DIR/terraform.tfstate" ]; then
    run_logged cleanup-before tf fixed destroy -auto-approve "$@" ||
      fail "could not destroy what an earlier run left. Run make reset"
    rm -f "$CASE_DIR"/terraform.tfstate*
  fi
}

# case_end <destroy args...>: destroy with fixed/ and drop the local state.
case_end() {
  expect_success destroy tf fixed destroy -auto-approve "$@"
  rm -f "$CASE_DIR"/terraform.tfstate*
  log "passed"
}
