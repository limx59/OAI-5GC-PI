#!/usr/bin/env bash
set -euo pipefail
umask 077

cd "$(dirname "$(realpath "$0")")/.."

unset DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH BUILDX_BUILDER BUILDKIT_HOST
export DOCKER_HOST=unix:///var/run/docker.sock

j=$(mktemp -d "$HOME/minimind-runs/public119c_XXXXXXXX")

echo "Build log: $j/build.log"

trap 'rc=$?; echo "$rc" > "$j/exit.code"; echo "Worker exit: $rc | $j"' EXIT

exec 9>"$HOME/minimind-runs/.public119c.lock"
flock -n 9 || { echo "STOP | Already running"; exit 1; }

{
    tag="minimind-public-local:agent-weightless-v1"

    docker version --format 'Engine {{.Server.Version}} {{.Server.Os}}/{{.Server.Arch}}'

    echo "7ee490bea961b2603f7aebc19c75d56a7f78759a8af747b3bd830dceb6d27afa  docs/build-context-v2.SHA256SUMS" | sha256sum --strict -c -

    sha256sum --strict -c docs/build-context-v2.SHA256SUMS

    python3 -IBu - <<'PY'
from pathlib import Path

root = Path("agent")

assert root.is_dir() and not root.is_symlink()

expected = {
    "Dockerfile",
    ".dockerignore",
    "agent.py",
    "prompt.json",
}

actual = {
    p.relative_to(root).as_posix()
    for p in root.rglob("*")
}

assert actual == expected, sorted(actual ^ expected)

for p in root.rglob("*"):
    assert p.is_file() and not p.is_symlink(), str(p)

print("Agent context allowlist PASS | 4 files")
PY

    test "$(docker image inspect --format '{{.Id}}' minimind-public-local:model-weightless-v1)" = "sha256:9debc02a582c818f1f89e5e341ae1bf6dd920d4963e97dd7b0b25c4997fd63d3"

    echo "Existing Model image preserved PASS"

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
        -f agent/Dockerfile \
        -t "$tag" \
        agent

    printf '\n========== New Agent Image ==========\n'

    docker image inspect \
        --format '{{.Id}} {{.Os}}/{{.Architecture}} User={{.Config.User}} Size={{.Size}}' \
        "$tag" | tee "$j/image.txt"

    test "$(docker image inspect --format '{{.Config.User}}' "$tag")" = "10001:10001"

    test "$(docker image inspect --format '{{index .Config.Labels "ai.minimind.weights"}}' "$tag")" = "none"

    test "$(docker image inspect --format '{{index .Config.Labels "ai.minimind.component"}}' "$tag")" = "agent"

    test "$(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$tag")" = "linux/amd64"

    test "$(docker image inspect --format '{{.Id}}' minimind-public-local:model-weightless-v1)" = "sha256:9debc02a582c818f1f89e5e341ae1bf6dd920d4963e97dd7b0b25c4997fd63d3"

    echo "STEP 119c BUILD PASS | $tag | no push" | tee "$j/DONE"

} 2>&1 | tee -a "$j/build.log"
