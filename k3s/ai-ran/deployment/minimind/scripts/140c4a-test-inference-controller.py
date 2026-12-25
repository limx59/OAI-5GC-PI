#!/usr/bin/env python3

import copy
import importlib.util
import json
import sys
from pathlib import Path

controller = Path(sys.argv[1])
templates_dir = Path(sys.argv[2])

spec = importlib.util.spec_from_file_location(
    "minimind_operator_v2", controller
)

module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

templates = {
    kind: json.loads(
        (templates_dir / f"{kind}.json").read_text()
    )
    for kind in ("deployment", "service")
}

uid = "test-minimind-uid"

cr = {
    "apiVersion": "ai-ran.example.org/v1alpha1",
    "kind": "MiniMind",
    "metadata": {
        "name": "full1280",
        "namespace": "minimind",
        "uid": uid,
        "generation": 1
    },
    "spec": {
        "modelClaim": "minimind-model-pvc",
        "inference": {
            "enabled": True
        }
    }
}

deployment_path = (
    module.DEPLOYMENTS + "/" + module.INFERENCE_NAME
)

service_path = (
    module.SERVICES + "/" + module.INFERENCE_NAME
)

class FakeAPI:
    def __init__(self):
        self.objects = {}
        self.calls = []

    def __call__(self, method, path, body=None):
        self.calls.append((method, path))

        if method == "GET":
            return copy.deepcopy(self.objects.get(path))

        if method == "POST":
            assert path in (
                module.DEPLOYMENTS,
                module.SERVICES
            )

            name = body["metadata"]["name"]
            key = path + "/" + name

            assert key not in self.objects

            obj = copy.deepcopy(body)
            obj["metadata"]["generation"] = 1
            obj["metadata"]["uid"] = "test-" + obj["kind"]

            self.objects[key] = obj

            return copy.deepcopy(obj)

        raise AssertionError(
            f"Unexpected API operation: {method} {path}"
        )

    def posts(self):
        return sum(
            method == "POST"
            for method, _ in self.calls
        )

def report(phase, reason):
    return phase, reason

def reconcile(api, resource=None, source=templates):
    return module.reconcile_inference(
        cr if resource is None else resource,
        report,
        api,
        source
    )

def check(name, actual, expected):
    assert actual == expected, (
        name, actual, expected
    )

    print("PASS |", name)

api = FakeAPI()

disabled = copy.deepcopy(cr)
disabled["spec"]["inference"]["enabled"] = False

check(
    "Inference disabled",
    reconcile(api, disabled),
    ("MetadataReady", "ModelJobComplete")
)

assert not api.calls

check(
    "Missing templates",
    reconcile(api, source=None),
    ("Degraded", "InferenceTemplatesMissing")
)

check(
    "Deployment creation",
    reconcile(api),
    ("Initializing", "InferenceDeploymentCreated")
)

assert deployment_path in api.objects

deployment = api.objects[deployment_path]

assert module.owned_by(deployment, uid)

pod = deployment["spec"]["template"]["spec"]
container = pod["containers"][0]

assert pod["runtimeClassName"] == "nvidia"
assert pod["nodeSelector"]["kubernetes.io/hostname"] == "p16v-wsl"
assert container["resources"]["limits"]["nvidia.com/gpu"] == "1"

assert deployment["spec"]["strategy"]["type"] == "Recreate"

assert any(
    mount["mountPath"] == "/model"
    and mount["readOnly"] is True
    for mount in container["volumeMounts"]
)

print("PASS | Deployment security and GPU configuration")

check(
    "Service creation",
    reconcile(api),
    ("Initializing", "InferenceServiceCreated")
)

assert service_path in api.objects

service = api.objects[service_path]

assert module.owned_by(service, uid)
assert service["spec"]["type"] == "ClusterIP"
assert service["spec"]["ports"][0]["port"] == 8000

print("PASS | Service configuration")

check(
    "Inference starting",
    reconcile(api),
    ("Initializing", "InferenceStarting")
)

deployment["status"] = {
    "observedGeneration": 1,
    "readyReplicas": 1,
    "updatedReplicas": 1,
    "conditions": [
        {
            "type": "Available",
            "status": "True"
        }
    ]
}

check(
    "Inference ready",
    reconcile(api),
    ("Ready", "InferenceReady")
)

before = api.posts()

for _ in range(5):
    assert reconcile(api) == (
        "Ready", "InferenceReady"
    )

assert api.posts() == before

print("PASS | Reconciliation idempotence")

deployment["metadata"]["generation"] = 2

check(
    "Stale observed generation",
    reconcile(api),
    ("Initializing", "InferenceStarting")
)

deployment["status"] = {
    "observedGeneration": 2,
    "conditions": [
        {
            "type": "Progressing",
            "status": "False",
            "reason": "ProgressDeadlineExceeded"
        }
    ]
}

check(
    "Deployment progress deadline exceeded",
    reconcile(api),
    ("Degraded", "InferenceUnavailable")
)

del api.objects[service_path]

check(
    "Deleted Service recreated",
    reconcile(api),
    ("Initializing", "InferenceServiceCreated")
)

del api.objects[deployment_path]

check(
    "Deleted Deployment recreated",
    reconcile(api),
    ("Initializing", "InferenceDeploymentCreated")
)

deployment = api.objects[deployment_path]

deployment["metadata"]["ownerReferences"][0]["uid"] = (
    "foreign-owner"
)

before = api.posts()

check(
    "Foreign Deployment ownership conflict",
    reconcile(api),
    ("Degraded", "InferenceOwnershipConflict")
)

assert api.posts() == before

deployment["metadata"]["ownerReferences"][0]["uid"] = uid

service = api.objects[service_path]

service["metadata"]["ownerReferences"][0]["uid"] = (
    "foreign-owner"
)

check(
    "Foreign Service ownership conflict",
    reconcile(api),
    ("Degraded", "InferenceOwnershipConflict")
)

assert api.posts() == before

service["metadata"]["ownerReferences"][0]["uid"] = uid

deployment["metadata"]["deletionTimestamp"] = (
    "2026-12-24T00:00:00Z"
)

check(
    "Terminating resource protection",
    reconcile(api),
    ("Pending", "InferenceResourceTerminating")
)

assert api.posts() == before

print()
print("INFERENCE_CONTROLLER_SELFTEST_PASS")
print("Live Kubernetes API requests: 0")
print("GPU resources requested: 0")
print("Model files modified: NO")
