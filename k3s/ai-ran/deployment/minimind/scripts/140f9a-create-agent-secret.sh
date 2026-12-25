#!/usr/bin/env bash

set -euo pipefail
set +x
umask 077
ulimit -c 0

cd "$(git rev-parse --show-toplevel)"

state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"
prev="$state/agent140f8e_xKcYmAeF"

test "$(git branch --show-current)" = k3s
test "$(cat "$prev/exit.code")" = 0

run=$(mktemp -d "$state/agent140f9a_XXXXXXXX")

echo "Run directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

{
    printf '\n========== Previous Regression Evidence ==========\n'

    (
        cd "$prev"
        sha256sum --strict -c SHA256SUMS
    )

    printf '\n========== Current MiniMind Status ==========\n'

    kubectl --context default -n minimind \
        get deployment minimind-operator minimind-inference

    kubectl --context default -n minimind \
        get minimind full1280 -o json \
        > "$run/minimind-before.json"

    printf '\n========== Secret Preparation ==========\n'

    cat > "$run/create-secret.py" <<'PY'
import base64
import hmac
import json
import secrets
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1])

cr = json.loads(
    (root / "minimind-before.json").read_text()
)

assert cr["spec"]["inference"]["enabled"] is True
assert not cr["spec"].get("agent", {}).get("enabled", False)
assert cr["status"]["phase"] == "Ready"
assert cr["status"]["reason"] == "InferenceReady"
assert cr["status"]["observedGeneration"] == cr["metadata"]["generation"]

print("PASS | Inference ready")
print("PASS | Agent remains disabled")

kubectl = [
    "kubectl",
    "--context", "default",
    "-n", "minimind"
]

def execute(args, payload=None):
    result = subprocess.run(
        kubectl + args,
        input=payload,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE
    )

    if result.returncode != 0:
        raise RuntimeError(
            f"Kubernetes operation failed: {args[0]}"
        )

    return result.stdout

existing = execute([
    "get", "secret", "minimind-agent-auth",
    "--ignore-not-found", "-o", "name"
])

assert not existing.strip()

print("PASS | No existing Agent Secret")

inference = json.loads(execute([
    "get", "secret", "minimind-inference-auth",
    "-o", "json"
]))

inference_key = base64.b64decode(
    inference["data"]["VLLM_API_KEY"],
    validate=True
)

assert len(inference_key) >= 32

agent_key = secrets.token_hex(32).encode()

assert len(agent_key) == 64
assert not hmac.compare_digest(
    inference_key, agent_key
)

print("PASS | Independent Agent credential generated")

manifest = {
    "apiVersion": "v1",
    "kind": "Secret",
    "metadata": {
        "name": "minimind-agent-auth",
        "namespace": "minimind"
    },
    "type": "Opaque",
    "data": {
        "AGENT_API_KEY": base64.b64encode(
            agent_key
        ).decode()
    }
}

payload = json.dumps(manifest).encode()

execute([
    "create",
    "--dry-run=server",
    "-f", "-"
], payload)

print("PASS | Secret server dry run")

execute([
    "create",
    "-f", "-"
], payload)

print("PASS | Agent Secret created")

created = json.loads(execute([
    "get", "secret", "minimind-agent-auth",
    "-o", "json"
]))

assert created["type"] == "Opaque"
assert set(created["data"]) == {"AGENT_API_KEY"}

actual = base64.b64decode(
    created["data"]["AGENT_API_KEY"],
    validate=True
)

assert hmac.compare_digest(actual, agent_key)
assert not hmac.compare_digest(actual, inference_key)

print("PASS | Agent Secret integrity")
print("PASS | Agent and Inference credentials differ")
print("AGENT_SECRET_VALIDATION_PASS")
PY

    printf '\n========== Python Syntax Validation ==========\n'

    python3 -IBc \
        'import sys; from pathlib import Path; p=Path(sys.argv[1]); compile(p.read_text(),str(p),"exec")' \
        "$run/create-secret.py"

    echo "PASS | Python syntax"

    printf '\n========== Create Agent API Secret ==========\n'

    python3 -IBu "$run/create-secret.py" "$run"

    printf '\n========== Secret Metadata Verification ==========\n'

    kubectl --context default -n minimind \
        get secret \
        minimind-inference-auth \
        minimind-agent-auth

    printf '\n========== Agent Secret Key Name ==========\n'

    kubectl --context default -n minimind \
        get secret minimind-agent-auth \
        -o go-template='{{range $k,$v := .data}}{{printf "%s\n" $k}}{{end}}'

    printf '\n========== Verify Agent Remains Disabled ==========\n'

    test -z "$(kubectl --context default -n minimind \
        get deployment minimind-agent \
        --ignore-not-found -o name)"

    test -z "$(kubectl --context default -n minimind \
        get service minimind-agent \
        --ignore-not-found -o name)"

    printf '\n========== Final Status ==========\n'

    echo "STEP 140f.9a AGENT API SECRET CREATION PASS"
    echo "Python syntax validation: PASS"
    echo "Secret server dry run: PASS"
    echo "Agent API Secret created: YES"
    echo "Independent credentials verified: YES"
    echo "API credentials printed: NO"
    echo "API credentials saved locally: NO"
    echo "Existing Inference Secret modified: NO"
    echo "Agent enabled: NO"
    echo "Agent Deployment created: NO"
    echo "Images pulled: NO"
    echo "GPU requested: NO"

} 2>&1 | tee "$run/prepare.log"

(
    cd "$run"
    sha256sum *.py *.json prepare.log > SHA256SUMS
    sha256sum --strict -c SHA256SUMS
)
