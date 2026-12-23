#!/usr/bin/env bash
set -euo pipefail
umask 077

cd "$(dirname "$(realpath "$0")")/.."

unset DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH BUILDX_BUILDER BUILDKIT_HOST
export DOCKER_HOST=unix:///var/run/docker.sock

j=$(mktemp -d "$HOME/minimind-runs/public119b2_XXXXXXXX")

echo "Build log: $j/build.log"

trap 'rc=$?; echo "$rc" > "$j/exit.code"; echo "Worker exit: $rc | $j"' EXIT

exec 9>"$HOME/minimind-runs/.public119b.lock"
flock -n 9 || { echo "STOP | Already running"; exit 1; }

{
    tag="minimind-public-local:model-weightless-v1"

    docker version --format 'Engine {{.Server.Version}} {{.Server.Os}}/{{.Server.Arch}}'

    echo "0a4b6246a705e7cb5165cc5bec88f6d36ddcf8195e061ebb13670431bb46c89d  docs/build-context.SHA256SUMS" | sha256sum --strict -c -

    sha256sum --strict -c docs/build-context.SHA256SUMS

    sha256sum --strict -c - <<'SUMS'
f8ed7a0c7006fa47673f5efcba5d9582e631339682b98448d8863660120eee80  model/Dockerfile.v2
312f164d691337ce5b1fe61e8e56b570085ca6e78537c4bce77ab6b43e8099de  model/Dockerfile.v2.dockerignore
SUMS

    python3 -IBu - <<'PY'
import hashlib
import stat
from pathlib import Path

old = Path("docs/build-context.SHA256SUMS")
new = Path("docs/build-context-v2.SHA256SUMS")

expected = {}

for line in old.read_text().splitlines():
    h, name = line.split("  ", 1)
    assert name not in expected
    expected[name] = h

expected.update({
    "model/Dockerfile.v2": "f8ed7a0c7006fa47673f5efcba5d9582e631339682b98448d8863660120eee80",
    "model/Dockerfile.v2.dockerignore": "312f164d691337ce5b1fe61e8e56b570085ca6e78537c4bce77ab6b43e8099de",
})

actual = set()
directories = set()

for component in ("model", "inference", "agent"):
    root = Path(component)
    assert root.is_dir() and not root.is_symlink()

    for p in root.rglob("*"):
        mode = p.lstat().st_mode

        assert not stat.S_ISLNK(mode), str(p)

        if stat.S_ISDIR(mode):
            directories.add(p.as_posix())
        elif stat.S_ISREG(mode):
            actual.add(p.as_posix())
        else:
            raise SystemExit("STOP | Special file " + str(p))

assert directories == {"model/payload"}
assert actual == set(expected), sorted(actual ^ set(expected))

for name, h in sorted(expected.items()):
    assert hashlib.sha256(Path(name).read_bytes()).hexdigest() == h, name

data = "".join(
    h + "  " + name + "\n"
    for name, h in sorted(expected.items())
)

assert not new.is_symlink()

if new.exists():
    assert new.is_file()
    assert new.read_text() == data
else:
    with new.open("x") as f:
        f.write(data)

print("Updated context allowlist PASS | 19 files")
print("Updated audit SHA256:", hashlib.sha256(new.read_bytes()).hexdigest())
PY

    sha256sum --strict -c docs/build-context-v2.SHA256SUMS

    if [[ -n "$(docker image ls --no-trunc -q "$tag")" ]]; then
        echo "STOP | Existing image preserved: $tag"
        exit 1
    fi

    echo "Building $tag using Dockerfile.v2"

    docker buildx build \
        --builder default \
        --platform linux/amd64 \
        --load \
        --progress=plain \
        --build-arg BUSYBOX_BASE=docker.io/library/busybox:1.37@sha256:5b0da975d434fb4475a57a353c505122dffbe8b066b7414a3a4391e20bc41028 \
        -f model/Dockerfile.v2 \
        -t "$tag" \
        model

    printf '\n========== New Model Image ==========\n'

    docker image inspect \
        --format '{{.Id}} {{.Os}}/{{.Architecture}} User={{.Config.User}} Size={{.Size}}' \
        "$tag" | tee "$j/image.txt"

    test "$(docker image inspect --format '{{.Config.User}}' "$tag")" = "2000:0"

    test "$(docker image inspect --format '{{index .Config.Labels "ai.minimind.weights"}}' "$tag")" = "none"

    test "$(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$tag")" = "linux/amd64"

    echo "STEP 119b.2 BUILD PASS | $tag | no push" | tee "$j/DONE"

} 2>&1 | tee -a "$j/build.log"
