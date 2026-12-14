#!/usr/bin/env python3
"""
Generate a Raspberry Pi 5 Cilium Envoy DaemonSet.

Reference deployment:
    K3s v1.36.7+k3s1
    Cilium 1.20.5
    Envoy 1.39.6
    Raspberry Pi 5 ARM64

Original deployment date:
    2026-12-12

Usage:
    python3 generate-cilium-envoy-rpi5.py

Input:
    cilium-envoy.json

Output:
    cilium-envoy-rpi5.json

This script generates a manifest locally.
It does not modify the Kubernetes cluster.
"""

import json
from pathlib import Path

source = Path("cilium-envoy.json")
output = Path("cilium-envoy-rpi5.json")

if not source.is_file():
    raise SystemExit("ERROR: Missing cilium-envoy.json")

if output.exists() or output.is_symlink():
    raise SystemExit("ERROR: Output already exists.")

ds = json.loads(source.read_text(encoding="utf-8"))

if ds.get("kind") != "DaemonSet":
    raise SystemExit("ERROR: Expected a DaemonSet.")

if ds["metadata"]["name"] != "cilium-envoy":
    raise SystemExit("ERROR: Unexpected DaemonSet name.")

name = "cilium-envoy-rpi5"

image = (
    "docker.io/apetutschnig/rpi-cilium-envoy@"
    "sha256:b1636171f71ccf083183a6ac4667519c691688de7c3d5f3b08b57a34903036b2"
)

ds.pop("status", None)

ds["metadata"] = {
    "name": name,
    "namespace": "kube-system",
    "labels": {
        "app.kubernetes.io/name": name,
        "app.kubernetes.io/part-of": "cilium",
        "k8s-app": name
    }
}

spec = ds["spec"]
template = spec["template"]
pod = template["spec"]

spec["selector"] = {
    "matchLabels": {
        "k8s-app": name
    }
}

template["metadata"]["labels"] = {
    "app.kubernetes.io/name": name,
    "app.kubernetes.io/part-of": "cilium",
    "k8s-app": name,
    "name": name
}

pod["nodeSelector"] = {
    "kubernetes.io/os": "linux",
    "kubernetes.io/arch": "arm64",
    "kubernetes.io/hostname": "rpi5"
}

containers = pod["containers"]

if len(containers) != 1:
    raise SystemExit("ERROR: Unexpected container count.")

if containers[0]["name"] != "cilium-envoy":
    raise SystemExit("ERROR: Unexpected container name.")

containers[0]["image"] = image
containers[0]["imagePullPolicy"] = "IfNotPresent"

spec["updateStrategy"] = {
    "type": "RollingUpdate",
    "rollingUpdate": {
        "maxUnavailable": 1,
        "maxSurge": 0
    }
}

with output.open("x", encoding="utf-8") as stream:
    stream.write(json.dumps(ds, indent=2) + "\n")

print("=== Generated DaemonSet ===")
print("File:", output)
print("Name:", name)
print("Image:", image)
print("Node Selector:", pod["nodeSelector"])
print("Service Account:", pod["serviceAccountName"])
print("Command:", containers[0]["command"])
print("Host Network:", pod["hostNetwork"])
print("Update Strategy:", spec["updateStrategy"])
print("Manifest generation: PASS")
