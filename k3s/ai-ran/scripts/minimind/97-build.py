from pathlib import Path
import sys,hashlib,subprocess
for p in sorted(Path("local").absolute().glob("agent94_*/eval.sh")):
    if p.parent.is_symlink() or p.is_symlink() or not p.is_file(): continue
    if hashlib.sha256(p.read_bytes()).hexdigest().startswith("5c596b815168e8b1"): break
else: raise SystemExit("Step 94 eval.sh missing or changed")

def checked(f):
    assert f.is_file() and not f.is_symlink()
    b=f.read_bytes()
    h=hashlib.sha256(b).hexdigest()
    assert h+"  "+str(f) in (p.parent/"scripts.sha256").read_text().splitlines()
    print("Verified",f.name,h)
    return b.decode()

t=checked(p)
launch=checked(p.with_name("94-agentic-eval-full.sh"))
launch=launch.replace("step94","step97").replace("Step 94","Step 97").replace("tmux94_","tmux97_")
def part(a,b):
    i=t.index(a)
    return t[i:t.index(b,i)]

s=t[:t.index('d="$runs/agent_split')]+r'''
exec 9<"$runs/train.lock"
flock -n 9 || { echo "GPU busy"; exit 1; }
test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98
git diff --quiet HEAD -- model trainer dataset/lm_dataset.py
ex="$runs/agent_export96_7IhQZwzL"
d="$runs/agent_eval94_5c596b815168e8b1"
m="$runs/tool_sft_data_01_Hgc4M6KY/dev.meta.jsonl"
for x in "$ex" "$d"; do
  [[ -s "$x/DONE" && ! -L "$x" ]]
  test "$(cat "$x/exit.code")" = 0
done
verify97() (
  cd "$ex"
  sha256sum --strict -c SHA256SUMS
)
verify97
sha256sum --strict -c - <<SUMS
919751082a953870732928c1614d5313dd79c26c65febe9c4b15b6f69b3c37f2  $ex/hf/model.safetensors
ae11f08e95f13568a086f0103f0dea9f161b62474a475b5159173abbf17459ef  $d/answers.jsonl
ad8bf0c94647adba3faa2f7d6e56a79090b6cc4b067759de3736af09e52c2af8  $d/summary.json
2a0bf030de77f306617aa1bc19c8b71faa2a55264f22a1bd44a74b901ec010cc  $m
8d41bf986c9b12a40abc2efc3573796c09b130e3f96520ca8b327cf17e6c689f  $rw/reward63.py
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
SUMS
run="$runs/agent_hf97_$1"
'''+part('[[ ! -L "$run" ]]','"$HOME/.venv-minimind-train/bin/python"')+r'''
"$HOME/.venv-minimind-train/bin/python" -Bu - "$run" "$d" "$m" "$ex/hf" <<'EVAL' 2>&1 | tee "$run/eval.log"
'''+part("import sys,json,re,math","from model.model_minimind")+part("import trainer.train_agent as A","run,ref,meta_file=")+r'''
from transformers import AutoModelForCausalLM
run,d,m,hf=map(Path,sys.argv[1:])
R,H="full1280","HF1280"
arms=(R,H)
names=(H,)
archive=[(c,{R:a[R]}) for c,a in map(json.loads,(d/"answers.jsonl").open())]
cases=[c for c,a in archive]
meta=list(map(json.loads,m.open()))
assert len(cases)==584 and len(meta)==320
assert all(cases[j][1]==z["id"] for j,z in enumerate(meta,64))
tok=AutoTokenizer.from_pretrained(hf,local_files_only=True,trust_remote_code=False)
assert len(tok)==6400 and tok.eos_token_id==2
G={}
ids={}
for j,c in enumerate(cases):
    x=c[3]
    if 48<=j<64 or j>=384:
        G[j]=gold(x["messages"][-1]["content"],x["gt"],x["tools"])
    text=tok.apply_chat_template(x["messages"],tools=x["tools"],tokenize=False,
        add_generation_prompt=True,open_thinking=False)
    ids[j+1]=tok(text,add_special_tokens=False).input_ids
ref=json.loads((hf.parent/"reload.json").read_text())
for k,v in [("prompts",ids),("vocab",tok.get_vocab())]:
    assert hashlib.sha256(json.dumps(v,sort_keys=True).encode()).hexdigest()==ref[k],k
assert torch.cuda.is_bf16_supported()
torch.backends.cuda.matmul.allow_tf32=False
net=AutoModelForCausalLM.from_pretrained(hf,local_files_only=True,trust_remote_code=False,use_safetensors=True)
assert net.config.model_type=="qwen3"
models={H:net.eval().cuda()}
print("Step 96 tokens 584/584 | HF FP32 | BF16 autocast | greedy 3 x 256")
'''+part("class Greedy:","for j,(c,a) in enumerate(prev):")+part("assert all(p.dtype==torch.float32",'(run/"summary.json").write_text')+r'''
assert stats[R]==json.loads((d/"summary.json").read_text())["results"][R]
diff=defaultdict(list)
for i,(c,a) in enumerate(rows,1):
    x,y=a[R],a[H]
    for k in ("turns","trace","eos"):
        if x[k]!=y[k]: diff[k].append(i)
    if x["turns"][-1]!=y["turns"][-1]: diff["final"].append(i)
    if i in (1,55,67,93,140,288,330,452,485,520,565):
        print("Case",i,"tokens",y["lengths"],"EOS",y["eos"],"calls",len(y["trace"]),"final",repr(y["turns"][-1][:72]))
changed=set().union(*(diff[k] for k in ("turns","trace","eos")))
print("Same turns + trace + EOS",584-len(changed),"/584")
for k,ix in diff.items(): print("Changed",k,len(ix),"first IDs",ix[:20])
for label,ix,fn in [("single",[j for j in G if cases[j][0]=="multi1"],strict),
                     ("dual",dual,strict),("triple",three,strict),("old",range(64,384),passed)]:
    a,b=({j+1 for j in ix if fn(j,rows[j][1][k])} for k in arms)
    print(label,"gained",sorted(b-a),"lost",sorted(a-b))
'''+t[t.index('(run/"summary.json").write_text'):]
for a,b in [
    ("Step 92 inputs","Step 94 inputs"),("=== Step 94 |","=== Step 97 |"),
    ("arms[:2],wins[:2]","arms[:1],wins[:1]"),("v in wins[2:]","v in wins[1:]"),
    ("engine.eos=[]","engine.eos=[]\n    engine.lengths=[]"),
    ("self.eos.append(","self.lengths.append(len(ids))\n        self.eos.append("),
    ("eos=engine.eos,","eos=engine.eos,lengths=engine.lengths,"),
    ("results=stats,","results=stats,changed=diff,"),
    ("verify93","verify97"),
    ("STEP 94 COMPLETE | 584 inputs | 5256 new + 1168 reused","STEP 97 COMPLETE | 584 inputs | 584 HF + 584 archived")]:
    assert s.count(a)==1,a
    s=s.replace(a,b)
assert "step97" in launch and "do_sample=False" in s and "flock -n 9" in s
assert not any(a in s for a in ("torch.load(","torch.save(",".step()",".half()","do_sample=True"))
compile(s.split("<<'EVAL'",1)[1].split("\n",1)[1].split("\nEVAL\n",1)[0],"eval97","exec")
f=Path(sys.argv[1])
for dst,body in [(f,launch),(f.with_name("eval.sh"),s)]:
    subprocess.run(["bash","-n"],input=body,text=True,check=True)
    dst.write_text(body)
print("Bash and Python syntax PASS | inference only")
