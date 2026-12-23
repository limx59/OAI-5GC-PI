#!/usr/bin/env bash
set -euo pipefail
umask 077
unset DOCKER_CONTEXT
export DOCKER_HOST=unix:///var/run/docker.sock LC_ALL=C.UTF-8
runs="$HOME/minimind-runs"
j=$(mktemp -d "$runs/images116j_XXXXXXXX")
cd "$j"
exec > >(tee -a test.log) 2>&1
echo "P16v test: $j"
cleanup() {
  rc=$?
  set +e
  for n in agent gpu; do
    [[ -s $n.id ]] || continue
    id=$(cat "$n.id")
    [[ $id =~ ^[0-9a-f]{64}$ ]] || continue
    docker stop -t 20 "$id" >/dev/null
    docker logs "$id" 2>&1 | sed -E 's/[0-9a-f]{64}/[redacted]/g' > "$n.log"
    docker rm -f "$id" >/dev/null || rc=1
    if ((rc)); then tail -20 "$n.log"; fi
  done
  if [[ -s net.id ]]; then docker network rm "$(cat net.id)" >/dev/null || rc=1; fi
  if ((rc==0)); then
    echo "vLLM HTTP 200 completions: $(grep -c 'POST /v1/completions HTTP/1.1" 200' gpu.log)"
    sha256sum client.py ref.jsonl results.jsonl *.id agent.log gpu.log > SHA256SUMS &&
    sha256sum --strict -c SHA256SUMS || rc=1
  fi
  echo "$rc" > exit.code
  if ((rc==0)); then echo "STEP 116j PASS | 50/50 | no push" | tee DONE; fi
  echo "Exit $rc | $j/test.log"
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
g=sha256:381c23b79b73821014c8ab06b15837edef71421b40191f223468a8401671fc6e
a=sha256:fa73ff27139aa96eabb9dde9a6a42d1344de880b6641a8850f15580e696f53f9
docker image inspect -f '{{.Id}} {{.Config.User}}' "$g" "$a" | tee images.id
cp "$runs/vllm114_nx0GmvwY/client.py" base.py
cp "$runs/vllm111_0u1bGu6d/results.jsonl" ref.jsonl
sed -e '/^p=Path(/,/^key=k.read_text/c\import os\nkey=os.environ["AGENT_API_KEY"]' \
    -e 's|../vllm111_0u1bGu6d/results.jsonl|ref.jsonl|' \
    -e 's/Step 114 | P16v loopback HTTP/Step 116j | Agent to vLLM/' base.py > client.py
sha256sum --strict -c - <<'SUMS'
4aeac4c478a15347f9491e459b85aa2688fe7bdcd5fcb7bb4fde3905ac861fea  client.py
485ec50e3236ff40b1ec83f6ce9d5071be56021757d38e4d0b0e78ae74621995  ref.jsonl
SUMS
free=$(/usr/lib/wsl/lib/nvidia-smi -i 0 --query-gpu=memory.free --format=csv,noheader,nounits)
echo "GPU free MiB $free"
((free>=3940)) || { echo "Low GPU headroom"; exit 1; }
net=mm-$(basename "$j")
docker network create --internal "$net" > net.id
VLLM_API_KEY=$(python3 -IBc 'import secrets;print(secrets.token_hex(32))')
AGENT_API_KEY=$(python3 -IBc 'import secrets;print(secrets.token_hex(32))')
export VLLM_API_KEY AGENT_API_KEY
docker run -d --pull=never --cidfile gpu.id --network "$net" --network-alias minimind-vllm \
  --gpus all --shm-size=1g -e CUDA_VISIBLE_DEVICES=0 -e VLLM_HOST_IP=127.0.0.1 -e VLLM_API_KEY "$g"
docker run -d --pull=never --cidfile agent.id --network "$net" -e VLLM_API_KEY -e AGENT_API_KEY "$a"
unset VLLM_API_KEY AGENT_API_KEY
gpu=$(cat gpu.id)
agent=$(cat agent.id)
tar -cf - client.py ref.jsonl | docker exec -i -w /tmp "$agent" tar -xf -
SECONDS=0
until docker exec "$agent" python -IBc 'import http.client as h; c=h.HTTPConnection("127.0.0.1",8001,timeout=5); c.request("GET","/health"); assert c.getresponse().status==200' 2>/dev/null; do
  [[ $(docker inspect -f '{{.State.Running}}' "$gpu" "$agent") == $'true\ntrue' ]] || exit 1
  echo "Waiting for Agent + vLLM | $SECONDS s"
  ((SECONDS<480)) || exit 1
  sleep 10
done
echo "Ready in $SECONDS s"
rc=0
docker exec -w /tmp "$agent" python -IBu client.py || rc=$?
docker exec "$agent" cat /tmp/results.jsonl > results.jsonl
[[ $(wc -l < results.jsonl) == 50 ]]
exit "$rc"
