#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
uptime

last reboot | head -10 || true

if command -v journalctl >/dev/null; then
    journalctl -k -b -1 --no-pager -n 80 || true
fi
