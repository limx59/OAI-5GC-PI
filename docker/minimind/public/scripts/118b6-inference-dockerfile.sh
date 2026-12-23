#!/usr/bin/env bash
set -euo pipefail
umask 077

cd "$(dirname "$(realpath "$0")")/.."

test -d inference
test ! -L inference

f=inference/Dockerfile

test ! -e "$f"
test ! -L "$f"

test -f inference/serve.py
test ! -L inference/serve.py
test -f inference/requirements.txt
test ! -L inference/requirements.txt

sha256sum --strict -c - <<'SUMS'
5716077d6f8f6f1712025b740efc78d8c7faa25a799f2061e48b9250ad43ce97  inference/serve.py
2f8415cd51cd20d161199f4e96e22d524fb2e83e4e4dfdafdd0aec8ece19e3d4  inference/requirements.txt
SUMS

set -o noclobber

cat > "$f" <<'DOCKERFILE'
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

LABEL ai.minimind.component="inference"
LABEL ai.minimind.hardware="nvidia-gpu"
LABEL ai.minimind.cuda="13.2"
LABEL ai.minimind.python="3.14.4"
LABEL ai.minimind.weights="none"
LABEL ai.minimind.dtype="bf16"
LABEL ai.minimind.torch="2.14.0+cu132"
LABEL ai.minimind.vllm="0.35.0"

COPY --chown=2000:0 --chmod=0444 serve.py /opt/minimind/serve.py

RUN mkdir /model && chmod 0555 /model

USER 2000:0

RUN python -IBc "import pathlib,runpy; p=pathlib.Path('/model'); assert p.is_dir() and not any(p.iterdir()); a=runpy.run_path('/opt/minimind/serve.py'); assert callable(a['verify']) and callable(a['expected_sha'])"

EXPOSE 8000

ENTRYPOINT ["python","-IBu","-c","import torch,runpy; assert torch.cuda.is_available() and torch.cuda.is_bf16_supported(including_emulation=False), 'NVIDIA BF16 GPU required'; runpy.run_path('/opt/minimind/serve.py',run_name='__main__')"]
DOCKERFILE

python3 -IBu - <<'PY'
from pathlib import Path

p = Path("inference/Dockerfile")
text = p.read_text()

copies = [
    line for line in text.splitlines()
    if line.startswith(("COPY ", "ADD "))
]

expected = [
    "COPY --chmod=0444 requirements.txt .",
    "COPY --chown=2000:0 --chmod=0444 serve.py /opt/minimind/serve.py",
]

assert copies == expected
assert "model.safetensors" not in text
assert "COPY payload" not in text
assert "ARG MANIFEST" not in text
assert "full1280" not in text
assert 'LABEL ai.minimind.weights="none"' in text

print("Dockerfile COPY allowlist PASS")
print("No embedded model payload PASS")
print("No checkpoint binding PASS")
PY

sha256sum "$f"

echo "STEP 118b.6 PASS | weightless GPU Dockerfile created"
