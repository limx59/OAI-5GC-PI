#!/usr/bin/env bash
set -euo pipefail
umask 077

cd "$(dirname "$(realpath "$0")")/.."

unset DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH BUILDX_BUILDER BUILDKIT_HOST
export DOCKER_HOST=unix:///var/run/docker.sock

j=$(mktemp -d "$HOME/minimind-runs/public119d2_XXXXXXXX")

echo "Build log: $j/build.log"

trap 'rc=$?; echo "$rc" > "$j/exit.code"; echo "Worker exit: $rc | $j"' EXIT

exec 9>>"$HOME/minimind-runs/.public119d.lock"
flock -n 9 || { echo "STOP | Already running"; exit 1; }

{
    tag="minimind-public-local:inference-gpu-nvidia-cu132-weightless-v1"

    model="minimind-public-local:model-weightless-v1"
    agent="minimind-public-local:agent-weightless-v1"
    private="limx59/minimind:full1280-gpu-nvidia-cu132"

    model_id="sha256:9debc02a582c818f1f89e5e341ae1bf6dd920d4963e97dd7b0b25c4997fd63d3"
    agent_id="sha256:7be6e7a8751137183196a0043a52dea51f3b2d462026e1b11a90caa4abbc9dda"
    private_id="sha256:381c23b79b73821014c8ab06b15837edef71421b40191f223468a8401671fc6e"

    docker version --format 'Engine {{.Server.Version}} {{.Server.Os}}/{{.Server.Arch}}'

    echo "7ee490bea961b2603f7aebc19c75d56a7f78759a8af747b3bd830dceb6d27afa  docs/build-context-v2.SHA256SUMS" | sha256sum --strict -c -

    sha256sum --strict -c docs/build-context-v2.SHA256SUMS

    python3 -IBu - <<'PY'
from pathlib import Path

root = Path("inference")

assert root.is_dir() and not root.is_symlink()

expected = {
    "Dockerfile",
    ".dockerignore",
    "requirements.txt",
    "serve.py",
}

actual = {
    p.relative_to(root).as_posix()
    for p in root.rglob("*")
}

assert actual == expected, sorted(actual ^ expected)

for p in root.rglob("*"):
    assert p.is_file() and not p.is_symlink(), str(p)

print("Inference context allowlist PASS | 4 files")
PY

    test "$(docker image inspect --format '{{.Id}}' "$model")" = "$model_id"
    test "$(docker image inspect --format '{{.Id}}' "$agent")" = "$agent_id"
    test "$(docker image inspect --format '{{.Id}}' "$private")" = "$private_id"

    echo "Existing images preserved PASS"

    if [[ -n "$(docker image ls --no-trunc -q "$tag")" ]]; then
        echo "STOP | Existing image preserved: $tag"
        exit 1
    fi

    echo "Building $tag"

    docker buildx build \
        --builder default \
        --platform linux/amd64 \
        --load \
        --progress=plain \
        -f inference/Dockerfile \
        -t "$tag" \
        inference

    printf '\n========== New Inference Image ==========\n'

    docker image inspect \
        --format '{{.Id}} {{.Os}}/{{.Architecture}} User={{.Config.User}} Size={{.Size}}' \
        "$tag" | tee "$j/image.txt"

    test "$(docker image inspect --format '{{.Config.User}}' "$tag")" = "2000:0"

    test "$(docker image inspect --format '{{index .Config.Labels "ai.minimind.weights"}}' "$tag")" = "none"

    test "$(docker image inspect --format '{{index .Config.Labels "ai.minimind.component"}}' "$tag")" = "inference"

    test "$(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$tag")" = "linux/amd64"

    printf '\n========== Empty Model Directory Check ==========\n'

    docker run --rm \
        --pull=never \
        --network none \
        --read-only \
        --cap-drop ALL \
        --security-opt no-new-privileges \
        --entrypoint python \
        "$tag" \
        -IBc 'import os,pathlib; p=pathlib.Path("/model"); assert os.getuid()==2000; assert p.is_dir() and not any(p.iterdir()); print("EMPTY_MODEL_DIRECTORY_PASS")'

    test "$(docker image inspect --format '{{.Id}}' "$model")" = "$model_id"
    test "$(docker image inspect --format '{{.Id}}' "$agent")" = "$agent_id"
    test "$(docker image inspect --format '{{.Id}}' "$private")" = "$private_id"

    echo "Existing images preserved after build PASS"

    echo "STEP 119d.2 BUILD PASS | $tag | no push" | tee "$j/DONE"

} 2>&1 | tee -a "$j/build.log"
