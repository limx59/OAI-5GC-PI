#!/usr/bin/env bash

set -euo pipefail
umask 077

cd "$(git rev-parse --show-toplevel)"

test "$(git branch --show-current)" = k3s
test "$(kubectl config current-context)" = default

state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"

prev="$state/operator140e1_QAlw8ieF"
diagnostic="$state/operator140e1c_BvC3KuCc"
candidate="$state/inference140c3_ocYdqLsz"

test "$(cat "$diagnostic/exit.code")" = 0

run=$(mktemp -d "$state/operator140e1d_XXXXXXXX")

echo "Run directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

{
    printf '\n========== Previous Diagnostic Evidence ==========\n'

    (
        cd "$diagnostic"
        sha256sum --strict -c SHA256SUMS
    )

    printf '\n========== Current Operator Baseline ==========\n'

    kubectl --context default \
        -n minimind get deployment minimind-operator \
        -o json > "$run/operator-before.json"

    printf '\n========== Generate Complete Replacement ==========\n'

    python3 -IBu - "$prev" "$run" <<'PY'
import copy
import json
import sys
from pathlib import Path

previous = Path(sys.argv[1])
root = Path(sys.argv[2])

before = json.loads(
    (root / "operator-before.json").read_text()
)

desired = json.loads(
    (previous / "operator-deployment.json").read_text()
)

assert before["metadata"]["name"] == "minimind-operator"
assert before["metadata"]["namespace"] == "minimind"
assert before["status"]["readyReplicas"] == 1

obj = copy.deepcopy(before)

obj.pop("status", None)
obj["metadata"].pop("managedFields", None)

pod = obj["spec"]["template"]["spec"]
container, = pod["containers"]

expected_pod = desired["spec"]["template"]["spec"]
expected_container, = expected_pod["containers"]

assert container["name"] == "operator"

assert container["image"] == (
    "docker.io/library/python:3.14-slim"
    "@sha256:6d1ef73b35eb9aa9e2e268517bc82e2e8ec7a74dbac397b46c70b020331084d0"
)

assert pod["nodeSelector"] == expected_pod["nodeSelector"]

assert pod["serviceAccountName"] == "minimind-operator"

assert {v["name"] for v in pod.get("volumes", [])} == {
    "operator-source"
}

assert {
    m["name"] for m in container.get("volumeMounts", [])
} == {"operator-source"}

container["image"] = expected_container["image"]
container["imagePullPolicy"] = "IfNotPresent"

container.pop("command", None)
container.pop("args", None)
container.pop("volumeMounts", None)

pod.pop("volumes", None)

pod["securityContext"]["runAsUser"] = 2000
pod["securityContext"]["runAsGroup"] = 0

assert obj["spec"]["strategy"]["type"] == "Recreate"

assert obj["metadata"]["resourceVersion"] == \
    before["metadata"]["resourceVersion"]

assert obj["metadata"]["uid"] == \
    before["metadata"]["uid"]

with (root / "operator-replace.json").open("x") as f:
    json.dump(obj, f, indent=2)
    f.write("\n")

rollback = copy.deepcopy(before)
rollback.pop("status", None)
rollback["metadata"].pop("managedFields", None)

with (root / "operator-v1-rollback.json").open("x") as f:
    json.dump(rollback, f, indent=2)
    f.write("\n")

print("PASS | Deployment UID preserved")
print("PASS | ResourceVersion concurrency protection")
print("PASS | Existing node placement preserved")
print("PASS | Operator V2 image selected")
print("PASS | Legacy ConfigMap volumes removed")
print("PASS | Legacy operator mounts removed")
print("PASS | Numeric UID/GID configured")
print("PASS | V1 rollback configuration saved")
PY

    printf '\n========== Replacement Server Dry Run ==========\n'

    kubectl --context default replace \
        --dry-run=server \
        --field-manager=minimind-operator-deployment \
        -f "$run/operator-replace.json" \
        -o json > "$run/operator-replace-dryrun.json"

    printf '\n========== Validate Replacement Result ==========\n'

    python3 -IBu - "$run" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

def load(name):
    return json.loads((root / name).read_text())

before = load("operator-before.json")
desired = load("operator-replace.json")
after = load("operator-replace-dryrun.json")

pod = after["spec"]["template"]["spec"]
container, = pod["containers"]

expected = desired["spec"]["template"]["spec"]["containers"][0]

checks = {
    "Deployment UID preserved":
        before["metadata"]["uid"] == after["metadata"]["uid"],

    "Deployment selector preserved":
        before["spec"]["selector"] == after["spec"]["selector"],

    "Operator V2 image":
        container["image"] == expected["image"],

    "Target node":
        pod["nodeSelector"]["kubernetes.io/hostname"] == "p16v-wsl",

    "AMD64 architecture":
        pod["nodeSelector"]["kubernetes.io/arch"] == "amd64",

    "UID 2000":
        pod["securityContext"]["runAsUser"] == 2000,

    "GID 0":
        pod["securityContext"]["runAsGroup"] == 0,

    "Non-root":
        pod["securityContext"]["runAsNonRoot"] is True,

    "Read-only root filesystem":
        container["securityContext"]["readOnlyRootFilesystem"] is True,

    "Privilege escalation disabled":
        container["securityContext"]["allowPrivilegeEscalation"] is False,

    "All capabilities dropped":
        "ALL" in container["securityContext"]["capabilities"]["drop"],

    "Legacy command removed":
        not container.get("command"),

    "Legacy args removed":
        not container.get("args"),

    "Legacy ConfigMap volumes removed":
        not pod.get("volumes"),

    "Legacy operator mounts removed":
        not container.get("volumeMounts"),

    "Recreate strategy":
        after["spec"]["strategy"]["type"] == "Recreate",

    "ServiceAccount preserved":
        pod["serviceAccountName"] == "minimind-operator",

    "Complete desired spec preserved":
        after["spec"] == desired["spec"]
}

for name, result in checks.items():
    print("PASS" if result else "FAIL", "|", name)

failed = [name for name, result in checks.items() if not result]

assert not failed, failed

print(f"OPERATOR_REPLACE_DRYRUN_PASS | {len(checks)}/{len(checks)}")
PY

    printf '\n========== Prepare Upgrade Bundle ==========\n'

    (
        cd "$candidate"

        sha256sum --strict -c - <<'SUMS'
9696a1173317891c0f989571940ad1f7f03dedb2226f7a7aa79ca44f7b9d9edb  minimind-crd.yaml
1560aee9d79c9ffa8e7881c2c06022cf8816010f526ec47b7c43f813e34ce22c  operator-rbac.yaml
980bd56318783c3b4a8125569a3c702f3b63765b8acf1dac03a182f7c92f2b37  minimind.yaml
SUMS
    )

    cp "$candidate/minimind-crd.yaml" "$run/"
    cp "$candidate/operator-rbac.yaml" "$run/"
    cp "$candidate/minimind.yaml" "$run/"

    printf '\n========== Verify Live Deployment Preservation ==========\n'

    kubectl --context default \
        -n minimind get deployment minimind-operator \
        -o json > "$run/operator-after.json"

    python3 -IBu - "$run" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

before = json.loads(
    (root / "operator-before.json").read_text()
)

after = json.loads(
    (root / "operator-after.json").read_text()
)

assert before["metadata"]["uid"] == after["metadata"]["uid"]
assert before["spec"] == after["spec"]

print("PASS | Live Operator deployment unchanged")
PY

    printf '\n========== Current Operator Status ==========\n'

    kubectl --context default \
        -n minimind get deployment,pod,job,pvc -o wide

    kubectl --context default \
        -n minimind logs deployment/minimind-operator \
        -c operator --tail=5

    printf '\n========== Final Status ==========\n'

    echo "STEP 140e.1d OPERATOR REPLACE DRYRUN PASS"
    echo "Upgrade bundle prepared: YES"
    echo "V1 rollback configuration saved: YES"
    echo "Kubernetes resources modified: NO"
    echo "Operator restarted: NO"
    echo "Images pulled: NO"
    echo "GPU requested: NO"
    echo "Model files modified: NO"
    echo "Host users created: NO"

} 2>&1 | tee "$run/prepare.log"

(
    cd "$run"
    sha256sum *.json *.yaml prepare.log > SHA256SUMS
    sha256sum --strict -c SHA256SUMS
)
