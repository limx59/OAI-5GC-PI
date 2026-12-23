#!/usr/bin/env bash
set -euo pipefail
umask 077
unset DOCKER_CONTEXT
export DOCKER_HOST=unix:///var/run/docker.sock LC_ALL=C.UTF-8
runs="$HOME/minimind-runs"
j=$(mktemp -d "$runs/images116h_XXXXXXXX")
cd "$j"
echo "P16v test: $j"
exec > >(tee -a test.log) 2>&1
cid=
cleanup() {
  rc=$?
  set +e
  if [[ "$cid" =~ ^[0-9a-f]{64}$ ]]; then
    docker stop -t 20 "$cid" >/dev/null
    docker logs "$cid" 2>&1 | VLLM_API_KEY="$key" python3 -IBc 'import sys,os; print(sys.stdin.read().replace(os.environ["VLLM_API_KEY"],"[redacted]"))' > server.log
    docker rm -f "$cid" >/dev/null || rc=1
    if ((rc)); then tail -40 server.log; fi
  fi
  echo "$rc" > exit.code
  if ((rc==0)); then echo "STEP 116h API PASS | 5/5 + chat | no push" | tee DONE; fi
  echo "Exit $rc | $j/test.log"
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
tag=limx59/oai-ai-ran-minimind:full1280-gpu-nvidia-cu132
img=sha256:381c23b79b73821014c8ab06b15837edef71421b40191f223468a8401671fc6e
[[ $(docker image inspect -f '{{.Id}}' "$tag") == "$img" ]] || { echo "Image mismatch"; exit 1; }
cp "$runs/vllm106_sswGiQDH/client.py" client.py
cp "$runs/vllm103c_KGTaXD3I/smoke.py" smoke.py
cp "$runs/vllm104_dadf9744cf483ba6/answers.jsonl" answers.jsonl
sha256sum --strict -c - <<'SUMS'
d76f1ddf3430ed44813b1296a32e557a751951f7f5d9e5be8a4dc3e45d879f0b  client.py
9f605037d7b420585d3c7450f5bc5a91374f3d8d95621e7c07940b8541ad7242  smoke.py
b99fd6fe41b22fa9a68975fd897ce961cbfb027f63e045254d658990eec80963  answers.jsonl
SUMS
cat > probe.py <<'PY'
import http.client,os,time
def get(path):
    c=http.client.HTTPConnection("127.0.0.1",8000,timeout=3)
    try:
        c.request("GET",path)
        return c.getresponse().status
    finally:
        c.close()
start=time.monotonic()
for i in range(150):
    if i%10==0: print("Waiting for API",int(time.monotonic()-start),"s")
    try:
        if get("/health")==200: break
    except (OSError,http.client.HTTPException): pass
    time.sleep(2)
else: raise TimeoutError("API startup")
status=get("/v1/models")
assert status in (401,403),status
print("Health 200 | no key",status)
PY
sed 's/^key=secret.read_text().strip()/key=os.environ["VLLM_API_KEY"]/;s/Step 105 API/Container API/' client.py >> probe.py
cat >> probe.py <<'PY'
msgs=[dict(role=m["role"],content=m["content"]) for m in rows[66][0][3]["messages"]]
z=api("chat/completions",dict(model="minimind",temperature=0,max_tokens=32,
      messages=msgs,chat_template_kwargs={"open_thinking":False}))["choices"][0]
assert z["finish_reason"]=="stop" and z["message"]["content"]=="9567 meters",z
print("Chat 67 PASS",z["message"]["content"])
PY
read -r total free < <(/usr/lib/wsl/lib/nvidia-smi -i 0 --query-gpu=memory.total,memory.free --format=csv,noheader,nounits | tr ',' ' ')
echo "GPU MiB free $free / $total"
((free >= total*45/100+256)) || { echo "Low GPU headroom"; exit 1; }
key=$(python3 -IBc 'import secrets; print(secrets.token_hex(32))')
cid=$(VLLM_API_KEY="$key" docker run -d --pull=never --network none --gpus all --shm-size=1g \
  -e VLLM_API_KEY -e VLLM_HOST_IP=127.0.0.1 -e CUDA_VISIBLE_DEVICES=0 "$img")
echo "Container $cid"
tar -cf - probe.py smoke.py answers.jsonl | docker exec -i -w /tmp "$cid" tar -xf -
docker exec -w /tmp "$cid" python -IBu probe.py /model answers.jsonl smoke.py -
docker exec "$cid" cat /tmp/results.jsonl > results.jsonl
sha256sum probe.py smoke.py answers.jsonl results.jsonl > SHA256SUMS
sha256sum --strict -c SHA256SUMS
