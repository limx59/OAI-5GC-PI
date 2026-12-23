#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$HOME/docker/minimind/scripts"
s=116h-local-api.sh
echo "a958ade3e1a00f3a0a377c051177b9bddd2e2b6784a0b80de0b937d2ac7cf949  $s" | sha256sum --strict -c -
unset DOCKER_CONTEXT
export DOCKER_HOST=unix:///var/run/docker.sock
tag=limx59/oai-ai-ran-minimind:full1280-gpu-nvidia-cu132
[[ $(docker image inspect -f '{{.Id}}' "$tag") == sha256:381c23b79b73821014c8ab06b15837edef71421b40191f223468a8401671fc6e ]]
pane=$(tmux display-message -p -t step105: '#{pane_id}')
[[ $(tmux display-message -p -t "$pane" '#{session_name} #{pane_pid} #{pane_in_mode}') == 'step105 176769 0' ]] || { echo "Step 105 pane changed"; exit 1; }
[[ $(ps -o ppid= -p 176900 | tr -d ' ') == 176850 ]] || { echo "Engine changed"; exit 1; }
ss -Hlntp 'sport = :8000' | grep -F 'pid=176850,'
busy=$(ss -Hnt state established 'sport = :8000')
[[ -z "$busy" ]] || { echo "Port 8000 has active connections"; exit 1; }
echo "Stopping Step 105 via Ctrl+C"
tmux send-keys -t "$pane" C-c
for i in {1..45}; do
  sleep 2
  if [[ ! -d /proc/176900 && ! -d /proc/176850 ]]; then
    free=$(/usr/lib/wsl/lib/nvidia-smi -i 0 --query-gpu=memory.free --format=csv,noheader,nounits)
    echo "Free GPU MiB $free"
    if ((free >= 3940)); then exec bash "$s"; fi
  fi
done
echo "Timeout | Step 116h skipped"
/usr/lib/wsl/lib/nvidia-smi
exit 1
