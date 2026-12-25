#!/usr/bin/env bash

set -euo pipefail
umask 077

cd "$(git rev-parse --show-toplevel)"

test "$(git branch --show-current)" = k3s

base="$PWD/k3s/ai-ran/deployment/minimind"
state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"
prev="$state/${1:?Controller preparation directory required}"

test "$(cat "$prev/exit.code")" = 0

git check-ignore -q "$state/prepare.log"

run=$(mktemp -d "$state/inference140c3_XXXXXXXX")

echo "Run directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

{
    printf '\n========== Previous Controller Evidence ==========\n'

    (
        cd "$prev"
        sha256sum --strict -c SHA256SUMS
    )

    printf '\n========== Existing Source Integrity ==========\n'

    sha256sum \
        "$base/base/minimind-crd.yaml" \
        "$base/base/operator-rbac.yaml" \
        "$base/overlays/standalone/minimind.yaml" \
        "$base/scripts/minimind_operator.py" |
        tee "$run/original.SHA256SUMS"

    printf '\n========== Kubernetes Baseline ==========\n'

    test "$(kubectl config current-context)" = default

    test "$(kubectl --context default \
        -n minimind get minimind full1280 \
        -o jsonpath='{.status.reason}')" = ModelJobComplete

    printf '\n========== Generate CRD And RBAC Candidates ==========\n'

    python3 -IBu - "$base" "$run" <<'PY'
import sys
from pathlib import Path

base = Path(sys.argv[1])
run = Path(sys.argv[2])

crd = (base / "base/minimind-crd.yaml").read_text()

anchor = "            status:\n"

assert crd.count(anchor) == 1
assert "inference:" not in crd

extension = """                inference:
                  type: object
                  properties:
                    enabled:
                      type: boolean
                      default: false
"""

crd = crd.replace(anchor, extension + anchor, 1)

with (run / "minimind-crd.yaml").open("x") as f:
    f.write(crd)

print("PASS | Inference CRD schema prepared")

rbac = (base / "base/operator-rbac.yaml").read_text()

anchor = "---\napiVersion: rbac.authorization.k8s.io/v1\nkind: RoleBinding"

assert rbac.count(anchor) == 1

extension = """  - apiGroups:
      - apps
    resources:
      - deployments
    resourceNames:
      - minimind-inference
    verbs:
      - get
  - apiGroups:
      - apps
    resources:
      - deployments
    verbs:
      - create
  - apiGroups:
      - ""
    resources:
      - services
    resourceNames:
      - minimind-inference
    verbs:
      - get
  - apiGroups:
      - ""
    resources:
      - services
    verbs:
      - create
"""

rbac = rbac.replace(anchor, extension + anchor, 1)

with (run / "operator-rbac.yaml").open("x") as f:
    f.write(rbac)

print("PASS | Namespace-scoped Inference RBAC prepared")

cr = (
    base / "overlays/standalone/minimind.yaml"
).read_text()

assert "inference:" not in cr

anchor = "  modelClaim: minimind-model-pvc"

assert cr.count(anchor) == 1

cr = cr.replace(
    anchor,
    anchor + "\n  inference:\n    enabled: false",
    1
)

with (run / "minimind.yaml").open("x") as f:
    f.write(cr)

print("PASS | Inference disabled by default")
PY

    printf '\n========== CRD Configuration Changes ==========\n'

    diff -u \
        "$base/base/minimind-crd.yaml" \
        "$run/minimind-crd.yaml" || test "$?" = 1

    printf '\n========== RBAC Configuration Changes ==========\n'

    diff -u \
        "$base/base/operator-rbac.yaml" \
        "$run/operator-rbac.yaml" || test "$?" = 1

    printf '\n========== Custom Resource Changes ==========\n'

    diff -u \
        "$base/overlays/standalone/minimind.yaml" \
        "$run/minimind.yaml" || test "$?" = 1

    printf '\n========== CRD Server Dry Run ==========\n'

    kubectl --context default apply \
        --server-side \
        --dry-run=server \
        --field-manager=minimind-operator-deployment \
        -f "$run/minimind-crd.yaml" \
        -o name

    printf '\n========== RBAC Server Dry Run ==========\n'

    kubectl --context default apply \
        --server-side \
        --dry-run=server \
        --field-manager=minimind-operator-deployment \
        -f "$run/operator-rbac.yaml" \
        -o name

    printf '\n========== Custom Resource Client Dry Run ==========\n'

    kubectl --context default apply \
        --dry-run=client \
        --validate=false \
        -f "$run/minimind.yaml" \
        -o name

    printf '\n========== Original Source Preservation ==========\n'

    sha256sum --strict -c "$run/original.SHA256SUMS"

    printf '\n========== Final Status ==========\n'

    echo "STEP 140c.3 CRD AND RBAC CANDIDATE PREPARATION PASS"
    echo "CRD candidate prepared: YES"
    echo "RBAC candidate prepared: YES"
    echo "Inference enabled by default: NO"
    echo "CRD server dry run: PASS"
    echo "RBAC server dry run: PASS"
    echo "Custom Resource server dry run: DEFERRED"
    echo "Existing source files modified: NO"
    echo "Kubernetes resources modified: NO"
    echo "Operator restarted: NO"
    echo "Images pulled: NO"
    echo "GPU requested: NO"
    echo "Host users created: NO"

} 2>&1 | tee "$run/prepare.log"

(
    cd "$run"

    sha256sum \
        prepare.log \
        original.SHA256SUMS \
        minimind-crd.yaml \
        operator-rbac.yaml \
        minimind.yaml > SHA256SUMS

    sha256sum --strict -c SHA256SUMS
)
