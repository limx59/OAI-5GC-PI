# MiniMind on Kubernetes

## Overview

MiniMind is deployed on the heterogeneous K3s platform
as an experimental foundation for cloud-native AI-RAN,
verified tool calling and future continual learning.

The deployment baseline was validated on December 24, 2026.

## Architecture

```mermaid
flowchart TD
    Client["Independent API Client"]
    CR["MiniMind Custom Resource"]
    Operator["Operator V3"]
    Agent["CPU Agent V1"]
    Inference["GPU vLLM Inference"]
    Job["Model Initialization Job"]
    PVC["Model PVC"]
    Registry["Docker Hub"]

    CR --> Operator
    Operator --> Job
    Operator --> Inference
    Operator --> Agent
    Registry -.-> Operator
    Registry -.-> Job
    Registry -.-> Inference
    Registry -.-> Agent
    Client --> Agent
    Agent --> Inference
    Job --> PVC
    PVC --> Inference
```

## Components

| Component | Responsibility |
|---|---|
| Model Job | Initialize model metadata |
| Model PVC | Store metadata and separately provisioned weights |
| Inference | GPU-accelerated vLLM serving |
| Agent V1 | Tool planning, verification, retry and execution |
| Operator V3 | Kubernetes resource reconciliation |
| MiniMind CRD | Declarative application configuration |

## Repository Structure

- `base/`: Kubernetes resources and workload templates.
- `base/model/`: Model initialization and storage.
- `base/inference/`: GPU inference templates.
- `base/agent/`: CPU agent templates.
- `overlays/standalone/`: Standalone deployment configuration.
- `scripts/`: Deployment and validation automation.

## Prerequisites

- Operational K3s cluster.
- Working Pod networking and cluster DNS.
- AMD64 worker with NVIDIA GPU support.
- NVIDIA RuntimeClass and device plugin.
- Docker Hub connectivity.
- Prepared model storage and compatible trained weights.
- Authorized Kubernetes management credentials.

The validated GPU worker uses an NVIDIA RTX 2000 Ada
GPU with 8 GB of VRAM.

## Container Images

The deployment uses independent weightless public images
with immutable digest references.

K3s retrieves images during workload deployment.
Manual image pre-pulling is not required.

Trained model weights must be provisioned separately.

See the [public image inventory](../../../../docker/minimind/public/README.md)
for image versions and digest references.

## Deployment Sequence

1. Verify cluster readiness, GPU scheduling and storage.
2. Prepare namespace, PV, PVC, CRD and RBAC resources.
3. Deploy the Operator.
4. Create the MiniMind custom resource.
5. Verify model initialization and provision trained weights.
6. Create the inference authentication Secret.
7. Enable inference and verify model serving.
8. Create the independent agent authentication Secret.
9. Enable the agent and verify readiness.
10. Execute functional and end-to-end acceptance tests.

The consolidated manifests have been synchronized with the
validated Operator V3 runtime configuration.

The official Kustomize configuration and standalone render
script have passed local rendering and structural validation.
A complete clean-cluster deployment replay remains pending.

Historical numbered scripts may depend on local evidence
from earlier development stages. They are not necessarily
standalone installation scripts.

A clean-cluster replay remains a separate validation task.

## MiniMind Custom Resource

```yaml
apiVersion: ai-ran.example.org/v1alpha1
kind: MiniMind
metadata:
  name: full1280
  namespace: minimind
spec:
  modelClaim: minimind-model-pvc
  inference:
    enabled: true
  agent:
    enabled: true
```

Expected final status:

```yaml
status:
  phase: Ready
  reason: AgentReady
```

The observed generation must match the resource generation.

## Runtime Verification

```bash
kubectl -n minimind get deployment,pod,service,job,pvc
kubectl -n minimind get minimind full1280 -o yaml
kubectl -n minimind logs deployment/minimind-operator --tail=20
```

## API Interfaces

| Component | Port | Endpoint |
|---|---:|---|
| Inference | 8000 | /health |
| Inference | 8000 | /v1/models |
| Inference | 8000 | /v1/completions |
| Inference | 8000 | /v1/chat/completions |
| Agent | 8001 | /live |
| Agent | 8001 | /health |
| Agent | 8001 | /v1/solve |

The solve endpoint accepts POST requests containing a
JSON object with a single question field.

Example:

```json
{"question": "请计算12+34"}
```

Example verified response:

```json
{
  "verified": true,
  "plan": "1",
  "retries": 0,
  "answer": "46"
}
```

## Agent Input Contract

Agent V1 intentionally implements a restricted mathematical
input format for controlled tool-calling experiments.

- Questions must begin with the required prefix: 请计算.
- Integer addition, subtraction and multiplication are supported.
- Parenthesized expressions are supported.
- Expressions contain between 3 and 40 characters.
- One, two or three distinct expressions may be submitted.
- Multiple expressions use the supported Chinese separators.
- Division, floating-point values and unary negative literals
  are not supported.
- Unrestricted natural-language input is not supported.

Example multi-expression request:

```json
{
  "question": "请计算12+34，另外请计算123*45，顺便请计算(12+34)*5"
}
```

The agent verifies required model-generated tool calls.
Missing calls are retried individually.

Unexpected tool calls are not executed.
The final answer is calculated from validated input
expressions using deterministic AST-based execution.

## Authentication and Security

Two independent Kubernetes Secrets are required.

| Secret | Key |
|---|---|
| minimind-inference-auth | VLLM_API_KEY |
| minimind-agent-auth | AGENT_API_KEY |

Clients authenticate with a Bearer token.
The agent uses the inference credential for upstream requests.

The services use ClusterIP exposure.
Validated workloads use non-root execution and restricted
container privileges.

Do not commit credentials, trained weights, kubeconfig
credentials or private runtime evidence.

Bearer authentication does not provide transport encryption.
TLS and network access controls must be evaluated before
exposing services outside the trusted laboratory.

## Acceptance Results

Validation date: December 24, 2026.

| Test | Result |
|---|---|
| Agent controller self-test | 25/25 |
| Inference controller regression | 16/16 |
| Agent authentication | PASS |
| Agent-to-inference connectivity | PASS |
| Mathematical functional tests | 5/5 |
| Invalid input rejection | 3/3 |
| Independent client E2E | 5/5 |
| Agent container restarts during acceptance | 0 |
| Additional inference restarts during Operator upgrade | 0 |

## Performance Baseline

| Test | Agent Pod client | Independent client |
|---|---:|---:|
| Addition | 1.454 s | 1.642 s |
| Multiplication | 0.399 s | 0.624 s |
| Parenthesized expression | 0.459 s | 0.698 s |
| Two expressions | 0.791 s | 1.144 s |
| Three expressions | 1.258 s | 1.525 s |

- Mean Agent Pod client latency: 0.872 seconds.
- Mean independent-client latency: 1.127 seconds.
- First-pass complete planning: 4/5 requests.
- Verified completion after retry: 5/5 requests.
- Correctly evaluated expressions: 8/8 per test suite.
- Agent image pull duration: 3.283 seconds.

The three-expression request initially produced plan 13,
omitting the second tool call. One targeted retry recovered
the missing call and all answers were correct.

The independent client used Kubernetes port forwarding.

These results describe a small laboratory acceptance suite,
not a general performance or accuracy guarantee.

Cross-node application traffic, external ingress and
concurrent load were not validated by this E2E test.

## Known Limitations

- Restricted natural-language input format.
- Limited mathematical tool inventory.
- Limited general model reasoning capability.
- Single GPU inference replica.
- Node-dependent model storage.
- No continuous availability guarantee during upgrades.
- No online model training or automatic model promotion.
- No validated general-purpose component shutdown workflow.

## Future Work

- Natural-language intent recognition.
- Structured tool validation and execution.
- Experience collection with verified feedback.
- SFT and LoRA incremental training.
- Reinforcement learning with verifiable rewards.
- Independent training and evaluation workloads.
- Model version management and controlled promotion.
- Model rollback and regression validation.
- AI-RAN telemetry, analysis and decision-support tools.

The current Agent V1 and Operator V3 form the experimental
baseline for future continual learning research.

<!-- MINIMIND-FINAL-DEPLOYMENT-20261224 -->

## Consolidated Deployment Configuration

The repository contains the synchronized Operator V3 CRD,
RBAC, Deployment and standalone Kustomize configuration.

The Operator uses an independent digest-pinned container
image with embedded workload templates.

The legacy operator-source ConfigMap generator is no longer
required by the current deployment configuration.

### Safe Startup Defaults

The standalone MiniMind custom resource intentionally starts
with inference and agent disabled.

```yaml
spec:
  modelClaim: minimind-model-pvc
  inference:
    enabled: false
  agent:
    enabled: false
```

The enabled custom resource shown earlier in this document
represents the final operational state, not the initial
installation state.

Disabling a component in the custom resource is not a
validated shutdown or resource deletion procedure.

Do not apply the initial standalone configuration blindly
to an existing active MiniMind installation.

### Render the Standalone Configuration

Run the following commands from the repository root.

```bash
cd "$HOME/Work/oai-5gc-pi-review"
bash k3s/ai-ran/deployment/minimind/scripts/render-standalone.sh p16v-wsl
```

The render script accepts the model node and an optional
operator node.

```text
render-standalone.sh MODEL_NODE [OPERATOR_NODE]
```

When the second argument is omitted, the operator node
defaults to the model node.

The script validates node hostname labels and the operator
node architecture before rendering the configuration.

Both node placeholders are resolved in the rendered output.

The validated configuration uses p16v-wsl for both nodes.

Separate model and operator node placement has not been
validated by the current acceptance suite.

### Node Placement Constraints

The render script resolves the standalone PV node affinity
and the operator Deployment node selector.

The embedded Model Job, Inference and Agent templates may
retain deployment-specific node selectors.

Changing the render arguments alone does not guarantee
complete workload portability to another worker node.

Review all embedded workload templates, storage paths,
GPU resources and node labels before changing placement.

### Fresh Deployment Workflow

1. Verify Kubernetes API access and cluster readiness.
2. Verify GPU availability and the NVIDIA RuntimeClass.
3. Prepare node-local model storage.
4. Render the standalone manifests.
5. Review the rendered resource inventory.
6. Validate manifests with Kubernetes server-side dry run.
7. Establish the namespace and CRD before creating the CR.
8. Deploy the remaining infrastructure resources.
9. Verify Operator readiness and Model Job completion.
10. Provision compatible trained model weights separately.
11. Create the inference authentication Secret securely.
12. Enable inference using a reviewed CR manifest.
13. Verify inference readiness and authenticated generation.
14. Create the independent agent authentication Secret.
15. Enable the agent using a reviewed CR manifest.
16. Verify AgentReady and execute application acceptance tests.

A fresh installation requires staged resource creation
because the CRD must be established before the MiniMind
custom resource can be accepted by the API server.

The existing numbered development scripts are historical
automation and validation evidence. Some scripts depend
on local artifacts from earlier development stages.

They are not a portable one-command installer.

### Container Image Retrieval

All four application components use public weightless
container images with immutable digest references.

K3s retrieves the required images during workload startup.
No manual image pre-pulling is required.

The IfNotPresent policy permits reuse of an existing
container-runtime image cache.

Actual image downloads can be verified through Kubernetes
image-pull events when those events remain available.

### Existing Deployment Protection

Repository synchronization does not require applying the
manifests to the running cluster.

The validated online installation remains enabled with
the following status:

```yaml
status:
  phase: Ready
  reason: AgentReady
```

The repository configuration and render script were
updated without recreating the existing workloads.

### Future Training Integration

The current deployment is an inference and verified
tool-execution baseline.

Future online training should introduce independent
experience collection, training and evaluation workloads.

Training must not overwrite the currently served model
weights without versioned validation and controlled
promotion.

Natural-language input generalization should be developed
separately while retaining strict tool schema validation
and deterministic execution safeguards.

The existing Agent V1 and Operator V3 should be preserved
as comparison baselines for future research.
