#!/usr/bin/env bash
set -euo pipefail
umask 077

cd "$(dirname "$(realpath "$0")")/.."

test -d agent
test ! -L agent

f=agent/Dockerfile

test ! -e "$f"
test ! -L "$f"

test -f agent/agent.py
test ! -L agent/agent.py
test -f agent/prompt.json
test ! -L agent/prompt.json

sha256sum --strict -c - <<'SUMS'
39899457520f884044e6a01181e74c739d7fab32a8552a9bc2ec5002170193c1  agent/agent.py
ee6d0c42bec2a178215f425cfbf4b51026b154864ed3c03fc5ad0e30cb457f2a  agent/prompt.json
SUMS

set -o noclobber

cat > "$f" <<'DOCKERFILE'
ARG PYTHON_BASE=docker.io/library/python:3.12-slim
FROM ${PYTHON_BASE}

WORKDIR /app

ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

COPY --chown=10001:10001 --chmod=0444 agent.py /app/agent.py

RUN mkdir -p /etc/minimind && chmod 0755 /etc/minimind

COPY --chown=10001:10001 --chmod=0444 prompt.json /etc/minimind/prompt.json

LABEL ai.minimind.component="agent"
LABEL ai.minimind.weights="none"
LABEL ai.minimind.api="/v1/solve"

USER 10001:10001

RUN python -IBc "import os,json,runpy; a=runpy.run_path('/app/agent.py'); p=json.load(open('/etc/minimind/prompt.json')); assert os.getuid()==10001 and os.getgid()==10001 and a['route']=='/v1/solve' and set(p)=={'prefix','suffix'} and all(isinstance(v,str) and v for v in p.values())"

EXPOSE 8001

ENTRYPOINT ["python","-IBu","/app/agent.py"]
DOCKERFILE

python3 -IBu - <<'PY'
from pathlib import Path

p = Path("agent/Dockerfile")
text = p.read_text()

copies = [
    line for line in text.splitlines()
    if line.startswith(("COPY ", "ADD "))
]

expected = [
    "COPY --chown=10001:10001 --chmod=0444 agent.py /app/agent.py",
    "COPY --chown=10001:10001 --chmod=0444 prompt.json /etc/minimind/prompt.json",
]

assert copies == expected
assert "model.safetensors" not in text
assert "COPY payload" not in text
assert "full1280" not in text
assert 'LABEL ai.minimind.weights="none"' in text
assert "USER 10001:10001" in text
assert "VLLM_API_KEY" not in text
assert "AGENT_API_KEY" not in text

print("Dockerfile COPY allowlist PASS")
print("No embedded model payload PASS")
print("No checkpoint label PASS")
print("No embedded API credentials PASS")
print("Non-root runtime configuration PASS")
PY

sha256sum "$f"

echo "STEP 118b.8 PASS | weightless Agent Dockerfile created"
