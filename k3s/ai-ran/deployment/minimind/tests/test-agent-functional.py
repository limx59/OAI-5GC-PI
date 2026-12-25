import json
import os
import time
import urllib.request
import urllib.error

url = (
    "http://minimind-agent.minimind.svc.cluster.local"
    ":8001/v1/solve"
)

key = os.environ["AGENT_API_KEY"]

def solve(question):
    request = urllib.request.Request(
        url,
        data=json.dumps(
            {"question": question},
            ensure_ascii=False
        ).encode("utf-8"),
        headers={
            "Authorization": "Bearer " + key,
            "Content-Type": "application/json"
        },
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

tests = [
    ("请计算12+34", "46"),
    ("请计算123*45", "5535"),
    ("请计算(12+34)*5", "230"),
    ("请计算12+34，另外请计算123*45", "46\n5535"),
    (
        "请计算12+34，另外请计算123*45，顺便请计算(12+34)*5",
        "46\n5535\n230"
    )
]

passed = 0

print("\n========== Valid Mathematical Requests ==========")

for i, (question, expected) in enumerate(tests, 1):
    print(f"\n========== Functional Test {i} ==========")
    print("Question:", question)
    print("Expected:", repr(expected))

    status, result, elapsed = solve(question)

    print("HTTP status:", status)
    print(f"Latency: {elapsed:.3f}s")
    print(json.dumps(result, ensure_ascii=False, indent=2))

    ok = (
        status == 200
        and result.get("verified") is True
        and result.get("answer") == expected
    )

    if ok:
        passed += 1
        print("PASS | Verified mathematical tool execution")
    else:
        print("FAIL | Mathematical tool execution")

print("\n========== Invalid Input Regression ==========")

invalid = [
    "计算12+34",
    "请计算12/3",
    "请计算1.5+2.5"
]

rejected = 0

for question in invalid:
    status, result, elapsed = solve(question)

    print("Question:", question)
    print("HTTP status:", status)
    print(json.dumps(result, ensure_ascii=False))

    if status == 400 and result.get("error") == "invalid_input":
        rejected += 1
        print("PASS | Invalid input rejected")
    else:
        print("FAIL | Invalid input validation")

print("\n========== Functional Test Summary ==========")

print(f"Mathematical tool tests: {passed}/{len(tests)}")
print(f"Invalid input tests: {rejected}/{len(invalid)}")

if passed != len(tests) or rejected != len(invalid):
    print("AGENT_FUNCTIONAL_TEST_FAIL")
    raise SystemExit(1)

print("AGENT_FUNCTIONAL_TEST_PASS")
