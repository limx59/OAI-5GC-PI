#!/usr/bin/env bash

set -euo pipefail
umask 077

cd "$(git rev-parse --show-toplevel)"

state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"
prev="$state/agent140f9b_GgUnWKGH"

test "$(git branch --show-current)" = k3s
test "$(cat "$prev/exit.code")" = 0

run=$(mktemp -d "$state/agent140f9c_XXXXXXXX")

echo "Run directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

k() {
    kubectl --context default -n minimind "$@"
}

{
    printf '\n========== Previous Preparation Evidence ==========\n'

    (
        cd "$prev"
        sha256sum --strict -c SHA256SUMS
    )

    printf '\n========== Verify Deployment Prerequisites ==========\n'

    k get secret minimind-inference-auth minimind-agent-auth

    k get deployment minimind-operator minimind-inference

    for kind in deployment service; do
        existing=$(k get "$kind" minimind-agent \
            --ignore-not-found -o name)

        test -z "$existing"
    done

    printf '\n========== Capture Current Baseline ==========\n'

    k get minimind full1280 -o json \
        > "$run/minimind-before.json"

    k get deployment minimind-inference -o json \
        > "$run/inference-before.json"

    k get deployment minimind-operator -o json \
        > "$run/operator-before.json"

    k get pods -o json > "$run/pods-before.json"

    printf '\n========== Prepare Agent Enable Candidate ==========\n'

    cat > "$run/prepare.py" <<'PY'
import copy
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
prev = Path(sys.argv[2])

def load(directory, name):
    return json.loads((directory / name).read_text())

current = load(root, "minimind-before.json")
baseline = load(prev, "minimind-before.json")
prepared = load(prev, "minimind-agent-enabled.json")

assert current["metadata"]["uid"] == baseline["metadata"]["uid"]
assert current["metadata"]["generation"] == baseline["metadata"]["generation"]
assert current["spec"] == baseline["spec"]

assert current["spec"]["inference"]["enabled"] is True
assert not current["spec"].get("agent", {}).get("enabled", False)
assert current["status"]["phase"] == "Ready"
assert current["status"]["reason"] == "InferenceReady"
assert current["status"]["observedGeneration"] == current["metadata"]["generation"]

for kind in ("operator", "inference"):
    obj = load(root, f"{kind}-before.json")
    original = load(prev, f"{kind}-before.json")

    assert obj["metadata"]["uid"] == original["metadata"]["uid"]
    assert obj["spec"] == original["spec"]
    assert obj["status"].get("readyReplicas") == 1

    print(f"PASS | Existing {kind} preserved")

candidate = copy.deepcopy(current)

candidate.pop("status", None)
candidate["metadata"].pop("managedFields", None)

candidate["spec"].setdefault("agent", {})["enabled"] = True

assert candidate["spec"] == prepared["spec"]

(root / "minimind-agent-enabled.json").write_text(
    json.dumps(candidate, indent=2) + "\n"
)

print("PASS | Current ResourceVersion captured")
print("PASS | Only agent.enabled changed")
print("PASS | Existing Inference and Model configuration preserved")
PY

    python3 -IBu "$run/prepare.py" "$run" "$prev"

    printf '\n========== JSON Syntax Validation ==========\n'

    python3 -m json.tool \
        "$run/minimind-agent-enabled.json" > /dev/null

    echo "PASS | JSON syntax"

    printf '\n========== Final Server Dry Run ==========\n'

    k replace --dry-run=server \
        -f "$run/minimind-agent-enabled.json" \
        -o json > "$run/minimind-dryrun.json"

    python3 -IBu - "$run" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

candidate = json.loads(
    (root / "minimind-agent-enabled.json").read_text()
)

dryrun = json.loads(
    (root / "minimind-dryrun.json").read_text()
)

assert candidate["spec"] == dryrun["spec"]
assert candidate["metadata"]["uid"] == dryrun["metadata"]["uid"]

print("PASS | Final server dry run")
PY

    printf '\n========== Enable MiniMind Agent ==========\n'

    k replace -f "$run/minimind-agent-enabled.json"

    printf '\n========== Observe Operator Reconciliation ==========\n'

    deployment=""
    service=""

    for i in $(seq 1 60); do
        deployment=$(k get deployment minimind-agent \
            --ignore-not-found -o name)

        service=$(k get service minimind-agent \
            --ignore-not-found -o name)

        if test -n "$deployment" && test -n "$service"; then
            echo "PASS | Operator created Agent Deployment and Service"
            break
        fi

        sleep 2
    done

    test -n "$deployment"
    test -n "$service"

    printf '\n========== Agent Online Deployment ==========\n'

    k get deployment,pod,service -o wide

    k get deployment minimind-agent -o json \
        > "$run/agent-deployment.json"

    k get service minimind-agent -o json \
        > "$run/agent-service.json"

    k get minimind full1280 -o json \
        > "$run/minimind-after.json"

    k get deployment minimind-inference -o json \
        > "$run/inference-after.json"

    k get pods -o json > "$run/pods-after.json"

    printf '\n========== Validate Agent Resource Creation ==========\n'

    cat > "$run/validate.py" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

def load(name):
    return json.loads((root / name).read_text())

cr = load("minimind-after.json")
deployment = load("agent-deployment.json")
service = load("agent-service.json")

assert cr["spec"]["agent"]["enabled"] is True
assert cr["spec"]["inference"]["enabled"] is True
assert cr["spec"]["modelClaim"] == "minimind-model-pvc"

uid = cr["metadata"]["uid"]

for obj in (deployment, service):
    assert any(
        ref.get("uid") == uid
        and ref.get("controller") is True
        for ref in obj["metadata"].get("ownerReferences", [])
    )

print("PASS | Agent resources owned by MiniMind CR")

pod = deployment["spec"]["template"]["spec"]
container, = pod["containers"]

expected = (
    "docker.io/limx59/oai-ai-minimind-public:"
    "agent-weightless-v1@sha256:"
    "7be6e7a8751137183196a0043a52dea51f3b2d462026e1b11a90caa4abbc9dda"
)

assert container["image"] == expected
assert container["imagePullPolicy"] == "IfNotPresent"
assert "nvidia.com/gpu" not in container["resources"]["requests"]
assert "nvidia.com/gpu" not in container["resources"]["limits"]
assert not pod.get("volumes")

assert service["spec"]["type"] == "ClusterIP"
assert service["spec"]["ports"][0]["port"] == 8001

print("PASS | Pinned Docker Hub Agent image")
print("PASS | Agent CPU-only configuration")
print("PASS | Agent ClusterIP Service")

before = load("inference-before.json")
after = load("inference-after.json")

assert before["metadata"]["uid"] == after["metadata"]["uid"]
assert before["metadata"]["generation"] == after["metadata"]["generation"]
assert before["spec"] == after["spec"]
assert after["status"].get("readyReplicas") == 1

def inference_pods(stage):
    result = {}

    for obj in load(f"pods-{stage}.json")["items"]:
        meta = obj["metadata"]

        if meta.get("labels", {}).get(
            "app.kubernetes.io/component"
        ) != "inference":
            continue

        result[meta["name"]] = {
            "uid": meta["uid"],
            "containers": {
                c["name"]: {
                    "containerID": c.get("containerID"),
                    "restartCount": c["restartCount"],
                    "ready": c["ready"]
                }
                for c in obj["status"].get(
                    "containerStatuses", []
                )
            }
        }

    return result

before = inference_pods("before")
after = inference_pods("after")

assert len(before) == 1
assert before == after

print("PASS | Existing Inference Deployment preserved")
print("PASS | Existing Inference Pod and container preserved")
print("PASS | No additional Inference restarts")
print("AGENT_RESOURCE_CREATION_PASS")
PY

    python3 -IBu "$run/validate.py" "$run"

    printf '\n========== Operator V3 Reconciliation ==========\n'

    k logs deployment/minimind-operator --tail=20

    printf '\n========== Recent Kubernetes Events ==========\n'

    k get events --sort-by=.metadata.creationTimestamp | tail -30

    printf '\n========== Final Status ==========\n'

    echo "STEP 140f.9c AGENT ENABLEMENT PASS"
    echo "Agent enabled: YES"
    echo "Agent Deployment created by Operator: YES"
    echo "Agent Service created by Operator: YES"
    echo "Manual image pre-pull: NO"
    echo "GPU requested by Agent: NO"
    echo "Existing Inference modified: NO"
    echo "Additional Inference restarts: NO"
    echo "Agent readiness: PENDING VERIFICATION"

} 2>&1 | tee "$run/deploy.log"

(
    cd "$run"
    sha256sum *.json *.py deploy.log > SHA256SUMS
    sha256sum --strict -c SHA256SUMS
)
