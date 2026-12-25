#!/usr/bin/env bash

set -euo pipefail

umask 077

cd "$(git rev-parse --show-toplevel)"

test "$(git branch --show-current)" = k3s

state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"

prev="$state/${1:?Previous deployment directory required}"

node="${2:?Target node required}"

ctx="${3:?Kubernetes context required}"

git check-ignore -q "$state/recovery.log"

run=$(mktemp -d "$state/operator139f_XXXXXXXX")

echo "Recovery test directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

{
    printf '\n========== Previous Deployment Evidence ==========\n'

    test "$(cat "$prev/exit.code")" = 0

    (
        cd "$prev"

        sha256sum --strict -c SHA256SUMS
    )

    python3 -IBu - "$run" "$node" "$ctx" <<'PY'
import json
import subprocess
import sys
import time
from pathlib import Path

run = Path(sys.argv[1])
node = sys.argv[2]
ctx = sys.argv[3]

ns = "minimind"
operator = "minimind-operator"
job = "minimind-model-init"
pv = "minimind-model-pv"
pvc = "minimind-model-pvc"
cr = "full1280"
resource = "miniminds.ai-ran.example.org"

selector = "app.kubernetes.io/component=operator"

def require(ok, message):
    if not ok:
        raise RuntimeError(message)

def k(*args):
    return subprocess.check_output(
        [
            "kubectl",
            "--context", ctx,
            "--request-timeout=30s",
            *args
        ],
        text=True
    ).strip()

def get(*args):
    return json.loads(k("get", *args, "-o", "json"))

def wait(label, seconds, probe):
    start = time.monotonic()

    while time.monotonic() - start < seconds:
        result = probe()

        if result:
            elapsed = round(
                time.monotonic() - start,
                2
            )

            print(
                "PASS |",
                label,
                "elapsed=" + str(elapsed) + "s"
            )

            return result, elapsed

        print(
            "Waiting:",
            label,
            flush=True
        )

        time.sleep(5)

    raise RuntimeError("TIMEOUT | " + label)

def instance():
    return get(resource, cr, "-n", ns)

def model_job():
    raw = k(
        "get", "job", job,
        "-n", ns,
        "--ignore-not-found",
        "-o", "json"
    )

    return json.loads(raw) if raw else None

def ready_pod():
    pods = get(
        "pods",
        "-n", ns,
        "-l", selector
    )["items"]

    ready = [
        p for p in pods
        if not p["metadata"].get("deletionTimestamp")
        and p["status"]["phase"] == "Running"
        and any(
            c["type"] == "Ready"
            and c["status"] == "True"
            for c in p["status"].get("conditions", [])
        )
    ]

    if len(ready) != 1:
        return None

    p = ready[0]

    require(
        p["spec"]["nodeName"] == node,
        "Operator scheduled on unexpected node"
    )

    return p

def completed(obj):
    if not obj:
        return False

    return any(
        c["type"] == "Complete"
        and c["status"] == "True"
        for c in obj.get("status", {}).get("conditions", [])
    )

def storage():
    volume = get("pv", pv)

    claim = get("pvc", pvc, "-n", ns)

    require(
        volume["status"]["phase"] == "Bound"
        and claim["status"]["phase"] == "Bound",
        "Persistent storage not bound"
    )

    require(
        volume["spec"]["persistentVolumeReclaimPolicy"]
        == "Retain",
        "Unexpected reclaim policy"
    )

    require(
        claim["spec"]["volumeName"] == pv
        and volume["spec"]["claimRef"]["uid"]
        == claim["metadata"]["uid"],
        "Unexpected PV/PVC binding"
    )

    return {
        "pv_uid": volume["metadata"]["uid"],
        "pvc_uid": claim["metadata"]["uid"],
        "path": volume["spec"]["local"]["path"],
        "node_affinity": volume["spec"]["nodeAffinity"],
        "reclaim_policy": "Retain",
    }

def metadata_ready():
    current = instance()

    status = current.get("status", {})

    return (
        status.get("phase") == "MetadataReady"
        and status.get("reason") == "ModelJobComplete"
        and status.get("observedGeneration")
        == current["metadata"]["generation"]
    )

print("\n========== Recovery Test Baseline ==========")

require(
    k("get", "--raw=/readyz") == "ok",
    "API Server unavailable"
)

require(
    metadata_ready(),
    "MiniMind is not MetadataReady"
)

before_storage = storage()

before_cr = instance()

before_deployment = get(
    "deployment", operator,
    "-n", ns
)

require(
    before_deployment["spec"]["replicas"] == 1,
    "Unexpected Operator replica count"
)

before_pod = ready_pod()

before_job = model_job()

require(
    before_pod is not None,
    "Operator Pod not ready"
)

require(
    completed(before_job),
    "Model Job not complete"
)

cr_uid = before_cr["metadata"]["uid"]

def owned_job(obj):
    return any(
        ref.get("uid") == cr_uid
        and ref.get("kind") == "MiniMind"
        and ref.get("controller") is True
        for ref in obj["metadata"].get(
            "ownerReferences", []
        )
    )

require(
    owned_job(before_job),
    "Original Model Job ownership mismatch"
)

old_pod_name = before_pod["metadata"]["name"]
old_pod_uid = before_pod["metadata"]["uid"]
old_job_uid = before_job["metadata"]["uid"]

baseline = {
    "storage": before_storage,
    "cr_uid": cr_uid,
    "operator_pod": old_pod_name,
    "operator_pod_uid": old_pod_uid,
    "model_job_uid": old_job_uid,
    "deployment_uid":
        before_deployment["metadata"]["uid"],
}

with (run / "baseline.json").open("x") as f:
    json.dump(baseline, f, indent=2)
    f.write("\n")

print("Operator Pod:", old_pod_name)
print("Operator Pod UID:", old_pod_uid)
print("Model Job UID:", old_job_uid)
print("MiniMind CR UID:", cr_uid)
print("Persistent storage baseline PASS")

try:
    print("\n========== Test 1: Operator Pod Recovery ==========")

    require(
        get("pod", old_pod_name, "-n", ns)[
            "metadata"
        ]["uid"] == old_pod_uid,
        "Operator Pod identity changed"
    )

    started = time.monotonic()

    print(
        k(
            "delete", "pod", old_pod_name,
            "-n", ns,
            "--wait=false"
        )
    )

    def replacement_operator():
        p = ready_pod()

        if not p:
            return None

        if p["metadata"]["uid"] == old_pod_uid:
            return None

        return p

    new_pod, _ = wait(
        "Replacement Operator Pod Ready",
        300,
        replacement_operator
    )

    new_pod_name = new_pod["metadata"]["name"]

    new_pod_uid = new_pod["metadata"]["uid"]

    def reconcile_resumed():
        logs = k(
            "logs",
            "-n", ns,
            new_pod_name,
            "-c", "operator",
            "--tail=30"
        )

        return "ModelJobComplete" in logs.splitlines()

    wait(
        "Operator reconciliation resumed",
        90,
        reconcile_resumed
    )

    operator_recovery_seconds = round(
        time.monotonic() - started,
        2
    )

    require(
        model_job()["metadata"]["uid"] == old_job_uid,
        "Model Job changed during Operator recovery"
    )

    require(
        storage() == before_storage,
        "Persistent storage changed"
    )

    require(
        instance()["metadata"]["uid"] == cr_uid,
        "MiniMind CR changed"
    )

    print("Old Operator Pod:", old_pod_name)
    print("New Operator Pod:", new_pod_name)
    print("New Operator Pod UID:", new_pod_uid)
    print("Operator recovery seconds:",
          operator_recovery_seconds)
    print("Existing Model Job preserved PASS")
    print("TEST 1 OPERATOR POD RECOVERY PASS")

    print("\n========== Test 2: Model Job Recovery ==========")

    require(
        model_job()["metadata"]["uid"] == old_job_uid,
        "Model Job identity changed"
    )

    require(
        completed(model_job()),
        "Model Job is not complete"
    )

    started = time.monotonic()

    print(
        k(
            "delete", "job", job,
            "-n", ns,
            "--cascade=foreground",
            "--wait=false"
        )
    )

    def replacement_job():
        obj = model_job()

        if not obj:
            return None

        if obj["metadata"]["uid"] == old_job_uid:
            return None

        if obj["metadata"].get("deletionTimestamp"):
            return None

        require(
            owned_job(obj),
            "Replacement Job ownership mismatch"
        )

        return obj

    new_job, _ = wait(
        "Operator recreated Model Job",
        120,
        replacement_job
    )

    new_job_uid = new_job["metadata"]["uid"]

    require(
        new_job["spec"]["backoffLimit"] == 3,
        "Unexpected Job retry policy"
    )

    require(
        new_job["spec"]["activeDeadlineSeconds"] == 600,
        "Unexpected Job deadline"
    )

    podspec = new_job["spec"]["template"]["spec"]

    require(
        podspec["containers"][0]["volumeMounts"][0][
            "readOnly"
        ] is True,
        "Replacement Job mount not read-only"
    )

    require(
        podspec["volumes"][0]["persistentVolumeClaim"][
            "readOnly"
        ] is True,
        "Replacement Job PVC not read-only"
    )

    def replacement_complete():
        obj = model_job()

        if not obj:
            return False

        require(
            obj["metadata"]["uid"] == new_job_uid,
            "Replacement Job identity changed"
        )

        conditions = obj.get(
            "status", {}
        ).get("conditions", [])

        require(
            not any(
                c["type"] in ("Failed", "FailureTarget")
                and c["status"] == "True"
                for c in conditions
            ),
            "Replacement Model Job failed"
        )

        return completed(obj)

    wait(
        "Replacement Model Job Complete",
        660,
        replacement_complete
    )

    wait(
        "MiniMind MetadataReady",
        90,
        metadata_ready
    )

    pods = get(
        "pods",
        "-n", ns,
        "-l",
        "batch.kubernetes.io/controller-uid="
        + new_job_uid
    )["items"]

    succeeded = [
        p for p in pods
        if p["status"]["phase"] == "Succeeded"
    ]

    require(
        len(succeeded) == 1,
        "Unexpected successful Model Pod count"
    )

    model_pod = succeeded[0]

    require(
        model_pod["spec"]["nodeName"] == node,
        "Replacement Model Pod node mismatch"
    )

    require(
        model_pod["status"]["containerStatuses"][0][
            "state"
        ]["terminated"]["exitCode"] == 0,
        "Replacement Model Pod exit failure"
    )

    logs = k(
        "logs",
        "-n", ns,
        model_pod["metadata"]["name"],
        "-c", "model-init"
    )

    require(
        "MODEL_METADATA_READY" in logs.splitlines(),
        "Replacement metadata verification failed"
    )

    model_recovery_seconds = round(
        time.monotonic() - started,
        2
    )

    print("Old Model Job UID:", old_job_uid)
    print("New Model Job UID:", new_job_uid)
    print("New Model Pod:",
          model_pod["metadata"]["name"])
    print("Model recovery seconds:",
          model_recovery_seconds)
    print("MODEL_METADATA_READY")
    print("TEST 2 MODEL JOB RECOVERY PASS")

    print("\n========== Final Resource Preservation ==========")

    require(
        storage() == before_storage,
        "Persistent storage identity changed"
    )

    require(
        instance()["metadata"]["uid"] == cr_uid,
        "MiniMind CR identity changed"
    )

    require(
        get("deployment", operator, "-n", ns)[
            "metadata"
        ]["uid"] == baseline["deployment_uid"],
        "Operator Deployment identity changed"
    )

    require(
        ready_pod() is not None,
        "Operator not ready"
    )

    require(
        metadata_ready(),
        "MiniMind not MetadataReady"
    )

    print("PV identity unchanged PASS")
    print("PVC identity unchanged PASS")
    print("PV Retain policy preserved PASS")
    print("MiniMind CR identity unchanged PASS")
    print("Operator Deployment identity unchanged PASS")
    print("Model read-only mount preserved PASS")

    report = {
        "operator_recovery": "PASS",
        "operator_recovery_seconds":
            operator_recovery_seconds,
        "old_operator_pod_uid": old_pod_uid,
        "new_operator_pod_uid": new_pod_uid,
        "model_recovery": "PASS",
        "model_recovery_seconds":
            model_recovery_seconds,
        "old_model_job_uid": old_job_uid,
        "new_model_job_uid": new_job_uid,
        "persistent_storage_preserved": True,
        "minimind_cr_preserved": True,
        "model_mount_read_only": True,
    }

    with (run / "recovery-report.json").open("x") as f:
        json.dump(report, f, indent=2)
        f.write("\n")

    print("\n========== Final Kubernetes Status ==========")

    print(k("get", "minimind", "-n", ns))

    print(
        k(
            "get",
            "deployment,job,pod,pvc",
            "-n", ns
        )
    )

    print(k("get", "pv", pv))

    print("\n========== Final Recovery Test Summary ==========")

    print("Operator Pod automatic recovery: PASS")
    print("Model Job automatic recovery: PASS")
    print("Persistent storage preservation: PASS")
    print("MiniMind CR preservation: PASS")
    print("GPU requested: NO")
    print("Host users created: NO")
    print("Original training directory mounted: NO")
    print("PV or PVC deleted: NO")
    print("T14p resources modified: NO")
    print("Git commit performed: NO")
    print("Git push performed: NO")

    print("STEP 139f OPERATOR RECOVERY TEST PASS")

except Exception:
    print("\n========== Recovery Failure Diagnostics ==========")

    for args in (
        ("get", "minimind", "-n", ns),
        ("get", "deployment,job,pod,pvc", "-n", ns),
        ("get", "pv", pv),
        (
            "logs",
            "-n", ns,
            "deployment/" + operator,
            "--tail=50"
        ),
        (
            "get", "events",
            "-n", ns,
            "-o",
            "custom-columns=OBJECT:.involvedObject.name,"
            "TYPE:.type,REASON:.reason"
        ),
    ):
        try:
            print(k(*args))
        except Exception:
            pass

    print("Recovery test stopped")
    print("Persistent resources preserved")
    print("Automatic rollback: NO")

    raise
PY

} 2>&1 | tee "$run/recovery.log"

(
    cd "$run"

    sha256sum \
        baseline.json \
        recovery-report.json \
        recovery.log \
        > SHA256SUMS

    sha256sum --strict -c SHA256SUMS
)

echo "STEP 139f COMPLETE | AUTOMATIC RECOVERY VERIFIED"
