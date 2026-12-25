#!/usr/bin/env bash

set -euo pipefail
umask 077

cd "$(git rev-parse --show-toplevel)"

test "$(git branch --show-current)" = k3s

base="$PWD/k3s/ai-ran/deployment/minimind"
state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"
prev="$state/${1:?Previous preparation directory required}"
target="$base/base/inference"

test "$(cat "$prev/exit.code")" = 0

git check-ignore -q "$state/prepare.log"

run=$(mktemp -d "$state/inference140c1_XXXXXXXX")

echo "Run directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

set -o noclobber

{
    printf '\n========== Previous Preparation Evidence ==========\n'

    (
        cd "$prev"
        sha256sum --strict -c SHA256SUMS
    )

    sha256sum --strict -c "$prev/source.SHA256SUMS"

    printf '\n========== Existing Operator Source ==========\n'

    sha256sum \
        "$base/scripts/minimind_operator.py" \
        "$base/base/model/job.json" \
        "$base/base/minimind-crd.yaml" \
        "$base/base/operator-rbac.yaml" \
        "$base/base/operator-deployment.yaml" |
        tee "$run/operator-before.SHA256SUMS"

    printf '\n========== Kubernetes Baseline ==========\n'

    test "$(kubectl config current-context)" = default

    test "$(kubectl --context default \
        -n minimind get minimind full1280 \
        -o jsonpath='{.status.reason}')" = ModelJobComplete

    printf '\n========== Convert Inference Templates ==========\n'

    for kind in deployment service; do
        test ! -e "$target/$kind.json"
        test ! -L "$target/$kind.json"

        kubectl --context default create \
            --dry-run=client \
            -f "$target/$kind.yaml" \
            -o json > "$run/$kind.raw.json"
    done

    printf '\n========== Validate Inference Template Security ==========\n'

    python3 -IBu - "$run" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

deployment = json.loads(
    (root / "deployment.raw.json").read_text()
)

service = json.loads(
    (root / "service.raw.json").read_text()
)

for obj, kind in [
    (deployment, "Deployment"),
    (service, "Service")
]:
    assert obj["kind"] == kind
    assert obj["metadata"]["name"] == "minimind-inference"
    assert obj["metadata"]["namespace"] == "minimind"

    obj.pop("status", None)

    for key in (
        "creationTimestamp",
        "resourceVersion",
        "uid",
        "managedFields"
    ):
        obj["metadata"].pop(key, None)

spec = deployment["spec"]
pod = spec["template"]["spec"]
container, = pod["containers"]

assert spec["replicas"] == 1
assert spec["strategy"]["type"] == "Recreate"

assert pod["runtimeClassName"] == "nvidia"
assert pod["automountServiceAccountToken"] is False
assert pod["nodeSelector"]["kubernetes.io/hostname"] == "p16v-wsl"
assert pod["nodeSelector"]["GPU-Node"] == "true"

assert pod["securityContext"]["runAsUser"] == 2000
assert pod["securityContext"]["runAsNonRoot"] is True

assert container["image"].endswith(
    "@sha256:9980c6827ddce39e8963c3471b4519478849a2426d4aaa073ae1b211defdb28b"
)

assert container["imagePullPolicy"] == "IfNotPresent"

assert container["resources"]["limits"]["nvidia.com/gpu"] == "1"
assert container["resources"]["requests"]["nvidia.com/gpu"] == "1"

assert container["securityContext"]["privileged"] is False
assert container["securityContext"]["allowPrivilegeEscalation"] is False
assert "ALL" in container["securityContext"]["capabilities"]["drop"]

mounts = {
    m["name"]: m
    for m in container["volumeMounts"]
}

assert mounts["model-storage"]["mountPath"] == "/model"
assert mounts["model-storage"]["readOnly"] is True

volumes = {
    v["name"]: v
    for v in pod["volumes"]
}

claim = volumes["model-storage"]["persistentVolumeClaim"]

assert claim["claimName"] == "minimind-model-pvc"
assert claim["readOnly"] is True

assert volumes["shared-memory"]["emptyDir"]["medium"] == "Memory"

env = {
    item["name"]: item
    for item in container["env"]
}

assert "value" not in env["VLLM_API_KEY"]

assert env["VLLM_API_KEY"]["valueFrom"]["secretKeyRef"] == {
    "name": "minimind-inference-auth",
    "key": "VLLM_API_KEY"
}

assert service["spec"]["type"] == "ClusterIP"
assert service["spec"]["ports"][0]["port"] == 8000

assert service["spec"]["selector"] == \
    spec["selector"]["matchLabels"]

for obj, name in [
    (deployment, "deployment.json"),
    (service, "service.json")
]:
    with (root / name).open("x") as f:
        json.dump(obj, f, indent=2)
        f.write("\n")

print("PASS | Pinned inference image")
print("PASS | Standalone node placement")
print("PASS | Single GPU allocation")
print("PASS | Recreate deployment strategy")
print("PASS | Read-only model storage")
print("PASS | Non-root container execution")
print("PASS | API key Secret reference")
print("PASS | ClusterIP service")
print("PASS | Deployment and Service selector consistency")
print("INFERENCE_TEMPLATE_VALIDATION_PASS")
PY

    printf '\n========== Server Dry Run ==========\n'

    kubectl --context default create \
        --dry-run=server \
        -f "$run/deployment.json" \
        -f "$run/service.json" \
        -o name

    printf '\n========== Save Operator Templates ==========\n'

    cp -n "$run/deployment.json" "$target/deployment.json"
    cp -n "$run/service.json" "$target/service.json"

    cmp "$run/deployment.json" "$target/deployment.json"
    cmp "$run/service.json" "$target/service.json"

    sha256sum \
        "$target/deployment.json" \
        "$target/service.json" |
        tee "$run/source.SHA256SUMS"

    printf '\n========== Existing Operator Preservation ==========\n'

    sha256sum --strict -c "$run/operator-before.SHA256SUMS"

    sha256sum --strict -c "$prev/source.SHA256SUMS"

    printf '\n========== Final Status ==========\n'

    echo "STEP 140c.1 INFERENCE OPERATOR TEMPLATE PREPARATION PASS"
    echo "Inference JSON templates created: 2"
    echo "Existing Operator source modified: NO"
    echo "Existing Model resources modified: NO"
    echo "Kubernetes resources created: NO"
    echo "API credentials created: NO"
    echo "Images pulled: NO"
    echo "GPU requested: NO"
    echo "Host users created: NO"
    echo "T14p resources modified: NO"

} 2>&1 | tee "$run/prepare.log"

(
    cd "$run"

    sha256sum \
        prepare.log \
        deployment.json \
        service.json \
        operator-before.SHA256SUMS \
        source.SHA256SUMS > SHA256SUMS

    sha256sum --strict -c SHA256SUMS
)
