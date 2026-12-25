# MiniMind Operator V2

Operator V2 is the preserved baseline for model
initialization and GPU inference lifecycle management.

## Responsibilities

- Observe the MiniMind custom resource.
- Verify model storage and initialization.
- Create the inference Deployment and Service.
- Report reconciliation status.
- Protect existing resources against ownership conflicts.

## Source Files

- `Dockerfile`
- `minimind_operator.py`
- `job.json`
- `inference-deployment.json`
- `inference-service.json`

## Validation

The inference controller passed 16 regression tests,
including resource creation, readiness, idempotence,
resource recovery and ownership protection.

This version is retained for comparison with Operator V3.

See [Operator V3](../operator-v3/README.md) for the
agent-enabled implementation.
