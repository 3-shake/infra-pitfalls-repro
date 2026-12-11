#!/usr/bin/env bash
# Start or stop Floci, the local AWS emulator.
#   scripts/floci.sh up    start Floci, make an access key and the state bucket
#   scripts/floci.sh down  stop Floci and the containers it started
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IMAGE="floci/floci:2.6.0@sha256:8e4febf54c41f18b68d7970e81143fea68ed5f50c54688fae0f23a122587a7b5"
NAME="pitfalls-floci"
NETWORK="pitfalls"
PORT=4566
CREDS="$ROOT/.floci/credentials"

# aws_as_test <args...>: test / test is a dummy pair, not an AWS key.
# Floci takes any key for its AWS APIs, so the pair is enough to ask
# Floci for the key below.
aws_as_test() {
  AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test aws "$@"
}

up() {
  # Without mise exec, the aws calls below would go to a real account.
  if [ "${AWS_ENDPOINT_URL:-}" != "http://127.0.0.1:$PORT" ]; then
    echo "AWS_ENDPOINT_URL does not point at Floci. Run make up." >&2
    exit 1
  fi
  if docker container inspect "$NAME" >/dev/null 2>&1; then
    echo "$NAME is already running. Run make down first." >&2
    exit 1
  fi

  # Floci starts the k3s container of each EKS cluster through the Docker
  # socket.
  docker network create "$NETWORK" >/dev/null
  docker run -d --rm --name "$NAME" --network "$NETWORK" \
    -p "127.0.0.1:$PORT:$PORT" \
    -v /var/run/docker.sock:/var/run/docker.sock \
    -e FLOCI_SERVICES_EKS_DOCKER_NETWORK="$NETWORK" \
    "$IMAGE" >/dev/null

  local ready=""
  for _ in $(seq 1 60); do
    if curl -fsS "http://127.0.0.1:$PORT/_floci/health" >/dev/null 2>&1; then
      ready=1
      break
    fi
    sleep 1
  done
  [ -n "$ready" ] || { echo "Floci did not become healthy" >&2; exit 1; }

  # The EKS token webhook refuses the test pair, so kubectl needs a key
  # that Floci's IAM knows. Floci issues it and it works only on this
  # Floci: it is not an AWS credential. Use that key for every call.
  local key secret account
  aws_as_test iam create-user --user-name pitfalls >/dev/null
  read -r key secret < <(aws_as_test iam create-access-key --user-name pitfalls \
    --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text)
  mkdir -p "$ROOT/.floci" "$ROOT/.terraform.d/plugin-cache"
  (umask 077 && printf '[default]\naws_access_key_id = %s\naws_secret_access_key = %s\n' \
    "$key" "$secret" >"$CREDS")
  account=$(aws sts get-caller-identity --query Account --output text)
  [ "$account" = 000000000000 ] || { echo "unexpected account: ${account:-none}" >&2; exit 1; }

  # The state bucket for cases/01-interrupted-apply.
  aws s3api create-bucket --bucket pitfalls-tfstate >/dev/null

  grep -m 1 -o 'floci [0-9.]* native' < <(docker logs "$NAME" 2>&1)
}

down() {
  # Stopping Floci lets it remove the k3s containers it started. Remove
  # what is left on its network, such as the ECR registry, by hand, and
  # the volumes those containers kept their data in.
  docker stop "$NAME" >/dev/null 2>&1 || true
  docker rm -f "$NAME" >/dev/null 2>&1 || true
  local id volume
  for id in $(docker ps -aq --filter "network=$NETWORK"); do
    docker rm -f -v "$id" >/dev/null
  done
  # floci-aws-ec2-volumes holds the EBS volumes of case 03.
  for volume in $(docker volume ls -q --filter name='^floci-aws-eks-pitfalls') \
    $(docker volume ls -q --filter name='^floci-aws-ecr-registry-data$') \
    $(docker volume ls -q --filter name='^floci-aws-ec2-volumes$'); do
    docker volume rm "$volume" >/dev/null
  done
  docker network rm "$NETWORK" >/dev/null 2>&1 || true
  rm -rf "$ROOT/.floci"
  # Floci keeps everything in memory, so local states are now stale.
  find "$ROOT/cases" -name 'terraform.tfstate*' -not -path '*/.terraform/*' -delete
}

case "${1:-}" in
  up) up ;;
  down) down ;;
  *) echo "usage: $0 up|down" >&2; exit 2 ;;
esac
