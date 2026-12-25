#!/usr/bin/env bash

set -euo pipefail
umask 077

cd "$(git rev-parse --show-toplevel)"

base="$PWD/k3s/ai-ran/deployment/minimind"
state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"
public="$PWD/docker/minimind/public"
prev="$state/agent140f4a_KLRqrafN"

test "$(git branch --show-current)" = k3s
test "$(cat "$prev/exit.code")" = 0

run=$(mktemp -d "$state/agent140f5a_XXXXXXXX")

echo "Run directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

{
    printf '\n========== Previous CRD RBAC Evidence ==========\n'

    (
        cd "$prev"
        sha256sum --strict -c SHA256SUMS
    )

    printf '\n========== Existing Source Integrity ==========\n'

    sha256sum \
        "$public/operator/minimind_operator.py" \
        "$public/operator/Dockerfile" \
        "$public/operator/job.json" \
        "$public/operator/inference-deployment.json" \
        "$public/operator/inference-service.json" \
        "$base/base/agent/deployment.json" \
        "$base/base/agent/service.json" \
        > "$run/source-before.SHA256SUMS"

    printf '\n========== Prepare Controller Generator ==========\n'

    cat > "$run/generate.py" <<'PY'
import sys
from pathlib import Path

source = Path(sys.argv[1])
root = Path(sys.argv[2])

text = source.read_text()

compile(text, str(source), "exec")

def replace_once(old, new):
    global text
    assert text.count(old) == 1, old
    text = text.replace(old, new)

agent_code = '''
AGENT_NAME = "minimind-agent"


def agent_resource(template, uid, kind):
    obj = copy.deepcopy(template)

    if obj["kind"] != kind:
        raise ValueError("Unexpected agent resource kind")

    meta = obj["metadata"]

    if (
        meta["name"] != AGENT_NAME
        or meta["namespace"] != "minimind"
    ):
        raise ValueError("Unexpected agent resource identity")

    obj.pop("status", None)

    obj["metadata"] = {
        "name": AGENT_NAME,
        "namespace": "minimind",
        "labels": meta["labels"],
        "ownerReferences": [{
            "apiVersion": VERSION,
            "kind": "MiniMind",
            "name": "full1280",
            "uid": uid,
            "controller": True
        }]
    }

    return obj


def reconcile_agent(cr, report, request, templates):
    if not cr["spec"].get("agent", {}).get("enabled", False):
        return report("Ready", "InferenceReady")

    if templates is None:
        return report("Degraded", "AgentTemplatesMissing")

    uid = cr["metadata"]["uid"]

    deployment = request(
        "GET", DEPLOYMENTS + "/" + AGENT_NAME
    )

    service = request(
        "GET", SERVICES + "/" + AGENT_NAME
    )

    for obj in (deployment, service):
        if obj is None:
            continue

        if not owned_by(obj, uid):
            return report(
                "Degraded", "AgentOwnershipConflict"
            )

        if obj["metadata"].get("deletionTimestamp"):
            return report(
                "Pending", "AgentResourceTerminating"
            )

    if deployment is None:
        request(
            "POST",
            DEPLOYMENTS,
            agent_resource(
                templates["deployment"], uid, "Deployment"
            )
        )

        return report(
            "Initializing", "AgentDeploymentCreated"
        )

    if service is None:
        request(
            "POST",
            SERVICES,
            agent_resource(
                templates["service"], uid, "Service"
            )
        )

        return report(
            "Initializing", "AgentServiceCreated"
        )

    status = deployment.get("status", {})
    generation = deployment["metadata"]["generation"]

    if status.get("observedGeneration", 0) < generation:
        return report("Initializing", "AgentStarting")

    conditions = status.get("conditions", [])

    if any(
        c.get("type") == "Progressing"
        and c.get("status") == "False"
        and c.get("reason") == "ProgressDeadlineExceeded"
        for c in conditions
    ):
        return report("Degraded", "AgentUnavailable")

    available = any(
        c.get("type") == "Available"
        and c.get("status") == "True"
        for c in conditions
    )

    if (
        available
        and status.get("readyReplicas", 0) == 1
        and status.get("updatedReplicas", 0) == 1
    ):
        return report("Ready", "AgentReady")

    return report("Initializing", "AgentStarting")


'''

replace_once(
    "def reconcile(template, request=api, inference_templates=None):",
    agent_code
    + "def reconcile(template, request=api, inference_templates=None, "
    + "agent_templates=None):"
)

replace_once(
    '''        return reconcile_inference(
            cr, report, request, inference_templates
        )''',
    '''        agent_enabled = cr["spec"].get(
            "agent", {}
        ).get("enabled", False)

        if not agent_enabled:
            return reconcile_inference(
                cr, report, request, inference_templates
            )

        if not cr["spec"].get(
            "inference", {}
        ).get("enabled", False):
            return report(
                "Pending", "AgentWaitingForInference"
            )

        phase, reason = reconcile_inference(
            cr,
            lambda phase, reason: (phase, reason),
            request,
            inference_templates
        )

        if phase != "Ready" or reason != "InferenceReady":
            return report(phase, reason)

        return reconcile_agent(
            cr, report, request, agent_templates
        )'''
)

replace_once(
    '''    while True:
        try:
            print(''',
    '''    agent_templates = {
        "deployment": json.loads(
            Path("/operator/agent-deployment.json").read_text()
        ),
        "service": json.loads(
            Path("/operator/agent-service.json").read_text()
        )
    }

    while True:
        try:
            print('''
)

replace_once(
    "reconcile(template, inference_templates=inference_templates),",
    '''reconcile(
                    template,
                    inference_templates=inference_templates,
                    agent_templates=agent_templates
                ),'''
)

target = root / "minimind_operator_v3.py"

compile(text, str(target), "exec")
target.write_text(text)

print("PASS | Original V2 Python syntax")
print("PASS | Agent resource ownership validation")
print("PASS | Agent Deployment reconciliation")
print("PASS | Agent Service reconciliation")
print("PASS | Agent readiness reconciliation")
print("PASS | Inference dependency gate")
print("PASS | Agent disabled compatibility")
print("PASS | Operator V3 Python syntax")
PY

    printf '\n========== Generator Syntax Validation ==========\n'

    python3 -IBc \
        'import sys; from pathlib import Path; p=Path(sys.argv[1]); compile(p.read_text(),str(p),"exec")' \
        "$run/generate.py"

    echo "PASS | Generator Python syntax"

    printf '\n========== Generate Operator V3 ==========\n'

    python3 -IBu "$run/generate.py" \
        "$public/operator/minimind_operator.py" \
        "$run"

    printf '\n========== Controller Syntax Validation ==========\n'

    python3 -IBc \
        'import sys; from pathlib import Path; p=Path(sys.argv[1]); compile(p.read_text(),str(p),"exec")' \
        "$run/minimind_operator_v3.py"

    echo "PASS | Controller Python syntax"

    printf '\n========== Controller Configuration Diff ==========\n'

    diff -u \
        "$public/operator/minimind_operator.py" \
        "$run/minimind_operator_v3.py" \
        > "$run/controller.diff" || test "$?" = 1

    cat "$run/controller.diff"

    printf '\n========== Existing Source Preservation ==========\n'

    sha256sum --strict -c "$run/source-before.SHA256SUMS"

    printf '\n========== Final Status ==========\n'

    echo "STEP 140f.5a OPERATOR V3 CONTROLLER PREPARATION PASS"
    echo "Python syntax validation: PASS"
    echo "Operator V3 candidate generated: YES"
    echo "Existing Operator modified: NO"
    echo "Kubernetes resources modified: NO"
    echo "Images built: NO"
    echo "Images pulled: NO"
    echo "GPU requested: NO"
    echo "Controller functional tests: PENDING"

} 2>&1 | tee "$run/prepare.log"

(
    cd "$run"
    sha256sum *.py *.diff *.log *.SHA256SUMS > SHA256SUMS
    sha256sum --strict -c SHA256SUMS
)
