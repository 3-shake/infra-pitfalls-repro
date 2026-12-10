#!/usr/bin/env bash
# Create or delete the EKS cluster that Floci runs on k3s.
#   scripts/eks.sh up    create the cluster and write .kube/config
#   scripts/eks.sh down  delete the cluster
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NAME="pitfalls"
VERSION="1.36"
# The image Floci 2.6.0 runs EKS 1.36 on.
K3S_IMAGE="rancher/k3s:v1.36.0-k3s1"

# Without mise exec, the aws calls would go to a real account and kubectl
# and helm would use ~/.kube/config.
if [ "${AWS_ENDPOINT_URL:-}" != "http://127.0.0.1:4566" ]; then
  echo "AWS_ENDPOINT_URL does not point at Floci. Run make up." >&2
  exit 1
fi
if [ "${KUBECONFIG:-}" != "$ROOT/.kube/config" ]; then
  echo "KUBECONFIG does not point at $ROOT/.kube/config. Run make up." >&2
  exit 1
fi

cluster_status() {
  aws eks describe-cluster --name "$NAME" --query cluster.status --output text 2>/dev/null
}

up() {
  if [ -n "$(cluster_status)" ]; then
    echo "EKS cluster $NAME already exists. Run make down first." >&2
    exit 1
  fi
  # Pull the image first: while Floci pulls it, CreateCluster may not answer.
  docker pull -q "$K3S_IMAGE" >/dev/null

  local vpc subnet_a subnet_b role status=""
  vpc=$(aws ec2 create-vpc --cidr-block 10.0.0.0/16 --query Vpc.VpcId --output text)
  subnet_a=$(aws ec2 create-subnet --vpc-id "$vpc" --cidr-block 10.0.1.0/24 \
    --availability-zone us-east-1a --query Subnet.SubnetId --output text)
  subnet_b=$(aws ec2 create-subnet --vpc-id "$vpc" --cidr-block 10.0.2.0/24 \
    --availability-zone us-east-1b --query Subnet.SubnetId --output text)
  role=$(aws iam create-role --role-name pitfalls-cluster --query Role.Arn --output text \
    --assume-role-policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"eks.amazonaws.com"},"Action":"sts:AssumeRole"}]}')
  aws eks create-cluster --name "$NAME" --kubernetes-version "$VERSION" --role-arn "$role" \
    --resources-vpc-config "subnetIds=$subnet_a,$subnet_b" >/dev/null ||
    echo "CreateCluster did not answer. Waiting for the cluster anyway." >&2

  for _ in $(seq 1 90); do
    status=$(cluster_status) || status=""
    [ "$status" = ACTIVE ] && break
    sleep 2
  done
  [ "$status" = ACTIVE ] || { echo "EKS cluster $NAME is ${status:-missing}" >&2; exit 1; }

  mkdir -p "$ROOT/.kube"
  aws eks update-kubeconfig --name "$NAME" --kubeconfig "$KUBECONFIG" --alias "$NAME" >/dev/null
  # kubectl wait fails when no node has registered yet.
  for _ in $(seq 1 60); do
    [ -n "$(kubectl get node -o name 2>/dev/null)" ] && break
    sleep 2
  done
  kubectl wait --for=condition=Ready node --all --timeout=120s >/dev/null
  kubectl version | grep -i server
}

down() {
  aws eks delete-cluster --name "$NAME" >/dev/null 2>&1 || true
  rm -rf "$ROOT/.kube"
}

case "${1:-}" in
  up) up ;;
  down) down ;;
  *) echo "usage: $0 up|down" >&2; exit 2 ;;
esac
