# MiniMind Public Container Images

## Overview

This directory contains independent weightless container
build contexts for model metadata, inference, agent and
operator components.

Public images are hosted in the
[MiniMind Docker Hub repository](https://hub.docker.com/r/limx59/oai-ai-minimind-public).

## Validated Image Inventory

| Component | Tag | Digest |
|---|---|---|
| Model | model-weightless-v1 | `sha256:9debc02a582c818f1f89e5e341ae1bf6dd920d4963e97dd7b0b25c4997fd63d3` |
| Inference | inference-gpu-nvidia-cu132-weightless-v1 | `sha256:9980c6827ddce39e8963c3471b4519478849a2426d4aaa073ae1b211defdb28b` |
| Agent | agent-weightless-v1 | `sha256:7be6e7a8751137183196a0043a52dea51f3b2d462026e1b11a90caa4abbc9dda` |
| Operator V2 | operator-v2 | `sha256:5c34f2c66e8481c3b9782bd87efaf3a419f48c8ad451c04fa6970afeb885aa9a` |
| Operator V3 | operator-v3 | `sha256:d47992d7d281f31cbb22bcba43ba3f29235541a4e190735aefefe0a8260c1f9e` |

## Build Contexts

| Directory | Purpose |
|---|---|
| model/ | Model metadata and tokenizer |
| inference/ | NVIDIA GPU inference runtime |
| agent/ | CPU tool-calling agent |
| operator/ | Operator V2 |
| operator-v3/ | Operator V3 |
| scripts/ | Build, audit and publication automation |
| docs/ | Build documentation and checksum records |

## Build and Publication Policy

- Preserve previously validated image versions.
- Use isolated and explicitly reviewed build contexts.
- Validate source syntax and resource templates.
- Exclude trained model weights and credentials.
- Verify container behavior before publication.
- Do not overwrite existing published version tags.
- Verify remote manifests and record immutable digests.

Kubernetes retrieves images from Docker Hub during normal
workload startup.

Manual image pre-pulling is not required.

## Related Documentation

- [MiniMind container project](../README.md)
- [Operator V2](operator/README.md)
- [Operator V3](operator-v3/README.md)
- [Kubernetes deployment](../../../k3s/ai-ran/deployment/minimind/README.md)
