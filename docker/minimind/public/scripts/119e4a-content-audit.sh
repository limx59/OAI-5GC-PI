#!/usr/bin/env bash
set -euo pipefail
umask 077
ulimit -c 0

cd "$(dirname "$(realpath "$0")")/.."

source="$HOME/minimind-runs/public119e3b2_yeYeI1uX"

test -d "$source"
test ! -L "$source"
test "$(cat "$source/exit.code")" = 0

(
    cd "$source"
    sha256sum --strict -c SHA256SUMS
)

j=$(mktemp -d "$HOME/minimind-runs/public119e4_XXXXXXXX")

echo "Audit directory: $j"

trap 'rc=$?; echo "$rc" > "$j/exit.code"; echo "Worker exit: $rc | $j"' EXIT

exec 9>>"$HOME/minimind-runs/.public119e.lock"
flock -n 9 || { echo "STOP | Audit already running"; exit 1; }

rc=0

python3 -IBu scripts/119e4a-content-audit.py "$source" "$j" 2>&1 | tee -a "$j/audit.log" || rc=$?

(
    cd "$j"

    files=(audit.log)

    for f in content-audit.json findings.jsonl; do
        if [[ -f "$f" ]]; then
            files+=("$f")
        fi
    done

    sha256sum "${files[@]}" > SHA256SUMS
    sha256sum --strict -c SHA256SUMS
)

exit "$rc"
