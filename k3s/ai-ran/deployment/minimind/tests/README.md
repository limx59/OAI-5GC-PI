# MiniMind Acceptance Tests

## Overview

This directory preserves the application-level acceptance
test sources validated on December 24, 2026.

The tests target an existing MiniMind deployment with
Operator V3, GPU inference and Agent V1 enabled.

They do not install Kubernetes resources or provision
model weights.

## Test Inventory

| Script | Purpose |
|---|---|
| test-inference-api.py | Inference API regression |
| test-agent-api.py | Agent health and upstream connectivity |
| test-agent-functional.py | Verified mathematical tool execution |
| test-e2e.py | Independent client end-to-end acceptance |

## Prerequisites

- Operational MiniMind deployment.
- Ready inference and agent workloads.
- Authorized Kubernetes API access.
- Python 3.
- Existing independent authentication Secrets.
- Working cluster DNS and Service connectivity.

## Execution Context

The inference regression test runs inside the inference
container.

The agent connectivity and functional tests run inside
the agent container.

The independent client test runs outside the application
containers and requires a local port-forward session.

## Agent Connectivity Test

Run from the repository root.

```bash
kubectl --context default -n minimind exec -i \
    deployment/minimind-agent -- python3 -IBu - \
    < k3s/ai-ran/deployment/minimind/tests/test-agent-api.py
```

## Agent Functional Test

```bash
kubectl --context default -n minimind exec -i \
    deployment/minimind-agent -- python3 -IBu - \
    < k3s/ai-ran/deployment/minimind/tests/test-agent-functional.py
```

The functional test validates five mathematical requests
and three invalid input cases.

A successful response must contain the expected answer
and verified=true.

## Independent Client Test

The client expects the agent endpoint at:

http://127.0.0.1:18001/v1/solve

Establish a localhost-only port-forward session in a
separate terminal.

```bash
kubectl --context default -n minimind port-forward \
    --address 127.0.0.1 \
    service/minimind-agent 18001:8001
```

Then execute the client from the repository root.

```bash
python3 -IBu \
    k3s/ai-ran/deployment/minimind/tests/test-e2e.py
```

Stop the port-forward session after testing.

The client reads the existing agent credential from
Kubernetes into process memory. It does not intentionally
print or persist the credential.

## Validated Baseline

| Test | Result |
|---|---|
| Inference API regression | PASS |
| Agent connectivity | PASS |
| Mathematical functional tests | 5/5 |
| Invalid input rejection | 3/3 |
| Independent client E2E | 5/5 |
| Mean independent client latency | 1.127 seconds |
| First-pass complete planning | 4/5 requests |
| Verified completion after retry | 5/5 requests |

These results represent the restricted Agent V1 laboratory
acceptance suite.

They do not establish general model accuracy, arbitrary
natural-language support, concurrent-load performance
or cross-node network performance.

## Security

Do not commit API keys, Kubernetes credentials, model
weights or private runtime logs.

Use an authorized laboratory environment.

The tests generate inference requests and consume GPU
resources, but do not intentionally modify Kubernetes
resource configuration.

## Related Documentation

- [MiniMind deployment](../README.md)
