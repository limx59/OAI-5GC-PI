import json
from pathlib import Path

source = Path("cilium-envoy.json")
output = Path("cilium-envoy-rpi5.json")

ds = json.loads(source.read_text())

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

assert len(containers) == 1
assert containers[0]["name"] == "cilium-envoy"

containers[0]["image"] = image
containers[0]["imagePullPolicy"] = "IfNotPresent"

spec["updateStrategy"] = {
    "type": "RollingUpdate",
    "rollingUpdate": {
        "maxUnavailable": 1,
        "maxSurge": 0
    }
}

output.write_text(json.dumps(ds, indent=2) + "\n")

print("=== Generated DaemonSet ===")
print("File:", output)
print("Name:", name)
print("Image:", image)
print("Node Selector:", pod["nodeSelector"])
print("Service Account:", pod["serviceAccountName"])
print("Command:", containers[0]["command"])
print("Host Network:", pod["hostNetwork"])
