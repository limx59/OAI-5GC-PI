import hmac
import json
import os
import socket
import time
import urllib.request
import urllib.error

agent_host = "minimind-agent.minimind.svc.cluster.local"
inference_host = "minimind-inference.minimind.svc.cluster.local"

agent_base = f"http://{agent_host}:8001"
inference_base = f"http://{inference_host}:8000"

agent_key = os.environ["AGENT_API_KEY"]
inference_key = os.environ["VLLM_API_KEY"]

assert len(agent_key) >= 32
assert len(inference_key) >= 32
assert not hmac.compare_digest(agent_key, inference_key)

print("PASS | Independent API credentials available")

for host, port in (
    (agent_host, 8001),
    (inference_host, 8000)
):
    addresses = socket.getaddrinfo(
        host, port, type=socket.SOCK_STREAM
    )

    assert addresses

    print("PASS | DNS resolution:", host)

    start = time.monotonic()

    with socket.create_connection((host, port), timeout=10):
        elapsed = time.monotonic() - start

    print(f"PASS | TCP connectivity: {host}:{port}")
    print(f"TCP latency: {elapsed:.3f}s")

for path in ("/live", "/health"):
    with urllib.request.urlopen(
        agent_base + path, timeout=15
    ) as response:
        assert response.status == 200

    print("PASS | Agent endpoint:", path)

with urllib.request.urlopen(
    inference_base + "/health", timeout=15
) as response:
    assert response.status == 200

print("PASS | Agent to Inference health endpoint")

for name, key in (
    ("Missing credential", None),
    ("Agent credential", agent_key)
):
    headers = {}

    if key is not None:
        headers["Authorization"] = "Bearer " + key

    request = urllib.request.Request(
        inference_base + "/v1/models",
        headers=headers
    )

    try:
        urllib.request.urlopen(request, timeout=15)
    except urllib.error.HTTPError as error:
        assert error.code == 401, error.code
    else:
        raise AssertionError(name + " unexpectedly accepted")

    print("PASS | Inference rejected:", name)

request = urllib.request.Request(
    inference_base + "/v1/models",
    headers={
        "Authorization": "Bearer " + inference_key
    }
)

with urllib.request.urlopen(request, timeout=15) as response:
    assert response.status == 200
    result = json.load(response)

assert any(
    model["id"] == "minimind"
    for model in result["data"]
)

print("PASS | Agent to Inference authenticated model discovery")

payload = {
    "model": "minimind",
    "messages": [{
        "role": "user",
        "content": "What is 12 plus 34?"
    }],
    "temperature": 0.2,
    "max_tokens": 64,
    "stream": False
}

request = urllib.request.Request(
    inference_base + "/v1/chat/completions",
    data=json.dumps(payload).encode(),
    headers={
        "Authorization": "Bearer " + inference_key,
        "Content-Type": "application/json"
    },
    method="POST"
)

start = time.monotonic()

with urllib.request.urlopen(request, timeout=120) as response:
    assert response.status == 200
    result = json.load(response)

elapsed = time.monotonic() - start

assert result["model"] == "minimind"

content = result["choices"][0]["message"]["content"]
tokens = result["usage"]["completion_tokens"]

assert isinstance(content, str) and content.strip()
assert tokens > 0

print("Model response:", content)
print("Completion tokens:", tokens)
print(f"Latency: {elapsed:.3f}s")
print(f"Effective throughput: {tokens / elapsed:.2f} tokens/s")

print("PASS | Agent to Inference cross-pod generation")
print("AGENT_INFERENCE_CONNECTIVITY_PASS")
