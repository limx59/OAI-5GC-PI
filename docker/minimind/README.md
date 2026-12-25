# MiniMind Container Development and Release

## Scope

This directory contains the MiniMind container development
sources for the OAI AI-RAN research project.

The original model, inference and agent container sources
are preserved alongside the public deployment variant.

Private training checkpoints, datasets, API credentials,
raw logs and Docker archives are not included.

## Architecture

- Model: initializes Hugging Face configuration and tokenizer files.
- Inference: loads externally provided model weights and serves vLLM.
- Agent: provides the verified tool-calling API at `/v1/solve`.

The model initialization container exits after preparing metadata.
The inference and agent containers run as services.

The inference model directory is mounted read-only during runtime.

## Validated Environment

- Platform: Linux amd64, P16v WSL
- Docker Engine: 29.8.0
- Python: 3.14.4 for GPU inference
- PyTorch: 2.14.0+cu132
- CUDA: 13.2
- vLLM: 0.35.0
- NVIDIA RTX 2000 Ada Generation Laptop GPU
- Native BF16 support verified

## Private Images

Repository: `docker.io/limx59/minimind`

- `agent-full1280`
- `full1280-gpu-nvidia-cu132`

The private images were preserved throughout public image development.

## Public Images

Repository: `docker.io/limx59/oai-ai-minimind-public`

All three public images exclude the project's private trained model weights.

| Component | Tag | Digest |
|---|---|---|
| Model | model-weightless-v1 | sha256:9debc02a582c818f1f89e5e341ae1bf6dd920d4963e97dd7b0b25c4997fd63d3 |
| Agent | agent-weightless-v1 | sha256:7be6e7a8751137183196a0043a52dea51f3b2d462026e1b11a90caa4abbc9dda |
| Inference | inference-gpu-nvidia-cu132-weightless-v1 | sha256:9980c6827ddce39e8963c3471b4519478849a2426d4aaa073ae1b211defdb28b |

## Build and Validation Scripts

- Step 116: original image source preparation, build and local validation.
- Step 117: privacy review and private registry publication.
- Step 118: public build context preparation.
- Step 119: public image build and OCI content review.
- Step 120: three-component end-to-end validation.
- Step 121: public registry publication and remote verification.

Use `public/model/Dockerfile.v2` for the validated Model build.

The earlier Model Dockerfile is retained as development history.
Its directory permission issue was corrected in Dockerfile.v2.

Historical scripts contain local run-directory dependencies.
They are preserved for traceability and are not all portable
standalone build or deployment entry points.

## End-to-End Verification

The corrected test script is:

`public/scripts/120b1-local-e2e-test-v2.sh`

Verified results:

- Model metadata initialization and idempotence: PASS.
- External model integrity verification: PASS.
- GPU CUDA and native BF16 support: PASS.
- Internal Docker network connectivity: PASS.
- API authentication and unauthorized request rejection: PASS.
- Real model inference and tool execution: PASS.
- Arithmetic answers: 9000, -588, 1022.
- Agent verification: true.
- Agent retries: 1.
- Test resource cleanup: PASS.
- Final worker exit code: 0.

The original Step 120b script is retained.
Its here-document pipeline issue was fixed in Step 120b.1.

## Security Review

OCI integrity and historical layer scans were completed.

The audit covered 32 historical layers.
The 43 previously incomplete static-library archive targets
were reviewed, leaving zero reported hard blocks.

The historical audit retained 3905 unresolved findings.
Manual release authorization was recorded separately.

The automated audit status remained HOLD.
Manual approval must not be represented as automated audit clearance.

Raw audit evidence and potential sensitive findings are not committed.

## Publication

The three public image digests were verified after publication.

Anonymous manifest access by tag and by digest succeeded for all
three public images.

Five original local image identities remained unchanged.

Publication worker exit code: 0.

No existing image was rebuilt or deleted during publication.

Anonymous manifest verification was not a full anonymous
download of every image layer.

## Future Deployment

Kubernetes deployment is planned for the existing K3s environment.

The Model image is intended for an init container.
Inference is intended for an NVIDIA GPU node.
Agent is intended for an application deployment.

Kubernetes manifests and GPU resource scheduling require
separate deployment validation.

The current images are validated for linux/amd64.
ARM64 deployment has not been validated.


---

## Public Release Build Architecture

```mermaid
flowchart TD
    A["Model configuration and tokenizer"] --> B["Model Dockerfile.v2"]
    C["Pinned GPU dependencies and serve.py"] --> D["Inference Dockerfile"]
    E["Agent source and prompt template"] --> F["Agent Dockerfile"]
    B --> G["Model metadata image"]
    D --> H["GPU inference image"]
    F --> I["Agent image"]
    G --> J["OCI and historical layer audit"]
    H --> J
    I --> J
    J --> K["Local end-to-end validation"]
    K --> L["Manual release authorization"]
    L --> M["Docker Hub publication"]
    M --> N["Remote digest and anonymous access verification"]
```

## Canonical Public Build Contexts

All commands in this section assume the current directory is
`docker/minimind/public`.

Verify the prepared build contexts:

```bash
sha256sum --strict -c docs/build-context-v2.SHA256SUMS
```

The final model recipe is `model/Dockerfile.v2`.
The earlier `model/Dockerfile` is retained as a historical source
and is not the successful release recipe.

### Build the Model Metadata Image

```bash
docker buildx build \
    --platform linux/amd64 \
    --load \
    --build-arg BUSYBOX_BASE=docker.io/library/busybox:1.37@sha256:5b0da975d434fb4475a57a353c505122dffbe8b066b7414a3a4391e20bc41028 \
    -f model/Dockerfile.v2 \
    -t minimind-dev:model \
    model
```

### Build the Agent Image

```bash
docker buildx build \
    --platform linux/amd64 \
    --load \
    --build-arg PYTHON_BASE=docker.io/library/python:3.12-slim@sha256:d348349087e79cfc52b4a3eda389c62ff9cee8f71f01cafb9e0f4e3e7eb70c14 \
    -f agent/Dockerfile \
    -t minimind-dev:agent \
    agent
```

### Build the NVIDIA GPU Inference Image

```bash
docker buildx build \
    --platform linux/amd64 \
    --load \
    --build-arg BASE=docker.io/library/python:3.14.4-slim-trixie@sha256:2ca02f32b4d9d893863367ce07ec1972819f476dd38d8612f2a9cb6a41cbb727 \
    -f inference/Dockerfile \
    -t minimind-dev:inference \
    inference
```

These commands use development tags so that existing release tags
are not overwritten.

A rebuild is not guaranteed to produce the published image digest.
In particular, OS package repositories and build metadata can change.

### Published Image Digests

Repository: `docker.io/limx59/oai-ai-minimind-public`

| Component | Tag | Digest |
|---|---|---|
| Model | model-weightless-v1 | `sha256:9debc02a582c818f1f89e5e341ae1bf6dd920d4963e97dd7b0b25c4997fd63d3` |
| Agent | agent-weightless-v1 | `sha256:7be6e7a8751137183196a0043a52dea51f3b2d462026e1b11a90caa4abbc9dda` |
| Inference | inference-gpu-nvidia-cu132-weightless-v1 | `sha256:9980c6827ddce39e8963c3471b4519478849a2426d4aaa073ae1b211defdb28b` |

### Pull Published Images

```bash
docker pull docker.io/limx59/oai-ai-minimind-public@sha256:9debc02a582c818f1f89e5e341ae1bf6dd920d4963e97dd7b0b25c4997fd63d3

docker pull docker.io/limx59/oai-ai-minimind-public@sha256:7be6e7a8751137183196a0043a52dea51f3b2d462026e1b11a90caa4abbc9dda

docker pull docker.io/limx59/oai-ai-minimind-public@sha256:9980c6827ddce39e8963c3471b4519478849a2426d4aaa073ae1b211defdb28b
```

A compatible NVIDIA GPU supporting BF16 is required for inference.
The externally trained model must be compatible with the supplied
metadata, tokenizer and inference implementation.

## Integration Test and Release Evidence

The successful three-container test used
`public/scripts/120b1-local-e2e-test-v2.sh`.

The preceding `120b-local-e2e-test.sh` is retained as a historical
source because its here-document pipeline required correction.

The final publication used
`public/scripts/121-publish-public-images.sh`.

These are historical release scripts containing fixed image identities
and experiment evidence requirements. Developers must create a new
release record for independently built images.

The reference automated audit retained unresolved pattern findings.
Archive-processing hard blocks were cleared and a manually
authorized release followed targeted review and successful E2E tests.

Remote image manifest digests and anonymous manifest access were
verified for all three public tags. This does not imply that every
possible secret or privacy risk was eliminated.

## Training Documentation

See [MiniMind Training Platform](../../k3s/ai-ran/README.md)
for dataset preparation, reference training stages, model export
and the complete source index.

## Container Source Index

- [116a-dockerfiles.sh](scripts/116a-dockerfiles.sh)
- [116d-minimind-sources.sh](scripts/116d-minimind-sources.sh)
- [116e-prepare-model.sh](scripts/116e-prepare-model.sh)
- [116f1-gpu-dockerfile.sh](scripts/116f1-gpu-dockerfile.sh)
- [116f2-build-gpu.sh](scripts/116f2-build-gpu.sh)
- [116f2a-retry.sh](scripts/116f2a-retry.sh)
- [116f2b-fix.py](scripts/116f2b-fix.py)
- [116g-local-gpu.sh](scripts/116g-local-gpu.sh)
- [116h2-stop105-retest.sh](scripts/116h2-stop105-retest.sh)
- [116h-local-api.sh](scripts/116h-local-api.sh)
- [116i-build-agent.sh](scripts/116i-build-agent.sh)
- [116j-two-containers.sh](scripts/116j-two-containers.sh)
- [117-final-privacy.sh](scripts/117-final-privacy.sh)
- [117a2-night-watch.sh](scripts/117a2-night-watch.sh)
- [117a2-privacy-audit.sh](scripts/117a2-privacy-audit.sh)
- [117a3-privacy-triage.sh](scripts/117a3-privacy-triage.sh)
- [117a4-image-review.sh](scripts/117a4-image-review.sh)
- [117a5-verify-public.sh](scripts/117a5-verify-public.sh)
- [117a6-review-layers.sh](scripts/117a6-review-layers.sh)
- [117a7-check-hits.sh](scripts/117a7-check-hits.sh)
- [117a-hub-check.sh](scripts/117a-hub-check.sh)
- [117b-push-private.sh](scripts/117b-push-private.sh)
- [118b3-model-dockerfile.sh](public/scripts/118b3-model-dockerfile.sh)
- [118b4-inference-dependencies.sh](public/scripts/118b4-inference-dependencies.sh)
- [118b5-inference-source.sh](public/scripts/118b5-inference-source.sh)
- [118b6-inference-dockerfile.sh](public/scripts/118b6-inference-dockerfile.sh)
- [118b7-agent-sources.sh](public/scripts/118b7-agent-sources.sh)
- [118b8-agent-dockerfile.sh](public/scripts/118b8-agent-dockerfile.sh)
- [118b9-dockerignore.sh](public/scripts/118b9-dockerignore.sh)
- [118b10-context-audit.sh](public/scripts/118b10-context-audit.sh)
- [119-final-audit.sh](public/scripts/119-final-audit.sh)
- [119a-final-ar-review.sh](public/scripts/119a-final-ar-review.sh)
- [119b1-model-dockerfile-v2.sh](public/scripts/119b1-model-dockerfile-v2.sh)
- [119b2-build-model-v2.sh](public/scripts/119b2-build-model-v2.sh)
- [119b-build-model.sh](public/scripts/119b-build-model.sh)
- [119c-build-agent.sh](public/scripts/119c-build-agent.sh)
- [119d2-build-inference.sh](public/scripts/119d2-build-inference.sh)
- [119e3b1-oci-audit.py](public/scripts/119e3b1-oci-audit.py)
- [119e3b1-oci-audit.sh](public/scripts/119e3b1-oci-audit.sh)
- [119e3b2-oci-audit-v2.py](public/scripts/119e3b2-oci-audit-v2.py)
- [119e3b2-oci-audit-v2.sh](public/scripts/119e3b2-oci-audit-v2.sh)
- [119e4a-content-audit.py](public/scripts/119e4a-content-audit.py)
- [119e4a-content-audit.sh](public/scripts/119e4a-content-audit.sh)
- [119e5b-locate-findings.py](public/scripts/119e5b-locate-findings.py)
- [119e5b-locate-findings.sh](public/scripts/119e5b-locate-findings.sh)
- [120b1-local-e2e-test-v2.sh](public/scripts/120b1-local-e2e-test-v2.sh)
- [120b-local-e2e-test.sh](public/scripts/120b-local-e2e-test.sh)
- [121-publish-public-images.sh](public/scripts/121-publish-public-images.sh)

<!-- MINIMIND-K3S-BASELINE-20261224 -->

## Kubernetes Operator Integration

The public MiniMind container architecture now includes
independent Operator V2 and V3 images.

Operator V3 extends inference lifecycle management with
agent resource reconciliation.

- [Public image inventory](public/README.md)
- [Operator V2](public/operator/README.md)
- [Operator V3](public/operator-v3/README.md)
- [Kubernetes deployment](../../k3s/ai-ran/deployment/minimind/README.md)
