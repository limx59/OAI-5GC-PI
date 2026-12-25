#!/usr/bin/env bash

set -euo pipefail

umask 077

cd "$(git rev-parse --show-toplevel)"

node="${1:?GPU node name required}"

local_dir="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"

git check-ignore -q "$local_dir/preflight.log"

mkdir -p "$local_dir"

run=$(mktemp -d "$local_dir/preflight138a_XXXXXXXX")

echo "Preflight directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

{
    printf '\n========== Repository Baseline ==========\n'

    git branch --show-current
    git log -1 --format='%h %s'

    printf '\n========== Kubernetes Context ==========\n'

    kubectl config current-context

    printf '\n========== API Server Readiness ==========\n'

    kubectl --request-timeout=15s get --raw='/readyz'

    printf '\n'

    python3 -IBu - "$node" <<'PY'
import json
import subprocess
import sys

node_name = sys.argv[1]
blocks = []

def get(*args):
    raw = subprocess.check_output(
        ["kubectl", "--request-timeout=30s", *args, "-o", "json"]
    )
    return json.loads(raw)

def check(ok, message):
    if ok:
        print("PASS |", message)
    else:
        print("HOLD |", message)
        blocks.append(message)

print("\n========== Target Node ==========")

node = get("get", "node", node_name)

meta = node["metadata"]
spec = node["spec"]
status = node["status"]
labels = meta.get("labels", {})
info = status.get("nodeInfo", {})

conditions = {
    row["type"]: row["status"]
    for row in status.get("conditions", [])
}

print("Node:", meta["name"])
print("Architecture:", info.get("architecture"))
print("Operating system:", info.get("osImage"))
print("Kernel:", info.get("kernelVersion"))
print("Container runtime:", info.get("containerRuntimeVersion"))
print("Kubelet:", info.get("kubeletVersion"))
print("CPU allocatable:", status["allocatable"].get("cpu"))
print("Memory allocatable:", status["allocatable"].get("memory"))

check(conditions.get("Ready") == "True", "Node Ready")
check(not spec.get("unschedulable", False), "Node schedulable")
check(info.get("architecture") == "amd64", "AMD64 architecture")

for name in ("MemoryPressure", "DiskPressure", "PIDPressure"):
    check(conditions.get(name) == "False", name + " absent")

print("\n========== GPU Node Labels ==========")

gpu_labels = {
    key: value
    for key, value in labels.items()
    if "gpu" in key.lower()
    or "nvidia" in key.lower()
}

for key, value in sorted(gpu_labels.items()):
    print(f"{key}={value}")

matched_labels = {
    key: value
    for key, value in labels.items()
    if key.lower() == "gpu-node"
    and value.lower() == "true"
}

check(bool(matched_labels), "GPU node role label present")

for key in matched_labels:
    print("Detected GPU role label:", key)

print("\n========== Node Scheduling Taints ==========")

taints = spec.get("taints", [])

if taints:
    for taint in taints:
        print(
            taint.get("key"),
            "effect=" + taint.get("effect", "")
        )
else:
    print("No node taints")

print("\n========== NVIDIA GPU Resources ==========")

capacity = status.get("capacity", {})
allocatable = status.get("allocatable", {})

gpu_capacity = int(capacity.get("nvidia.com/gpu", "0"))
gpu_allocatable = int(allocatable.get("nvidia.com/gpu", "0"))

print("GPU capacity:", gpu_capacity)
print("GPU allocatable:", gpu_allocatable)

check(gpu_capacity >= 1, "GPU advertised by kubelet")
check(gpu_allocatable >= 1, "GPU resource allocatable")

print("\n========== Existing GPU Workloads ==========")

pods = get(
    "get", "pods", "-A",
    "--field-selector", "spec.nodeName=" + node_name
)

gpu_pods = []

for pod in pods.get("items", []):
    phase = pod.get("status", {}).get("phase")

    if phase in {"Succeeded", "Failed"}:
        continue

    pod_spec = pod.get("spec", {})
    requests = []

    containers = (
        pod_spec.get("containers", [])
        + pod_spec.get("initContainers", [])
    )

    for container in containers:
        resources = container.get("resources", {})
        limits = resources.get("limits", {})
        req = resources.get("requests", {})

        gpu = max(
            int(req.get("nvidia.com/gpu", "0")),
            int(limits.get("nvidia.com/gpu", "0"))
        )

        if gpu:
            requests.append(
                (container["name"], gpu)
            )

    if requests:
        gpu_pods.append(pod["metadata"]["name"])

        print(
            pod["metadata"]["namespace"],
            pod["metadata"]["name"],
            "phase=" + str(phase),
            "gpu=" + str(requests)
        )

print("Active GPU requesting pods:", len(gpu_pods))

check(
    not gpu_pods,
    "No existing active GPU-requesting workload on target node"
)

print("\n========== NVIDIA RuntimeClass ==========")

runtime_classes = get("get", "runtimeclass")

runtimes = {
    item["metadata"]["name"]: item
    for item in runtime_classes.get("items", [])
}

for name, item in sorted(runtimes.items()):
    print("RuntimeClass:", name, "Handler:", item.get("handler"))

runtime = runtimes.get("nvidia")

check(runtime is not None, "NVIDIA RuntimeClass exists")

if runtime:
    check(
        runtime.get("handler") == "nvidia",
        "NVIDIA runtime handler"
    )

    scheduling = runtime.get("scheduling", {})
    selector = scheduling.get("nodeSelector", {})

    compatible = all(
        labels.get(key) == value
        for key, value in selector.items()
    )

    print("RuntimeClass selector entries:", len(selector))

    check(
        compatible,
        "RuntimeClass node selector compatible"
    )

print("\n========== StorageClass Inventory ==========")

storage = get("get", "storageclass")
classes = storage.get("items", [])
defaults = []

for item in classes:
    name = item["metadata"]["name"]
    annotations = item["metadata"].get("annotations", {})

    default = any(
        annotations.get(key) == "true"
        for key in (
            "storageclass.kubernetes.io/is-default-class",
            "storageclass.beta.kubernetes.io/is-default-class"
        )
    )

    if default:
        defaults.append(name)

    print(
        "Name:", name,
        "| Provisioner:", item.get("provisioner"),
        "| Default:", default,
        "| Binding:", item.get("volumeBindingMode"),
        "| Reclaim:", item.get("reclaimPolicy"),
        "| Expansion:", item.get("allowVolumeExpansion", False)
    )

check(len(defaults) == 1, "Exactly one default StorageClass")

local_path = next(
    (
        item for item in classes
        if item["metadata"]["name"] == "local-path"
    ),
    None
)

check(local_path is not None, "local-path StorageClass exists")

if local_path:
    check(
        local_path.get("volumeBindingMode")
        == "WaitForFirstConsumer",
        "Delayed local volume binding"
    )

print("\n========== Existing MiniMind Namespace ==========")

namespaces = get("get", "namespaces")

existing = [
    item["metadata"]["name"]
    for item in namespaces.get("items", [])
    if "minimind" in item["metadata"]["name"].lower()
]

if existing:
    for name in existing:
        print("Existing namespace:", name)
else:
    print("No existing MiniMind namespace")

check(not existing, "No MiniMind namespace conflict")

print("\n========== Final Preflight Summary ==========")

print("Target node:", node_name)
print("GPU capacity:", gpu_capacity)
print("GPU allocatable:", gpu_allocatable)
print("Existing GPU workloads:", len(gpu_pods))
print("Default StorageClass:", ", ".join(defaults))
print("Unresolved checks:", len(blocks))

print("Kubernetes resources modified: NO")
print("Node labels modified: NO")
print("Images pulled: NO")
print("Model files modified: NO")
print("T14p resources modified: NO")

if blocks:
    print("\n========== Unresolved Checks ==========")

    for message in blocks:
        print("REVIEW:", message)

    print("STEP 138a PREFLIGHT HOLD")
    raise SystemExit(2)

print("STEP 138a NODE AND STORAGE PREFLIGHT PASS")
PY

} 2>&1 | tee "$run/preflight.log"

(
    cd "$run"

    sha256sum preflight.log > SHA256SUMS

    sha256sum --strict -c SHA256SUMS
)

echo "STEP 138a COMPLETE | READ-ONLY"
