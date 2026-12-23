#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$HOME/docker/minimind"
[[ -d inference && ! -L inference ]]
f=inference/Dockerfile.gpu
t=$(mktemp inference/.gpu_XXXXXXXX)
trap 'rm -f "$t"' EXIT
cat > "$t" <<'GPU'
ARG BASE=docker.io/library/python:3.14.4-slim-trixie
FROM ${BASE}
WORKDIR /opt/minimind
RUN apt-get update && apt-get install -y --no-install-recommends build-essential libnuma1 libgomp1 libgl1 libglib2.0-0t64 libibverbs1 diffutils ca-certificates && rm -rf /var/lib/apt/lists/*
RUN python -m pip install --no-cache-dir uv==0.13.13 && python -m venv --without-pip /opt/venv
ENV PATH=/opt/venv/bin:$PATH UV_HTTP_TIMEOUT=600
COPY --chmod=0444 requirements.txt .
RUN uv pip install --python /opt/venv/bin/python --no-cache --only-binary :all: --torch-backend=cu132 -r requirements.txt && uv pip check --python /opt/venv/bin/python && uv pip freeze --python /opt/venv/bin/python > /tmp/freeze && diff -u requirements.txt /tmp/freeze
RUN python -IBc "import sys,torch,sysconfig,pathlib; assert sys.version_info[:3]==(3,14,4) and torch.version.cuda=='13.2'; assert (pathlib.Path(sysconfig.get_path('include'))/'Python.h').is_file()" && command -v vllm && command -v gcc
ENV HOME=/tmp HF_HOME=/tmp/hf XDG_CACHE_HOME=/tmp/cache TRITON_CACHE_DIR=/tmp/triton HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
ENV VLLM_NO_USAGE_STATS=1 DO_NOT_TRACK=1 VLLM_WORKER_MULTIPROC_METHOD=spawn TOKENIZERS_PARALLELISM=false PYTHONDONTWRITEBYTECODE=1
ENV NVIDIA_DRIVER_CAPABILITIES=compute,utility
ARG MANIFEST
ENV MODEL_MANIFEST_SHA256=${MANIFEST}
LABEL ai.minimind.hardware="nvidia-gpu" ai.minimind.cuda="13.2" ai.minimind.checkpoint="full1280"
LABEL ai.minimind.python="3.14.4" ai.minimind.weights="fp32" ai.minimind.dtype="bf16" ai.minimind.torch="2.14.0+cu132" ai.minimind.vllm="0.35.0"
COPY --chown=2000:0 --chmod=0444 serve.py /opt/minimind/serve.py
COPY --chown=2000:0 --chmod=0444 payload/* /model/
RUN ls -ldn /model && chmod 0555 /model && ls -ldn /model /model/SHA256SUMS
USER 2000:0
RUN python -IBc "import pathlib,runpy; runpy.run_path('serve.py')['verify'](pathlib.Path('/model'))"
EXPOSE 8000
ENTRYPOINT ["python","-IBu","-c","import torch,runpy; assert torch.cuda.is_available() and torch.cuda.is_bf16_supported(including_emulation=False), 'NVIDIA BF16 GPU required'; runpy.run_path('/opt/minimind/serve.py',run_name='__main__')"]
GPU
if [[ ! -e "$f" && ! -L "$f" ]]; then ln -T "$t" "$f"; fi
[[ -f "$f" && ! -L "$f" ]] && cmp -s "$t" "$f" || { echo "Preserved local file: $f"; exit 1; }
sha256sum "$f"
echo "STEP 116f1 PASS | Dockerfile only"
