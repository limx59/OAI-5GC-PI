#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C.UTF-8 CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1
export HF_DATASETS_OFFLINE=1 TOKENIZERS_PARALLELISM=false
cd "$HOME/docker/minimind"
r=$(mktemp -d "$HOME/minimind-runs/images116e_XXXXXXXX")
echo "P16v release: $r"
trap 'echo "$?" > "$r/exit.code"' EXIT
{
sha256sum --strict -c - <<'SUMS'
bfc474ba4909c414b30f790dccb25f5b346eaa5ea7446db45991ca34255fcbed  model-image/Dockerfile
142e88c8dcc0fc12a3faa5ff9ff9f4c1f9ea1b419e2afdb87fe5c6b56997de2c  inference/serve.py
e2e4f89f4285106523a00411a324005aa1f039819594a435acf916308abd1518  agent/agent.py
SUMS
"$HOME/.venv-minimind-vllm/bin/python" -IBu - "$r" <<'PY'
from pathlib import Path
import json,os,runpy,shutil,sys,uuid
from transformers import AutoTokenizer
out=Path(sys.argv[1])
ex=out.parent/"agent_export96_7IhQZwzL"
srv=out.parent/"vllm113_nvrx3did"
assert (ex/"DONE").stat().st_size and (ex/"exit.code").read_text().strip()=="0"
app=runpy.run_path("inference/serve.py")
digest=app["digest"]
names=app["FILES"]
assert len(set(names))==len(names)==7
def checked(folder,name):
    p=folder/name
    assert p.is_file() and not p.is_symlink(),name
    h=digest(p)
    assert h+"  "+name in (folder/"SHA256SUMS").read_text().splitlines(),name
    return h
sums={n:checked(ex,"hf/"+n) for n in names}
assert sums["model.safetensors"]==app["WEIGHT"]
print("Step 96 full1280 verified",app["WEIGHT"])
profile_sha=checked(srv,"profile.json")
x=json.loads((srv/"profile.json").read_text())
ms=x["messages"]
assert ms[-1]=={"role":"user","content":""}
assert {t["function"]["name"] for t in x["tools"]}=={"calculate_math","unit_converter"}
ctx=out/"model-image"
p=ctx/"payload"
p.mkdir(parents=True)
shutil.copyfile("model-image/Dockerfile",ctx/"Dockerfile")
for n in names:
    shutil.copyfile(ex/"hf"/n,p/n)
mf=p/"SHA256SUMS"
mf.write_text("".join(sums[n]+"  "+n+"\n" for n in names))
h=digest(mf)
os.environ["MODEL_MANIFEST_SHA256"]=h
app["verify"](p)
print("MODEL_MANIFEST_SHA256="+h)
tok=AutoTokenizer.from_pretrained(str(p),local_files_only=True,trust_remote_code=False)
assert len(tok)==6400 and tok.eos_token_id==2
def render(q):
    return tok.apply_chat_template(ms[:-1]+[dict(role="user",content=q)],
        tools=x["tools"],tokenize=False,open_thinking=False,add_generation_prompt=True)
marker=uuid.uuid4().hex
pre,post=render(marker).split(marker)
assert pre and post
for q in ["请计算(741+138)*17","请计算417+326*5，另外请计算919-77",
          "请计算(426+174)*15，另外请计算327-915，顺便请计算218+134*6"]:
    assert render(q)==pre+q+post
    assert len(tok(render(q),add_special_tokens=False).input_ids)+256<=2048
prompt=out/"prompt.json"
prompt.write_text(json.dumps(dict(prefix=pre,suffix=post),ensure_ascii=False))
meta=dict(checkpoint="full1280",model=dict(manifestSHA256=h,weightSHA256=app["WEIGHT"]),
          promptSHA256=digest(prompt),profileSHA256=profile_sha)
(out/"release.json").write_text(json.dumps(meta,indent=2)+"\n")
print("Step 113 prompt reconstruction PASS 3/3")
PY
cmp model-image/Dockerfile "$r/model-image/Dockerfile"
cd "$r"
(cd model-image/payload && sha256sum --strict -c SHA256SUMS)
sha256sum model-image/Dockerfile model-image/payload/SHA256SUMS prompt.json release.json > SHA256SUMS
sha256sum --strict -c SHA256SUMS
du -sh model-image
echo "STEP 116e MODEL READY | full1280 | no build or push" | tee DONE
} 2>&1 | tee "$r/prepare.log"
