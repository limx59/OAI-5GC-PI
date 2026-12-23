# Raspberry Pi 5 · Cilium Envoy deployment record

**Historical command archive · 12 December 2026**  
The date comes from the backup directory name. The user supplied the Bash histories and a later Pod listing. Commands below preserve the recorded arguments, guard conditions and order. Line wrapping and indentation have been restored. The initial terminal clear was omitted.

> **Do not replay the write commands on the running cluster.** This record contains a live JSON patch and a one-time create. The UID, generation, directory and Pod name belong to the original installation. The Python block alone works on local files and overwrites its output in the current directory.

## Deployment at a glance

| Item | Recorded value |
| --- | --- |
| Management host | `t480s-wsl` · `192.0.2.6` |
| Target | `rpi5` · `192.0.2.1` · Linux ARM64 |
| Working directory on the management host | `~/oai-k3s-backup/cilium-envoy-20261212-215526` |
| Input | `cilium-envoy.json`, a pre-change export of the upstream DaemonSet |
| Generated files | `cilium-envoy-rpi5.json` and `envoy-amd64-patch.json` |
| Namespace | `kube-system` |
| Later Pod listing | Five Envoy Pods owned by `cilium-envoy` and one owned by `cilium-envoy-rpi5` |
| Pi agent | `quay.io/cilium/cilium:v1.20.5` |
| Pi proxy | `apetutschnig/rpi-cilium-envoy` · tag checked earlier `1.39.6` · deployed by digest |

The Pi downloaded the proxy image. The server built the Pi DaemonSet from the saved upstream object **before** narrowing the upstream selector to AMD64. Kubernetes managed the Pi Pod through its dedicated DaemonSet. The recorded change used direct `kubectl patch` and `kubectl create` calls. This history contains no Helm upgrade for the change.

| Setting | Upstream Envoy | Pi Envoy |
| --- | --- | --- |
| DaemonSet | `cilium-envoy` | `cilium-envoy-rpi5` |
| Node selection | Added `kubernetes.io/arch=amd64` | Required Linux, ARM64 and hostname `rpi5` |
| Update strategy | `OnDelete` | `RollingUpdate`, unavailable 1, surge 0 |
| Pod label used by the checks | `k8s-app=cilium-envoy` | `k8s-app=cilium-envoy-rpi5` |

## 1. Image preparation on the Pi

Raspberry Pi history 1642–1657. Earlier records show that the image was also tested separately. The pull and inspection used the following digest.

```bash
image="docker.io/apetutschnig/rpi-cilium-envoy@sha256:b1636171f71ccf083183a6ac4667519c691688de7c3d5f3b08b57a34903036b2"
echo '=== Pull Raspberry Pi Envoy into K3s ==='
sudo k3s crictl pull "$image"
echo '=== Verify K3s Images ==='
sudo k3s crictl images | grep -E 'IMAGE|cilium|envoy'
echo '=== Verify Image Digest ==='
sudo k3s crictl inspecti "$image" | python3 -c '
import json,sys
data=json.load(sys.stdin)
status=data["status"]
print("Image ID:",status.get("id"))
print("Repo Digests:",status.get("repoDigests"))
print("Size:",status.get("size"))
'
echo '=== Disk Space ==='
df -h /
```

## 2. Manifest generation on the K3s server

Server history 1136–1219. The earlier backup commands named four files in the timestamped directory, including `cilium-envoy.json`, `cilium-envoy.yaml`, `cilium-envoy-config.yaml` and `envoy-pods-before.txt`. Their contents were not supplied. The Python generator reads only the JSON export. For offline inspection, use a scratch directory containing a copy of that export. The separate Python file is the body of this here-document.

```bash
cd ~/oai-k3s-backup/cilium-envoy-20261212-215526
python3 <<'PY'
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
PY

echo '=== Server-side Dry Run ==='
sudo k3s kubectl create --dry-run=server -f cilium-envoy-rpi5.json
echo '=== Generated File ==='
ls -lh cilium-envoy-rpi5.json
```

The generator replaces the object's metadata, Pod labels, selector, node selector, image, pull policy and update strategy. It removes status. The source supplies other fields, including service account, command, networking, volumes, mounts, security settings and any existing affinity. The new top-level metadata does not retain Helm ownership annotations. The generator does not modify the ConfigMap.

## 3. Scheduling change on the K3s server

Server history 1220–1247. **Historical cluster write.** The two JSON Patch tests guard the original UID and generation. A new or updated DaemonSet can fail those tests. Preserve the checks in this archive. The path token `~1` encodes the slash in `kubernetes.io/arch`.

```bash
(
  set -eu
  cd ~/oai-k3s-backup/cilium-envoy-20261212-215526
  cat > envoy-amd64-patch.json <<'EOF'
[
  {
    "op": "test",
    "path": "/metadata/uid",
    "value": "b2d68ac8-2087-42c3-91a5-2c4cf1aa9da3"
  },
  {
    "op": "test",
    "path": "/metadata/generation",
    "value": 2
  },
  {
    "op": "replace",
    "path": "/spec/updateStrategy",
    "value": {
      "type": "OnDelete"
    }
  },
  {
    "op": "add",
    "path": "/spec/template/spec/nodeSelector/kubernetes.io~1arch",
    "value": "amd64"
  }
]
EOF
  echo '=== Validate Patch ==='
  sudo k3s kubectl -n kube-system patch ds cilium-envoy \
    --type=json --patch-file=envoy-amd64-patch.json --dry-run=server
  echo '=== Apply AMD64 Scheduling Policy ==='
  sudo k3s kubectl -n kube-system patch ds cilium-envoy \
    --type=json --patch-file=envoy-amd64-patch.json
  sleep 10
  echo '=== Updated DaemonSet ==='
  sudo k3s kubectl -n kube-system get ds cilium-envoy
  echo '=== Update Strategy ==='
  sudo k3s kubectl -n kube-system get ds cilium-envoy \
    -o jsonpath='{.spec.updateStrategy}'
  echo
  echo '=== Current Envoy Pods ==='
  sudo k3s kubectl -n kube-system get pods \
    -l k8s-app=cilium-envoy \
    -o custom-columns="NAME:.metadata.name,NODE:.spec.nodeName,UID:.metadata.uid,RESTARTS:.status.containerStatuses[0].restartCount" \
    | tee envoy-pods-after.txt
  echo '=== Compare AMD64 Pods ==='
  diff -u \
    <(grep -v rpi5 envoy-pods-before.txt | sort) \
    <(grep -v rpi5 envoy-pods-after.txt | sort) || true
  echo '=== Raspberry Pi Pods ==='
  sudo k3s kubectl -n kube-system get pods \
    --field-selector spec.nodeName=rpi5 -o wide
  echo '=== Cluster Nodes ==='
  sudo k3s kubectl get nodes
)
```

## 4. Creation and checks on the K3s server

Server history 1248. **Historical cluster write.** The manifest set `metadata.namespace` to `kube-system`. The command created the DaemonSet. The controller then managed the Pi Pod. The named agent Pod `cilium-pqffm` belonged to that installation.

```bash
(
  set -eu
  cd ~/oai-k3s-backup/cilium-envoy-20261212-215526
  echo '=== Deploy Raspberry Pi Envoy ==='
  sudo k3s kubectl create -f cilium-envoy-rpi5.json
  echo '=== Wait for Raspberry Pi Envoy ==='
  sudo k3s kubectl -n kube-system \
    rollout status daemonset/cilium-envoy-rpi5 --timeout=180s || true
  echo '=== Envoy DaemonSets ==='
  sudo k3s kubectl -n kube-system get ds \
    cilium-envoy cilium-envoy-rpi5
  echo '=== Raspberry Pi System Pods ==='
  sudo k3s kubectl -n kube-system get pods \
    --field-selector spec.nodeName=rpi5 -o wide
  echo '=== Raspberry Pi Envoy Logs ==='
  sudo k3s kubectl -n kube-system logs \
    -l k8s-app=cilium-envoy-rpi5 --tail=30 || true
  echo '=== Raspberry Pi Cilium Status ==='
  sudo k3s kubectl -n kube-system exec \
    cilium-pqffm -c cilium-agent -- cilium-dbg status
  echo '=== Cluster Nodes ==='
  sudo k3s kubectl get nodes -L kubernetes.io/arch
)
```

## 5. What the evidence establishes

The later listing shows `cilium-envoy-rpi5-xcsx2` on `rpi5`, owned by `cilium-envoy-rpi5`. Its image and image ID both match the pinned third-party digest above. The other five Envoy Pods reported the upstream image. The listing omitted readiness. The original rollout and log commands allowed errors through `|| true`, so the history alone cannot establish a successful rollout or a clean log.

For a fresh check, this separate read-only command reports current DaemonSet counts and node selectors on the server.

```bash
sudo k3s kubectl -n kube-system get ds cilium-envoy cilium-envoy-rpi5 \
  -o custom-columns='NAME:.metadata.name,DESIRED:.status.desiredNumberScheduled,READY:.status.numberReady,AVAILABLE:.status.numberAvailable,MISSCHEDULED:.status.numberMisscheduled,STRATEGY:.spec.updateStrategy.type,NODE_SELECTOR:.spec.template.spec.nodeSelector'
```

For the recorded six-node topology, expect five upstream and one Pi instance, all ready and available, with zero misscheduled. Check the current cluster inventory before applying those counts elsewhere.

## 6. Upgrade considerations

- The upstream architecture rule excludes **all** non-AMD64 nodes. The Pi rule admits only the specific ARM64 host named `rpi5`. A second ARM64 node needs an explicit placement decision.
- The generator replaces `nodeSelector` but retains any original affinity. Review both when using another source export. [Kubernetes node selection](https://kubernetes.io/docs/concepts/scheduling-eviction/assign-pod-node/)
- With `OnDelete`, a template change does not automatically roll all matching upstream Pods. Check actual images after upgrades. [Kubernetes DaemonSet updates](https://kubernetes.io/docs/tasks/manage-daemon/update-daemon-set/)
- For future changes, review the rendered Helm configuration and maintain the Pi manifest under version control. Verify that the two placement rules stay disjoint and that the Pi proxy remains compatible with the agent. The original history only documents the direct intervention.

---

### Documentation Address Sanitization

Personal infrastructure addresses in the historical examples
have been replaced with documentation-only IPv4 addresses.

- `192.0.2.0/24` represents an example private overlay network.
- `198.51.100.0/24` represents an example local network.
- `developer` represents a generic local user account.
- `example.com` represents a documentation-only email domain.

These example addresses must not be used as actual deployment
parameters. Substitute the appropriate locally managed addresses
when reproducing the documented procedures.

Kubernetes Pod CIDRs, Service CIDRs, cluster DNS references
and functional deployment settings are preserved.
