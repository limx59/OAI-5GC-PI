#!/usr/bin/env bash

set -euo pipefail
umask 077

root=$(dirname "$(dirname "$(realpath "$0")")")

model_node="${1:?Usage: render-standalone.sh MODEL_NODE [OPERATOR_NODE]}"
operator_node="${2:-$model_node}"

test "$#" -le 2

for node in "$model_node" "$operator_node"; do
    python3 -IBc '
import re
import sys

node = sys.argv[1]

assert len(node) <= 63
assert re.fullmatch(
    r"[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?",
    node
)
' "$node"

    test "$(kubectl --context default get node "$node" \
        -o jsonpath='{.metadata.labels.kubernetes\.io/hostname}')" = "$node"
done

test "$(kubectl --context default get node "$operator_node" \
    -o jsonpath='{.metadata.labels.kubernetes\.io/arch}')" = amd64

kubectl --context default kustomize "$root" |
python3 -IBc '
import sys

model_node, operator_node = sys.argv[1:]

text = sys.stdin.read()

replacements = {
    "replace-model-node": model_node,
    "replace-operator-node": operator_node
}

for placeholder, node in replacements.items():
    assert text.count(placeholder) == 1, placeholder

    text = text.replace(placeholder, node, 1)

    assert placeholder not in text

sys.stdout.write(text)
' "$model_node" "$operator_node"
