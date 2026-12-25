#!/usr/bin/env bash

set -euo pipefail
umask 077

cd "$(git rev-parse --show-toplevel)"

state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"

prev="$state/agent140f8c_dlfB2QmH"
prepared="$state/agent140f8b_osG1xtRn"

test "$(git branch --show-current)" = k3s
test "$(cat "$prev/exit.code")" = 0
test "$(cat "$prepared/exit.code")" = 0

run=$(mktemp -d "$state/agent140f8d_XXXXXXXX")

echo "Run directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

capture() {
    local stage="$1"

    for name in operator inference; do
        kubectl --context default -n minimind \
            get deployment "minimind-$name" \
            -o json > "$run/$name-$stage.json"
    done

    kubectl --context default -n minimind \
        get pods -o json > "$run/pods-$stage.json"

    kubectl --context default -n minimind \
        get minimind full1280 \
        -o json > "$run/minimind-$stage.json"

    kubectl --context default \
        get crd miniminds.ai-ran.example.org \
        -o json > "$run/crd-$stage.json"

    kubectl --context default -n minimind \
        get role minimind-operator \
        -o json > "$run/role-$stage.json"

    kubectl --context default -n minimind \
        get service minimind-inference \
        -o json > "$run/service-$stage.json"

    kubectl --context default -n minimind \
        get job minimind-model-init \
        -o json > "$run/job-$stage.json"

    kubectl --context default -n minimind \
        get pvc minimind-model-pvc \
        -o json > "$run/pvc-$stage.json"
}

{
    printf '\n========== Previous Upgrade Evidence ==========\n'

    for directory in "$prev" "$prepared"; do
        (
            cd "$directory"
            sha256sum --strict -c SHA256SUMS
        )
    done

    printf '\n========== Capture Current Baseline ==========\n'

    capture before

    printf '\n========== Prepare Operator Upgrade Candidate ==========\n'

    cat > "$run/prepare.py" <<'PY'
import copy
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
prev = Path(sys.argv[2])
prepared = Path(sys.argv[3])

def load(directory, name):
    return json.loads((directory / name).read_text())

for kind, field in (
    ("crd", "spec"),
    ("role", "rules"),
    ("operator", "spec"),
    ("inference", "spec")
):
    current = load(root, f"{kind}-before.json")
    baseline = load(prev, f"{kind}-after.json")

    assert current["metadata"]["uid"] == baseline["metadata"]["uid"]
    assert current[field] == baseline[field]

    print(f"PASS | {kind} baseline preserved")

cr = load(root, "minimind-before.json")

assert cr["spec"]["inference"]["enabled"] is True
assert not cr["spec"].get("agent", {}).get("enabled", False)
assert cr["status"]["reason"] == "InferenceReady"
assert cr["status"]["observedGeneration"] == cr["metadata"]["generation"]

operator = load(root, "operator-before.json")
inference = load(root, "inference-before.json")

assert operator["status"].get("readyReplicas") == 1
assert inference["status"].get("readyReplicas") == 1

candidate = copy.deepcopy(operator)
candidate.pop("status", None)
candidate["metadata"].pop("managedFields", None)

desired = load(prepared, "operator-candidate.json")

candidate["spec"] = copy.deepcopy(desired["spec"])

expected = copy.deepcopy(operator["spec"])

container, = expected["template"]["spec"]["containers"]

assert container["name"] == "operator"

container["image"] = (
    "docker.io/limx59/oai-ai-minimind-public:"
    "operator-v3@sha256:"
    "d47992d7d281f31cbb22bcba43ba3f29235541a4e190735aefefe0a8260c1f9e"
)

assert candidate["spec"] == expected

(root / "operator-candidate.json").write_text(
    json.dumps(candidate, indent=2) + "\n"
)

print("PASS | Operator image is the only spec change")
print("PASS | Current ResourceVersion preserved")
print("PASS | Agent remains disabled")
PY

    python3 -IBu "$run/prepare.py" \
        "$run" "$prev" "$prepared"

    printf '\n========== JSON Syntax Validation ==========\n'

    python3 -m json.tool \
        "$run/operator-candidate.json" > /dev/null

    echo "PASS | JSON syntax"

    printf '\n========== Final Server Dry Run ==========\n'

    kubectl --context default replace \
        --dry-run=server \
        -f "$run/operator-candidate.json" \
        -o json > "$run/operator-dryrun.json"

    python3 -IBu - "$run" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

candidate = json.loads(
    (root / "operator-candidate.json").read_text()
)

dryrun = json.loads(
    (root / "operator-dryrun.json").read_text()
)

assert candidate["spec"] == dryrun["spec"]
assert candidate["metadata"]["uid"] == dryrun["metadata"]["uid"]

print("PASS | Final server dry run")
PY

    printf '\n========== Upgrade Operator V3 ==========\n'

    kubectl --context default replace \
        -f "$run/operator-candidate.json"

    printf '\n========== Monitor Online Operator Rollout ==========\n'

    kubectl --context default -n minimind \
        rollout status deployment/minimind-operator \
        --timeout=600s

    printf '\n========== Wait For Controller Reconciliation ==========\n'

    sleep 35

    printf '\n========== Capture Post-Upgrade Resources ==========\n'

    capture after

    printf '\n========== Validate Upgrade Results ==========\n'

    cat > "$run/validate.py" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

def load(name):
    return json.loads((root / name).read_text())

operator = load("operator-after.json")
candidate = load("operator-candidate.json")
before = load("operator-before.json")

assert operator["metadata"]["uid"] == before["metadata"]["uid"]
assert operator["spec"] == candidate["spec"]
assert operator["status"].get("readyReplicas") == 1
assert operator["status"].get("updatedReplicas") == 1
assert operator["status"].get("observedGeneration") == operator["metadata"]["generation"]

print("PASS | Operator V3 Deployment ready")
print("PASS | Operator Deployment UID preserved")

for kind, field in (
    ("inference", "spec"),
    ("service", "spec"),
    ("job", "spec"),
    ("pvc", "spec"),
    ("crd", "spec"),
    ("role", "rules")
):
    before = load(f"{kind}-before.json")
    after = load(f"{kind}-after.json")

    assert before["metadata"]["uid"] == after["metadata"]["uid"]
    assert before[field] == after[field]

    print(f"PASS | Existing {kind} preserved")

inference = load("inference-after.json")

assert inference["status"].get("readyReplicas") == 1

def pods(stage, component):
    result = {}

    for pod in load(f"pods-{stage}.json")["items"]:
        meta = pod["metadata"]

        if meta.get("labels", {}).get(
            "app.kubernetes.io/component"
        ) != component:
            continue

        result[meta["name"]] = {
            "uid": meta["uid"],
            "containers": {
                c["name"]: {
                    "containerID": c.get("containerID"),
                    "restartCount": c["restartCount"],
                    "ready": c["ready"]
                }
                for c in pod["status"].get(
                    "containerStatuses", []
                )
            }
        }

    return result

before = pods("before", "inference")
after = pods("after", "inference")

assert len(before) == 1
assert before == after
assert all(
    c["ready"]
    for pod in after.values()
    for c in pod["containers"].values()
)

print("PASS | Inference Pod UID preserved")
print("PASS | Inference container ID preserved")
print("PASS | No additional Inference container restarts")

before = pods("before", "operator")
after = pods("after", "operator")

assert len(after) == 1
assert before != after

assert all(
    c["ready"]
    for pod in after.values()
    for c in pod["containers"].values()
)

print("PASS | New Operator Pod ready")

cr = load("minimind-after.json")

assert cr["spec"]["inference"]["enabled"] is True
assert not cr["spec"].get("agent", {}).get("enabled", False)
assert cr["status"]["phase"] == "Ready"
assert cr["status"]["reason"] == "InferenceReady"
assert cr["status"]["observedGeneration"] == cr["metadata"]["generation"]

print("PASS | MiniMind CR remains InferenceReady")
print("PASS | Agent remains disabled")
print("OPERATOR_V3_UPGRADE_VALIDATION_PASS")
PY

    python3 -IBu "$run/validate.py" "$run"

    printf '\n========== Operator V3 Logs ==========\n'

    kubectl --context default -n minimind \
        logs deployment/minimind-operator --tail=20

    printf '\n========== Current MiniMind Resources ==========\n'

    kubectl --context default -n minimind \
        get deployment,pod,service,job,pvc -o wide

    printf '\n========== Operator Image Pull Events ==========\n'

    kubectl --context default -n minimind \
        get events --sort-by=.metadata.creationTimestamp \
        | tail -40

    printf '\n========== Final Status ==========\n'

    echo "STEP 140f.8d OPERATOR V3 ONLINE UPGRADE PASS"
    echo "Operator V3 deployed: YES"
    echo "Operator rollout: PASS"
    echo "Existing Inference Deployment modified: NO"
    echo "Inference Pod recreated: NO"
    echo "Additional Inference container restarts: NO"
    echo "Model Job and PVC modified: NO"
    echo "Manual image pre-pull: NO"
    echo "Agent enabled: NO"
    echo "Inference API regression: PENDING"

} 2>&1 | tee "$run/upgrade.log"

(
    cd "$run"
    sha256sum *.json *.py upgrade.log > SHA256SUMS
    sha256sum --strict -c SHA256SUMS
)
