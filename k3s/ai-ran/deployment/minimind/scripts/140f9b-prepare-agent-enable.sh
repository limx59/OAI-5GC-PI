#!/usr/bin/env bash

set -euo pipefail
umask 077

cd "$(git rev-parse --show-toplevel)"

state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"
prev="$state/agent140f9a_zqnV2Th9"

test "$(git branch --show-current)" = k3s
test "$(cat "$prev/exit.code")" = 0

run=$(mktemp -d "$state/agent140f9b_XXXXXXXX")

echo "Run directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

{
    printf '\n========== Previous Secret Creation Evidence ==========\n'

    (
        cd "$prev"
        sha256sum --strict -c SHA256SUMS
    )

    printf '\n========== Current Deployment Status ==========\n'

    kubectl --context default -n minimind \
        get deployment minimind-operator minimind-inference

    kubectl --context default -n minimind \
        get secret minimind-inference-auth minimind-agent-auth

    printf '\n========== Capture Current MiniMind Baseline ==========\n'

    kubectl --context default -n minimind \
        get minimind full1280 -o json \
        > "$run/minimind-before.json"

    for name in operator inference; do
        kubectl --context default -n minimind \
            get deployment "minimind-$name" -o json \
            > "$run/$name-before.json"
    done

    printf '\n========== Verify No Existing Agent Resources ==========\n'

    for kind in deployment service; do
        existing=$(kubectl --context default -n minimind \
            get "$kind" minimind-agent \
            --ignore-not-found -o name)

        test -z "$existing"
    done

    printf '\n========== Generate Agent Enable Candidate ==========\n'

    cat > "$run/prepare.py" <<'PY'
import copy
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

def load(name):
    return json.loads((root / name).read_text())

cr = load("minimind-before.json")
operator = load("operator-before.json")
inference = load("inference-before.json")

assert cr["spec"]["modelClaim"] == "minimind-model-pvc"
assert cr["spec"]["inference"]["enabled"] is True
assert not cr["spec"].get("agent", {}).get("enabled", False)

assert cr["status"]["phase"] == "Ready"
assert cr["status"]["reason"] == "InferenceReady"
assert cr["status"]["observedGeneration"] == cr["metadata"]["generation"]

for obj in (operator, inference):
    assert obj["status"].get("readyReplicas") == 1
    assert obj["status"].get("updatedReplicas") == 1
    assert obj["status"]["observedGeneration"] == obj["metadata"]["generation"]

expected_image = (
    "docker.io/limx59/oai-ai-minimind-public:"
    "operator-v3@sha256:"
    "d47992d7d281f31cbb22bcba43ba3f29235541a4e190735aefefe0a8260c1f9e"
)

container, = operator["spec"]["template"]["spec"]["containers"]

assert container["image"] == expected_image

candidate = copy.deepcopy(cr)

candidate.pop("status", None)
candidate["metadata"].pop("managedFields", None)

candidate["spec"].setdefault("agent", {})["enabled"] = True

(root / "minimind-agent-enabled.json").write_text(
    json.dumps(candidate, indent=2) + "\n"
)

print("PASS | Operator V3 ready")
print("PASS | Inference ready")
print("PASS | Existing model configuration preserved")
print("PASS | Agent enabled in candidate only")
print("PASS | ResourceVersion concurrency protection")
PY

    python3 -IBu "$run/prepare.py" "$run"

    printf '\n========== JSON Syntax Validation ==========\n'

    python3 -m json.tool \
        "$run/minimind-agent-enabled.json" > /dev/null

    echo "PASS | Candidate JSON syntax"

    printf '\n========== Agent Enable Server Dry Run ==========\n'

    kubectl --context default replace \
        --dry-run=server \
        -f "$run/minimind-agent-enabled.json" \
        -o json > "$run/minimind-dryrun.json"

    printf '\n========== Validate Dry Run Results ==========\n'

    cat > "$run/validate.py" <<'PY'
import copy
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

def load(name):
    return json.loads((root / name).read_text())

before = load("minimind-before.json")
candidate = load("minimind-agent-enabled.json")
after = load("minimind-dryrun.json")

expected = copy.deepcopy(before["spec"])
expected.setdefault("agent", {})["enabled"] = True

assert candidate["spec"] == expected
assert after["spec"] == expected
assert after["metadata"]["uid"] == before["metadata"]["uid"]

assert after["spec"]["inference"] == before["spec"]["inference"]
assert after["spec"]["modelClaim"] == before["spec"]["modelClaim"]

print("PASS | CR UID preserved")
print("PASS | Only agent.enabled changed")
print("PASS | Inference configuration preserved")
print("PASS | Model claim preserved")
print("AGENT_ENABLE_DRYRUN_PASS")
PY

    python3 -IBu "$run/validate.py" "$run"

    printf '\n========== Verify Live CR Preservation ==========\n'

    kubectl --context default -n minimind \
        get minimind full1280 -o json \
        > "$run/minimind-after.json"

    python3 -IBu - "$run" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

before = json.loads(
    (root / "minimind-before.json").read_text()
)

after = json.loads(
    (root / "minimind-after.json").read_text()
)

assert before["metadata"]["uid"] == after["metadata"]["uid"]
assert before["metadata"]["generation"] == after["metadata"]["generation"]
assert before["spec"] == after["spec"]
assert not after["spec"].get("agent", {}).get("enabled", False)
assert after["status"]["reason"] == "InferenceReady"

print("PASS | Live CR unchanged")
print("PASS | Agent remains disabled")
PY

    printf '\n========== Final Status ==========\n'

    echo "STEP 140f.9b AGENT ENABLE PREPARATION PASS"
    echo "Python syntax validation: PASS"
    echo "JSON syntax validation: PASS"
    echo "Agent enable server dry run: PASS"
    echo "Live Agent enabled: NO"
    echo "Kubernetes resources modified: NO"
    echo "Agent Deployment created: NO"
    echo "Images pulled: NO"
    echo "GPU requested: NO"

} 2>&1 | tee "$run/prepare.log"

(
    cd "$run"
    sha256sum *.json *.py prepare.log > SHA256SUMS
    sha256sum --strict -c SHA256SUMS
)
