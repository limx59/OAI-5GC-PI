#!/usr/bin/env bash
set -euo pipefail
export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH"
exec tail -n 15 -F "$HOME/minimind-runs/${1:-dpo_b2_01}/train.log"
