#!/usr/bin/env bash

set -euo pipefail
umask 077

cd "$(git rev-parse --show-toplevel)"

base="$PWD/k3s/ai-ran/deployment/minimind"
state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"

prev="$state/agent140f8a_LSaIsRwd"
schema="$state/agent140f4a_KLRqrafN"

test "$(git branch --show-current)" = k3s
test "$(cat "$prev/exit.code")" = 0
test "$(cat "$schema/exit.code")" = 0

run=$(mktemp -d "$state/agent140f8b_XXXXXXXX")

echo "Run directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

{
    printf '\n========== Previous Upgrade Evidence ==========\n'

    (
        cd "$prev"
        sha256sum --strict -c SHA256SUMS
    )

    (
        cd "$schema"
        sha256sum --strict -c SHA256SUMS
    )

    printf '\n========== Capture Current Kubernetes Resources ==========\n'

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

    printf '\n========== Prepare Upgrade Candidate Generator ==========\n'

    cat > "$run/prepare-upgrade.py" <<'PY'
import copy
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
prev = Path(sys.argv[2])
schema = Path(sys.argv[3])

def load(directory, name):
    return json.loads((directory / name).read_text())

def save(name, obj):
    (root / name).write_text(
        json.dumps(obj, indent=2) + "\n"
    )

def clean(obj):
    obj.pop("status", None)
    obj["metadata"].pop("managedFields", None)
    return obj

pin = load(prev, "operator-image-pin.json")

assert pin["version"] == "v3"
assert pin["platform"] == "linux/amd64"

expected = (
    "docker.io/limx59/oai-ai-minimind-public:"
    "operator-v3@sha256:"
    "d47992d7d281f31cbb22bcba43ba3f29235541a4e190735aefefe0a8260c1f9e"
)

assert pin["pinnedImage"] == expected

cr = load(root, "minimind-before.json")

assert cr["spec"]["inference"]["enabled"] is True
assert not cr["spec"].get("agent", {}).get("enabled", False)
assert cr["status"]["reason"] == "InferenceReady"
assert cr["status"]["observedGeneration"] == cr["metadata"]["generation"]

for kind, field in (
    ("crd", "spec"),
    ("role", "rules")
):
    current = load(root, f"{kind}-before.json")
    original = load(schema, f"{kind}-before.json")
    prepared = load(schema, f"{kind}-candidate.json")

    assert current["metadata"]["uid"] == original["metadata"]["uid"]
    assert current[field] == original[field]

    candidate = clean(copy.deepcopy(current))
    candidate[field] = copy.deepcopy(prepared[field])

    save(f"{kind}-candidate.json", candidate)

    print(f"PASS | {kind} current baseline verified")
    print(f"PASS | {kind} previously validated configuration reused")

operator = load(root, "operator-before.json")
baseline = load(prev, "operator-before.json")

assert operator["metadata"]["uid"] == baseline["metadata"]["uid"]
assert operator["spec"] == baseline["spec"]
assert operator["status"].get("readyReplicas") == 1

candidate = clean(copy.deepcopy(operator))

containers = candidate["spec"]["template"]["spec"]["containers"]

assert len(containers) == 1

container = containers[0]

assert container["name"] == "operator"

old_image = (
    "docker.io/limx59/oai-ai-minimind-public:"
    "operator-v2@sha256:"
    "5c34f2c66e8481c3b9782bd87efaf3a419f48c8ad451c04fa6970afeb885aa9a"
)

assert container["image"] == old_image

container["image"] = expected

save("operator-candidate.json", candidate)

inference = load(root, "inference-before.json")
baseline = load(prev, "inference-before.json")

assert inference["metadata"]["uid"] == baseline["metadata"]["uid"]
assert inference["metadata"]["generation"] == baseline["metadata"]["generation"]
assert inference["spec"] == baseline["spec"]
assert inference["status"].get("readyReplicas") == 1

print("PASS | Operator V2 baseline verified")
print("PASS | Operator V3 pinned image configured")
print("PASS | Existing Operator configuration preserved")
print("PASS | Existing Inference configuration preserved")
print("PASS | Agent remains disabled")
print("PASS | ResourceVersion concurrency protection")
PY

    printf '\n========== Python Syntax Validation ==========\n'

    python3 -IBc \
        'import sys; from pathlib import Path; p=Path(sys.argv[1]); compile(p.read_text(),str(p),"exec")' \
        "$run/prepare-upgrade.py"

    echo "PASS | Upgrade generator Python syntax"

    python3 -IBu "$run/prepare-upgrade.py" \
        "$run" "$prev" "$schema"

    printf '\n========== JSON Syntax Validation ==========\n'

    for p in "$run"/*-candidate.json; do
        python3 -m json.tool "$p" > /dev/null
        echo "PASS | $(basename "$p")"
    done

    printf '\n========== Server Dry Run ==========\n'

    for kind in crd role operator; do
        kubectl --context default replace \
            --dry-run=server \
            -f "$run/$kind-candidate.json" \
            -o json > "$run/$kind-dryrun.json"

        echo "PASS | Server dry run: $kind"
    done

    printf '\n========== Validate Upgrade Differences ==========\n'

    cat > "$run/validate-upgrade.py" <<'PY'
import copy
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

def load(name):
    return json.loads((root / name).read_text())

for kind, field in (
    ("crd", "spec"),
    ("role", "rules"),
    ("operator", "spec")
):
    before = load(f"{kind}-before.json")
    candidate = load(f"{kind}-candidate.json")
    after = load(f"{kind}-dryrun.json")

    assert before["metadata"]["uid"] == after["metadata"]["uid"]
    assert candidate[field] == after[field]

    print(f"PASS | {kind} UID preserved")
    print(f"PASS | {kind} dry run configuration matches candidate")

before = load("operator-before.json")
after = load("operator-dryrun.json")

expected = copy.deepcopy(before["spec"])

expected["template"]["spec"]["containers"][0]["image"] = (
    after["spec"]["template"]["spec"]["containers"][0]["image"]
)

assert expected == after["spec"]

print("PASS | Operator image is the only Deployment spec change")
print("OPERATOR_V3_UPGRADE_DRYRUN_PASS")
PY

    python3 -IBc \
        'import sys; from pathlib import Path; p=Path(sys.argv[1]); compile(p.read_text(),str(p),"exec")' \
        "$run/validate-upgrade.py"

    echo "PASS | Upgrade validator Python syntax"

    python3 -IBu "$run/validate-upgrade.py" "$run"

    printf '\n========== Verify Live Resource Preservation ==========\n'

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

    python3 -IBu - "$run" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

for kind, field in (
    ("crd", "spec"),
    ("role", "rules"),
    ("operator", "spec"),
    ("inference", "spec")
):
    before = json.loads(
        (root / f"{kind}-before.json").read_text()
    )
    after = json.loads(
        (root / f"{kind}-after.json").read_text()
    )

    assert before["metadata"]["uid"] == after["metadata"]["uid"]
    assert before[field] == after[field]

    if kind in ("operator", "inference"):
        assert after["status"].get("readyReplicas") == 1
        assert before["metadata"]["generation"] == after["metadata"]["generation"]

    print(f"PASS | Live {kind} unchanged")
PY

    printf '\n========== Final Status ==========\n'

    echo "STEP 140f.8b OPERATOR V3 UPGRADE PREPARATION PASS"
    echo "Python syntax validation: PASS"
    echo "JSON syntax validation: PASS"
    echo "CRD server dry run: PASS"
    echo "RBAC server dry run: PASS"
    echo "Operator server dry run: PASS"
    echo "Kubernetes resources modified: NO"
    echo "Existing Inference modified: NO"
    echo "Operator restarted: NO"
    echo "Images pulled: NO"
    echo "Agent enabled: NO"

} 2>&1 | tee "$run/prepare.log"

(
    cd "$run"
    sha256sum *.json *.py prepare.log > SHA256SUMS
    sha256sum --strict -c SHA256SUMS
)
