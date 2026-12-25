#!/usr/bin/env bash

set -euo pipefail
umask 077

cd "$(git rev-parse --show-toplevel)"

state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"
prev="$state/agent140f9c_JuR1BpKF"

test "$(cat "$prev/exit.code")" = 0

run=$(mktemp -d "$state/agent140f9d_XXXXXXXX")

echo "Run directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

k() {
    kubectl --context default -n minimind "$@"
}

{
    printf '\n========== Previous Deployment Evidence ==========\n'

    (
        cd "$prev"
        sha256sum --strict -c SHA256SUMS
    )

    printf '\n========== Prepare Rollout Validator ==========\n'

    cat > "$run/validate.py" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
prev = Path(sys.argv[2])

def load(name):
    return json.loads((root / name).read_text())

cr = load("minimind-after.json")

assert cr["spec"]["agent"]["enabled"] is True
assert cr["spec"]["inference"]["enabled"] is True
assert cr["status"]["phase"] == "Ready"
assert cr["status"]["reason"] == "AgentReady"
assert cr["status"]["observedGeneration"] == cr["metadata"]["generation"]

print("PASS | MiniMind CR AgentReady")

for name in ("operator", "inference", "agent"):
    obj = load(f"{name}-deployment.json")
    status = obj["status"]

    assert status.get("readyReplicas") == 1
    assert status.get("updatedReplicas") == 1
    assert status.get("availableReplicas") == 1
    assert status["observedGeneration"] == obj["metadata"]["generation"]

    print(f"PASS | {name} Deployment ready")

pods = load("pods-after.json")["items"]

agents = [
    p for p in pods
    if p["metadata"].get("labels", {}).get(
        "app.kubernetes.io/component"
    ) == "agent"
    and not p["metadata"].get("deletionTimestamp")
]

assert len(agents) == 1

agent = agents[0]

assert agent["spec"]["nodeName"] == "p16v-wsl"
assert agent["status"]["phase"] == "Running"

container, = agent["status"]["containerStatuses"]

assert container["ready"] is True
assert container["state"].get("running") is not None
assert container["restartCount"] == 0
assert container.get("imageID")

print("PASS | Agent Pod running on p16v-wsl")
print("PASS | Agent container ready")
print("PASS | Agent restart count: 0")
print("Agent image ID:", container["imageID"])
print("Agent Pod IP:", agent["status"]["podIP"])

service = load("agent-service.json")

assert service["spec"]["type"] == "ClusterIP"
assert service["spec"]["ports"][0]["port"] == 8001

endpoints = load("agent-endpoints.json")["items"]

ready_addresses = {
    address
    for item in endpoints
    for endpoint in item.get("endpoints", [])
    if endpoint.get("conditions", {}).get("ready") is True
    for address in endpoint.get("addresses", [])
}

assert agent["status"]["podIP"] in ready_addresses

print("PASS | Agent Service ready endpoint")
print("Agent ClusterIP:", service["spec"]["clusterIP"])

def inference_identity(items):
    return {
        p["metadata"]["uid"]: {
            c["name"]: (
                c.get("containerID"),
                c["restartCount"]
            )
            for c in p["status"].get("containerStatuses", [])
        }
        for p in items
        if p["metadata"].get("labels", {}).get(
            "app.kubernetes.io/component"
        ) == "inference"
    }

before = json.loads(
    (prev / "pods-before.json").read_text()
)["items"]

assert len(inference_identity(before)) == 1
assert inference_identity(before) == inference_identity(pods)

print("PASS | Existing Inference container preserved")
print("PASS | No additional Inference restarts")

events = load("agent-events.json")["items"]

uid = agent["metadata"]["uid"]

pull_events = [
    e for e in events
    if e.get("involvedObject", {}).get("uid") == uid
    and e.get("reason") in ("Pulling", "Pulled")
]

for event in pull_events:
    print(
        "IMAGE EVENT |",
        event["reason"],
        event.get("message", "")
    )

if any(
    e.get("reason") == "Pulled"
    and "Successfully pulled image" in e.get("message", "")
    for e in pull_events
):
    print("PASS | Online image pull confirmed")
else:
    print("NOTICE | Online download not confirmed by retained events")

print("AGENT_ROLLOUT_VALIDATION_PASS")
PY

    printf '\n========== Python Syntax Validation ==========\n'

    python3 -IBc \
        'import sys; from pathlib import Path; p=Path(sys.argv[1]); compile(p.read_text(),str(p),"exec")' \
        "$run/validate.py"

    echo "PASS | Python syntax"

    printf '\n========== Monitor Agent Online Rollout ==========\n'

    k rollout status deployment/minimind-agent \
        --timeout=600s

    printf '\n========== Wait For Operator Reconciliation ==========\n'

    k wait \
        --for=jsonpath='{.status.reason}'=AgentReady \
        minimind/full1280 \
        --timeout=120s

    printf '\n========== Capture Deployment Evidence ==========\n'

    for name in operator inference agent; do
        k get deployment "minimind-$name" -o json \
            > "$run/$name-deployment.json"
    done

    k get pods -o json \
        > "$run/pods-after.json"

    k get minimind full1280 -o json \
        > "$run/minimind-after.json"

    k get service minimind-agent -o json \
        > "$run/agent-service.json"

    k get endpointslices \
        -l kubernetes.io/service-name=minimind-agent \
        -o json > "$run/agent-endpoints.json"

    k get events -o json \
        > "$run/agent-events.json"

    printf '\n========== JSON Syntax Validation ==========\n'

    for p in "$run"/*.json; do
        python3 -m json.tool "$p" > /dev/null
        echo "PASS | $(basename "$p")"
    done

    printf '\n========== Validate Agent Rollout ==========\n'

    python3 -IBu "$run/validate.py" "$run" "$prev"

    printf '\n========== Agent Startup Logs ==========\n'

    k logs deployment/minimind-agent --tail=50

    printf '\n========== Operator V3 Reconciliation ==========\n'

    k logs deployment/minimind-operator --tail=20

    printf '\n========== Current MiniMind Resources ==========\n'

    k get deployment,pod,service,job,pvc -o wide

    printf '\n========== MiniMind Custom Resource ==========\n'

    k get minimind full1280 -o yaml

    printf '\n========== Final Status ==========\n'

    echo "STEP 140f.9d AGENT ROLLOUT PASS"
    echo "Python syntax validation: PASS"
    echo "JSON syntax validation: PASS"
    echo "Agent Deployment ready: YES"
    echo "Agent Service ready: YES"
    echo "MiniMind CR AgentReady: YES"
    echo "Agent container restarts: 0"
    echo "Additional Inference restarts: NO"
    echo "Manual image pre-pull: NO"
    echo "Kubernetes resource configuration modified: NO"
    echo "Agent API functional test: PENDING"

} 2>&1 | tee "$run/rollout.log"

(
    cd "$run"
    sha256sum *.json *.py rollout.log > SHA256SUMS
    sha256sum --strict -c SHA256SUMS
)
