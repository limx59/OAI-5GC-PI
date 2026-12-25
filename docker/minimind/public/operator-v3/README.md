# MiniMind Operator V3

## Overview

Operator V3 extends Operator V2 with Agent Deployment
and Service reconciliation while preserving existing
model and inference behavior.

## Reconciliation

```mermaid
flowchart TD
    CR["MiniMind CR"]
    Model["Model initialization"]
    Inference["Inference reconciliation"]
    Agent["Agent reconciliation"]
    Ready["Ready / AgentReady"]

    CR --> Model
    Model --> Inference
    Inference -->|Inference enabled and ready| Agent
    Agent --> Ready
```

Agent reconciliation requires enabled and ready inference.

## Resource Templates

- `job.json`
- `inference-deployment.json`
- `inference-service.json`
- `agent-deployment.json`
- `agent-service.json`

The templates are embedded in the independent Operator image.

## Container Properties

| Property | Value |
|---|---|
| Platform | linux/amd64 |
| Runtime | Python 3.14 |
| UID/GID | 2000:0 |
| Hardware | CPU |
| Model weights | None |
| Version | v3 |

## Build

Run from the complete Operator V3 build context on an
AMD64 Docker build host.

```bash
docker buildx build --platform linux/amd64 --load --tag minimind-public-local:operator-v3 .
```

Use a new version tag when changing the validated source.
Do not overwrite the preserved release image.

## Validation

| Test | Result |
|---|---|
| Agent controller self-test | 25/25 |
| Inference controller regression | 16/16 |
| V2 and V3 regression output comparison | Identical |
| Isolated container runtime test | PASS |
| Non-root execution | PASS |
| Remote image digest verification | PASS |
| Online Kubernetes upgrade | PASS |

The online upgrade preserved the existing inference Pod
and container identity without additional restarts.

## Limitations

The current controller targets a restricted standalone
deployment with predefined resource names.

Resource creation and recovery are supported.

General-purpose configuration drift correction,
automatic model promotion and training lifecycle
management are not implemented.

Disabling an already deployed component is not documented
as a verified resource deletion or shutdown procedure.

## Related Documentation

- [Operator V2](../operator/README.md)
- [Public image inventory](../README.md)
- [Kubernetes deployment](../../../../k3s/ai-ran/deployment/minimind/README.md)
