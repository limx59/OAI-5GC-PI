#!/usr/bin/env bash

set -euo pipefail
umask 077

cd "$(git rev-parse --show-toplevel)"

state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"
prev="$state/agent140f8b_osG1xtRn"

test "$(git branch --show-current)" = k3s
test "$(cat "$prev/exit.code")" = 0

run=$(mktemp -d "$state/agent140f8c_XXXXXXXX")

echo "Run directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

{
    printf '\n========== Previous Upgrade Evidence ==========\n'

    (
        cd "$prev"
        sha256sum --strict -c SHA256SUMS
    )

    printf '\n========== Capture Current Baseline ==========\n'

    kubectl --context default \
        get crd miniminds.ai-ran.example.org \
        -o json > "$run/crd-before.json"

    kubectl --context default -n minimind \
        get role minimind-operator \
        -o json > "$run/role-before.json"

    kubectl --context default -n minimind \
        get deployment minimind-operator \
        -o json > "$run/operator-before.json"

    kubectl --context default -n minimind \
        get deployment minimind-inference \
        -o json > "$run/inference-before.json"

    kubectl --context default -n minimind \
        get minimind full1280 \
        -o json > "$run/minimind-before.json"

    kubectl --context default -n minimind \
        get pods -o json > "$run/pods-before.json"

    printf '\n========== Prepare Upgrade Files ==========\n'

    cat > "$run/prepare.py" <<'PY'
import copy
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
prev = Path(sys.argv[2])

def load(directory, name):
    return json.loads((directory / name).read_text())

for kind, field in (
    ("crd", "spec"),
    ("role", "rules")
):
    current = load(root, f"{kind}-before.json")
    baseline = load(prev, f"{kind}-before.json")
    prepared = load(prev, f"{kind}-candidate.json")

    assert current["metadata"]["uid"] == baseline["metadata"]["uid"]
    assert current[field] == baseline[field]

    candidate = copy.deepcopy(current)
    candidate.pop("status", None)
    candidate["metadata"].pop("managedFields", None)
    candidate[field] = copy.deepcopy(prepared[field])

    (root / f"{kind}-candidate.json").write_text(
        json.dumps(candidate, indent=2) + "\n"
    )

    print(f"PASS | {kind} baseline unchanged")
    print(f"PASS | {kind} ResourceVersion refreshed")

for kind in ("operator", "inference"):
    current = load(root, f"{kind}-before.json")
    baseline = load(prev, f"{kind}-before.json")

    assert current["metadata"]["uid"] == baseline["metadata"]["uid"]
    assert current["spec"] == baseline["spec"]
    assert current["status"].get("readyReplicas") == 1

    print(f"PASS | {kind} Deployment preserved")

cr = load(root, "minimind-before.json")

assert cr["spec"]["inference"]["enabled"] is True
assert not cr["spec"].get("agent", {}).get("enabled", False)
assert cr["status"]["reason"] == "InferenceReady"
assert cr["status"]["observedGeneration"] == cr["metadata"]["generation"]

print("PASS | Inference ready")
print("PASS | Agent remains disabled")
PY

    printf '\n========== Python Syntax Validation ==========\n'

    python3 -IBc \
        'import sys; from pathlib import Path; p=Path(sys.argv[1]); compile(p.read_text(),str(p),"exec")' \
        "$run/prepare.py"

    echo "PASS | Python syntax"

    python3 -IBu "$run/prepare.py" "$run" "$prev"

    printf '\n========== JSON Syntax Validation ==========\n'

    for p in "$run"/*-candidate.json; do
        python3 -m json.tool "$p" > /dev/null
        echo "PASS | $(basename "$p")"
    done

    printf '\n========== Final Server Dry Run ==========\n'

    for kind in crd role; do
        kubectl --context default replace \
            --dry-run=server \
            -f "$run/$kind-candidate.json" \
            -o json > "$run/$kind-dryrun.json"

        echo "PASS | Server dry run: $kind"
    done

    printf '\n========== Upgrade MiniMind CRD ==========\n'

    kubectl --context default replace \
        -f "$run/crd-candidate.json"

    kubectl --context default wait \
        --for=condition=Established \
        crd/miniminds.ai-ran.example.org \
        --timeout=60s

    printf '\n========== Upgrade Operator RBAC ==========\n'

    kubectl --context default replace \
        -f "$run/role-candidate.json"

    printf '\n========== Capture Post-Upgrade Resources ==========\n'

    kubectl --context default \
        get crd miniminds.ai-ran.example.org \
        -o json > "$run/crd-after.json"

    kubectl --context default -n minimind \
        get role minimind-operator \
        -o json > "$run/role-after.json"

    kubectl --context default -n minimind \
        get deployment minimind-operator \
        -o json > "$run/operator-after.json"

    kubectl --context default -n minimind \
        get deployment minimind-inference \
        -o json > "$run/inference-after.json"

    kubectl --context default -n minimind \
        get minimind full1280 \
        -o json > "$run/minimind-after.json"

    kubectl --context default -n minimind \
        get pods -o json > "$run/pods-after.json"

    printf '\n========== Validate Upgrade Results ==========\n'

    cat > "$run/validate.py" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

def load(name):
    return json.loads((root / name).read_text())

for kind, field in (
    ("crd", "spec"),
    ("role", "rules")
):
    before = load(f"{kind}-before.json")
    candidate = load(f"{kind}-candidate.json")
    after = load(f"{kind}-after.json")

    assert before["metadata"]["uid"] == after["metadata"]["uid"]
    assert candidate[field] == after[field]

    print(f"PASS | {kind} upgraded successfully")
    print(f"PASS | {kind} UID preserved")

for kind in ("operator", "inference"):
    before = load(f"{kind}-before.json")
    after = load(f"{kind}-after.json")

    assert before["metadata"]["uid"] == after["metadata"]["uid"]
    assert before["metadata"]["generation"] == after["metadata"]["generation"]
    assert before["spec"] == after["spec"]
    assert after["status"].get("readyReplicas") == 1

    print(f"PASS | {kind} Deployment unchanged")

def workload_pods(name):
    result = {}

    for pod in load(name)["items"]:
        meta = pod["metadata"]
        component = meta.get("labels", {}).get(
            "app.kubernetes.io/component"
        )

        if component not in ("operator", "inference"):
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

before = workload_pods("pods-before.json")
after = workload_pods("pods-after.json")

assert len(before) == 2
assert before == after

assert all(
    c["ready"]
    for pod in after.values()
    for c in pod["containers"].values()
)

print("PASS | Existing Operator and Inference Pod UIDs preserved")
print("PASS | Existing container IDs preserved")
print("PASS | No additional container restarts")

cr = load("minimind-after.json")

assert cr["spec"]["inference"]["enabled"] is True
assert not cr["spec"].get("agent", {}).get("enabled", False)
assert cr["status"]["reason"] == "InferenceReady"

print("PASS | Inference remains ready")
print("PASS | Agent remains disabled")
print("CRD_RBAC_UPGRADE_VALIDATION_PASS")
PY

    python3 -IBc \
        'import sys; from pathlib import Path; p=Path(sys.argv[1]); compile(p.read_text(),str(p),"exec")' \
        "$run/validate.py"

    echo "PASS | Validator Python syntax"

    python3 -IBu "$run/validate.py" "$run"

    printf '\n========== Verify Operator Permissions ==========\n'

    sa=$(kubectl --context default -n minimind \
        get deployment minimind-operator \
        -o jsonpath='{.spec.template.spec.serviceAccountName}')

    test -n "$sa"

    identity="system:serviceaccount:minimind:$sa"

    for resource in deployments services; do
        for name in minimind-inference minimind-agent; do
            result=$(kubectl --context default -n minimind \
                auth can-i get "$resource/$name" \
                --as="$identity")

            test "$result" = yes

            echo "PASS | GET $resource/$name"
        done
    done

    printf '\n========== Verify No Agent Resources ==========\n'

    test -z "$(kubectl --context default -n minimind \
        get deployment minimind-agent \
        --ignore-not-found -o name)"

    test -z "$(kubectl --context default -n minimind \
        get service minimind-agent \
        --ignore-not-found -o name)"

    printf '\n========== Current MiniMind Status ==========\n'

    kubectl --context default -n minimind \
        get deployment,pod,service -o wide

    kubectl --context default -n minimind \
        get minimind full1280 -o yaml

    printf '\n========== Final Status ==========\n'

    echo "STEP 140f.8c CRD RBAC UPGRADE PASS"
    echo "CRD upgraded: YES"
    echo "RBAC upgraded: YES"
    echo "Existing Operator Deployment modified: NO"
    echo "Existing Inference Deployment modified: NO"
    echo "Additional container restarts: NO"
    echo "Agent enabled: NO"
    echo "Images pulled: NO"
    echo "Operator V3 rollout: PENDING"

} 2>&1 | tee "$run/upgrade.log"

(
    cd "$run"
    sha256sum *.json *.py upgrade.log > SHA256SUMS
    sha256sum --strict -c SHA256SUMS
)
