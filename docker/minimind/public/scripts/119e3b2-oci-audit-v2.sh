#!/usr/bin/env bash
set -euo pipefail
umask 077
ulimit -c 0

cd "$(dirname "$(realpath "$0")")/.."

unset DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH
export DOCKER_HOST=unix:///var/run/docker.sock
export LC_ALL=C.UTF-8

j=$(mktemp -d "$HOME/minimind-runs/public119e3b2_XXXXXXXX")

echo "Audit directory: $j"

trap 'rc=$?; echo "$rc" > "$j/exit.code"; echo "Worker exit: $rc | $j"' EXIT

exec 9>>"$HOME/minimind-runs/.public119e.lock"
flock -n 9 || { echo "STOP | Audit already running"; exit 1; }

python3 -IBu scripts/119e3b2-oci-audit-v2.py "$j" 2>&1 | tee -a "$j/audit.log"

(
    cd "$j"
    sha256sum oci-audit.json audit.log > SHA256SUMS
    sha256sum --strict -c SHA256SUMS
)
