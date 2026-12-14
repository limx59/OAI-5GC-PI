#!/usr/bin/env bash
#
# Verify NVIDIA Device Plugin deployment and GPU resources.
#
# Usage:
#   ./verify.sh

set -euo pipefail

export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}"

NAMESPACE="nvidia-device-plugin"
PLUGIN="nvidia-device-plugin"

k() {
    K3S_CONFIG_FILE=/dev/null kubectl "$@"
}

echo '=== Kubernetes Context ==='
k config current-context

echo '=== Kubernetes API Health ==='
k --request-timeout=10s get --raw=/readyz
echo

echo '=== NVIDIA HelmChart ==='
k -n kube-system get helmchart "$PLUGIN"

echo '=== NVIDIA RuntimeClass ==='
k get runtimeclass nvidia

echo '=== NVIDIA Device Plugin DaemonSet ==='
k -n "$NAMESPACE" get ds "$PLUGIN" -o wide

echo '=== NVIDIA Device Plugin Pods ==='
k -n "$NAMESPACE" get pods -o wide

echo '=== Check DaemonSet Readiness ==='

desired=$(k -n "$NAMESPACE" get ds "$PLUGIN" \
    -o jsonpath='{.status.desiredNumberScheduled}')

ready=$(k -n "$NAMESPACE" get ds "$PLUGIN" \
    -o jsonpath='{.status.numberReady}')

if [[ "$desired" -lt 1 || "$ready" -ne "$desired" ]]; then
    echo "ERROR: Device Plugin readiness: $ready/$desired"
    exit 1
fi

echo "Device Plugin readiness: $ready/$desired PASS"

echo '=== GPU Nodes ==='

k get nodes -l GPU-Node=true \
    -L kubernetes.io/arch,GPU-Node

echo '=== Cluster GPU Resources ==='

k get nodes \
    -o custom-columns='NAME:.metadata.name,ARCH:.status.nodeInfo.architecture,GPU-CAPACITY:.status.capacity.nvidia\.com/gpu,GPU-ALLOCATABLE:.status.allocatable.nvidia\.com/gpu'

echo '=== Verify GPU Registration ==='

nodes=$(k get nodes -l GPU-Node=true -o name)

if [[ -z "$nodes" ]]; then
    echo 'ERROR: No GPU nodes found.'
    exit 1
fi

total=0

for node in $nodes; do

    echo "========== $node =========="

    k wait --for=condition=Ready "$node" --timeout=15s

    capacity=$(k get "$node" \
        -o jsonpath='{.status.capacity.nvidia\.com/gpu}')

    allocatable=$(k get "$node" \
        -o jsonpath='{.status.allocatable.nvidia\.com/gpu}')

    echo "GPU Capacity: ${capacity:-0}"
    echo "GPU Allocatable: ${allocatable:-0}"

    if [[ ! "$capacity" =~ ^[1-9][0-9]*$ ]] ||
       [[ ! "$allocatable" =~ ^[1-9][0-9]*$ ]]; then
        echo "ERROR: GPU registration failed on $node"
        exit 1
    fi

    total=$((total + allocatable))

    echo "GPU registration: PASS"

    echo '=== Allocated GPU Resources ==='

    k describe "$node" |
        sed -n '/Allocated resources:/,/Events:/p' |
        grep -E 'Resource|nvidia.com/gpu' || true

done

echo
echo '========== SUMMARY =========='

echo "Device Plugin Ready: $ready/$desired"
echo "Total Allocatable GPUs: $total"
echo 'NVIDIA Device Plugin Verification: PASS'
