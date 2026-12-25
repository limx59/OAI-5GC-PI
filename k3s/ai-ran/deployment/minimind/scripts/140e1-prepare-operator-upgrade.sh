#!/usr/bin/env bash

set -euo pipefail
umask 077

cd "$(git rev-parse --show-toplevel)"

test "$(git branch --show-current)" = k3s
test "$(kubectl config current-context)" = default

base="$PWD/k3s/ai-ran/deployment/minimind"
state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"

candidate="$state/inference140c3_ocYdqLsz"
migration="$state/inference140c3b_nMHxmxPH"

image="docker.io/limx59/oai-ai-minimind-public:operator-v2@sha256:5c34f2c66e8481c3b9782bd87efaf3a419f48c8ad451c04fa6970afeb885aa9a"

run=$(mktemp -d "$state/operator140e1_XXXXXXXX")

echo "Run directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

{
    printf '\n========== Previous Migration Evidence ==========\n'

    test "$(cat "$migration/exit.code")" = 0

    (
        cd "$migration"
        sha256sum --strict -c SHA256SUMS
    )

    sha256sum --strict -c "$candidate/original.SHA256SUMS"

    printf '\n========== Current Operator Baseline ==========\n'

    kubectl --context default \
        -n minimind get deployment minimind-operator \
        -o json > "$run/operator-before.json"

    kubectl --context default \
        -n minimind get minimind full1280 \
        -o json > "$run/minimind-before.json"

    kubectl --context default \
        -n minimind get job minimind-model-init \
        -o json > "$run/model-job-before.json"

    kubectl --context default \
        -n minimind get pvc minimind-model-pvc \
        -o json > "$run/pvc-before.json"

    kubectl --context default \
        get pv minimind-model-pv \
        -o json > "$run/pv-before.json"

    printf '\n========== Convert Existing Deployment Source ==========\n'

    kubectl --context default create \
        --dry-run=client \
        -f "$base/base/operator-deployment.yaml" \
        -o json > "$run/operator-source.json"

    printf '\n========== Generate Operator V2 Deployment ==========\n'

    python3 -IBu - "$run" "$image" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
image = sys.argv[2]

def load(name):
    return json.loads((root / name).read_text())

before = load("operator-before.json")
obj = load("operator-source.json")
cr = load("minimind-before.json")
job = load("model-job-before.json")
pvc = load("pvc-before.json")
pv = load("pv-before.json")

assert before["status"]["readyReplicas"] == 1
assert cr["status"]["reason"] == "ModelJobComplete"
assert pvc["status"]["phase"] == "Bound"
assert pv["status"]["phase"] == "Bound"

assert any(
    c["type"] == "Complete" and c["status"] == "True"
    for c in job["status"]["conditions"]
)

assert not cr["spec"].get(
    "inference", {}
).get("enabled", False)

assert obj["kind"] == "Deployment"
assert obj["metadata"]["name"] == "minimind-operator"

obj.pop("status", None)

for key in (
    "creationTimestamp",
    "resourceVersion",
    "uid",
    "managedFields"
):
    obj["metadata"].pop(key, None)

spec = obj["spec"]
pod = spec["template"]["spec"]

container, = pod["containers"]

assert container["name"] == "operator"

assert pod["serviceAccountName"] == "minimind-operator"

assert pod["nodeSelector"]["kubernetes.io/arch"] == "amd64"

live_pod = before["spec"]["template"]["spec"]

assert live_pod["nodeSelector"]["kubernetes.io/hostname"] == "p16v-wsl"
assert live_pod["nodeSelector"]["kubernetes.io/arch"] == "amd64"

pod["nodeSelector"] = dict(live_pod["nodeSelector"])

assert pod["securityContext"]["runAsUser"] == 10001
assert pod["securityContext"]["runAsGroup"] == 10001

pod["securityContext"]["runAsUser"] = 2000
pod["securityContext"]["runAsGroup"] = 0

print("PASS | Live standalone node placement inherited")
print("PASS | Operator V2 numeric UID/GID configured")

assert spec["selector"] == before["spec"]["selector"]

container["image"] = image
container["imagePullPolicy"] = "IfNotPresent"

container["command"] = []
container["args"] = []

configmap_volumes = {
    volume["name"]
    for volume in pod.get("volumes", [])
    if "configMap" in volume
}

assert configmap_volumes

container["volumeMounts"] = [
    mount
    for mount in container.get("volumeMounts", [])
    if mount["name"] not in configmap_volumes
]

pod["volumes"] = [
    volume
    for volume in pod.get("volumes", [])
    if volume["name"] not in configmap_volumes
]

for mount in container["volumeMounts"]:
    path = mount["mountPath"]
    assert path != "/operator"
    assert not path.startswith("/operator/")

assert not container["volumeMounts"]
assert not pod["volumes"]

spec["strategy"] = {"type": "Recreate"}

assert "nvidia.com/gpu" not in container.get(
    "resources", {}
).get("limits", {})

assert "nvidia.com/gpu" not in container.get(
    "resources", {}
).get("requests", {})

assert pod.get("runtimeClassName") != "nvidia"

with (root / "operator-deployment.json").open("x") as f:
    json.dump(obj, f, indent=2)
    f.write("\n")

print("PASS | Existing Operator healthy")
print("PASS | Model Job complete")
print("PASS | Model storage bound")
print("PASS | Inference remains disabled")
print("PASS | Operator V2 image pinned")
print("PASS | Existing Deployment selector preserved")
print("PASS | ServiceAccount preserved")
print("PASS | Standalone node placement preserved")
print("PASS | Legacy ConfigMap mounts removed")
print("PASS | Image entrypoint enabled")
print("PASS | Recreate strategy")
print("PASS | No GPU allocation")
print("OPERATOR_V2_CANDIDATE_PASS")
PY

    printf '\n========== Operator Deployment Server Dry Run ==========\n'

    kubectl --context default apply \
        --server-side \
        --dry-run=server \
        --force-conflicts \
        --field-manager=minimind-operator-deployment \
        -f "$run/operator-deployment.json" \
        -o json > "$run/operator-dryrun.json"

    printf '\n========== Verify Proposed Deployment ==========\n'

    python3 -IBu - "$run" "$image" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
image = sys.argv[2]

before = json.loads(
    (root / "operator-before.json").read_text()
)

after = json.loads(
    (root / "operator-dryrun.json").read_text()
)

assert before["metadata"]["uid"] == after["metadata"]["uid"]

assert before["spec"]["selector"] == after["spec"]["selector"]

pod = after["spec"]["template"]["spec"]
container, = pod["containers"]

assert container["image"] == image

assert pod["nodeSelector"]["kubernetes.io/hostname"] == "p16v-wsl"
assert pod["nodeSelector"]["kubernetes.io/arch"] == "amd64"

assert pod["securityContext"]["runAsUser"] == 2000
assert pod["securityContext"]["runAsGroup"] == 0
assert pod["securityContext"]["runAsNonRoot"] is True

assert container["securityContext"]["readOnlyRootFilesystem"] is True
assert container["securityContext"]["allowPrivilegeEscalation"] is False
assert "ALL" in container["securityContext"]["capabilities"]["drop"]

assert not container.get("command")
assert not container.get("args")

assert not any(
    "configMap" in volume
    for volume in pod.get("volumes", [])
)

assert not any(
    mount["mountPath"] == "/operator"
    or mount["mountPath"].startswith("/operator/")
    for mount in container.get("volumeMounts", [])
)

assert after["spec"]["strategy"]["type"] == "Recreate"

print("PASS | Deployment UID preserved")
print("PASS | Independent Operator image selected")
print("PASS | Legacy ConfigMap dependency removed")
print("OPERATOR_V2_SERVER_DRYRUN_PASS")
PY

    printf '\n========== Prepare Upgrade Configuration Bundle ==========\n'

    cp "$candidate/minimind-crd.yaml" \
        "$run/minimind-crd.yaml"

    cp "$candidate/operator-rbac.yaml" \
        "$run/operator-rbac.yaml"

    cp "$candidate/minimind.yaml" \
        "$run/minimind.yaml"

    printf '\n========== Upgrade Candidate Checksums ==========\n'

    (
        cd "$run"

        sha256sum \
            minimind-crd.yaml \
            operator-rbac.yaml \
            minimind.yaml \
            operator-deployment.json > upgrade.SHA256SUMS

        sha256sum --strict -c upgrade.SHA256SUMS
    )

    printf '\n========== Verify Live Operator Preservation ==========\n'

    kubectl --context default \
        -n minimind get deployment minimind-operator \
        -o json > "$run/operator-after.json"

    python3 -IBu - "$run" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

before = json.loads(
    (root / "operator-before.json").read_text()
)

after = json.loads(
    (root / "operator-after.json").read_text()
)

assert before["metadata"]["uid"] == after["metadata"]["uid"]
assert before["spec"] == after["spec"]

print("PASS | Live Operator deployment unchanged")
PY

    kubectl --context default \
        -n minimind logs deployment/minimind-operator \
        -c operator --tail=5

    printf '\n========== Final Status ==========\n'

    echo "STEP 140e.1 OPERATOR V2 UPGRADE PREPARATION PASS"
    echo "Upgrade configuration prepared: YES"
    echo "Operator server dry run: PASS"
    echo "Inference enabled: NO"
    echo "Existing Operator restarted: NO"
    echo "Kubernetes resources modified: NO"
    echo "Images pulled: NO"
    echo "GPU requested: NO"
    echo "Model files modified: NO"
    echo "Host users created: NO"
    echo "T14p resources modified: NO"

} 2>&1 | tee "$run/prepare.log"

(
    cd "$run"

    sha256sum \
        *.json \
        *.yaml \
        prepare.log \
        upgrade.SHA256SUMS > SHA256SUMS

    sha256sum --strict -c SHA256SUMS
)
