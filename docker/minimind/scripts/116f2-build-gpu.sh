#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C.UTF-8
cd "$HOME/docker/minimind"
runs="$HOME/minimind-runs"
r="$runs/images116e_JG1fgpfk"
v="$runs/vllm102_ePSo8OLa"
j=$(mktemp -d "$runs/images116f2_XXXXXXXX")
trap 'rc=$?; echo "$rc" > "$j/exit.code"; echo "Worker exit: $rc | $j"; exit "$rc"' EXIT
exec > >(tee -a "$j/build.log") 2>&1
echo "P16v build: $j"
unset DOCKER_CONTEXT BUILDX_BUILDER BUILDKIT_HOST
export DOCKER_HOST=unix:///var/run/docker.sock
docker version --format 'Engine {{.Server.Version}} {{.Server.Os}}/{{.Server.Arch}}'
for d in "$r" "$v"; do
  (cd "$d"; test -s DONE; test "$(cat exit.code)" = 0; sha256sum --strict --quiet -c SHA256SUMS)
done
c="$j/context"
mkdir -p "$c/payload"
cp inference/Dockerfile.gpu "$c/Dockerfile"
cp inference/serve.py "$c/"
cp "$v/infer.freeze" "$c/requirements.txt"
cp "$r/model-image/payload"/{SHA256SUMS,chat_template.jinja,config.json,generation_config.json,model.safetensors,special_tokens_map.json,tokenizer.json,tokenizer_config.json} "$c/payload/"
cd "$c"
h=91de0a21c57d15a342c1b9c9127737fb7ec555ea8c832f9ae6fd519f1c82cff5
echo "14c28448c247754cfc67af3cb0a88f006f3f8df27e51cbe3e90cdd7f243548f7  Dockerfile" | sha256sum --strict -c -
echo "142e88c8dcc0fc12a3faa5ff9ff9f4c1f9ea1b419e2afdb87fe5c6b56997de2c  serve.py" | sha256sum --strict -c -
echo "$h  payload/SHA256SUMS" | sha256sum --strict -c -
(cd payload && sha256sum --strict -c SHA256SUMS)
cmp requirements.txt "$v/infer.freeze"
if grep -qEv '^[a-zA-Z0-9_.-]+==[a-zA-Z0-9_.+!-]+$' requirements.txt; then echo "Unexpected dependency format"; exit 1; fi
for pin in vllm==0.35.0 torch==2.14.0+cu132 nvidia-cuda-runtime==13.2.75; do grep -Fx "$pin" requirements.txt; done
tag=limx59/oai-ai-ran-minimind:full1280-gpu-nvidia-cu132
echo "Building $tag"
docker build --platform linux/amd64 --load --progress=plain --build-arg "MANIFEST=$h" -t "$tag" .
docker image inspect --format '{{.Id}} {{.Os}}/{{.Architecture}} {{.Config.User}}' "$tag" | tee "$j/image.txt"
echo "STEP 116f2 BUILD PASS | $tag | no push" | tee "$j/DONE"
