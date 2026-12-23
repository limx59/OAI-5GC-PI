import sys,re,subprocess,hashlib
from pathlib import Path

p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent54_zEZ7xxER/54-tool-sft-pilot640.sh').absolute()

assert p.is_file() and not p.is_symlink()

raw=p.read_bytes()
sha=hashlib.sha256(raw).hexdigest()

assert sha+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines()

print("Step 54 verified",sha)

s=raw.decode()

def change(a,b,n=1):
    global s
    assert s.count(a)==n,(a,s.count(a))
    s=s.replace(a,b)

change("tool_sft_pilot640","tool_sft_pair640",4)

change("--data_path ../pilot.jsonl","--data_path ../paired.jsonl")

change('{"post":640,"eos":1152}','{"post":640,"eos":960}')

change("640 rows | 1152 assistant EOS","640 rows | 960 assistant EOS")

change("640 rows | 320 pairs | 64 groups","Source pool | 640 rows | 64 groups")

change('sha256sum "$out" "$ck" pilot.jsonl',
       'sha256sum "$out" "$ck" paired.jsonl paired.meta.jsonl pilot.jsonl')

change("STEP 54 TOOL SFT PILOT PASS","STEP 56 TOOL SFT PAIR640 PASS")

extra=r'''
import hashlib,unicodedata,random

idx=d.parent/"agent_split_01_6Ira12KJ/index.jsonl"

assert hashlib.sha256(idx.read_bytes()).hexdigest()=="41844f9a134e323c9271c36d583c8537a07915e8ca6d2b661ad321fa42064adb"

blocked={json.loads(line)[4] for line in idx.open()}

blocked.update(m["id"] for m in dev)

assert not {m["group"] for m in sample}&{m["group"] for m in dev}

def key(q):
    text=" ".join(unicodedata.normalize("NFKC",q).split())
    return hashlib.sha256(json.dumps([text]).encode()).hexdigest()

prefix={}

for m in sample:
    assert key(m["prompt"])==m["id"]

    if not m["call"]:
        q=m["prompt"]
        assert q.endswith(m["answer"])
        prefix[q.isascii()]=q.removesuffix(m["answer"])

assert len(prefix)==2

batch=[]
balance=Counter()
pairs=Counter()

source=list(map(json.loads,Path("../pilot.jsonl").open()))

for j,(row,m) in enumerate(zip(source,sample,strict=True)):

    call=m["call"]

    if not call:
        continue

    g=m["group"]
    name=call["name"]
    args=call["arguments"]

    if name=="calculate_math":
        text=args["expression"]
        offset=0 if text.startswith("(") else 2
    else:
        assert name=="unit_converter"
        text=str(args["value"])+" "+args["from_unit"]
        offset=4 if args["from_unit"]=="feet" else 6

    if ((g-8)//8+offset)%8>=5:
        continue

    chat=row["conversations"]

    assert chat[1]["content"]==m["prompt"] and len(chat)==5

    order=tuple(m["order"])

    assert [t["function"]["name"] for t in json.loads(chat[0]["tools"])]==list(order)

    en=m["prompt"].isascii()

    q=prefix[en]+text

    cp=dict(m,prompt=q,id=key(q),call=None,answer=text)

    short=[
        chat[0],
        dict(chat[1],content=q),
        dict(chat[-1],content=text)
    ]

    assert not short[-1].get("tool_calls")
    assert not short[-1].get("reasoning_content")

    for obj,z,mode in [(row,m,"tool"),({"conversations":short},cp,"copy")]:

        assert z["id"] not in blocked

        batch.append((obj,dict(z,mode=mode,source_row=j)))

        balance[name,en,order.index(name),mode]+=1

        pairs[text,order,mode]+=1

assert len(batch)==640
assert len(balance)==16 and set(balance.values())=={40},balance
assert len(pairs)==640 and len({k[0] for k in pairs})==160
assert len({z["group"] for _,z in batch})==64
assert len({z["id"] for _,z in batch})==320
assert len({(z["id"],tuple(z["order"])) for _,z in batch})==640

random.Random(56).shuffle(batch)

sample=[z for _,z in batch]

for path,items in [
    ("../paired.jsonl",[row for row,z in batch]),
    ("../paired.meta.jsonl",sample)
]:
    with open(path,"x") as stream:
        for item in items:
            print(json.dumps(item,ensure_ascii=False),file=stream)

    print(hashlib.sha256(Path(path).read_bytes()).hexdigest(),path)

print("Pair640 | 160 payloads x 2 intents x 2 orders | 64 groups")
print("Tool 320 | Copy 320 | 16 balanced cells x 40 | exact group overlap 0")
'''

mark,=re.finditer(r"(?m)^sys\.argv\s*=",s)

s=s[:mark.start()]+extra+"\n"+s[mark.start():]

for v in (
    "--from_weight sft_p16v_b4_02 --from_resume 0",
    "--max_seq_len 512",
    "--epochs 1 --learning_rate 5e-6 --seed 44",
    "remove_empty_think=False"
):
    assert v in s,v

def block(t):
    return s.split("<<'"+t+"'",1)[1].split("\n",1)[1].split("\n"+t+"\n",1)[0]

for code in (s,block("P16V")):
    subprocess.run(["bash","-n"],input=code,text=True,check=True)

for t in ("TRAIN","VERIFY"):
    compile(block(t),t,"exec")

with open(sys.argv[1],"x") as f:
    f.write(s)

print("Bash and Python syntax PASS")
