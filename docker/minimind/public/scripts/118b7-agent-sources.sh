#!/usr/bin/env bash
set -euo pipefail
umask 077

cd "$(dirname "$(realpath "$0")")/.."

python3 -IBu - <<'PY'
import ast
import hashlib
import json
from pathlib import Path

src = Path("../agent/full1280")
dst = Path("agent")

def require(ok, msg):
    if not ok:
        raise SystemExit("STOP | " + msg)

def digest(data):
    return hashlib.sha256(data).hexdigest()

require(src.is_dir() and not src.is_symlink(), "Invalid source")
require(dst.is_dir() and not dst.is_symlink(), "Invalid destination")
require(not any(dst.iterdir()), "Destination is not empty")

files = {
    "agent.py": 5577,
    "prompt.json": 1124,
}

payload = {}

for name, size in files.items():
    p = src / name

    require(p.is_file() and not p.is_symlink(), "Invalid source " + name)

    data = p.read_bytes()

    require(len(data) == size, "Unexpected source size " + name)

    payload[name] = data

    print("Source SHA256", digest(data), name)

code = payload["agent.py"].decode("utf-8")

ast.parse(code)
compile(code, "agent.py", "exec")

prompt = json.loads(payload["prompt.json"])

require(set(prompt) == {"prefix", "suffix"}, "Invalid prompt keys")
require(
    all(isinstance(v, str) and v for v in prompt.values()),
    "Invalid prompt values"
)

ns = {"__name__": "offline"}
exec(compile(code, "agent.py", "exec"), ns)

require(ns["route"] == "/v1/solve", "Unexpected API route")
require(callable(ns["solve"]), "Missing solve function")
require(callable(ns["parse"]), "Missing parse function")

ns["template"] = prompt

q = "请计算(426+174)*15，另外请计算327-915，顺便请计算218+134*6"

g = ns["splitq"](q)

require(len(g) == 3, "Unexpected expression count")

def mock(path, body):
    require(path == "completions", "Unexpected API path")

    ids = [0, 2] if body["prompt"] == prompt["prefix"] + q + prompt["suffix"] else [retry]

    text = "".join(
        "<tool_call>" +
        json.dumps({
            "name": "calculate_math",
            "arguments": {"expression": g[i]}
        }) +
        "</tool_call>"
        for i in ids
    )

    return {
        "choices": [{
            "text": text,
            "token_ids": [11, 2],
            "finish_reason": "stop"
        }]
    }

ns["api"] = mock

retry = 1

status, result = ns["solve"](q, g)

require(status == 200, "Positive test status")
require(result["verified"] is True, "Positive verification failed")
require(result["plan"] == "13", "Unexpected plan")
require(result["retries"] == 1, "Unexpected retry count")
require(result["answer"] == "9000\n-588\n1022", "Unexpected answer")

print("Offline repair test PASS")

retry = 0

status, result = ns["solve"](q, g)

require(status == 502, "Negative test status")
require(result["verified"] is False, "Negative verification failed")
require("answer" not in result, "Unexpected answer")
require(result["retries"] == 1, "Unexpected retry count")

print("Offline rejection test PASS")

require(ns["slots"].acquire(False), "First slot unavailable")
require(ns["slots"].acquire(False), "Second slot unavailable")

try:
    status, result = ns["solve"](q, g)
    require(status == 503, "Busy test status")
    require(result["verified"] is False, "Busy verification failed")
finally:
    ns["slots"].release()
    ns["slots"].release()

print("Offline concurrency limit test PASS")

for name, data in payload.items():
    with (dst / name).open("xb") as f:
        f.write(data)

    require((dst / name).read_bytes() == data, "Copy mismatch " + name)
    require((src / name).read_bytes() == data, "Source changed " + name)

    print("Public SHA256", digest(data), name)

require(
    {p.name for p in dst.iterdir()} == set(files),
    "Unexpected destination contents"
)

print("STEP 118b.7 PASS | Agent sources ready | no model weights")
PY
