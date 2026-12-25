#!/usr/bin/env bash

set -euo pipefail
umask 077

cd "$(git rev-parse --show-toplevel)"

base="$PWD/k3s/ai-ran/deployment/minimind"
state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"
target="$base/base/agent"

test "$(git branch --show-current)" = k3s
test ! -L "$target"
if test -e "$target"; then
    test -d "$target"
    test -z "$(find "$target" -mindepth 1 -print -quit)"
fi

run=$(mktemp -d "$state/agent140f3b_XXXXXXXX")

echo "Run directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

{
    printf '\n========== Existing Resource Baseline ==========\n'

    kubectl --context default -n minimind \
        get deployment minimind-inference minimind-operator

    kubectl --context default -n minimind \
        get minimind full1280 -o json > "$run/minimind-before.json"

    kubectl --context default -n minimind \
        get deployment minimind-inference -o json \
        > "$run/inference-before.json"

    kubectl --context default -n minimind \
        get service minimind-inference

    printf '\n========== Existing Source Integrity ==========\n'

    sha256sum \
        "$base/base/inference/deployment.json" \
        "$base/base/inference/service.json" \
        "$base/scripts/minimind_operator.py" \
        "$PWD/docker/minimind/public/operator/minimind_operator.py" \
        "$PWD/docker/minimind/public/agent/agent.py" \
        > "$run/source-before.SHA256SUMS"

    printf '\n========== Prepare Agent Templates ==========\n'

    python3 -IBu - "$run" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

cr = json.loads(
    (root / "minimind-before.json").read_text()
)

assert cr["spec"]["inference"]["enabled"] is True
assert cr["status"]["reason"] == "InferenceReady"
assert cr["status"]["observedGeneration"] == cr["metadata"]["generation"]

labels = {
    "app.kubernetes.io/name": "minimind",
    "app.kubernetes.io/component": "agent"
}

image = (
    "docker.io/limx59/oai-ai-minimind-public:"
    "agent-weightless-v1@sha256:"
    "7be6e7a8751137183196a0043a52dea51f3b2d462026e1b11a90caa4abbc9dda"
)

def secret_env(name, secret):
    return {
        "name": name,
        "valueFrom": {
            "secretKeyRef": {
                "name": secret,
                "key": name
            }
        }
    }

def probe(path, period, threshold):
    return {
        "httpGet": {
            "path": path,
            "port": "http"
        },
        "periodSeconds": period,
        "timeoutSeconds": 5,
        "failureThreshold": threshold
    }

deployment = {
    "apiVersion": "apps/v1",
    "kind": "Deployment",
    "metadata": {
        "name": "minimind-agent",
        "namespace": "minimind",
        "labels": labels
    },
    "spec": {
        "replicas": 1,
        "revisionHistoryLimit": 3,
        "strategy": {"type": "Recreate"},
        "selector": {"matchLabels": labels},
        "template": {
            "metadata": {"labels": labels},
            "spec": {
                "automountServiceAccountToken": False,
                "enableServiceLinks": False,
                "terminationGracePeriodSeconds": 30,
                "nodeSelector": {
                    "kubernetes.io/arch": "amd64",
                    "kubernetes.io/hostname": "p16v-wsl"
                },
                "securityContext": {
                    "runAsNonRoot": True,
                    "runAsUser": 10001,
                    "runAsGroup": 10001,
                    "seccompProfile": {
                        "type": "RuntimeDefault"
                    }
                },
                "containers": [{
                    "name": "agent",
                    "image": image,
                    "imagePullPolicy": "IfNotPresent",
                    "ports": [{
                        "name": "http",
                        "containerPort": 8001,
                        "protocol": "TCP"
                    }],
                    "env": [
                        {
                            "name": "VLLM_HOST",
                            "value": "minimind-inference.minimind.svc.cluster.local"
                        },
                        {
                            "name": "VLLM_PORT",
                            "value": "8000"
                        },
                        secret_env(
                            "VLLM_API_KEY",
                            "minimind-inference-auth"
                        ),
                        secret_env(
                            "AGENT_API_KEY",
                            "minimind-agent-auth"
                        )
                    ],
                    "securityContext": {
                        "privileged": False,
                        "allowPrivilegeEscalation": False,
                        "readOnlyRootFilesystem": True,
                        "capabilities": {
                            "drop": ["ALL"]
                        }
                    },
                    "resources": {
                        "requests": {
                            "cpu": "100m",
                            "memory": "64Mi"
                        },
                        "limits": {
                            "cpu": "1",
                            "memory": "256Mi"
                        }
                    },
                    "startupProbe": probe("/live", 5, 24),
                    "livenessProbe": probe("/live", 15, 3),
                    "readinessProbe": probe("/health", 10, 3)
                }]
            }
        }
    }
}

service = {
    "apiVersion": "v1",
    "kind": "Service",
    "metadata": {
        "name": "minimind-agent",
        "namespace": "minimind",
        "labels": labels
    },
    "spec": {
        "type": "ClusterIP",
        "selector": labels,
        "ports": [{
            "name": "http",
            "port": 8001,
            "targetPort": "http",
            "protocol": "TCP"
        }]
    }
}

for name, obj in (
    ("deployment", deployment),
    ("service", service)
):
    (root / f"{name}.json").write_text(
        json.dumps(obj, indent=2) + "\n"
    )

print("PASS | Agent Deployment template generated")
print("PASS | Agent Service template generated")
PY

    printf '\n========== Validate Agent Template Security ==========\n'

    python3 -IBu - "$run" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

d = json.loads((root / "deployment.json").read_text())
s = json.loads((root / "service.json").read_text())

pod = d["spec"]["template"]["spec"]
c, = pod["containers"]

assert "@sha256:" in c["image"]
assert c["imagePullPolicy"] == "IfNotPresent"
assert pod["automountServiceAccountToken"] is False
assert pod["securityContext"]["runAsNonRoot"] is True
assert pod["securityContext"]["runAsUser"] == 10001
assert pod["securityContext"]["runAsGroup"] == 10001
assert c["securityContext"]["readOnlyRootFilesystem"] is True
assert c["securityContext"]["allowPrivilegeEscalation"] is False
assert c["securityContext"]["capabilities"]["drop"] == ["ALL"]
assert "nvidia.com/gpu" not in c["resources"]["requests"]
assert "nvidia.com/gpu" not in c["resources"]["limits"]
assert not pod.get("volumes")
assert not c.get("volumeMounts")
assert not pod.get("runtimeClassName")
assert s["spec"]["type"] == "ClusterIP"

assert (
    d["spec"]["selector"]["matchLabels"]
    == d["spec"]["template"]["metadata"]["labels"]
    == s["spec"]["selector"]
)

env = {e["name"]: e for e in c["env"]}

assert env["VLLM_HOST"]["value"] == (
    "minimind-inference.minimind.svc.cluster.local"
)

for name, secret in (
    ("VLLM_API_KEY", "minimind-inference-auth"),
    ("AGENT_API_KEY", "minimind-agent-auth")
):
    assert "value" not in env[name]
    assert env[name]["valueFrom"]["secretKeyRef"] == {
        "name": secret,
        "key": name
    }

print("PASS | Pinned public image")
print("PASS | Non-root container")
print("PASS | Read-only root filesystem")
print("PASS | No GPU allocation")
print("PASS | No model storage access")
print("PASS | No ServiceAccount token")
print("PASS | Independent Secret references")
print("PASS | Inference Service DNS")
print("PASS | ClusterIP service")
print("PASS | Deployment and Service selectors")
print("AGENT_TEMPLATE_VALIDATION_PASS")
PY

    printf '\n========== Client Dry Run ==========\n'

    kubectl --context default create \
        --dry-run=client \
        -f "$run/deployment.json" \
        -f "$run/service.json"

    printf '\n========== Server Dry Run ==========\n'

    kubectl --context default create \
        --dry-run=server \
        -f "$run/deployment.json" \
        -f "$run/service.json"

    printf '\n========== Existing Source Preservation ==========\n'

    sha256sum --strict -c "$run/source-before.SHA256SUMS"

    printf '\n========== Save Agent Templates ==========\n'

    mkdir -p "$target"

    cp "$run/deployment.json" "$target/deployment.json"
    cp "$run/service.json" "$target/service.json"

    for kind in deployment service; do
        kubectl --context default create \
            --dry-run=client \
            -f "$target/$kind.json" \
            -o yaml > "$target/$kind.yaml"

        kubectl --context default create \
            --dry-run=client \
            -f "$target/$kind.yaml" \
            -o json > "$run/$kind-from-yaml.json"

        kubectl --context default create \
            --dry-run=client \
            -f "$target/$kind.json" \
            -o json > "$run/$kind-normalized.json"
    done

    python3 -IBu - "$run" <<'CHECK'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

for kind in ("deployment", "service"):
    a = json.loads(
        (root / f"{kind}-normalized.json").read_text()
    )
    b = json.loads(
        (root / f"{kind}-from-yaml.json").read_text()
    )

    assert a == b, kind
    print(f"PASS | {kind} YAML and JSON equivalent")
CHECK

    kubectl --context default create \
        --dry-run=server \
        -f "$target/deployment.yaml" \
        -f "$target/service.yaml"


    sha256sum \
        "$target/deployment.json" \
        "$target/service.json" \
        "$target/deployment.yaml" \
        "$target/service.yaml" \
        > "$run/source.SHA256SUMS"

    sha256sum --strict -c "$run/source.SHA256SUMS"

    printf '\n========== Verify No Live Agent Resources ==========\n'

    test -z "$(kubectl --context default -n minimind \
        get deployment minimind-agent \
        --ignore-not-found -o name)"

    test -z "$(kubectl --context default -n minimind \
        get service minimind-agent \
        --ignore-not-found -o name)"

    printf '\n========== Verify Inference Preservation ==========\n'

    kubectl --context default -n minimind \
        get deployment minimind-inference -o json \
        > "$run/inference-after.json"

    python3 -IBu - "$run" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

before = json.loads(
    (root / "inference-before.json").read_text()
)

after = json.loads(
    (root / "inference-after.json").read_text()
)

assert before["metadata"]["uid"] == after["metadata"]["uid"]
assert before["metadata"]["generation"] == after["metadata"]["generation"]
assert before["spec"] == after["spec"]
assert after["status"].get("readyReplicas") == 1

print("PASS | Existing Inference Deployment preserved")
PY

    printf '\n========== Final Status ==========\n'

    echo "STEP 140f.3b AGENT TEMPLATE PREPARATION PASS"
    echo "Agent Deployment template created: YES"
    echo "Agent Service template created: YES"
    echo "Client dry run: PASS"
    echo "Server dry run: PASS"
    echo "Existing Inference modified: NO"
    echo "Existing Operator modified: NO"
    echo "Kubernetes resources created: NO"
    echo "API credentials created: NO"
    echo "Images pulled: NO"
    echo "GPU requested: NO"
    echo "Model files modified: NO"

} 2>&1 | tee "$run/prepare.log"

(
    cd "$run"
    sha256sum *.json *.log *.SHA256SUMS > SHA256SUMS
    sha256sum --strict -c SHA256SUMS
)
