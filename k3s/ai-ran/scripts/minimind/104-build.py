import hashlib,subprocess,sys,textwrap
from pathlib import Path
for p in sorted(Path("local").absolute().glob("agent97_*/eval.sh")):
    if p.is_symlink() or p.parent.is_symlink() or not p.is_file(): continue
    raw=p.read_bytes()
    h=hashlib.sha256(raw).hexdigest()
    if not h.startswith("e6d06908bc08f458"): continue
    if h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines(): break
else: raise SystemExit("Verified Step 97 eval.sh missing")
print("Step 97 verified",h)
s=raw.decode()
def change(a,b):
    global s
    assert s.count(a)==1,(a,s.count(a))
    s=s.replace(a,b)

change('agent_hf97_$1','vllm104_$1')
change('agent_eval94_5c596b815168e8b1','agent_hf97_e6d06908bc08f458')
change('ae11f08e95f13568a086f0103f0dea9f161b62474a475b5159173abbf17459ef','4da8736ef2e831d374fb24eb3e8eb01af894457a424d6abbbee29e1d7d32a33a')
change('ad8bf0c94647adba3faa2f7d6e56a79090b6cc4b067759de3736af09e52c2af8','3c2b5769bf48e66429c6e4e253aab23949226a65ed0dd943cb7b3467e203fc27')
change('CUDA_VISIBLE_DEVICES=0','CUDA_VISIBLE_DEVICES=""')
change('export PYTHONPATH=',r'''export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH"
export VLLM_NO_USAGE_STATS=1 DO_NOT_TRACK=1 VLLM_WORKER_MULTIPROC_METHOD=spawn
export CC=/usr/bin/gcc
prev="$runs/vllm103c_KGTaXD3I"
(cd "$prev" && test -s DONE && test "$(cat exit.code)" = 0 && sha256sum --strict --quiet -c SHA256SUMS)
uv pip freeze --python "$HOME/.venv-minimind-vllm/bin/python" > "$run/infer.freeze"
cmp "$prev/infer.freeze" "$run/infer.freeze"
export PYTHONPATH=''')
change('from transformers import AutoModelForCausalLM','import os,subprocess')
change('R,H="full1280","HF1280"','R,H="HF1280","vLLM1280"')
s=s[:s.index("assert torch.cuda.is_bf16_supported()")]+r'''
worker=run/"engine.py"
worker.write_text("""import sys,os,json
if __name__=="__main__":
    out=os.fdopen(os.dup(1),"w",1)
    os.dup2(2,1)
    from vllm import LLM,SamplingParams
    llm=LLM(model=sys.argv[1],trust_remote_code=False,dtype="bfloat16",enforce_eager=True,
        gpu_memory_utilization=0.45,max_model_len=2048,max_num_seqs=1,
        max_num_batched_tokens=2048,enable_prefix_caching=False,generation_config="vllm")
    sp=SamplingParams(temperature=0,max_tokens=256,stop_token_ids=[2],detokenize=False)
    print("Engine ready | vLLM BF16 greedy")
    for line in sys.stdin:
        p=json.loads(line)
        assert len(p)+256<=2048
        o,=llm.generate([{"prompt_token_ids":p}],sp,use_tqdm=False)
        y,=o.outputs
        assert list(o.prompt_token_ids)==p and y.finish_reason in ("stop","length")
        print(json.dumps(list(y.token_ids)),file=out,flush=True)
""")
env=dict(os.environ,CUDA_VISIBLE_DEVICES="0")
for k in ("PYTHONPATH","PYTHONHOME"): env.pop(k,None)
cmd=[str(Path.home()/".venv-minimind-vllm/bin/python"),"-IBu",str(worker),str(hf)]
class Greedy:
    def rollout(self,prompt_ids,attention_mask,max_new_tokens,**kw):
        assert max_new_tokens==256
        print(json.dumps(prompt_ids[0].tolist()),file=self.m.stdin,flush=True)
        line=self.m.stdout.readline()
        if not line: raise RuntimeError("vLLM stopped, see engine log above")
        ids=json.loads(line)
        assert 1<=len(ids)<=256 and all(type(i)==int and 0<=i<6400 for i in ids)
        a=torch.tensor([ids],dtype=torch.long)
'''+s[s.index("        self.lengths.append(len(ids))"):]
change('device="cuda"','device="cpu"')
s=s[:s.index('assert all(p.dtype==torch.float32')]+s[s.index('for j,(c,a) in enumerate(archive):'):]
change('        with torch.autocast("cuda",dtype=torch.bfloat16):\n            a=', '        a=')
i=s.index("for j,c in enumerate(cases):",s.index("done=0\n"))
j=s.index("assert len(rows)==584",i)
s=s[:i]+'''with subprocess.Popen(cmd,env=env,stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True) as proc:
    models={H:proc}
'''+textwrap.indent(s[i:j],"    ")+'''    proc.stdin.close()
    assert proc.wait()==0
'''+s[j:]
change('Step 94 inputs','Step 97 inputs')
change('show("Chat no call",range(16)','show("Chat no call (2-16)",range(1,16)')
change('if i in (1,55,','if i in (55,')
change('=== Step 97 |','=== Step 104 |')
change('STEP 97 COMPLETE | 584 inputs | 584 HF','STEP 104 COMPLETE | 584 inputs | 584 vLLM')
change('sha256sum answers.jsonl summary.json eval.log','sha256sum answers.jsonl summary.json engine.py infer.freeze eval.log')
assert not any(x in s for x in ('torch.save(','.step()','torch.load(','do_sample=True'))
code=s.split("<<'EVAL'",1)[1].split("\n",1)[1].split("\nEVAL\n",1)[0]
compile(code,"eval104","exec")
compile(code.split('worker.write_text("""')[1].split('"""')[0],"engine","exec")
subprocess.run(["bash","-n"],input=s,text=True,check=True)
Path(sys.argv[1]).write_text(s)
print("Step 104 syntax PASS | offline inference only")
