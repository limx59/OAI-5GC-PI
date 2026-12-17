#!/usr/bin/env bash
set -euo pipefail
export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH"
exec watch -n 2 /usr/lib/wsl/lib/nvidia-smi
