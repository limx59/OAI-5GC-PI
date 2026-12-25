#!/usr/bin/env bash

set -euo pipefail
umask 077

command -v kubectl >/dev/null

printf '\n========== Kubernetes Client ==========\n'

kubectl version --client

printf '\n========== Kubernetes Context ==========\n'

kubectl config current-context

printf '\n========== Kubernetes API Health ==========\n'

kubectl --request-timeout=20s get --raw='/readyz'

printf '\n'

printf '\n========== Kubernetes Version ==========\n'

kubectl --request-timeout=20s version

printf '\n========== Cluster Nodes ==========\n'

kubectl --request-timeout=20s get nodes -o wide |
    awk '
        NR == 1 {
            print $1, $2, $3, $4, $5
            next
        }
        {
            print $1, $2, $3, $4, $5
        }
    '

printf '\n========== Node Architecture and Operating System ==========\n'

kubectl --request-timeout=20s get nodes \
    -o custom-columns='NODE:.metadata.name,ARCH:.status.nodeInfo.architecture,OS:.status.nodeInfo.osImage,KERNEL:.status.nodeInfo.kernelVersion,RUNTIME:.status.nodeInfo.containerRuntimeVersion'

printf '\n========== Node Hardware Capacity ==========\n'

kubectl --request-timeout=20s get nodes \
    -o custom-columns='NODE:.metadata.name,CPU:.status.capacity.cpu,MEMORY:.status.capacity.memory,GPU:.status.capacity.nvidia\.com/gpu,PODS:.status.capacity.pods'

printf '\n========== Node Allocatable Resources ==========\n'

kubectl --request-timeout=20s get nodes \
    -o custom-columns='NODE:.metadata.name,CPU:.status.allocatable.cpu,MEMORY:.status.allocatable.memory,GPU:.status.allocatable.nvidia\.com/gpu,PODS:.status.allocatable.pods'

printf '\n========== Node Scheduling Labels ==========\n'

kubectl --request-timeout=20s get nodes \
    -L kubernetes.io/arch,GPU-NODE,ARM-NODE,nvidia.com/gpu.present,nvidia.com/gpu.product

printf '\n========== Node Scheduling Restrictions ==========\n'

kubectl --request-timeout=20s get nodes \
    -o custom-columns='NODE:.metadata.name,UNSCHEDULABLE:.spec.unschedulable,TAINT-KEYS:.spec.taints[*].key,TAINT-EFFECTS:.spec.taints[*].effect'

printf '\n========== Current Resource Utilization ==========\n'

if ! kubectl --request-timeout=20s top nodes; then
    echo "NOTICE | Node metrics unavailable"
fi

printf '\n========== Existing Namespaces ==========\n'

kubectl --request-timeout=20s get namespaces

printf '\n========== Runtime Classes ==========\n'

kubectl --request-timeout=20s get runtimeclasses

printf '\n========== Storage Classes ==========\n'

kubectl --request-timeout=20s get storageclasses

printf '\n========== Cluster Preflight Summary ==========\n'

echo "Cluster resource inventory completed"
echo "Kubernetes resources modified: NO"
echo "Images pulled: NO"
echo "Workloads deployed: NO"
echo "STEP 137b CLUSTER PREFLIGHT COMPLETE"
