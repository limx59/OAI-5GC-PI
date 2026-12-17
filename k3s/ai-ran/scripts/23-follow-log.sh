#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
exec tail -n 15 -F "$HOME/minimind-runs/${1:-dpo_b2_01}/train.log"
