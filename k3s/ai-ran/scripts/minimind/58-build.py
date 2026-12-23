import sys,hashlib,re,subprocess
from pathlib import Path

p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent54_zEZ7xxER/54-tool-sft-pilot640.sh')
assert p.is_file() and not p.is_symlink()
raw=p.read_bytes()
assert hashlib.sha256(raw).hexdigest()=="e9fd16d0fc1d1975a93b9259ad64c5353366923737e98af0cb08000aad9d8e1a"
s=raw.decode()

def change(a,b,n=1):
    global s
    assert s.count(a)==n,a
    s=s.replace(a,b)

change("tool_sft_pilot640","tool_sft_match640",4)
change("--data_path ../pilot.jsonl","--data_path ../match.jsonl")
change('sha256sum "$out" "$ck" pilot.jsonl',
       'sha256sum "$out" "$ck" match.jsonl match.meta.jsonl pilot.jsonl')
change("STEP 54 TOOL SFT PILOT PASS","STEP 58 TOOL SFT MATCH640 PASS")

extra=r'''
import hashlib
src=d.parent/"tool_sft_pair640_DMQtcu3y"
pilot=d.parent/"tool_sft_pilot640_79kC3AqZ/pilot.jsonl"
pool=Path("../pilot.jsonl").read_bytes()
assert pool==pilot.read_bytes(),"Step 54 rows changed"
original=pool.splitlines()

def checked_lines(name,sha):
    raw=(src/name).read_bytes()
    assert hashlib.sha256(raw).hexdigest()==sha,name
    return raw.splitlines()

data56=checked_lines("paired.jsonl","c88054c85056cfc2bada7959b737a039c826ec2f8f353f1ae667fa315467d6fe")
meta56=checked_lines("paired.meta.jsonl","078955452aa794a6422029d67d33dbfcb0fb45b84d11de66a80fd4cf1dcaf7d2")
assert len(data56)==len(meta56)==len(original)==640

chosen={}
balance=Counter()
for line,rawmeta in zip(data56,meta56,strict=True):
    z=json.loads(rawmeta)
    if z["mode"]!="copy": continue
    g=z["group"]
    pos=z["source_row"]
    positive=sample[pos]
    args=positive["call"]["arguments"]
    if "expression" in args:
        text=args["expression"]
        kind="brackets" if text.startswith("(") else "other_math"
    else:
        kind=args["from_unit"]
        text=str(args["value"])+" "+kind
    if kind!=("brackets","meters","feet","other_math")[(g-8)//16]: continue
    assert z["answer"]==text and z["prompt"].endswith(text)
    assert positive["group"]==g and positive["order"]==z["order"]
    en=z["prompt"].isascii()
    assert en==positive["prompt"].isascii()
    chat=json.loads(line)["conversations"]
    assert [x["role"] for x in chat]==["system","user","assistant"]
    assert chat[0]==json.loads(original[pos])["conversations"][0]
    assert chat[1]["content"]==z["prompt"] and chat[2]["content"]==text
    assert not z["call"] and not chat[2].get("tool_calls")
    key=(g,tuple(z["order"]))
    assert key not in chosen
    chosen[key]=(line,z)
    balance[kind,en,key[1]]+=1

assert len(chosen)==128 and len(balance)==16 and set(balance.values())=={8}
target=original.copy()
actual=sample.copy()
for j,m in enumerate(sample):
    if not m["call"]:
        target[j],actual[j]=chosen.pop((m["group"],tuple(m["order"])))
assert not chosen
assert sum(bool(m["call"]) and target[i]==original[i] for i,m in enumerate(sample))==512
assert len({m["id"] for m in actual})==320
assert len({(m["id"],tuple(m["order"])) for m in actual})==640
for k in ("id","group"):
    assert not {m[k] for m in actual}&{m[k] for m in dev}
print("Step 54 tool rows unchanged at same positions: 512/512")
print("Copy rows 128 | changed prompts",sum(a["prompt"]!=b["prompt"] for a,b in zip(sample,actual)))
print("4 types x 2 languages x 2 orders x 8 | Dev ID/group overlap 0")
sample=actual
with open("../match.jsonl","xb") as stream:
    stream.write(b"\n".join(target)+b"\n")
with open("../match.meta.jsonl","x") as stream:
    for m in sample: print(json.dumps(m,ensure_ascii=False),file=stream)
'''
mark,=re.finditer(r"(?m)^sys\.argv\s*=",s)
s=s[:mark.start()]+extra+"\n"+s[mark.start():]

def block(t):
    return s.split("<<'"+t+"'",1)[1].split("\n",1)[1].split("\n"+t+"\n",1)[0]

for code in (s,block("P16V")):
    subprocess.run(["bash","-n"],input=code,text=True,check=True)
for t in ("TRAIN","VERIFY"):
    compile(block(t),t,"exec")
with open(sys.argv[1],"x") as stream:
    stream.write(s)
print("Step 54 SHA256, Bash and Python syntax PASS")
