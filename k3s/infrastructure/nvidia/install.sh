#!/usr/bin/env bash
#
# Install NVIDIA Device Plugin on K3s using Helm Controller.
#
# Usage:
#   ./install.sh
#   ./install.sh --dry-run
#   ./install.sh --apply

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MANIFEST="$SCRIPT_DIR/nvidia-device-plugin.yaml"

export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}"

k() {
    K3S_CONFIG_FILE=/dev/null kubectl "$@"
}

case "${1:---dry-run}" in
    --dry-run)
        MODE=dry-run
        ;;
    --apply)
        MODE=apply
        ;;
    *)
        echo "Usage: $0 [--dry-run|--apply]"
        exit 1
        ;;
esac

echo '=== Check Prerequisites ==='

command -v kubectl >/dev/null
test -r "$MANIFEST"

echo "Mode: $MODE"
echo "Manifest: $MANIFEST"

echo '=== Kubernetes Context ==='
k config current-context

echo '=== Kubernetes API Health ==='
k --request-timeout=10s get --raw=/readyz
echo

echo '=== Check K3s Helm Controller CRD ==='
k get crd helmcharts.helm.cattle.io

echo '=== Check NVIDIA RuntimeClass ==='
k get runtimeclass nvidia

echo '=== Check GPU Nodes ==='

GPU_NODES=$(k get nodes \
    -l GPU-Node=true \
    -o name)

if [[ -z "$GPU_NODES" ]]; then
    echo 'ERROR: No node labeled GPU-Node=true.'
    exit 1
fi

k get nodes -l GPU-Node=true \
    -L kubernetes.io/arch,GPU-Node

echo '=== Validate Deployment Manifest ==='

k apply --dry-run=server -f "$MANIFEST"

if [[ "$MODE" == "dry-run" ]]; then
    echo '=== Dry Run Passed ==='
    echo 'No cluster resources were modified.'
    exit 0
fi

echo '=== Install NVIDIA Device Plugin ==='

k apply -f "$MANIFEST"

echo '=== Check HelmChart ==='

k -n kube-system get helmchart nvidia-device-plugin

echo '=== Installation Request Submitted ==='
echo 'Run verify.sh to check deployment status.'
