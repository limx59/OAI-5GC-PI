import base64
import json
import subprocess
import time
import urllib.request
import urllib.error

url = "http://127.0.0.1:18001/v1/solve"

secret = json.loads(
    subprocess.check_output([
        "kubectl", "--context", "default",
        "-n", "minimind",
        "get", "secret", "minimind-agent-auth",
        "-o", "json"
    ])
)

key = base64.b64decode(
    secret["data"]["AGENT_API_KEY"],
    validate=True
).decode()

assert len(key) >= 32

print("PASS | Client credential available")

def solve(question, credential=None):
    headers = {"Content-Type": "application/json"}

    if credential is not None:
        headers["Authorization"] = "Bearer " + credential

    request = urllib.request.Request(
        url,
        data=json.dumps(
            {"question": question},
            ensure_ascii=False
        ).encode(),
        headers=headers,
        method="POST"
    )

    start = time.monotonic()

    try:
        with urllib.request.urlopen(
            request, timeout=400
        ) as response:
            status = response.status
            result = json.load(response)
    except urllib.error.HTTPError as error:
        status = error.code
        result = json.load(error)

    return status, result, time.monotonic() - start

status, result, elapsed = solve("请计算12+34")

assert status == 401

print("PASS | Unauthenticated client rejected")

tests = [
    ("请计算12+34", "46"),
    ("请计算123*45", "5535"),
    ("请计算(12+34)*5", "230"),
    (
        "请计算12+34，另外请计算123*45",
        "46\n5535"
    ),
    (
        "请计算12+34，另外请计算123*45，顺便请计算(12+34)*5",
        "46\n5535\n230"
    )
]

passed = 0
latencies = []
retries = 0

for i, (question, expected) in enumerate(tests, 1):
    print(f"\n========== E2E Test {i} ==========")
    print("Question:", question)

    status, result, elapsed = solve(question, key)

    print("HTTP status:", status)
    print("Response:", json.dumps(result, ensure_ascii=False))
    print(f"Latency: {elapsed:.3f}s")

    ok = (
        status == 200
        and result.get("verified") is True
        and result.get("answer") == expected
    )

    if ok:
        passed += 1
        latencies.append(elapsed)
        retries += result["retries"]
        print("PASS | Independent client E2E")
    else:
        print("FAIL | Independent client E2E")

print("\n========== E2E Summary ==========")

print(f"Passed: {passed}/{len(tests)}")
print("Total retries:", retries)

if latencies:
    print(f"Average latency: {sum(latencies)/len(latencies):.3f}s")

assert passed == len(tests)

print("MINIMIND_INDEPENDENT_CLIENT_E2E_PASS")
