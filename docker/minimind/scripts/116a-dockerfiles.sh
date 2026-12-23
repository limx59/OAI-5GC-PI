#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(dirname "$(realpath "$0")")/../../.."
d="$PWD/docker/minimind"
for p in "$PWD/docker" "$d" "$d"/{agent,inference,model-image}; do
  [[ ! -L "$p" && ( ! -e "$p" || -d "$p" ) ]] || { echo "Check $p"; exit 1; }
done
mkdir -p "$d"/{agent,inference,model-image}
t=$(mktemp -d "$d/.stage_XXXXXXXX")
trap 'rm -f "$t"/{agent,inference,model-image}; rmdir "$t"' EXIT
cat > "$t/agent" <<'DOCKER'
ARG PYTHON_BASE=python:3.12-slim
FROM ${PYTHON_BASE}
WORKDIR /app
COPY --chown=10001:10001 --chmod=0444 agent.py /app/agent.py
USER 10001:10001
EXPOSE 8001
ENTRYPOINT ["python", "-IBu", "/app/agent.py"]
DOCKER
cat > "$t/inference" <<'DOCKER'
ARG VLLM_BASE=docker.io/vllm/vllm-openai:v0.35.0
FROM ${VLLM_BASE}
USER root
WORKDIR /opt/minimind
COPY --chown=2000:0 --chmod=0444 serve.py /opt/minimind/serve.py
RUN command -v vllm && command -v gcc && python3 -c "import importlib.metadata as m,sys,sysconfig,pathlib; assert sys.version_info >= (3,11); assert m.version('vllm') == '0.35.0'; assert (pathlib.Path(sysconfig.get_path('include'))/'Python.h').is_file()"
ENV HOME=/tmp HF_HOME=/tmp/hf XDG_CACHE_HOME=/tmp/cache TRITON_CACHE_DIR=/tmp/triton UV_CACHE_DIR=/tmp/uv \
    VLLM_NO_USAGE_STATS=1 DO_NOT_TRACK=1 HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1 \
    VLLM_WORKER_MULTIPROC_METHOD=spawn TOKENIZERS_PARALLELISM=false PYTHONDONTWRITEBYTECODE=1
USER 2000:0
EXPOSE 8000
ENTRYPOINT ["python3","-IBu","/opt/minimind/serve.py"]
CMD []
DOCKER
cat > "$t/model-image" <<'DOCKER'
ARG BUSYBOX_BASE=docker.io/library/busybox:1.37
FROM ${BUSYBOX_BASE}
COPY --chown=2000:0 --chmod=0440 payload/* /payload/
RUN cd /payload && sha256sum -c SHA256SUMS
USER 2000:0
ENTRYPOINT ["/bin/sh", "-ec", "cp -f /payload/* /model/ && cd /model && sha256sum -c SHA256SUMS"]
DOCKER
for n in agent inference model-image; do
  f="$d/$n/Dockerfile"
  if [[ -L "$f" || -e "$f" ]]; then
    [[ -f "$f" && ! -L "$f" ]] && cmp -s "$t/$n" "$f" || { echo "Conflict: $f"; exit 1; }
  fi
done
for n in agent inference model-image; do
  f="$d/$n/Dockerfile"
  if [[ ! -e "$f" ]]; then ln -T "$t/$n" "$f"; fi
  cmp "$t/$n" "$f"
  sha256sum "$f"
done
echo "STEP 116a PASS | 3 Dockerfiles | no build or push"
