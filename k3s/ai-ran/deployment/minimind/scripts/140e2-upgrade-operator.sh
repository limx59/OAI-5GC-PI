#!/usr/bin/env bash

set -euo pipefail
umask 077

cd "$(git rev-parse --show-toplevel)"

test "$(hostname)" = raspberrypi
test "$(git branch --show-current)" = k3s
test "$(kubectl config current-context)" = default

state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"
prev="$state/${1:?Upgrade preparation directory required}"

test "$(cat "$prev/exit.code")" = 0

run=$(mktemp -d "$state/operator140e2_XXXXXXXX")

echo "Run directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

k() {
    kubectl --context default "$@"
}

{
    printf '\n========== Previous Upgrade Evidence ==========\n'

    (
        cd "$prev"
        sha256sum --strict -c SHA256SUMS
    )

    printf '\n========== Kubernetes API Readiness ==========\n'

    k --request-timeout=20s get --raw=/readyz
    printf '\n'

    printf '\n========== Capture Live Resource Baseline ==========\n'

    k -n minimind get deployment minimind-operator \
        -o json > "$run/operator-before.json"

    k -n minimind get minimind full1280 \
        -o json > "$run/minimind-before.json"

    k -n minimind get job minimind-model-init \
        -o json > "$run/job-before.json"

    k -n minimind get pvc minimind-model-pvc \
        -o json > "$run/pvc-before.json"

    k get pv minimind-model-pv \
        -o json > "$run/pv-before.json"

    k get crd miniminds.ai-ran.example.org \
        -o json > "$run/crd-before.json"

    k -n minimind get role minimind-operator \
        -o json > "$run/role-before.json"

    printf '\n========== Refresh Replacement Configuration ==========\n'

    python3 -IBu - "$prev" "$run" <<'PY'
import copy
import json
import sys
from pathlib import Path

previous = Path(sys.argv[1])
root = Path(sys.argv[2])

def load(path):
    return json.loads(path.read_text())

before = load(root / "operator-before.json")
baseline = load(previous / "operator-before.json")
desired = load(previous / "operator-replace.json")

assert before["metadata"]["uid"] == baseline["metadata"]["uid"]
assert before["spec"] == baseline["spec"]
assert before["status"]["readyReplicas"] == 1

cr = load(root / "minimind-before.json")
job = load(root / "job-before.json")
pvc = load(root / "pvc-before.json")
pv = load(root / "pv-before.json")

assert cr["status"]["reason"] == "ModelJobComplete"
assert not cr["spec"].get("inference", {}).get("enabled", False)

assert any(
    c["type"] == "Complete" and c["status"] == "True"
    for c in job["status"]["conditions"]
)

assert pvc["status"]["phase"] == "Bound"
assert pv["status"]["phase"] == "Bound"

replacement = copy.deepcopy(before)
replacement.pop("status", None)
replacement["metadata"].pop("managedFields", None)
replacement["spec"] = desired["spec"]

with (root / "operator-replace.json").open("x") as f:
    json.dump(replacement, f, indent=2)
    f.write("\n")

rollback = copy.deepcopy(before)
rollback.pop("status", None)
rollback["metadata"].pop("managedFields", None)

with (root / "operator-v1-rollback.json").open("x") as f:
    json.dump(rollback, f, indent=2)
    f.write("\n")

print("PASS | Live Operator configuration unchanged")
print("PASS | Latest ResourceVersion captured")
print("PASS | Model Job complete")
print("PASS | Persistent storage bound")
print("PASS | Inference remains disabled")
print("PASS | V1 rollback configuration saved")
PY

    printf '\n========== Final CRD Server Dry Run ==========\n'

    k apply \
        --server-side \
        --dry-run=server \
        --force-conflicts \
        --field-manager=minimind-operator-deployment \
        -f "$prev/minimind-crd.yaml" \
        -o name

    printf '\n========== Final RBAC Server Dry Run ==========\n'

    k apply \
        --server-side \
        --dry-run=server \
        --force-conflicts \
        --field-manager=minimind-operator-deployment \
        -f "$prev/operator-rbac.yaml" \
        -o name

    printf '\n========== Final Operator Replace Dry Run ==========\n'

    k replace \
        --dry-run=server \
        --field-manager=minimind-operator-deployment \
        -f "$run/operator-replace.json" \
        -o json > "$run/operator-dryrun.json"

    python3 -IBu - "$run" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

desired = json.loads(
    (root / "operator-replace.json").read_text()
)

actual = json.loads(
    (root / "operator-dryrun.json").read_text()
)

assert actual["metadata"]["uid"] == desired["metadata"]["uid"]
assert actual["spec"] == desired["spec"]

pod = actual["spec"]["template"]["spec"]
container, = pod["containers"]

assert not pod.get("volumes")
assert not container.get("volumeMounts")
assert not container.get("command")
assert not container.get("args")

assert pod["securityContext"]["runAsUser"] == 2000
assert pod["securityContext"]["runAsGroup"] == 0

print("FINAL_OPERATOR_DRYRUN_PASS")
PY

    printf '\n========== Apply MiniMind CRD ==========\n'

    k apply \
        --server-side \
        --force-conflicts \
        --field-manager=minimind-operator-deployment \
        -f "$prev/minimind-crd.yaml"

    k wait \
        --for=condition=Established \
        crd/miniminds.ai-ran.example.org \
        --timeout=60s

    printf '\n========== Apply Operator RBAC ==========\n'

    k apply \
        --server-side \
        --force-conflicts \
        --field-manager=minimind-operator-deployment \
        -f "$prev/operator-rbac.yaml"

    printf '\n========== Verify Operator Permissions ==========\n'

    sa="system:serviceaccount:minimind:minimind-operator"

    for resource in deployments.apps services; do
        test "$(k auth can-i create "$resource" \
            -n minimind --as="$sa")" = yes

        test "$(k auth can-i get \
            "$resource/minimind-inference" \
            -n minimind --as="$sa")" = yes

        echo "PASS | Operator permissions: $resource"
    done

    printf '\n========== Validate Disabled Inference Configuration ==========\n'

    k apply \
        --server-side \
        --dry-run=server \
        --field-manager=minimind-operator-deployment \
        -f "$prev/minimind.yaml" \
        -o json > "$run/minimind-dryrun.json"

    python3 -IBu - "$run/minimind-dryrun.json" <<'PY'
import json
import sys
from pathlib import Path

obj = json.loads(Path(sys.argv[1]).read_text())

assert obj["spec"]["inference"]["enabled"] is False

print("PASS | Inference disabled")
PY

    k apply \
        --server-side \
        --field-manager=minimind-operator-deployment \
        -f "$prev/minimind.yaml"

    printf '\n========== Refresh Deployment ResourceVersion ==========\n'

    k -n minimind get deployment minimind-operator \
        -o json > "$run/operator-current.json"

    python3 -IBu - "$run" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

def load(name):
    return json.loads((root / name).read_text())

before = load("operator-before.json")
current = load("operator-current.json")
desired = load("operator-replace.json")

assert current["metadata"]["uid"] == before["metadata"]["uid"]
assert current["spec"] == before["spec"]

desired["metadata"]["resourceVersion"] = \
    current["metadata"]["resourceVersion"]

with (root / "operator-final.json").open("x") as f:
    json.dump(desired, f, indent=2)
    f.write("\n")

print("PASS | Latest ResourceVersion verified")
PY

    printf '\n========== Upgrade Operator V2 Online ==========\n'

    date -Is

    k replace \
        --field-manager=minimind-operator-deployment \
        -f "$run/operator-final.json"

    printf '\n========== Wait For Operator Rollout ==========\n'

    k -n minimind rollout status \
        deployment/minimind-operator \
        --timeout=300s

    printf '\n========== Operator V2 Runtime Status ==========\n'

    k -n minimind get deployment,pod,job,pvc -o wide

    printf '\n========== Observe Reconciliation ==========\n'

    sleep 35

    k -n minimind logs deployment/minimind-operator \
        -c operator --tail=30 --timestamps |
        tee "$run/operator-runtime.log"

    printf '\n========== Capture Post-Upgrade Resources ==========\n'

    k -n minimind get deployment minimind-operator \
        -o json > "$run/operator-after.json"

    k -n minimind get minimind full1280 \
        -o json > "$run/minimind-after.json"

    k -n minimind get job minimind-model-init \
        -o json > "$run/job-after.json"

    k -n minimind get pvc minimind-model-pvc \
        -o json > "$run/pvc-after.json"

    k get pv minimind-model-pv \
        -o json > "$run/pv-after.json"

    printf '\n========== Verify Resource Preservation ==========\n'

    python3 -IBu - "$run" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

def load(name):
    return json.loads((root / name).read_text())

for resource in ("operator", "minimind", "job", "pvc", "pv"):
    before = load(f"{resource}-before.json")
    after = load(f"{resource}-after.json")

    assert before["metadata"]["uid"] == after["metadata"]["uid"], resource

    print("PASS | Resource UID preserved:", resource)

operator = load("operator-after.json")
desired = load("operator-final.json")
cr = load("minimind-after.json")

assert operator["spec"] == desired["spec"]
assert operator["status"]["readyReplicas"] == 1

assert operator["status"]["observedGeneration"] == \
    operator["metadata"]["generation"]

assert cr["spec"]["inference"]["enabled"] is False
assert cr["status"]["reason"] == "ModelJobComplete"

assert load("pvc-after.json")["status"]["phase"] == "Bound"
assert load("pv-after.json")["status"]["phase"] == "Bound"

assert any(
    c["type"] == "Complete" and c["status"] == "True"
    for c in load("job-after.json")["status"]["conditions"]
)

logs = (root / "operator-runtime.log").read_text()

assert "ModelJobComplete" in logs
assert "Reconcile error" not in logs

print("PASS | Independent Operator V2 running")
print("PASS | Model reconciliation resumed")
print("PASS | Original Model Job preserved")
print("PASS | Persistent storage preserved")
print("PASS | Inference remains disabled")
PY

    printf '\n========== Verify Inference Not Started ==========\n'

    test -z "$(k -n minimind get deployment minimind-inference \
        --ignore-not-found -o name)"

    test -z "$(k -n minimind get service minimind-inference \
        --ignore-not-found -o name)"

    printf '\n========== Final Status ==========\n'

    echo "STEP 140e.2 OPERATOR V2 ONLINE UPGRADE PASS"
    echo "Independent Operator deployed: YES"
    echo "CRD upgraded: YES"
    echo "RBAC upgraded: YES"
    echo "Model reconciliation: PASS"
    echo "Original Model Job preserved: YES"
    echo "Original PV/PVC preserved: YES"
    echo "Inference enabled: NO"
    echo "Inference image pulled by script: NO"
    echo "GPU requested by upgrade: NO"
    echo "Host users created: NO"
    echo "T14p resources modified: NO"

} 2>&1 | tee "$run/upgrade.log"

(
    cd "$run"
    sha256sum *.json *.log > SHA256SUMS
    sha256sum --strict -c SHA256SUMS
)
