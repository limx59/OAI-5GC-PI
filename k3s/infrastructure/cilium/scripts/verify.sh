#!/usr/bin/env bash
#
# Verify Cilium and Raspberry Pi 5 Envoy deployment.
#
# Usage:
#   ./verify.sh
#
# This script does not modify Kubernetes resources.

set -euo pipefail

export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}"
export K3S_CONFIG_FILE=/dev/null

echo "========== Cilium Envoy Verification =========="

echo
echo "=== Kubernetes Context ==="

kubectl config current-context

echo
echo "=== Kubernetes API Health ==="

kubectl --request-timeout=10s get --raw=/readyz
echo

echo
echo "=== Cluster Nodes ==="

kubectl get nodes \
    -L kubernetes.io/arch,GPU-Node,ARM-Node

echo
echo "=== Cilium DaemonSets ==="

kubectl -n kube-system get ds \
    cilium \
    cilium-envoy \
    cilium-envoy-rpi5 \
    -o wide

echo
echo "=== Envoy ServiceAccount ==="

kubectl -n kube-system get serviceaccount cilium-envoy

echo
echo "=== Envoy ConfigMap ==="

kubectl -n kube-system get configmap cilium-envoy-config

echo
echo "=== Envoy Pods ==="

kubectl -n kube-system get pods \
    -l 'k8s-app in (cilium-envoy,cilium-envoy-rpi5)' \
    -o wide

echo
echo "=== Automated Deployment Validation ==="

python3 - <<'CHECK'
import json
import subprocess

def get(*args):
    return json.loads(
        subprocess.check_output(
            ["kubectl", *args, "-o", "json"],
            text=True
        )
    )

def require(condition, message):
    if not condition:
        raise SystemExit(f"FAIL: {message}")
    print(f"PASS: {message}")

namespace = "kube-system"
node = "rpi5"

expected_image = (
    "docker.io/apetutschnig/rpi-cilium-envoy@"
    "sha256:b1636171f71ccf083183a6ac4667519c691688de7c3d5f3b08b57a34903036b2"
)

nodes = get("get", "nodes")["items"]

node_map = {
    n["metadata"]["name"]: n
    for n in nodes
}

require(node in node_map, "Raspberry Pi node exists")

rpi = node_map[node]

require(
    rpi["status"]["nodeInfo"]["architecture"] == "arm64",
    "Raspberry Pi architecture is ARM64"
)

require(
    any(
        c["type"] == "Ready" and c["status"] == "True"
        for c in rpi["status"]["conditions"]
    ),
    "Raspberry Pi node is Ready"
)

daemonsets = {}

for name in ["cilium", "cilium-envoy", "cilium-envoy-rpi5"]:

    ds = get("-n", namespace, "get", "ds", name)

    daemonsets[name] = ds

    status = ds["status"]

    desired = status["desiredNumberScheduled"]
    ready = status.get("numberReady", 0)
    available = status.get("numberAvailable", 0)
    missed = status.get("numberMisscheduled", 0)

    print(f"\n=== {name} ===")
    print(f"Desired: {desired}")
    print(f"Ready: {ready}")
    print(f"Available: {available}")
    print(f"Misscheduled: {missed}")

    require(
        desired > 0 and ready == desired,
        f"{name} readiness"
    )

    require(
        available == desired,
        f"{name} availability"
    )

    require(
        missed == 0,
        f"{name} scheduling"
    )

official = daemonsets["cilium-envoy"]
custom = daemonsets["cilium-envoy-rpi5"]

official_spec = official["spec"]["template"]["spec"]
custom_spec = custom["spec"]["template"]["spec"]

print("\n=== Scheduling Policy ===")

require(
    official_spec["nodeSelector"].get(
        "kubernetes.io/arch"
    ) == "amd64",
    "Official Envoy restricted to AMD64"
)

require(
    official["spec"]["updateStrategy"]["type"] == "OnDelete",
    "Official Envoy update strategy"
)

require(
    custom_spec["nodeSelector"].get(
        "kubernetes.io/arch"
    ) == "arm64",
    "Custom Envoy restricted to ARM64"
)

require(
    custom_spec["nodeSelector"].get(
        "kubernetes.io/hostname"
    ) == node,
    "Custom Envoy restricted to rpi5"
)

require(
    custom["status"]["desiredNumberScheduled"] == 1,
    "Exactly one Raspberry Pi Envoy instance"
)

require(
    custom["spec"]["updateStrategy"]["type"] == "RollingUpdate",
    "Raspberry Pi Envoy update strategy"
)

print("\n=== Image and Runtime Configuration ===")

require(
    custom_spec["containers"][0]["image"] == expected_image,
    "Pinned third-party Envoy image digest"
)

require(
    custom_spec["serviceAccountName"] == "cilium-envoy",
    "Shared Envoy ServiceAccount"
)

require(
    custom_spec.get("hostNetwork") is True,
    "Host networking enabled"
)

require(
    any(
        v.get("configMap", {}).get("name")
        == "cilium-envoy-config"
        for v in custom_spec["volumes"]
    ),
    "Shared Envoy ConfigMap"
)

print("\n=== Running Envoy Pod Validation ===")

pods = get(
    "-n", namespace,
    "get", "pods",
    "-l", "k8s-app in (cilium-envoy,cilium-envoy-rpi5)"
)["items"]

active = [
    p for p in pods
    if not p["metadata"].get("deletionTimestamp")
]

require(
    len(active) == (
        official["status"]["desiredNumberScheduled"] + 1
    ),
    "Expected Envoy Pod count"
)

seen = set()

for pod in active:

    name = pod["metadata"]["name"]
    hostname = pod["spec"]["nodeName"]
    app = pod["metadata"]["labels"]["k8s-app"]

    statuses = pod["status"].get("containerStatuses", [])

    print(f"\nPod: {name}")
    print(f"Node: {hostname}")
    print(f"Restarts: {sum(s['restartCount'] for s in statuses)}")

    require(
        hostname not in seen,
        f"No duplicate Envoy on {hostname}"
    )

    seen.add(hostname)

    require(
        pod["status"]["phase"] == "Running"
        and bool(statuses)
        and all(s["ready"] for s in statuses),
        f"{name} is Running and Ready"
    )

    if hostname == node:

        require(
            app == "cilium-envoy-rpi5",
            "Raspberry Pi uses custom Envoy"
        )

        require(
            pod["spec"]["containers"][0]["image"]
            == expected_image,
            "Raspberry Pi Pod image digest"
        )

        require(
            any(
                owner.get("uid") == custom["metadata"]["uid"]
                and owner.get("controller") is True
                for owner in pod["metadata"].get(
                    "ownerReferences", []
                )
            ),
            "Raspberry Pi Pod ownership"
        )

    else:

        require(
            app == "cilium-envoy",
            f"Official Envoy on {hostname}"
        )

        require(
            node_map[hostname]["status"]["nodeInfo"][
                "architecture"
            ] == "amd64",
            f"AMD64 architecture on {hostname}"
        )

require(node in seen, "Raspberry Pi Envoy Pod exists")

print("\n=== Deployment Summary ===")

print("Cluster nodes:", len(nodes))
print("Envoy Pods:", len(active))
print("Official Envoy:", len(active) - 1)
print("Raspberry Pi Envoy: 1")
print("Deployment verification: PASS")
CHECK

echo
echo "=== Raspberry Pi Cilium Agent Health ==="

agent=$(kubectl -n kube-system get pods \
    -l k8s-app=cilium \
    --field-selector spec.nodeName=rpi5 \
    -o jsonpath='{.items[0].metadata.name}')

test -n "$agent"

echo "Agent Pod: $agent"

kubectl -n kube-system exec "$agent" \
    -c cilium-agent -- \
    cilium-dbg status

echo
echo "========== FINAL SUMMARY =========="
echo "DaemonSet verification: PASS"
echo "Scheduling isolation: PASS"
echo "Envoy Pod readiness: PASS"
echo "Configured image digest: PASS"
echo "Cilium status command: PASS"
echo "Cluster modification: NOT EXECUTED"
