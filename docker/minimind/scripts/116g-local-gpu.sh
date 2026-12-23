#!/usr/bin/env bash
set -euo pipefail
umask 077
unset DOCKER_CONTEXT
export DOCKER_HOST=unix:///var/run/docker.sock LC_ALL=C.UTF-8
runs="$HOME/minimind-runs"
j=$(mktemp -d "$runs/images116g_XXXXXXXX")
cd "$j"
trap 'rc=$?; echo "$rc" > exit.code; echo "Exit $rc | $j/test.log"' EXIT
exec > >(tee -a test.log) 2>&1
echo "P16v test: $j"
tag=limx59/oai-ai-ran-minimind:full1280-gpu-nvidia-cu132
img=sha256:381c23b79b73821014c8ab06b15837edef71421b40191f223468a8401671fc6e
docker image inspect -f '{{.Id}} {{.Os}}/{{.Architecture}} {{.Config.User}}' "$tag" | tee image.txt
grep -Fxq "$img linux/amd64 2000:0" image.txt || { echo "Image mismatch"; exit 1; }
cp "$runs/vllm103c_KGTaXD3I/smoke.py" original.py
cp "$runs/vllm104_dadf9744cf483ba6/answers.jsonl" .
sed 's/HF/vLLM/g;s/gpu_memory_utilization=0.45/gpu_memory_utilization=0.25/' original.py > smoke.py
sed -i '/^            calls=parse/i\            assert len(want)=={67:0,55:1,140:1,520:2,452:3}[i]' smoke.py
sha256sum --strict -c - <<'SUMS'
3a62e1a3c974356c9cf5d50bf3476c223d7c381b98d187c3b205d8e950c7dfd2  smoke.py
b99fd6fe41b22fa9a68975fd897ce961cbfb027f63e045254d658990eec80963  answers.jsonl
SUMS
cat > check.py <<'PY'
import os,runpy,torch
from pathlib import Path
assert os.getuid()==2000
assert os.environ["MODEL_MANIFEST_SHA256"]=="91de0a21c57d15a342c1b9c9127737fb7ec555ea8c832f9ae6fd519f1c82cff5"
runpy.run_path("/opt/minimind/serve.py")["verify"](Path("/model"))
print("Embedded full1280 PASS")
assert torch.cuda.is_available() and torch.cuda.is_bf16_supported(including_emulation=False)
free,total=torch.cuda.mem_get_info()
print(torch.cuda.get_device_name(),torch.__version__,"CUDA",torch.version.cuda,"free MiB",free>>20)
assert free>=total//4+768*1024**2,"Insufficient free GPU memory"
x=torch.ones((128,128),device="cuda",dtype=torch.bfloat16)
assert (x@x==128).all().item()
print("GPU BF16 PASS")
PY
tar -cf - check.py smoke.py answers.jsonl |
docker run --rm -i --pull=never --gpus all --network none --shm-size=1g \
  -e VLLM_HOST_IP=127.0.0.1 -e CUDA_VISIBLE_DEVICES=0 -e CC=/usr/bin/gcc \
  -w /tmp --entrypoint /bin/sh "$img" -ec '
  tar -xf -
  python -IBu check.py
  python -IBu smoke.py /model answers.jsonl
  sed "s/^/RESULT /" results.jsonl
' | tee output.log | sed -u '/^RESULT /d'
sed -n 's/^RESULT //p' output.log > results.jsonl
python3 -IB - <<'PY'
import json
rows=list(map(json.loads,open("results.jsonl")))
assert [r["case"] for r in rows]==[67,55,140,520,452]
assert all(r["calls_match"] and r["same"] and r["eos"] and all(r["eos"]) for r in rows)
PY
sha256sum image.txt check.py smoke.py results.jsonl output.log > SHA256SUMS
echo "STEP 116g GPU PASS | 5/5 | offline | no push" | tee DONE
