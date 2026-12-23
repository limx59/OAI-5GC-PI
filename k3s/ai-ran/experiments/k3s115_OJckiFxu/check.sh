set -euo pipefail
trap 'echo "$?" > exit.code' EXIT
exec >host.log 2>&1
/usr/lib/wsl/lib/nvidia-smi --query-gpu=name,memory.total,memory.used,memory.free --format=csv
for x in nvidia-container-runtime nvidia-ctk; do
  command -v "$x" || echo "$x not in PATH"
done
for port in 8000 8001; do
  curl -q --noproxy '*' -fsS --max-time 10 -o /dev/null -w "Health $port HTTP %{http_code}\n" "http://127.0.0.1:$port/health"
done
