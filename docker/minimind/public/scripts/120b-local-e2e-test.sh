#!/usr/bin/env bash
set -euo pipefail
umask 077
ulimit -c 0

cd "$(dirname "$(realpath "$0")")/.."

unset DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH
unset BUILDX_BUILDER BUILDKIT_HOST

export DOCKER_HOST=unix:///var/run/docker.sock
export LC_ALL=C.UTF-8

j=$(mktemp -d "$HOME/minimind-runs/public120b_XXXXXXXX")

echo "Test directory: $j"

exec > >(tee -a "$j/test.log") 2>&1

suffix="${j##*_}"

net="mm120b-net-$suffix"
vol="mm120b-model-$suffix"

seed="mm120b-seed-$suffix"
model="mm120b-model-$suffix"
repeat="mm120b-repeat-$suffix"
infer="mm120b-infer-$suffix"
agent="mm120b-agent-$suffix"

model_ref="minimind-public-local:model-weightless-v1"
infer_ref="minimind-public-local:inference-gpu-nvidia-cu132-weightless-v1"
agent_ref="minimind-public-local:agent-weightless-v1"

model_id="sha256:9debc02a582c818f1f89e5e341ae1bf6dd920d4963e97dd7b0b25c4997fd63d3"
infer_id="sha256:9980c6827ddce39e8963c3471b4519478849a2426d4aaa073ae1b211defdb28b"
agent_id="sha256:7be6e7a8751137183196a0043a52dea51f3b2d462026e1b11a90caa4abbc9dda"

private_gpu="limx59/minimind:full1280-gpu-nvidia-cu132"
private_agent="limx59/minimind:agent-full1280"

private_gpu_id="sha256:381c23b79b73821014c8ab06b15837edef71421b40191f223468a8401671fc6e"
private_agent_id="sha256:fa73ff27139aa96eabb9dde9a6a42d1344de880b6641a8850f15580e696f53f9"

payload="$HOME/minimind-runs/images116e_JG1fgpfk/model-image/payload"

export MODEL_MANIFEST_SHA256="91de0a21c57d15a342c1b9c9127737fb7ec555ea8c832f9ae6fd519f1c82cff5"
export MODEL_WEIGHT_SHA256="919751082a953870732928c1614d5313dd79c26c65febe9c4b15b6f69b3c37f2"

volume_created=0

check_images() {
    test "$(docker image inspect --format '{{.Id}}' "$model_ref")" = "$model_id"
    test "$(docker image inspect --format '{{.Id}}' "$infer_ref")" = "$infer_id"
    test "$(docker image inspect --format '{{.Id}}' "$agent_ref")" = "$agent_id"

    test "$(docker image inspect --format '{{.Id}}' "$private_gpu")" = "$private_gpu_id"
    test "$(docker image inspect --format '{{.Id}}' "$private_agent")" = "$private_agent_id"
}

cleanup() {
    rc=$?

    trap - EXIT INT TERM

    set +e

    printf '\n========== Test Resource Cleanup ==========\n'

    for name in agent infer model repeat seed; do
        if [[ -s "$j/$name.id" ]]; then
            cid=$(cat "$j/$name.id")

            if docker container inspect "$cid" >/dev/null 2>&1; then

                docker logs "$cid" 2>&1 |
                    python3 -IBc '
import os
import sys

keys = [
    os.environ.get("VLLM_API_KEY", ""),
    os.environ.get("AGENT_API_KEY", "")
]

for line in sys.stdin:
    for key in keys:
        if key:
            line = line.replace(key, "[REDACTED]")
    sys.stdout.write(line)
' > "$j/$name.log" || rc=1

                docker container rm -f "$cid" >/dev/null || rc=1

                echo "Removed test container: $name"
            fi
        fi
    done

    if [[ -s "$j/network.id" ]]; then
        docker network rm "$(cat "$j/network.id")" >/dev/null || rc=1
        echo "Test network cleanup completed"
    fi

    if [[ "$volume_created" = 1 ]]; then
        docker volume rm "$vol" >/dev/null || rc=1
        echo "Test volume cleanup completed"
    fi

    unset VLLM_API_KEY AGENT_API_KEY

    if ! check_images; then
        echo "FAIL | Original image identity check"
        rc=1
    else
        echo "Original private and public candidate images preserved"
    fi

    printf '\n========== Final E2E Status ==========\n'

    if [[ "$rc" = 0 ]]; then
        echo "STEP 120b E2E PASS | MODEL + INFERENCE + AGENT"
        echo "LOCAL VALIDATION ONLY | NO TAG | NO PUSH"
        echo "PUBLIC RELEASE NOT AUTHORIZED"
        echo "STEP 120b E2E PASS" > "$j/DONE"
    else
        echo "STEP 120b E2E FAIL | NO TAG | NO PUSH"
    fi

    echo "$rc" > "$j/exit.code"

    echo "Test results: $j"
    echo "Worker exit: $rc"

    exit "$rc"
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

exec 9>>"$HOME/minimind-runs/.public120b.lock"

flock -n 9 || {
    echo "STOP | E2E test already running"
    exit 1
}

printf '\n========== Environment ==========\n'

python3 -IBc '
import sys
assert sys.version_info[:3] == (3,14,4)
print("Python:", sys.version.split()[0])
'

docker version --format 'Engine {{.Server.Version}} {{.Server.Os}}/{{.Server.Arch}}'

printf '\n========== Image Identity Verification ==========\n'

check_images

for ref in "$model_ref" "$infer_ref" "$agent_ref"; do
    test "$(docker image inspect \
        --format '{{index .Config.Labels "ai.minimind.weights"}}' \
        "$ref")" = "none"

    test "$(docker image inspect \
        --format '{{.Os}}/{{.Architecture}}' \
        "$ref")" = "linux/amd64"

    docker image inspect \
        --format '{{.Id}} {{.Os}}/{{.Architecture}} User={{.Config.User}}' \
        "$ref"
done

echo "Image identity PASS | 3 public + 2 private"

printf '\n========== Build Context Integrity ==========\n'

echo "7ee490bea961b2603f7aebc19c75d56a7f78759a8af747b3bd830dceb6d27afa  docs/build-context-v2.SHA256SUMS" |
    sha256sum --strict -c -

sha256sum --strict -c docs/build-context-v2.SHA256SUMS

printf '\n========== External Model Integrity ==========\n'

test -d "$payload"
test ! -L "$payload"

python3 -IBu - "$payload" <<'PY'
import hashlib
import os
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])

names = {
    "chat_template.jinja",
    "config.json",
    "generation_config.json",
    "model.safetensors",
    "special_tokens_map.json",
    "tokenizer.json",
    "tokenizer_config.json",
}

def digest(p):
    with p.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()

assert {p.name for p in root.iterdir()} == names | {"SHA256SUMS"}

for p in root.iterdir():
    assert p.is_file() and not p.is_symlink()

manifest = root / "SHA256SUMS"

assert digest(manifest) == os.environ["MODEL_MANIFEST_SHA256"]

entries = {}

for line in manifest.read_text().splitlines():
    m = re.fullmatch(r"([0-9a-f]{64})  ([A-Za-z0-9_.-]+)", line)
    assert m
    h, name = m.groups()
    assert name in names and name not in entries
    entries[name] = h

assert set(entries) == names

for name, h in sorted(entries.items()):
    assert digest(root / name) == h, name
    print("External payload verified:", name)

assert entries["model.safetensors"] == os.environ["MODEL_WEIGHT_SHA256"]

metadata = Path("model/payload")

for name in sorted(names - {"model.safetensors"}):
    assert digest(metadata / name) == entries[name], name

print("Public metadata matches external model PASS")
print("External model integrity PASS")
PY

printf '\n========== Temporary Resource Preflight ==========\n'

for name in "$seed" "$model" "$repeat" "$infer" "$agent"; do
    if docker container inspect "$name" >/dev/null 2>&1; then
        echo "STOP | Existing container name"
        exit 1
    fi
done

if docker volume inspect "$vol" >/dev/null 2>&1; then
    echo "STOP | Existing volume preserved"
    exit 1
fi

if docker network inspect "$net" >/dev/null 2>&1; then
    echo "STOP | Existing network preserved"
    exit 1
fi

docker volume create \
    --label ai.minimind.test=120b \
    "$vol"

volume_created=1

docker network create \
    --internal \
    --label ai.minimind.test=120b \
    "$net" > "$j/network.id"

test "$(docker network inspect \
    --format '{{.Internal}}' "$net")" = "true"

echo "Isolated network and volume ready"

printf '\n========== Seed External Weight ==========\n'

tar -C "$payload" -cf - model.safetensors SHA256SUMS |
docker run --pull=never -i \
    --name "$seed" \
    --cidfile "$j/seed.id" \
    --network none \
    --user 0:0 \
    --mount "type=volume,source=$vol,target=/model" \
    --entrypoint /bin/sh \
    "$model_ref" \
    -ec '
        test -z "$(ls -A /model)"
        tar -xf - -C /model
        chown 2000:0 /model /model/model.safetensors /model/SHA256SUMS
        chmod 0770 /model
        chmod 0440 /model/model.safetensors /model/SHA256SUMS
        test -f /model/model.safetensors
        test -f /model/SHA256SUMS
        echo EXTERNAL_WEIGHT_READY
    '

printf '\n========== Model Container ==========\n'

docker run --pull=never \
    --name "$model" \
    --cidfile "$j/model.id" \
    --network none \
    --read-only \
    --cap-drop ALL \
    --security-opt no-new-privileges \
    --mount "type=volume,source=$vol,target=/model" \
    "$model_ref"

docker logs "$model" 2>&1 |
    grep -Fx MODEL_METADATA_READY

test "$(docker inspect \
    --format '{{.State.ExitCode}}' "$model")" = 0

echo "Model container initialization PASS"

printf '\n========== Model Initialization Idempotence ==========\n'

docker run --pull=never \
    --name "$repeat" \
    --cidfile "$j/repeat.id" \
    --network none \
    --read-only \
    --cap-drop ALL \
    --security-opt no-new-privileges \
    --mount "type=volume,source=$vol,target=/model" \
    "$model_ref"

docker logs "$repeat" 2>&1 |
    grep -Fx MODEL_METADATA_READY

test "$(docker inspect \
    --format '{{.State.ExitCode}}' "$repeat")" = 0

echo "Model initialization idempotence PASS"

printf '\n========== Generate Temporary API Credentials ==========\n'

VLLM_API_KEY=$(python3 -IBc \
    'import secrets; print(secrets.token_hex(32))')

AGENT_API_KEY=$(python3 -IBc \
    'import secrets; print(secrets.token_hex(32))')

export VLLM_API_KEY AGENT_API_KEY

echo "Temporary credentials generated | values hidden"

printf '\n========== Start GPU Inference Container ==========\n'

check_images

docker run -d --pull=never \
    --name "$infer" \
    --cidfile "$j/infer.id" \
    --network "$net" \
    --network-alias minimind-vllm \
    --gpus all \
    --shm-size=1g \
    --cap-drop ALL \
    --security-opt no-new-privileges \
    --mount "type=volume,source=$vol,target=/model,readonly" \
    -e CUDA_VISIBLE_DEVICES=0 \
    -e VLLM_HOST_IP=127.0.0.1 \
    -e MODEL_MANIFEST_SHA256 \
    -e MODEL_WEIGHT_SHA256 \
    -e VLLM_API_KEY \
    "$infer_ref"

printf '\n========== Start Agent Container ==========\n'

docker run -d --pull=never \
    --name "$agent" \
    --cidfile "$j/agent.id" \
    --network "$net" \
    --network-alias minimind-agent \
    --read-only \
    --cap-drop ALL \
    --security-opt no-new-privileges \
    -e VLLM_HOST=minimind-vllm \
    -e VLLM_PORT=8000 \
    -e VLLM_API_KEY \
    -e AGENT_API_KEY \
    "$agent_ref"

printf '\n========== Wait For Service Readiness ==========\n'

start=$SECONDS
ready=0

while (( SECONDS - start < 600 )); do

    test "$(docker inspect \
        --format '{{.State.Running}}' "$infer")" = "true"

    test "$(docker inspect \
        --format '{{.State.Running}}' "$agent")" = "true"

    if docker exec "$agent" python -IBc '
import http.client
import json
import os

c = http.client.HTTPConnection(
    "127.0.0.1", 8001, timeout=5
)

c.request("GET", "/health")
r = c.getresponse()
assert r.status == 200
r.read()
c.close()

c = http.client.HTTPConnection(
    "minimind-vllm", 8000, timeout=5
)

c.request(
    "GET",
    "/v1/models",
    headers={
        "Authorization": "Bearer " + os.environ["VLLM_API_KEY"]
    }
)

r = c.getresponse()
assert r.status == 200

models = json.loads(r.read())["data"]

assert any(m["id"] == "minimind" for m in models)

c.close()
' >/dev/null 2>&1; then

        ready=1
        break
    fi

    echo "Waiting for services: $((SECONDS-start))s"

    sleep 10
done

test "$ready" = 1

echo "Inference API ready PASS"
echo "Agent API ready PASS"
echo "Agent-to-Inference DNS and connectivity PASS"

printf '\n========== Model Integrity Runtime Evidence ==========\n'

docker logs "$infer" 2>&1 |
    grep -Fx MODEL_INTEGRITY_VERIFIED

printf '\n========== GPU Runtime Verification ==========\n'

docker exec "$infer" python -IBu -c '
import torch

assert torch.cuda.is_available()
assert torch.cuda.is_bf16_supported(including_emulation=False)
assert torch.version.cuda == "13.2"

print("CUDA:", torch.version.cuda)
print("PyTorch:", torch.__version__)
print("GPU:", torch.cuda.get_device_name(0))
print("BF16: SUPPORTED")
print("GPU runtime PASS")
'

printf '\n========== End-to-End API Verification ==========\n'

docker exec -i "$agent" python -IBu - <<'PY' |
    tee "$j/api-test.txt"
import ast
import http.client
import json
import os
from pathlib import Path

def request(host, port, method, path, body=None, key=None):
    headers = {}

    if key is not None:
        headers["Authorization"] = "Bearer " + key

    if body is not None:
        headers["Content-Type"] = "application/json"
        body = json.dumps(body, ensure_ascii=False).encode("utf-8")

    conn = http.client.HTTPConnection(
        host,
        port,
        timeout=180,
    )

    try:
        conn.request(method, path, body=body, headers=headers)
        response = conn.getresponse()
        status = response.status
        raw = response.read(1048577)
        assert len(raw) <= 1048576
        return status, raw
    finally:
        conn.close()

vllm_key = os.environ["VLLM_API_KEY"]
agent_key = os.environ["AGENT_API_KEY"]

status, _ = request(
    "minimind-vllm", 8000,
    "GET", "/v1/models"
)

assert status in (401, 403), status

print("Inference unauthorized request rejected PASS")

status, raw = request(
    "minimind-vllm", 8000,
    "GET", "/v1/models",
    key=vllm_key
)

assert status == 200

models = json.loads(raw)["data"]

assert any(m["id"] == "minimind" for m in models)

print("Inference authorized request PASS")

tree = ast.parse(Path("/app/agent.py").read_text())

handlers = [
    node for node in ast.walk(tree)
    if isinstance(node, ast.FunctionDef)
    and node.name == "do_POST"
]

assert len(handlers) == 1

strings = {
    node.value
    for node in ast.walk(handlers[0])
    if isinstance(node, ast.Constant)
    and isinstance(node.value, str)
}

candidates = [
    name for name in (
        "question",
        "query",
        "text",
        "input",
        "q",
        "prompt",
        "message",
    )
    if name in strings
]

assert candidates, "Request field not recognized"

question = "请计算(426+174)*15，另外请计算327-915，顺便请计算218+134*6"

status, _ = request(
    "127.0.0.1", 8001,
    "POST", "/v1/solve",
    body={candidates[0]: question},
)

assert status in (401, 403), status

print("Agent unauthorized request rejected PASS")

result = None

for field in candidates:
    status, raw = request(
        "127.0.0.1", 8001,
        "POST", "/v1/solve",
        body={field: question},
        key=agent_key,
    )

    if status in (400, 422):
        continue

    print("Agent HTTP status:", status)

    assert status == 200, "Agent inference request failed"

    result = json.loads(raw)
    break

assert result is not None, "Agent request schema rejected"

assert result["verified"] is True

expected = "9000\n-588\n1022"

assert result["answer"] == expected, "Unexpected answer"

print("Question:", question)

print("Expected results:")
print(expected)

print("Actual results:")
print(result["answer"])

print("Verified:", result["verified"])

if isinstance(result.get("retries"), int):
    print("Retries:", result["retries"])

print("Real model inference PASS")
print("Agent tool execution PASS")
print("Mathematical answer verification PASS")
print("E2E_API_PASS")
PY

grep -Fx E2E_API_PASS "$j/api-test.txt"

printf '\n========== Container Isolation Verification ==========\n'

for name in "$infer" "$agent"; do

    test "$(docker inspect \
        --format '{{len .HostConfig.PortBindings}}' \
        "$name")" = 0

    docker inspect \
        --format '{{.Name}} Running={{.State.Running}} User={{.Config.User}}' \
        "$name"
done

test "$(docker inspect \
    --format '{{range .Mounts}}{{if eq .Destination "/model"}}{{.RW}}{{end}}{{end}}' \
    "$infer")" = "false"

echo "No host ports published PASS"
echo "Inference model volume read-only PASS"

printf '\n========== Final Image Identity Verification ==========\n'

check_images

echo "Image identities unchanged PASS | 5/5"

printf '\n========== E2E Test Summary ==========\n'

echo "Model initialization: PASS"
echo "Model idempotence: PASS"
echo "External weight integrity: PASS"
echo "Inference startup: PASS"
echo "GPU CUDA 13.2: PASS"
echo "GPU BF16: PASS"
echo "Agent startup: PASS"
echo "Internal network connectivity: PASS"
echo "API authentication: PASS"
echo "Real mathematical inference: PASS"
echo "Answer verification: PASS"
echo "Original images preserved: PASS"
echo "Images pushed: 0"

