#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
tail -n 12 "$HOME/minimind-runs"/{sft_smoke32,sft_pilot512,dpo_smoke32,dpo_pilot512}/train.log
