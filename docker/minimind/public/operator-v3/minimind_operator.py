import copy
import http.client
import json
import os
import ssl
import time
from pathlib import Path

VERSION = "ai-ran.example.org/v1alpha1"

CR = (
    "/apis/" + VERSION
    + "/namespaces/minimind/miniminds/full1280"
)

PVC = (
    "/api/v1/namespaces/minimind/"
    "persistentvolumeclaims/minimind-model-pvc"
)

JOBS = "/apis/batch/v1/namespaces/minimind/jobs"

NAME = "minimind-model-init"

SA = Path("/var/run/secrets/kubernetes.io/serviceaccount")

PIN = (
    "docker.io/limx59/oai-ai-minimind-public:"
    "model-weightless-v1@sha256:"
    "9debc02a582c818f1f89e5e341ae1bf6dd920d4963e97dd7b0b25c4997fd63d3"
)

CLAIM_UID = "ai-ran.example.org/claim-uid"

def api(method, path, body=None):
    conn = http.client.HTTPSConnection(
        os.environ["KUBERNETES_SERVICE_HOST"],
        int(os.environ["KUBERNETES_SERVICE_PORT_HTTPS"]),
        context=ssl.create_default_context(
            cafile=str(SA / "ca.crt")
        ),
        timeout=15
    )

    try:
        headers = {
            "Authorization":
                "Bearer " + (SA / "token").read_text().strip()
        }

        headers["Content-Type"] = (
            "application/merge-patch+json"
            if method == "PATCH"
            else "application/json"
        )

        conn.request(
            method,
            path,
            None if body is None else json.dumps(body),
            headers
        )

        response = conn.getresponse()

        raw = response.read()

        if response.status == 404 and method == "GET":
            return None

        if not 200 <= response.status < 300:
            raise RuntimeError(
                "HTTP " + str(response.status)
            )

        return json.loads(raw)

    finally:
        conn.close()

def model_job(template, uid, claim_uid):
    job = copy.deepcopy(template)

    spec = job["spec"]

    pod = spec["template"]["spec"]

    container, = pod["containers"]

    volume, = pod["volumes"]

    mount, = container["volumeMounts"]

    if (
        job["kind"] != "Job"
        or container["image"] != PIN
        or container.get("command")
        or container.get("args")
        or pod.get("initContainers")
        or pod.get("automountServiceAccountToken") is not False
        or volume["persistentVolumeClaim"]["claimName"]
        != "minimind-model-pvc"
        or mount["name"] != volume["name"]
        or mount["mountPath"] != "/model"
    ):
        raise ValueError("Unexpected model template")

    job.pop("status", None)

    job["metadata"] = {
        "name": NAME,
        "namespace": "minimind",
        "labels": template["metadata"]["labels"],
        "annotations": {
            CLAIM_UID: claim_uid
        },
        "ownerReferences": [
            {
                "apiVersion": VERSION,
                "kind": "MiniMind",
                "name": "full1280",
                "uid": uid,
                "controller": True
            }
        ]
    }

    mount["readOnly"] = True

    volume["persistentVolumeClaim"]["readOnly"] = True

    spec["backoffLimit"] = 3

    spec["activeDeadlineSeconds"] = 600

    return job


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


def reconcile(template, request=api, inference_templates=None, agent_templates=None):
    cr = request("GET", CR)

    if not cr or cr["metadata"].get("deletionTimestamp"):
        return "Idle"

    meta = cr["metadata"]

    def report(phase, reason):
        status = {
            "phase": phase,
            "reason": reason,
            "observedGeneration": meta["generation"]
        }

        if cr.get("status") != status:
            request(
                "PATCH",
                CR + "/status",
                {
                    "metadata": {
                        "resourceVersion": meta["resourceVersion"]
                    },
                    "status": status
                }
            )

        return reason

    if cr["spec"].get("modelClaim") != "minimind-model-pvc":
        return report("Degraded", "UnexpectedClaim")

    claim = request("GET", PVC)

    if (
        not claim
        or claim["metadata"].get("deletionTimestamp")
        or claim.get("status", {}).get("phase") != "Bound"
    ):
        return report("Pending", "WaitingForPVC")

    if claim["spec"].get("volumeName") != "minimind-model-pv":
        return report("Degraded", "UnexpectedVolume")

    claim_uid = claim["metadata"]["uid"]

    job = request("GET", JOBS + "/" + NAME)

    if job is None:
        request(
            "POST",
            JOBS,
            model_job(
                template,
                meta["uid"],
                claim_uid
            )
        )

        return report("Initializing", "JobCreated")

    info = job["metadata"]

    if info.get("deletionTimestamp"):
        return report("Pending", "JobTerminating")

    if not any(
        ref.get("uid") == meta["uid"]
        and ref.get("controller") is True
        for ref in info.get("ownerReferences", [])
    ):
        return report(
            "Degraded",
            "JobOwnershipConflict"
        )

    if (
        info.get("annotations", {}).get(CLAIM_UID)
        != claim_uid
    ):
        return report("Degraded", "ClaimChanged")

    flags = {
        condition["type"]
        for condition in job.get(
            "status", {}
        ).get("conditions", [])
        if condition["status"] == "True"
    }

    if flags & {"Failed", "FailureTarget"}:
        return report("Degraded", "ModelJobFailed")

    if "Complete" in flags:
        agent_enabled = cr["spec"].get(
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
        )

    return report("Initializing", "JobRunning")

if __name__ == "__main__":
    template = json.loads(
        Path("/operator/job.json").read_text()
    )

    inference_templates = {
        "deployment": json.loads(
            Path("/operator/inference-deployment.json").read_text()
        ),
        "service": json.loads(
            Path("/operator/inference-service.json").read_text()
        )
    }

    agent_templates = {
        "deployment": json.loads(
            Path("/operator/agent-deployment.json").read_text()
        ),
        "service": json.loads(
            Path("/operator/agent-service.json").read_text()
        )
    }

    while True:
        try:
            print(
                reconcile(
                    template,
                    inference_templates=inference_templates,
                    agent_templates=agent_templates
                ),
                flush=True
            )

        except Exception as exc:
            print(
                "Reconcile error",
                type(exc).__name__,
                str(exc) if type(exc) is RuntimeError else "",
                flush=True
            )

        time.sleep(15)
