#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
export KUBECONFIG="$HOME/.kube/config"
export K3S_CONFIG_FILE=/dev/null

date -u

kubectl --request-timeout=8s get nodes -o wide

kubectl --request-timeout=8s -n kube-node-lease get leases -o custom-columns=NODE:.metadata.name,RENEW:.spec.renewTime
