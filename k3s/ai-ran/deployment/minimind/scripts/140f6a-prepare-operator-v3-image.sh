#!/usr/bin/env bash

set -euo pipefail
umask 077

cd "$(git rev-parse --show-toplevel)"

base="$PWD/k3s/ai-ran/deployment/minimind"
state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"
public="$PWD/docker/minimind/public"

prev="$state/agent140f5a_nWMuQJw0"
regression="$state/agent140f5c3_PFnziRxj"

source="$public/operator"
target="$public/operator-v3"

test "$(git branch --show-current)" = k3s
test "$(cat "$prev/exit.code")" = 0
test "$(cat "$regression/exit.code")" = 0
test ! -e "$target"
test ! -L "$target"

run=$(mktemp -d "$state/agent140f6a_XXXXXXXX")

echo "Run directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

{
    printf '\n========== Previous Controller Evidence ==========\n'

    (
        cd "$prev"
        sha256sum --strict -c SHA256SUMS
    )

    (
        cd "$regression"
        sha256sum --strict -c SHA256SUMS
    )

    sha256sum --strict -c "$prev/source-before.SHA256SUMS"

    printf '\n========== Prepare Isolated Build Context ==========\n'

    stage="$run/operator-v3"

    mkdir "$stage"

    cp "$prev/minimind_operator_v3.py" \
        "$stage/minimind_operator.py"

    for name in job inference-deployment inference-service; do
        cp "$source/$name.json" "$stage/$name.json"
    done

    cp "$base/base/agent/deployment.json" \
        "$stage/agent-deployment.json"

    cp "$base/base/agent/service.json" \
        "$stage/agent-service.json"

    printf '\n========== Generate Operator V3 Dockerfile ==========\n'

    cat > "$run/prepare-dockerfile.py" <<'PY'
import sys
from pathlib import Path

source = Path(sys.argv[1])
target = Path(sys.argv[2])

text = source.read_text()

old = 'LABEL ai.minimind.version="v2"'
new = 'LABEL ai.minimind.version="v3"'

assert text.count(old) == 1
text = text.replace(old, new)

old = 'USER 2000:0'

new = """COPY --chown=2000:0 --chmod=0440 agent-deployment.json /operator/agent-deployment.json
COPY --chown=2000:0 --chmod=0440 agent-service.json /operator/agent-service.json

USER 2000:0"""

assert text.count(old) == 1
text = text.replace(old, new)

assert 'ENTRYPOINT ["python3", "-IBu", "/operator/minimind_operator.py"]' in text
assert 'LABEL ai.minimind.weights="none"' in text
assert 'LABEL ai.minimind.hardware="cpu"' in text

target.write_text(text)

print("PASS | Operator V3 version label")
print("PASS | Original base image preserved")
print("PASS | Agent templates embedded")
print("PASS | Non-root UID/GID preserved")
print("PASS | Original entrypoint preserved")
PY

    python3 -IBc \
        'import sys; from pathlib import Path; p=Path(sys.argv[1]); compile(p.read_text(),str(p),"exec")' \
        "$run/prepare-dockerfile.py"

    echo "PASS | Dockerfile generator Python syntax"

    python3 -IBu "$run/prepare-dockerfile.py" \
        "$source/Dockerfile" \
        "$stage/Dockerfile"

    printf '\n========== Generate Docker Build Allowlist ==========\n'

    cat > "$stage/.dockerignore" <<'IGNORE'
**
!Dockerfile
!.dockerignore
!minimind_operator.py
!job.json
!inference-deployment.json
!inference-service.json
!agent-deployment.json
!agent-service.json
IGNORE

    printf '\n========== Validate Build Context ==========\n'

    cat > "$run/validate-context.py" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

expected = {
    "Dockerfile",
    ".dockerignore",
    "minimind_operator.py",
    "job.json",
    "inference-deployment.json",
    "inference-service.json",
    "agent-deployment.json",
    "agent-service.json"
}

assert {p.name for p in root.iterdir()} == expected
assert all(p.is_file() and not p.is_symlink() for p in root.iterdir())

controller = root / "minimind_operator.py"

compile(controller.read_text(), str(controller), "exec")

print("PASS | Operator V3 Python syntax")

resources = {
    "job.json": ("Job", "minimind-model-init"),
    "inference-deployment.json": ("Deployment", "minimind-inference"),
    "inference-service.json": ("Service", "minimind-inference"),
    "agent-deployment.json": ("Deployment", "minimind-agent"),
    "agent-service.json": ("Service", "minimind-agent")
}

for filename, (kind, name) in resources.items():
    obj = json.loads((root / filename).read_text())

    assert obj["kind"] == kind
    assert obj["metadata"]["name"] == name
    assert obj["metadata"]["namespace"] == "minimind"

    print("PASS | JSON template:", filename)

dockerfile = (root / "Dockerfile").read_text()

for filename in resources:
    assert f"/operator/{filename}" in dockerfile

assert "USER 2000:0" in dockerfile
assert 'LABEL ai.minimind.version="v3"' in dockerfile
assert 'LABEL ai.minimind.weights="none"' in dockerfile
assert 'LABEL ai.minimind.hardware="cpu"' in dockerfile

print("PASS | Build context allowlist")
print("PASS | All five templates included")
print("PASS | No model weights in build context")
print("PASS | No credential files in build context")
print("OPERATOR_V3_BUILD_CONTEXT_VALIDATION_PASS")
PY

    python3 -IBc \
        'import sys; from pathlib import Path; p=Path(sys.argv[1]); compile(p.read_text(),str(p),"exec")' \
        "$run/validate-context.py"

    echo "PASS | Context validator Python syntax"

    python3 -IBu "$run/validate-context.py" "$stage"

    printf '\n========== Dockerfile Diff ==========\n'

    diff -u "$source/Dockerfile" "$stage/Dockerfile" \
        || test "$?" = 1

    printf '\n========== Existing Source Preservation ==========\n'

    sha256sum --strict -c "$prev/source-before.SHA256SUMS"

    printf '\n========== Save Operator V3 Build Context ==========\n'

    mkdir "$target"

    cp -a "$stage/." "$target/"

    python3 -IBu "$run/validate-context.py" "$target"

    printf '\n========== Build Context Inventory ==========\n'

    ls -lah "$target"

    (
        cd "$target"

        sha256sum \
            Dockerfile \
            .dockerignore \
            minimind_operator.py \
            *.json
    ) > "$run/context.SHA256SUMS"

    (
        cd "$target"
        sha256sum --strict -c "$run/context.SHA256SUMS"
    )

    printf '\n========== Final Status ==========\n'

    echo "STEP 140f.6a OPERATOR V3 BUILD CONTEXT PASS"
    echo "Operator V3 build context created: YES"
    echo "Python syntax validation: PASS"
    echo "JSON syntax validation: PASS"
    echo "Existing Operator V2 modified: NO"
    echo "Kubernetes resources modified: NO"
    echo "Images built: NO"
    echo "Images pulled: NO"
    echo "Images pushed: NO"
    echo "GPU requested: NO"
    echo "Model files modified: NO"

} 2>&1 | tee "$run/prepare.log"

(
    cd "$run"

    sha256sum *.py *.log *.SHA256SUMS > SHA256SUMS

    sha256sum --strict -c SHA256SUMS
)
