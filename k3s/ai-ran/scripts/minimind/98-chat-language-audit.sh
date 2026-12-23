#!/usr/bin/env bash
set -euo pipefail
export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export LC_ALL=C.UTF-8 TOKENIZERS_PARALLELISM=false
cd "$HOME/minimind-runs"
d=agent_hf97_e6d06908bc08f458
ex=agent_export96_7IhQZwzL
test -s "$d/DONE"
test "$(cat "$d/exit.code")" = 0
(cd "$ex" && sha256sum --strict --quiet -c SHA256SUMS)
"$HOME/.venv-minimind-train/bin/python" -IBu - "$d" "$ex" <<'PY'
import sys,json,hashlib,unicodedata
from pathlib import Path
from transformers import AutoTokenizer

d,ex=map(Path,sys.argv[1:])
def load(path,sha):
    raw=(path/"answers.jsonl").read_bytes()
    assert hashlib.sha256(raw).hexdigest()==sha,path
    return list(map(json.loads,raw.splitlines()))

rows=load(d,"4da8736ef2e831d374fb24eb3e8eb01af894457a424d6abbbee29e1d7d32a33a")
assert len(rows)==584 and all(c[0]=="chat" for c,a in rows[:16])
def ko(s):
    return any(unicodedata.name(c,"").startswith("HANGUL") for c in s)

tok=AutoTokenizer.from_pretrained(ex/"hf",local_files_only=True,trust_remote_code=False)
def prompt(c):
    x=c[3]
    return tok.apply_chat_template(x["messages"],tools=x["tools"],tokenize=False,
        open_thinking=False,add_generation_prompt=True)

p=[prompt(c) for c,a in rows[:16]]
print("Case 1 rendered prompt",repr(p[0]))
print("Chat prompts with Hangul",[i for i,t in enumerate(p,1) if ko(t)])
for stage in ("native","reload"):
    ids=json.loads((ex/(stage+".json")).read_text())["cases"]["1"][1]
    t=tok.decode(ids,skip_special_tokens=False)
    print("CPU FP32",stage,"Hangul",ko(t),repr(t[:80]))

def report(data,models):
    assert [c for c,a in data[:16]]==[c for c,a in rows[:16]]
    for k in models:
        bs=[a[k] for c,a in data[:16]]
        text=[b["turns"][-1] for b in bs]
        print(k,"Hangul IDs",[i for i,t in enumerate(text,1) if ko(t)],
              "missing EOS",sum(not all(b["eos"]) for b in bs),"/16",
              "Case 1",repr(text[0][:56]))

for path,sha,models in [
    ("agent_eval51_f381a43eb87dc895_d87af6d316d6","95f883eb461d057a0ab5b77a56c0a523ca48ed1b5d3da74c0c9174804a5fda43",["SFT2"]),
    ("agent_eval94_5c596b815168e8b1","ae11f08e95f13568a086f0103f0dea9f161b62474a475b5159173abbf17459ef",["Replay1280","mix96","full8","full512","full1024","full1487"])]:
    if (Path(path)/"answers.jsonl").is_file():
        report(load(Path(path),sha),models)
    else:
        print("Archive missing",path)
report(rows,["full1280","HF1280"])
a=rows[0][1]
print("Case 1 identical",all(a["full1280"][k]==a["HF1280"][k] for k in ("turns","trace","eos")))
hits=[i for i,(c,a) in enumerate(rows,1) if ko(a["HF1280"]["turns"][-1])]
print("HF finals with Hangul",len(hits),"/584",hits[:30])
PY
v="$HOME/.venv-minimind-vllm/bin/python"
if [[ -x "$v" ]]; then
  "$v" -IB -c 'import sys,importlib.metadata as m; print("Inference Python",sys.version.split()[0],{p.metadata["Name"]:p.version for p in m.distributions() if p.metadata["Name"] in ("vllm","torch","transformers")})' || echo "Inference environment unavailable"
else
  echo "Inference Python missing: $v"
fi
echo "STEP 98 AUDIT COMPLETE | 0 updates"
