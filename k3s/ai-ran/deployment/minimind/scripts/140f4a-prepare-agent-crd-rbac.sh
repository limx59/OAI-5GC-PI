#!/usr/bin/env bash

set -euo pipefail
umask 077

cd "$(git rev-parse --show-toplevel)"

base="$PWD/k3s/ai-ran/deployment/minimind"
state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"
prev="$state/agent140f3b_KVMMuEzJ"

test "$(git branch --show-current)" = k3s
test "$(cat "$prev/exit.code")" = 0

run=$(mktemp -d "$state/agent140f4a_XXXXXXXX")

echo "Run directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

{
    printf '\n========== Previous Agent Template Evidence ==========\n'

    (
        cd "$prev"
        sha256sum --strict -c SHA256SUMS
    )

    sha256sum --strict -c "$prev/source.SHA256SUMS"

    printf '\n========== Existing Source Integrity ==========\n'

    sha256sum \
        "$base/base/minimind-crd.yaml" \
        "$base/base/operator-rbac.yaml" \
        "$base/base/operator-deployment.yaml" \
        "$base/overlays/standalone/minimind.yaml" \
        "$PWD/docker/minimind/public/operator/minimind_operator.py" \
        > "$run/source-before.SHA256SUMS"

    printf '\n========== Current Kubernetes Baseline ==========\n'

    kubectl --context default \
        get crd miniminds.ai-ran.example.org \
        -o json > "$run/crd-before.json"

    kubectl --context default -n minimind \
        get role minimind-operator \
        -o json > "$run/role-before.json"

    kubectl --context default -n minimind \
        get minimind full1280 \
        -o json > "$run/minimind-before.json"

    kubectl --context default -n minimind \
        get deployment minimind-inference \
        -o json > "$run/inference-before.json"

    printf '\n========== Generate CRD And RBAC Candidates ==========\n'

    cat > "$run/prepare.py" <<'PY'
import copy
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

def load(name):
    return json.loads((root / name).read_text())

def save(name, obj):
    (root / name).write_text(
        json.dumps(obj, indent=2) + "\n"
    )

def clean(obj):
    obj.pop("status", None)
    obj["metadata"].pop("managedFields", None)
    return obj

crd = load("crd-before.json")
role = load("role-before.json")
cr = load("minimind-before.json")
inference = load("inference-before.json")

assert cr["spec"]["inference"]["enabled"] is True
assert cr["status"]["reason"] == "InferenceReady"
assert cr["status"]["observedGeneration"] == cr["metadata"]["generation"]
assert inference["status"]["readyReplicas"] == 1

candidate = clean(copy.deepcopy(crd))

versions = [
    v for v in candidate["spec"]["versions"]
    if v["name"] == "v1alpha1"
]

assert len(versions) == 1

properties = versions[0]["schema"]["openAPIV3Schema"][
    "properties"
]["spec"]["properties"]

assert "inference" in properties
assert "agent" not in properties

properties["agent"] = {
    "type": "object",
    "properties": {
        "enabled": {
            "type": "boolean",
            "default": False
        }
    }
}

save("crd-candidate.json", candidate)

candidate = clean(copy.deepcopy(role))

for group, resource in (
    ("apps", "deployments"),
    ("", "services")
):
    matches = [
        r for r in candidate["rules"]
        if r.get("apiGroups") == [group]
        and r.get("resources") == [resource]
        and r.get("resourceNames") == ["minimind-inference"]
        and r.get("verbs") == ["get"]
    ]

    assert len(matches) == 1, resource

    matches[0]["resourceNames"].append("minimind-agent")

    assert any(
        r.get("apiGroups") == [group]
        and r.get("resources") == [resource]
        and "create" in r.get("verbs", [])
        for r in candidate["rules"]
    )

save("role-candidate.json", candidate)

print("PASS | Existing Inference schema preserved")
print("PASS | Agent schema added")
print("PASS | Agent disabled by default")
print("PASS | Existing RBAC rules preserved")
print("PASS | Agent Deployment GET permission added")
print("PASS | Agent Service GET permission added")
print("PASS | Existing CREATE permissions reused")
print("PASS | No new Secret or DELETE permissions")
PY

    printf '\n========== Python Syntax Validation ==========\n'

    python3 -IBu - "$run/prepare.py" <<'PY'
import sys
from pathlib import Path

p = Path(sys.argv[1])
compile(p.read_text(), str(p), "exec")
print("PASS | Python syntax:", p.name)
PY

    python3 -IBu "$run/prepare.py" "$run"

    printf '\n========== JSON Syntax Validation ==========\n'

    for name in crd-candidate role-candidate; do
        python3 -m json.tool "$run/$name.json" > /dev/null
        echo "PASS | JSON syntax: $name.json"
    done

    printf '\n========== CRD Server Dry Run ==========\n'

    kubectl --context default replace \
        --dry-run=server \
        -f "$run/crd-candidate.json" \
        -o json > "$run/crd-dryrun.json"

    printf '\n========== RBAC Server Dry Run ==========\n'

    kubectl --context default replace \
        --dry-run=server \
        -f "$run/role-candidate.json" \
        -o json > "$run/role-dryrun.json"

    printf '\n========== Validate Dry Run Results ==========\n'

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
    after = load(f"{kind}-dryrun.json")

    assert before["metadata"]["uid"] == after["metadata"]["uid"]
    assert candidate[field] == after[field]

    print(f"PASS | {kind} UID preserved")
    print(f"PASS | {kind} desired configuration preserved")

print("AGENT_CRD_RBAC_DRYRUN_PASS")
PY

    python3 -IBu - "$run/validate.py" <<'PY'
import sys
from pathlib import Path

p = Path(sys.argv[1])
compile(p.read_text(), str(p), "exec")
print("PASS | Python syntax:", p.name)
PY

    python3 -IBu "$run/validate.py" "$run"

    printf '\n========== Existing Source Preservation ==========\n'

    sha256sum --strict -c "$run/source-before.SHA256SUMS"

    printf '\n========== Verify Live Resource Preservation ==========\n'

    kubectl --context default \
        get crd miniminds.ai-ran.example.org \
        -o json > "$run/crd-after.json"

    kubectl --context default -n minimind \
        get role minimind-operator \
        -o json > "$run/role-after.json"

    cmp "$run/crd-before.json" "$run/crd-after.json"
    cmp "$run/role-before.json" "$run/role-after.json"

    echo "PASS | Live CRD unchanged"
    echo "PASS | Live RBAC unchanged"

    printf '\n========== Existing Inference Status ==========\n'

    kubectl --context default -n minimind \
        get deployment minimind-inference minimind-operator

    printf '\n========== Final Status ==========\n'

    echo "STEP 140f.4a AGENT CRD RBAC PREPARATION PASS"
    echo "Python syntax validation: PASS"
    echo "JSON syntax validation: PASS"
    echo "CRD server dry run: PASS"
    echo "RBAC server dry run: PASS"
    echo "Existing source files modified: NO"
    echo "Kubernetes resources modified: NO"
    echo "Operator restarted: NO"
    echo "Images pulled: NO"
    echo "GPU requested: NO"

} 2>&1 | tee "$run/prepare.log"

(
    cd "$run"
    sha256sum *.json *.py *.log *.SHA256SUMS > SHA256SUMS
    sha256sum --strict -c SHA256SUMS
)
