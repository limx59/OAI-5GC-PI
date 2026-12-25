import json
import os
import socket
import time
import urllib.request
import urllib.error

host = "minimind-inference.minimind.svc.cluster.local"
base = f"http://{host}:8000"

key = os.environ["VLLM_API_KEY"]

assert len(key) >= 32

print("PASS | Inference API credential available")

addresses = socket.getaddrinfo(
    host, 8000, type=socket.SOCK_STREAM
)

assert addresses

print("PASS | Inference Service DNS resolution")

with urllib.request.urlopen(
    base + "/health", timeout=10
) as response:
    assert response.status == 200

print("PASS | Health endpoint HTTP 200")

for name, headers in (
    ("Missing API key", {}),
    ("Invalid API key", {
        "Authorization": "Bearer invalid-regression-key"
    })
):
    request = urllib.request.Request(
        base + "/v1/models",
        headers=headers
    )

    try:
        urllib.request.urlopen(request, timeout=10)
    except urllib.error.HTTPError as error:
        assert error.code == 401, error.code
    else:
        raise AssertionError(name + " unexpectedly accepted")

    print("PASS |", name, "rejected")

headers = {
    "Authorization": "Bearer " + key,
    "Content-Type": "application/json"
}

request = urllib.request.Request(
    base + "/v1/models",
    headers=headers
)

with urllib.request.urlopen(request, timeout=10) as response:
    assert response.status == 200
    models = json.load(response)

assert any(
    model["id"] == "minimind"
    for model in models["data"]
)

print("PASS | Authenticated model discovery")

payload = {
    "model": "minimind",
    "messages": [{
        "role": "user",
        "content": "What is Kubernetes?"
    }],
    "temperature": 0.2,
    "max_tokens": 128,
    "stream": False
}

request = urllib.request.Request(
    base + "/v1/chat/completions",
    data=json.dumps(payload).encode(),
    headers=headers,
    method="POST"
)

start = time.monotonic()

with urllib.request.urlopen(request, timeout=120) as response:
    assert response.status == 200
    result = json.load(response)

elapsed = time.monotonic() - start

assert result["model"] == "minimind"

choice = result["choices"][0]
content = choice["message"]["content"]
usage = result["usage"]

assert isinstance(content, str) and content.strip()
assert usage["completion_tokens"] > 0

print("Response:", content)
print("Finish reason:", choice["finish_reason"])
print("Completion tokens:", usage["completion_tokens"])
print(f"Latency: {elapsed:.3f} seconds")
print(
    f"Effective throughput: "
    f"{usage['completion_tokens']/elapsed:.2f} tokens/s"
)

print("PASS | Actual model generation")
print("INFERENCE_API_REGRESSION_PASS")
