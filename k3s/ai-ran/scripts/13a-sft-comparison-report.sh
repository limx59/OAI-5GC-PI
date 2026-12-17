#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
tail -n 40 "$HOME/minimind-runs/sft-comparison.log"
