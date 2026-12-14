#!/usr/bin/env bash
#
# Run NVIDIA CUDA VectorAdd validation on K3s.
#
# Usage:
#   ./test-cuda.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MANIFEST="$SCRIPT_DIR/cuda-vectoradd-test.yaml"

export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}"

NAMESPACE="nvidia-device-plugin"
POD="cuda-vectoradd-test"
TIMEOUT=180
CREATED=false

k() {
    K3S_CONFIG_FILE=/dev/null kubectl "$@"
}

cleanup() {
    if [[ "$CREATED" == true ]]; then
        echo '=== Clean Up CUDA Test Pod ==='
        k -n "$NAMESPACE" delete pod "$POD" \
            --ignore-not-found \
            --timeout=60s || true
    fi
}

trap cleanup EXIT

echo '=== Kubernetes Context ==='
k config current-context

echo '=== Check CUDA Test Manifest ==='
test -r "$MANIFEST"

echo '=== Check Existing Test Pod ==='

existing=$(k -n "$NAMESPACE" get pod "$POD" \
    --ignore-not-found -o name)

if [[ -n "$existing" ]]; then
    echo "ERROR: Pod $POD already exists."
    exit 1
fi

echo '=== Validate CUDA Test Manifest ==='

k create --dry-run=server -f "$MANIFEST"

echo '=== Create CUDA Test Pod ==='

k create -f "$MANIFEST"
CREATED=true

echo '=== Wait for CUDA Computation ==='

start=$SECONDS

while true; do
    phase=$(k -n "$NAMESPACE" get pod "$POD" \
        -o jsonpath='{.status.phase}')

    echo "Pod phase: $phase"

    case "$phase" in
        Succeeded)
            break
            ;;
        Failed)
            echo 'ERROR: CUDA test pod failed.'
            k -n "$NAMESPACE" logs "$POD" || true
            k -n "$NAMESPACE" describe pod "$POD" || true
            exit 1
            ;;
    esac

    if (( SECONDS - start >= TIMEOUT )); then
        echo 'ERROR: CUDA test timed out.'
        k -n "$NAMESPACE" describe pod "$POD" || true
        exit 1
    fi

    sleep 3
done

echo '=== CUDA Test Pod Information ==='

k -n "$NAMESPACE" get pod "$POD" -o wide

echo '=== GPU Scheduling Result ==='

node=$(k -n "$NAMESPACE" get pod "$POD" \
    -o jsonpath='{.spec.nodeName}')

echo "Node: $node"

echo '=== CUDA Runtime Logs ==='

logs=$(k -n "$NAMESPACE" logs "$POD")

printf '%s\n' "$logs"

if ! grep -Fq 'Test PASSED' <<< "$logs"; then
    echo 'ERROR: CUDA computation validation failed.'
    exit 1
fi

echo
echo '========== SUMMARY =========='
echo "GPU Node: $node"
echo "Pod Phase: $phase"
echo "Elapsed Time: $((SECONDS - start)) seconds"
echo 'CUDA VectorAdd Test: PASS'
