#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
cd "$(dirname "$0")"
sha256sum -c SHA256SUMS
