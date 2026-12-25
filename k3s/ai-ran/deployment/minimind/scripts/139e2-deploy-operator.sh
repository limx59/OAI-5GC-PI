#!/usr/bin/env bash

set -euo pipefail

umask 077

cd "$(git rev-parse --show-toplevel)"

test "$(git branch --show-current)" = k3s

base="$PWD/k3s/ai-ran/deployment/minimind"

state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"

prev="$state/${1:?Previous preflight directory required}"

config="$state/${2:?Previous configuration directory required}"

node="${3:?Target node required}"

ctx="${4:?Kubernetes context required}"

git check-ignore -q "$state/deploy.log"

run=$(mktemp -d "$state/operator139e2_XXXXXXXX")

echo "Deployment directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

{
    printf '\n========== Previous Deployment Evidence ==========\n'

    test "$(cat "$prev/exit.code")" = 0

    test "$(cat "$config/exit.code")" = 0

    (
        cd "$prev"

        sha256sum --strict -c SHA256SUMS
    )

    (
        cd "$base"

        sha256sum --strict -c "$config/source.SHA256SUMS"
    )

    echo "Previous deployment integrity PASS"

    python3 -IBu - "$prev" "$run" "$node" "$ctx" <<'PY'
import json
import re
import subprocess
import sys
import time
from pathlib import Path

previous = Path(sys.argv[1])
run = Path(sys.argv[2])
node = sys.argv[3]
ctx = sys.argv[4]

ns = "minimind"
crd = "miniminds.ai-ran.example.org"
instance = "full1280"
operator = "minimind-operator"
pv = "minimind-model-pv"
pvc = "minimind-model-pvc"
job = "minimind-model-init"

runtime = json.loads(
    (previous / "operator-runtime-pin.json").read_text()
)

def require(ok, message):
    if not ok:
        raise RuntimeError(message)

def k(*args, data=None):
    return subprocess.check_output(
        [
            "kubectl",
            "--context", ctx,
            "--request-timeout=30s",
            *args
        ],
        input=data,
        text=True
    ).strip()

def get(*args):
    return json.loads(k("get", *args, "-o", "json"))

def wait(label, timeout, probe):
    deadline = time.monotonic() + timeout

    while time.monotonic() < deadline:
        if probe():
            print("PASS |", label)
            return

        print("Waiting:", label, flush=True)

        time.sleep(5)

    raise RuntimeError("TIMEOUT | " + label)

def absent(kind, name):
    return not k(
        "get", kind, name,
        "--ignore-not-found",
        "-o", "name"
    )

print("\n========== Kubernetes Baseline ==========")

require(
    k("get", "--raw=/readyz") == "ok",
    "API Server not ready"
)

target = get("node", node)

require(
    any(
        c["type"] == "Ready"
        and c["status"] == "True"
        for c in target["status"]["conditions"]
    ),
    "Target node not ready"
)

require(
    not target["spec"].get("unschedulable", False),
    "Target node unschedulable"
)

require(
    target["metadata"]["labels"].get(
        "kubernetes.io/hostname"
    ) == node,
    "Target hostname mismatch"
)

require(
    target["metadata"]["labels"].get(
        "kubernetes.io/arch"
    ) == "amd64",
    "Target architecture mismatch"
)

for kind, name in (
    ("namespace", ns),
    ("crd", crd),
    ("pv", pv),
):
    require(
        absent(kind, name),
        "Existing resource: " + name
    )

print("API Server readiness PASS")
print("Target node readiness PASS")
print("Resource conflict check PASS")

print("\n========== Deployment Manifest Allowlist ==========")

text = (
    previous / "standalone-operator-pinned.yaml"
).read_text()

documents = {}

expected = {
    "Namespace": ns,
    "CustomResourceDefinition": crd,
    "PersistentVolume": pv,
    "PersistentVolumeClaim": pvc,
    "ServiceAccount": operator,
    "Role": operator,
    "RoleBinding": operator,
    "Deployment": operator,
    "MiniMind": instance,
    "ConfigMap": None,
}

for doc in re.split(
    r"^---[ \t]*$",
    text,
    flags=re.MULTILINE
):
    if not doc.strip():
        continue

    match = re.search(
        r"^kind:[ \t]+([A-Za-z]+)[ \t]*$",
        doc,
        re.MULTILINE
    )

    require(match is not None, "Missing resource kind")

    kind = match.group(1)

    require(
        kind in expected and kind not in documents,
        "Unexpected resource: " + kind
    )

    documents[kind] = doc.strip() + "\n"

require(
    set(documents) == set(expected),
    "Incomplete resource allowlist"
)

require(
    "replace-model-node" not in text
    and "replace-operator-node" not in text,
    "Unresolved node placeholders"
)

require(
    runtime["reference"] in documents["Deployment"],
    "Operator image digest mismatch"
)

for kind, doc in documents.items():
    with (run / (kind + ".yaml")).open("x") as f:
        f.write(doc)

    print("VERIFIED:", kind)

print("Resource allowlist PASS | 10/10")
print("Direct Model Job excluded PASS")

cluster_scoped = {
    "Namespace",
    "CustomResourceDefinition",
    "PersistentVolume",
}

def create(kind, dry=False):
    args = [
        "create",
        "--validate=strict"
    ]

    if dry:
        args.append("--dry-run=server")

    if kind not in cluster_scoped:
        args += ["-n", ns]

    obj = json.loads(
        k(
            *args,
            "-f", "-",
            "-o", "json",
            data=documents[kind]
        )
    )

    name = obj["metadata"]["name"]

    require(obj["kind"] == kind, "Resource kind mismatch")

    if expected[kind] is not None:
        require(
            name == expected[kind],
            "Resource name mismatch"
        )
    else:
        require(
            name.startswith("minimind-operator-source-"),
            "Unexpected ConfigMap name"
        )

    print(
        "DRY RUN" if dry else "CREATED",
        kind,
        name
    )

    return obj

try:
    print("\n========== Cluster Resource Server Dry Run ==========")

    for kind in (
        "CustomResourceDefinition",
        "Namespace",
        "PersistentVolume",
    ):
        create(kind, True)

    print("\n========== Register MiniMind CRD ==========")

    create("CustomResourceDefinition")

    print(
        k(
            "wait",
            "--for=condition=Established",
            "crd/" + crd,
            "--timeout=120s"
        )
    )

    print("\n========== Create MiniMind Namespace ==========")

    create("Namespace")

    wait(
        "Namespace Active",
        60,
        lambda: get("namespace", ns)["status"]["phase"]
        == "Active"
    )

    print("\n========== Namespaced Resource Server Dry Run ==========")

    for kind in (
        "PersistentVolumeClaim",
        "ServiceAccount",
        "Role",
        "RoleBinding",
        "ConfigMap",
        "Deployment",
        "MiniMind",
    ):
        create(kind, True)

    print("All resource server dry runs PASS")

    print("\n========== Create Persistent Model Storage ==========")

    volume = create("PersistentVolume")

    claim = create("PersistentVolumeClaim")

    def storage_ready():
        v = get("pv", pv)

        c = get("pvc", pvc, "-n", ns)

        if (
            v.get("status", {}).get("phase") != "Bound"
            or c.get("status", {}).get("phase") != "Bound"
        ):
            return False

        require(
            v["metadata"]["uid"]
            == volume["metadata"]["uid"],
            "PV identity changed"
        )

        require(
            c["metadata"]["uid"]
            == claim["metadata"]["uid"],
            "PVC identity changed"
        )

        require(
            v["spec"]["claimRef"]["uid"]
            == c["metadata"]["uid"],
            "PV/PVC binding UID mismatch"
        )

        require(
            c["spec"]["volumeName"] == pv,
            "Unexpected bound PV"
        )

        require(
            v["spec"]["persistentVolumeReclaimPolicy"]
            == "Retain",
            "Unexpected reclaim policy"
        )

        require(
            v["spec"]["local"]["path"]
            == "/var/lib/minimind/models/full1280-v1",
            "Unexpected model path"
        )

        require(
            v["spec"]["nodeAffinity"]["required"][
                "nodeSelectorTerms"
            ] == [
                {
                    "matchExpressions": [
                        {
                            "key": "kubernetes.io/hostname",
                            "operator": "In",
                            "values": [node]
                        }
                    ]
                }
            ],
            "Unexpected PV node affinity"
        )

        return True

    wait("PV/PVC Bound", 120, storage_ready)

    print("Persistent storage Retain policy PASS")

    print("\n========== Create Operator Identity and RBAC ==========")

    for kind in (
        "ServiceAccount",
        "Role",
        "RoleBinding",
        "ConfigMap",
    ):
        create(kind)

    identity = (
        "system:serviceaccount:"
        + ns + ":" + operator
    )

    checks = [
        (
            True,
            "get",
            "miniminds.ai-ran.example.org/full1280"
        ),
        (
            True,
            "get",
            "persistentvolumeclaims/" + pvc
        ),
        (
            True,
            "create",
            "jobs.batch"
        ),
        (
            False,
            "delete",
            "persistentvolumeclaims/" + pvc
        ),
        (
            False,
            "delete",
            "persistentvolumes/" + pv
        ),
        (
            False,
            "get",
            "secrets"
        ),
    ]

    for allowed, verb, resource in checks:
        result = subprocess.run(
            [
                "kubectl",
                "--context", ctx,
                "--request-timeout=30s",
                "auth", "can-i",
                verb, resource,
                "-n", ns,
                "--as=" + identity
            ],
            capture_output=True,
            text=True
        )

        require(
            result.stdout.strip()
            == ("yes" if allowed else "no"),
            "Unexpected RBAC result: "
            + verb + " " + resource
        )

        print(
            "RBAC PASS:",
            verb,
            resource,
            "allowed=" + str(allowed)
        )

    print("\n========== Start MiniMind Operator ==========")

    create("Deployment")

    print(
        k(
            "rollout", "status",
            "deployment/" + operator,
            "-n", ns,
            "--timeout=300s"
        )
    )

    pods = get(
        "pods",
        "-n", ns,
        "-l",
        "app.kubernetes.io/component=operator"
    )["items"]

    require(len(pods) == 1, "Unexpected Operator Pod count")

    op = pods[0]

    require(
        op["spec"]["nodeName"] == node,
        "Operator scheduled on unexpected node"
    )

    require(
        op["spec"]["containers"][0]["image"]
        == runtime["reference"],
        "Unexpected Operator image"
    )

    print("Operator Pod:", op["metadata"]["name"])
    print("Operator node:", node)

    def operator_idle():
        logs = k(
            "logs",
            "-n", ns,
            op["metadata"]["name"],
            "-c", "operator",
            "--tail=30"
        )

        return "Idle" in logs.splitlines()

    wait(
        "Operator Kubernetes API access",
        90,
        operator_idle
    )

    require(
        not k(
            "get", "job", job,
            "-n", ns,
            "--ignore-not-found",
            "-o", "name"
        ),
        "Model Job already exists"
    )

    print("\n========== Create MiniMind Custom Resource ==========")

    cr = create("MiniMind")

    cr_uid = cr["metadata"]["uid"]

    def metadata_ready():
        current = get(
            "miniminds.ai-ran.example.org",
            instance,
            "-n", ns
        )

        status = current.get("status", {})

        require(
            current["metadata"]["uid"] == cr_uid,
            "MiniMind resource replaced"
        )

        phase = status.get("phase", "Pending")
        reason = status.get("reason", "Waiting")

        print(
            "MiniMind:",
            phase,
            reason,
            flush=True
        )

        if phase == "Degraded":
            raise RuntimeError(
                "MiniMind Degraded: " + reason
            )

        return (
            phase == "MetadataReady"
            and reason == "ModelJobComplete"
            and status.get("observedGeneration")
            == current["metadata"]["generation"]
        )

    wait(
        "MiniMind MetadataReady",
        720,
        metadata_ready
    )

    print("\n========== Verify Operator-Owned Model Job ==========")

    model = get("job", job, "-n", ns)

    require(
        any(
            ref.get("uid") == cr_uid
            and ref.get("kind") == "MiniMind"
            and ref.get("controller") is True
            for ref in model["metadata"].get(
                "ownerReferences", []
            )
        ),
        "Model Job ownership mismatch"
    )

    require(
        model["spec"]["backoffLimit"] == 3,
        "Unexpected Job retry policy"
    )

    require(
        model["spec"]["activeDeadlineSeconds"] == 600,
        "Unexpected Job deadline"
    )

    podspec = model["spec"]["template"]["spec"]

    require(
        podspec["containers"][0]["volumeMounts"][0][
            "readOnly"
        ] is True,
        "Model mount is not read-only"
    )

    require(
        podspec["volumes"][0]["persistentVolumeClaim"][
            "readOnly"
        ] is True,
        "Model PVC is not read-only"
    )

    model_pods = get(
        "pods",
        "-n", ns,
        "-l",
        "batch.kubernetes.io/controller-uid="
        + model["metadata"]["uid"]
    )["items"]

    succeeded = [
        p for p in model_pods
        if p["status"]["phase"] == "Succeeded"
    ]

    require(
        len(succeeded) == 1,
        "Unexpected successful Model Pod count"
    )

    p = succeeded[0]

    require(
        p["spec"]["nodeName"] == node,
        "Unexpected Model Pod node"
    )

    require(
        p["status"]["containerStatuses"][0][
            "state"
        ]["terminated"]["exitCode"] == 0,
        "Model container failed"
    )

    logs = k(
        "logs",
        "-n", ns,
        p["metadata"]["name"],
        "-c", "model-init"
    )

    require(
        "MODEL_METADATA_READY" in logs.splitlines(),
        "Missing Model readiness marker"
    )

    print("Model Job ownership PASS")
    print("Model Job retry policy PASS")
    print("Model read-only mount PASS")
    print("Model Pod node placement PASS")
    print("MODEL_METADATA_READY")

    print("\n========== Final Persistent Storage Verification ==========")

    require(
        storage_ready(),
        "Persistent storage binding lost"
    )

    print("\n========== Final MiniMind Resource Status ==========")

    print(k("get", "minimind", "-n", ns))

    print(k("get", "deployment,job,pod,pvc", "-n", ns))

    print(k("get", "pv", pv))

    print("\n========== Final Deployment Summary ==========")

    print("Operator running: YES")
    print("Model Job created by Operator: YES")
    print("Model metadata initialization: PASS")
    print("Model storage binding: PASS")
    print("Model storage read-only: YES")
    print("GPU requested: NO")
    print("Host users created: NO")
    print("Original training directory mounted: NO")
    print("Inference deployed: NO")
    print("Agent deployed: NO")
    print("T14p resources modified: NO")
    print("Git commit performed: NO")
    print("Git push performed: NO")

    print("STEP 139e.2 OPERATOR DEPLOYMENT PASS")

except Exception:
    print("\n========== Failure Diagnostics ==========")

    for args in (
        ("get", "minimind", "-n", ns),
        ("get", "deployment,job,pod,pvc", "-n", ns),
        ("get", "pv", pv),
        (
            "get", "events",
            "-n", ns,
            "-o",
            "custom-columns=OBJECT:.involvedObject.name,"
            "TYPE:.type,REASON:.reason"
        ),
        (
            "logs",
            "-n", ns,
            "deployment/" + operator,
            "--tail=50"
        ),
    ):
        try:
            print(k(*args))
        except Exception:
            pass

    print("Deployment stopped")
    print("Existing resources preserved")
    print("Automatic rollback: NO")

    raise
PY

} 2>&1 | tee "$run/deploy.log"

(
    cd "$run"

    sha256sum deploy.log *.yaml > SHA256SUMS

    sha256sum --strict -c SHA256SUMS
)

echo "STEP 139e.2 COMPLETE | OPERATOR AND MODEL READY"
