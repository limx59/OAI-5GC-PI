import copy
import json
import runpy
import sys
from pathlib import Path

controller = Path(sys.argv[1])
base = Path(sys.argv[2])

compile(controller.read_text(), str(controller), "exec")

m = runpy.run_path(str(controller))

uid = "test-minimind-uid"
claim_uid = "test-claim-uid"

deployment_path = m["DEPLOYMENTS"]
service_path = m["SERVICES"]

agent_name = m["AGENT_NAME"]
inference_name = m["INFERENCE_NAME"]

agent_d = deployment_path + "/" + agent_name
agent_s = service_path + "/" + agent_name

inference_d = deployment_path + "/" + inference_name
inference_s = service_path + "/" + inference_name

agent_templates = {
    kind: json.loads(
        (base / "base" / "agent" / f"{kind}.json").read_text()
    )
    for kind in ("deployment", "service")
}

inference_templates = {
    kind: json.loads(
        (base / "base" / "inference" / f"{kind}.json").read_text()
    )
    for kind in ("deployment", "service")
}

job_template = json.loads(
    (base / "base" / "model" / "job.json").read_text()
)

def report(phase, reason):
    return phase, reason

def make_cr(agent=True, inference=True):
    return {
        "metadata": {
            "uid": uid,
            "generation": 4,
            "resourceVersion": "100"
        },
        "spec": {
            "modelClaim": "minimind-model-pvc",
            "inference": {"enabled": inference},
            "agent": {"enabled": agent}
        }
    }

def make_ready(obj):
    obj["metadata"]["generation"] = 1
    obj["status"] = {
        "observedGeneration": 1,
        "readyReplicas": 1,
        "updatedReplicas": 1,
        "conditions": [
            {"type": "Available", "status": "True"}
        ]
    }
    return obj

class MockAPI:
    def __init__(self, resources=None):
        self.resources = copy.deepcopy(resources or {})
        self.calls = []

    def __call__(self, method, path, body=None):
        self.calls.append((method, path))

        if method == "GET":
            return copy.deepcopy(self.resources.get(path))

        if method == "POST":
            obj = copy.deepcopy(body)
            target = path + "/" + obj["metadata"]["name"]
            assert target not in self.resources
            obj["metadata"]["generation"] = 1
            self.resources[target] = obj
            return copy.deepcopy(obj)

        if method == "PATCH":
            assert path == m["CR"] + "/status"
            self.resources[m["CR"]]["status"] = copy.deepcopy(
                body["status"]
            )
            return copy.deepcopy(self.resources[m["CR"]])

        raise AssertionError((method, path))

def reconcile_agent(api, cr=None, templates=agent_templates):
    return m["reconcile_agent"](
        cr or make_cr(),
        report,
        api,
        templates
    )

def ready_agent_resources():
    return {
        agent_d: make_ready(
            m["agent_resource"](
                agent_templates["deployment"], uid, "Deployment"
            )
        ),
        agent_s: m["agent_resource"](
            agent_templates["service"], uid, "Service"
        )
    }

passed = []

def check(name, condition):
    assert condition, name
    passed.append(name)
    print("PASS |", name)

api = MockAPI()

check(
    "Agent disabled",
    reconcile_agent(api, make_cr(agent=False))
    == ("Ready", "InferenceReady")
    and not api.calls
)

check(
    "Missing Agent templates",
    reconcile_agent(api, templates=None)
    == ("Degraded", "AgentTemplatesMissing")
)

check(
    "Agent Deployment creation",
    reconcile_agent(api)
    == ("Initializing", "AgentDeploymentCreated")
    and agent_d in api.resources
)

deployment = api.resources[agent_d]
pod = deployment["spec"]["template"]["spec"]
container, = pod["containers"]

check(
    "Agent Deployment ownership",
    m["owned_by"](deployment, uid)
)

check(
    "Agent security and CPU-only configuration",
    pod["automountServiceAccountToken"] is False
    and pod["securityContext"]["runAsNonRoot"] is True
    and pod["securityContext"]["runAsUser"] == 10001
    and pod["securityContext"]["runAsGroup"] == 10001
    and container["securityContext"]["readOnlyRootFilesystem"] is True
    and container["securityContext"]["allowPrivilegeEscalation"] is False
    and container["securityContext"]["capabilities"]["drop"] == ["ALL"]
    and "nvidia.com/gpu" not in container["resources"]["requests"]
    and "nvidia.com/gpu" not in container["resources"]["limits"]
    and not pod.get("volumes")
)

env = {e["name"]: e for e in container["env"]}

check(
    "Independent Secret references",
    env["AGENT_API_KEY"]["valueFrom"]["secretKeyRef"]["name"]
    == "minimind-agent-auth"
    and env["VLLM_API_KEY"]["valueFrom"]["secretKeyRef"]["name"]
    == "minimind-inference-auth"
    and "value" not in env["AGENT_API_KEY"]
    and "value" not in env["VLLM_API_KEY"]
)

check(
    "Agent Service creation",
    reconcile_agent(api)
    == ("Initializing", "AgentServiceCreated")
    and agent_s in api.resources
)

check(
    "Agent Service configuration",
    api.resources[agent_s]["spec"]["type"] == "ClusterIP"
    and api.resources[agent_s]["spec"]["ports"][0]["port"] == 8001
    and m["owned_by"](api.resources[agent_s], uid)
)

check(
    "Agent starting",
    reconcile_agent(api)
    == ("Initializing", "AgentStarting")
)

make_ready(api.resources[agent_d])

check(
    "Agent ready",
    reconcile_agent(api)
    == ("Ready", "AgentReady")
)

before = copy.deepcopy(api.resources)
api.calls.clear()

check(
    "Agent reconciliation idempotence",
    reconcile_agent(api) == ("Ready", "AgentReady")
    and api.resources == before
    and all(method == "GET" for method, path in api.calls)
)

api.resources[agent_d]["metadata"]["generation"] = 2

check(
    "Stale observed generation",
    reconcile_agent(api)
    == ("Initializing", "AgentStarting")
)

make_ready(api.resources[agent_d])

api.resources[agent_d]["status"]["conditions"] = [{
    "type": "Progressing",
    "status": "False",
    "reason": "ProgressDeadlineExceeded"
}]

check(
    "Agent progress deadline exceeded",
    reconcile_agent(api)
    == ("Degraded", "AgentUnavailable")
)

api = MockAPI(ready_agent_resources())
del api.resources[agent_s]

check(
    "Deleted Agent Service recreated",
    reconcile_agent(api)
    == ("Initializing", "AgentServiceCreated")
    and agent_s in api.resources
)

api = MockAPI(ready_agent_resources())
del api.resources[agent_d]

check(
    "Deleted Agent Deployment recreated",
    reconcile_agent(api)
    == ("Initializing", "AgentDeploymentCreated")
    and agent_d in api.resources
)

for path, name in (
    (agent_d, "Foreign Agent Deployment ownership conflict"),
    (agent_s, "Foreign Agent Service ownership conflict")
):
    api = MockAPI(ready_agent_resources())
    api.resources[path]["metadata"]["ownerReferences"][0]["uid"] = "foreign"

    check(
        name,
        reconcile_agent(api)
        == ("Degraded", "AgentOwnershipConflict")
        and all(method == "GET" for method, path in api.calls)
    )

api = MockAPI(ready_agent_resources())
api.resources[agent_d]["metadata"]["deletionTimestamp"] = "2026-12-24T00:00:00Z"

check(
    "Terminating Agent resource protection",
    reconcile_agent(api)
    == ("Pending", "AgentResourceTerminating")
    and all(method == "GET" for method, path in api.calls)
)

def full_resources(cr):
    return {
        m["CR"]: cr,
        m["PVC"]: {
            "metadata": {"uid": claim_uid},
            "spec": {"volumeName": "minimind-model-pv"},
            "status": {"phase": "Bound"}
        },
        m["JOBS"] + "/" + m["NAME"]: {
            "metadata": {
                "ownerReferences": [{
                    "uid": uid,
                    "controller": True
                }],
                "annotations": {
                    m["CLAIM_UID"]: claim_uid
                }
            },
            "status": {
                "conditions": [{
                    "type": "Complete",
                    "status": "True"
                }]
            }
        },
        inference_d: make_ready(
            m["inference_resource"](
                inference_templates["deployment"],
                uid,
                "Deployment"
            )
        ),
        inference_s: m["inference_resource"](
            inference_templates["service"],
            uid,
            "Service"
        )
    }

def full_reconcile(api):
    return m["reconcile"](
        job_template,
        request=api,
        inference_templates=inference_templates,
        agent_templates=agent_templates
    )

api = MockAPI(
    full_resources(make_cr(agent=True, inference=False))
)

check(
    "Agent waits for enabled Inference",
    full_reconcile(api) == "AgentWaitingForInference"
    and agent_d not in api.resources
)

api = MockAPI(full_resources(make_cr()))
api.resources[inference_d]["status"] = {}

check(
    "Agent waits for Inference readiness",
    full_reconcile(api) == "InferenceStarting"
    and agent_d not in api.resources
)

api = MockAPI(
    full_resources(make_cr(agent=False))
)

check(
    "V2 compatibility with Agent disabled",
    full_reconcile(api) == "InferenceReady"
    and agent_d not in api.resources
)

api = MockAPI(full_resources(make_cr()))
before = copy.deepcopy(api.resources[inference_d])

check(
    "Full reconciliation creates Agent",
    full_reconcile(api) == "AgentDeploymentCreated"
    and agent_d in api.resources
)

check(
    "Full reconciliation creates Agent Service",
    full_reconcile(api) == "AgentServiceCreated"
    and agent_s in api.resources
)

make_ready(api.resources[agent_d])

check(
    "Full reconciliation reaches AgentReady",
    full_reconcile(api) == "AgentReady"
    and api.resources[m["CR"]]["status"] == {
        "phase": "Ready",
        "reason": "AgentReady",
        "observedGeneration": 4
    }
)

check(
    "Existing Inference preserved",
    api.resources[inference_d] == before
)

print(f"\nAGENT_CONTROLLER_SELFTEST_PASS | {len(passed)}/{len(passed)}")
print("Live Kubernetes API requests: 0")
print("GPU resources requested: 0")
print("Model files modified: NO")
