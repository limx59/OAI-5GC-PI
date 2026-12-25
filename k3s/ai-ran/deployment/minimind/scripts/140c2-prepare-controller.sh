#!/usr/bin/env bash

set -euo pipefail
umask 077

cd "$(git rev-parse --show-toplevel)"

base="$PWD/k3s/ai-ran/deployment/minimind"
state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"
prev="$state/${1:?Previous preparation directory required}"

test "$(git branch --show-current)" = k3s
test "$(cat "$prev/exit.code")" = 0

run=$(mktemp -d "$state/inference140c2_XXXXXXXX")

echo "Run directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

{
    printf '\n========== Previous Preparation Evidence ==========\n'

    (
        cd "$prev"
        sha256sum --strict -c SHA256SUMS
    )

    sha256sum --strict -c "$prev/source.SHA256SUMS"
    sha256sum --strict -c "$prev/operator-before.SHA256SUMS"

    printf '\n========== Generate Extended Controller ==========\n'

    python3 -IBu - "$base" "$run" <<'PY'
import sys
from pathlib import Path

base = Path(sys.argv[1])
run = Path(sys.argv[2])

source = (
    base / "scripts/minimind_operator.py"
).read_text()

extension = '''
DEPLOYMENTS = "/apis/apps/v1/namespaces/minimind/deployments"
SERVICES = "/api/v1/namespaces/minimind/services"
INFERENCE_NAME = "minimind-inference"

def owned_by(obj, uid):
    return any(
        ref.get("apiVersion") == VERSION
        and ref.get("kind") == "MiniMind"
        and ref.get("name") == "full1280"
        and ref.get("uid") == uid
        and ref.get("controller") is True
        for ref in obj["metadata"].get("ownerReferences", [])
    )

def inference_resource(template, uid, kind):
    obj = copy.deepcopy(template)

    if obj["kind"] != kind:
        raise ValueError("Unexpected inference resource kind")

    meta = obj["metadata"]

    if (
        meta["name"] != INFERENCE_NAME
        or meta["namespace"] != "minimind"
    ):
        raise ValueError("Unexpected inference resource identity")

    obj.pop("status", None)

    obj["metadata"] = {
        "name": INFERENCE_NAME,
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

def reconcile_inference(cr, report, request, templates):
    if not cr["spec"].get("inference", {}).get("enabled", False):
        return report("MetadataReady", "ModelJobComplete")

    if templates is None:
        return report("Degraded", "InferenceTemplatesMissing")

    uid = cr["metadata"]["uid"]

    deployment = request(
        "GET", DEPLOYMENTS + "/" + INFERENCE_NAME
    )

    service = request(
        "GET", SERVICES + "/" + INFERENCE_NAME
    )

    for obj in (deployment, service):
        if obj is None:
            continue

        if not owned_by(obj, uid):
            return report(
                "Degraded", "InferenceOwnershipConflict"
            )

        if obj["metadata"].get("deletionTimestamp"):
            return report(
                "Pending", "InferenceResourceTerminating"
            )

    if deployment is None:
        request(
            "POST",
            DEPLOYMENTS,
            inference_resource(
                templates["deployment"], uid, "Deployment"
            )
        )

        return report(
            "Initializing", "InferenceDeploymentCreated"
        )

    if service is None:
        request(
            "POST",
            SERVICES,
            inference_resource(
                templates["service"], uid, "Service"
            )
        )

        return report(
            "Initializing", "InferenceServiceCreated"
        )

    status = deployment.get("status", {})
    generation = deployment["metadata"]["generation"]

    if status.get("observedGeneration", 0) < generation:
        return report("Initializing", "InferenceStarting")

    conditions = status.get("conditions", [])

    if any(
        c.get("type") == "Progressing"
        and c.get("status") == "False"
        and c.get("reason") == "ProgressDeadlineExceeded"
        for c in conditions
    ):
        return report("Degraded", "InferenceUnavailable")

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
        return report("Ready", "InferenceReady")

    return report("Initializing", "InferenceStarting")

'''

old = "def reconcile(template, request=api):"

new = (
    extension
    + "\n"
    + "def reconcile(template, request=api, inference_templates=None):"
)

assert source.count(old) == 1

source = source.replace(old, new)

old = '''    if "Complete" in flags:
        return report(
            "MetadataReady",
            "ModelJobComplete"
        )'''

new = '''    if "Complete" in flags:
        return reconcile_inference(
            cr, report, request, inference_templates
        )'''

assert source.count(old) == 1

source = source.replace(old, new)

old = '''    while True:
        try:'''

new = '''    inference_templates = {
        "deployment": json.loads(
            Path("/operator/inference-deployment.json").read_text()
        ),
        "service": json.loads(
            Path("/operator/inference-service.json").read_text()
        )
    }

    while True:
        try:'''

assert source.count(old) == 1

source = source.replace(old, new)

old = "reconcile(template),"

new = "reconcile(template, inference_templates=inference_templates),"

assert source.count(old) == 1

source = source.replace(old, new)


compile(source, "minimind_operator_v2.py", "exec")

with (run / "minimind_operator_v2.py").open("x") as f:
    f.write(source)

print("Extended controller generated")
print("Python syntax validation PASS")
PY

    printf '\n========== Controller Changes ==========\n'

    diff -u \
        "$base/scripts/minimind_operator.py" \
        "$run/minimind_operator_v2.py" || test "$?" = 1

    printf '\n========== Existing Operator Preservation ==========\n'

    sha256sum --strict -c "$prev/operator-before.SHA256SUMS"

    printf '\n========== Existing Inference Template Preservation ==========\n'

    sha256sum --strict -c "$prev/source.SHA256SUMS"

    printf '\n========== Final Status ==========\n'

    echo "STEP 140c.2 CONTROLLER CANDIDATE PREPARATION PASS"
    echo "Original controller modified: NO"
    echo "Kubernetes resources modified: NO"
    echo "Operator restarted: NO"
    echo "Images pulled: NO"
    echo "GPU requested: NO"
    echo "Model files modified: NO"
    echo "Host users created: NO"

} 2>&1 | tee "$run/prepare.log"

(
    cd "$run"

    sha256sum \
        prepare.log \
        minimind_operator_v2.py > SHA256SUMS

    sha256sum --strict -c SHA256SUMS
)
