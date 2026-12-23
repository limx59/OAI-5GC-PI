#!/usr/bin/env bash
set -eu
umask 077
if tmux has-session -t '=step96' 2>/dev/null; then
  exec tmux attach-session -t '=step96'
fi
cd "$HOME/minimind-runs"
j=$(mktemp -d "$PWD/agent_export96_XXXXXXXX")
cd "$j"
cat > work.sh <<'WORK'
set -euo pipefail
umask 077
run="$PWD"
echo "P16v run: $run"
export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export TOKENIZERS_PARALLELISM=false PYTHONDONTWRITEBYTECODE=1 GIT_OPTIONAL_LOCKS=0 LC_ALL=C.UTF-8
unset PYTHONOPTIMIZE
repo="$HOME/minimind"
runs="$HOME/minimind-runs"
p="$runs/agent_full93_38d11894032dfc1d"
d="$runs/agent_eval94_5c596b815168e8b1"
py="$HOME/.venv-minimind-train/bin/python"
w="$p/out/mix_1280_fp32.pth"
a="$d/answers.jsonl"
for x in "$p" "$d"; do
  test -s "$x/DONE"
  test "$(cat "$x/exit.code")" = 0
done
git -C "$repo" rev-parse HEAD > source.commit
test "$(cat source.commit)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98
git -C "$repo" diff --quiet HEAD -- model
cat > input.sha256 <<SUMS
4f3a736c3be96a4c6e33a3f1f445cd7dd7a5b7ea878166c031b7fab78bbe15c9  $w
ae11f08e95f13568a086f0103f0dea9f161b62474a475b5159173abbf17459ef  $a
SUMS
sha256sum "$repo"/model/{model_minimind.py,tokenizer.json,tokenizer_config.json} >> input.sha256
sha256sum --strict -c input.sha256
cat > export.py <<'PY'
import sys,json,hashlib,torch,transformers
from pathlib import Path
from transformers import AutoTokenizer,AutoModelForCausalLM
torch.set_num_threads(4)
stage,w,a=sys.argv[1:4]
native=stage=="native"
out=Path("hf")
print(stage,"CPU FP32 | torch",torch.__version__,"transformers",transformers.__version__)
if native:
    sys.path.insert(0,sys.argv[4])
    from model.model_minimind import MiniMindConfig,MiniMindForCausalLM
    c=MiniMindConfig(hidden_size=768,num_hidden_layers=8,use_moe=False)
    model=MiniMindForCausalLM(c)
    src=Path(sys.argv[4])/"model"
else:
    src=out
    model=AutoModelForCausalLM.from_pretrained(out,local_files_only=True,
        trust_remote_code=False,use_safetensors=True)
    assert model.config.model_type=="qwen3"
tok=AutoTokenizer.from_pretrained(src,local_files_only=True,trust_remote_code=False)
assert len(tok)==6400 and tok.eos_token_id==2
sd=torch.load(w,map_location="cpu",weights_only=True,mmap=True)
if native: model.load_state_dict(sd,strict=True)
model.eval()
back=model.state_dict()
assert len(sd)==91 and sd.keys()==back.keys()
for k,v in sd.items():
    assert v.dtype==back[k].dtype==torch.float32 and torch.isfinite(v).all() and torch.equal(v,back[k]),k
print("FP32 tensors verified",len(sd))
rows=list(map(json.loads,open(a)))
assert len(rows)==584
copy_id=next(i for i,(_,b) in enumerate(rows,1) if "copy_pass" in b["full1280"].get("score",{}))
ids={}
for i,(case,_) in enumerate(rows,1):
    x=case[3]
    text=tok.apply_chat_template(x["messages"],tools=x["tools"],tokenize=False,
        add_generation_prompt=True,open_thinking=False)
    ids[i]=tok(text,add_special_tokens=False).input_ids
def digest(x):
    return hashlib.sha256(json.dumps(x,sort_keys=True).encode()).hexdigest()
result=dict(prompts=digest(ids),vocab=digest(tok.get_vocab()),cases={})
with torch.inference_mode():
    for i in (1,55,copy_id,93,140,330,452,520,565):
        x=torch.tensor([ids[i]])
        mask=torch.ones_like(x)
        z=model(x,attention_mask=mask,use_cache=False).logits[0,-1].float()
        assert z.numel()==6400 and torch.isfinite(z).all()
        y=model.generate(input_ids=x,attention_mask=mask,do_sample=False,
            max_new_tokens=160 if i==452 else 64,repetition_penalty=1.0,
            eos_token_id=tok.eos_token_id,pad_token_id=tok.pad_token_id)
        seq=y[0,x.size(1):].tolist()
        assert seq
        result["cases"][str(i)]=[z.tolist(),seq]
        print("Case",i,"generated",len(seq))
Path(stage+".json").write_text(json.dumps(result,allow_nan=False))
if native:
    from transformers import Qwen3Config,Qwen3ForCausalLM
    assert not c.use_moe and getattr(c,"rope_scaling",None) is None
    fields="vocab_size hidden_size intermediate_size num_hidden_layers num_attention_heads num_key_value_heads rms_norm_eps rope_theta max_position_embeddings tie_word_embeddings hidden_act"
    cfg=Qwen3Config(**{k:getattr(c,k) for k in fields.split()},
        head_dim=getattr(c,"head_dim",c.hidden_size//c.num_attention_heads),
        bos_token_id=c.bos_token_id,eos_token_id=tok.eos_token_id,pad_token_id=tok.pad_token_id,
        attention_bias=False,use_sliding_window=False,sliding_window=None)
    print("Qwen3 config",cfg.hidden_size,cfg.num_hidden_layers,cfg.head_dim,cfg.rope_theta)
    q=Qwen3ForCausalLM(cfg)
    q.load_state_dict(sd,strict=True)
    q.eval().save_pretrained(out,safe_serialization=True)
    tok.save_pretrained(out)
    assert (out/"model.safetensors").is_file()
    print("Exported",cfg.model_type,"head_dim",cfg.head_dim,"tied",cfg.tie_word_embeddings)
else:
    ref=json.loads(Path("native.json").read_text())
    assert all(ref[k]==result[k] for k in ("prompts","vocab"))
    print("Vocabulary and prompt tokens PASS 584/584")
    errors=[]
    for i,(z,y) in result["cases"].items():
        old,seq=ref["cases"][i]
        delta=max(abs(v-u) for v,u in zip(z,old,strict=True))
        print("Case",i,"max abs logit diff",delta,"same tokens",seq==y)
        if delta>0.005 or seq!=y: errors.append(i)
    assert len(result["cases"])==9 and not errors,errors
    print("Isolated HF reload and greedy prefixes PASS 9/9")
PY
"$py" -IBu export.py native "$w" "$a" "$repo"
"$py" -IBu export.py reload "$w" "$a"
sha256sum --strict -c input.sha256
sha256sum work.sh export.py source.commit input.sha256 native.json reload.json > SHA256SUMS
find hf -type f -print0 | sort -z | xargs -0 sha256sum >> SHA256SUMS
sha256sum --strict -c SHA256SUMS
sha256sum hf/model.safetensors
echo "HF directory: $run/hf"
WORK
cat > start.sh <<'START'
set -o pipefail
umask 077
bash work.sh 2>&1 | tee console.log
rc=$?
echo "$rc" > exit.code
if [[ $rc == 0 ]]; then
  echo "STEP 96 EXPORT PASS | full1280 | FP32 | 0 updates" | tee DONE
fi
echo "Worker exit: $rc | $PWD"
read -r -p "Press Enter to close this pane. " reply
exit "$rc"
START
exec tmux new-session -s step96 -c "$j" 'exec bash ./start.sh'
