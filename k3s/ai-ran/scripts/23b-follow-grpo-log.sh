#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
exec tail -n 15 -F "$HOME/minimind-runs/grpo_b1_01/train.log"
