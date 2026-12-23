#!/usr/bin/env bash
set -euo pipefail
umask 077
ulimit -c 0

cd "$(dirname "$(realpath "$0")")/.."

source="$HOME/minimind-runs/public119e3b2_yeYeI1uX"
previous="$HOME/minimind-runs/public119e4_uAMKHJI4"

for d in "$source" "$previous"; do
    test -d "$d"
    test ! -L "$d"
    test "$(cat "$d/exit.code")" = 0

    (
        cd "$d"
        sha256sum --strict -c SHA256SUMS
    )
done

j=$(mktemp -d "$HOME/minimind-runs/public119e5b_XXXXXXXX")

echo "Audit directory: $j"

trap 'rc=$?; echo "$rc" > "$j/exit.code"; echo "Worker exit: $rc | $j"' EXIT

exec 9>>"$HOME/minimind-runs/.public119e.lock"
flock -n 9 || { echo "STOP | Audit already running"; exit 1; }

python3 -IBu scripts/119e5b-locate-findings.py \
    "$source" "$previous" "$j" 2>&1 | tee -a "$j/audit.log"

(
    cd "$j"
    sha256sum located-findings.jsonl audit.log > SHA256SUMS
    sha256sum --strict -c SHA256SUMS
)
