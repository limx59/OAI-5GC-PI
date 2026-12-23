#!/usr/bin/env bash
set -euo pipefail
umask 077

cd "$(dirname "$(realpath "$0")")/.."

unset DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH BUILDX_BUILDER BUILDKIT_HOST
export DOCKER_HOST=unix:///var/run/docker.sock

j=$(mktemp -d "$HOME/minimind-runs/public119b_XXXXXXXX")

echo "Build log: $j/build.log"

trap 'rc=$?; echo "$rc" > "$j/exit.code"; echo "Worker exit: $rc | $j"' EXIT

exec 9>"$HOME/minimind-runs/.public119b.lock"
flock -n 9 || { echo "STOP | Already running"; exit 1; }

{
    tag="minimind-public-local:model-weightless-v1"

    docker version --format 'Engine {{.Server.Version}} {{.Server.Os}}/{{.Server.Arch}}'

    echo "0a4b6246a705e7cb5165cc5bec88f6d36ddcf8195e061ebb13670431bb46c89d  docs/build-context.SHA256SUMS" | sha256sum --strict -c -

    sha256sum --strict -c docs/build-context.SHA256SUMS

    test ! -L model

    python3 -IBu - <<'PY'
from pathlib import Path

root = Path("model")

expected = {
    "Dockerfile",
    ".dockerignore",
    "payload",
    "payload/SHA256SUMS",
    "payload/config.json",
    "payload/generation_config.json",
    "payload/tokenizer.json",
    "payload/tokenizer_config.json",
    "payload/special_tokens_map.json",
    "payload/chat_template.jinja",
}

actual = {
    p.relative_to(root).as_posix()
    for p in root.rglob("*")
}

assert actual == expected

for p in root.rglob("*"):
    assert not p.is_symlink()
    assert p.is_dir() if p == root / "payload" else p.is_file()

print("Model context allowlist PASS")
PY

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
        -t "$tag" \
        model

    printf '\n========== New Model Image ==========\n'

    docker image inspect \
        --format '{{.Id}} {{.Os}}/{{.Architecture}} User={{.Config.User}} Size={{.Size}}' \
        "$tag" | tee "$j/image.txt"

    test "$(docker image inspect --format '{{.Config.User}}' "$tag")" = "2000:0"

    test "$(docker image inspect --format '{{index .Config.Labels "ai.minimind.weights"}}' "$tag")" = "none"

    test "$(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$tag")" = "linux/amd64"

    echo "STEP 119b BUILD PASS | $tag | no push" | tee "$j/DONE"

} 2>&1 | tee -a "$j/build.log"
