from pathlib import Path
import hashlib,re,subprocess,sys

p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent54_zEZ7xxER/54-tool-sft-pilot640.sh')
assert p.is_file() and not p.is_symlink()
raw=p.read_bytes()
assert hashlib.sha256(raw).hexdigest()=="e9fd16d0fc1d1975a93b9259ad64c5353366923737e98af0cb08000aad9d8e1a"
s=raw.decode()

def change(a,b,n=1):
    global s
    assert s.count(a)==n,(a,s.count(a))
    s=s.replace(a,b)

def at(name):
    m,=re.finditer("(?m)^"+name+r"\s*=",s)
    return m.start()

s=s[:at("ids")]+r'''
import hashlib,random,unicodedata
idx=d.parent/"agent_split_01_6Ira12KJ/index.jsonl"
assert hashlib.sha256(idx.read_bytes()).hexdigest()=="41844f9a134e323c9271c36d583c8537a07915e8ca6d2b661ad321fa42064adb"
dev=list(map(json.loads,(d/"dev.meta.jsonl").open()))
blocked={json.loads(t)[4] for t in idx.open()}
blocked.update(m["id"] for m in dev)
assert len(dev)==320 and not set(range(256))&{m["group"] for m in dev}

def key(q):
    text=" ".join(unicodedata.normalize("NFKC",q).split())
    return hashlib.sha256(json.dumps([text]).encode()).hexdigest()

prefix={}
for m in meta:
    if not m["call"]:
        q=m["prompt"]
        a=m["answer"]
        assert q.endswith(a)
        head=prefix.setdefault(q.isascii(),q[:-len(a)])
        assert head==q[:-len(a)]
assert len(prefix)==2

batch=[]
balance=Counter()
for j,(row,m) in enumerate(zip(rows,meta,strict=True)):
    call=m["call"]
    if not call: continue
    g=m["group"]
    en=m["prompt"].isascii()
    order=tuple(m["order"])
    args=call["arguments"]
    math=call["name"]=="calculate_math"
    if math:
        text=args["expression"]
        kind="brackets" if text.startswith("(") else "other_math"
    else:
        assert call["name"]=="unit_converter"
        kind=args["from_unit"]
        text=str(args["value"])+" "+kind
    batch.append((row,dict(m,mode="tool",source_row=j)))
    balance["tool",kind,en,order]+=1
    english_math=(g//8)%2==0
    if en!=(english_math if math else not english_math): continue
    chat=json.loads(row)["conversations"]
    q=prefix[en]+text
    short=[chat[0],dict(chat[1],content=q),dict(chat[-1],content=text)]
    assert not short[-1].get("tool_calls") and not short[-1].get("reasoning_content")
    cp=dict(m,id=key(q),prompt=q,answer=text,call=None,mode="copy",source_row=j)
    batch.append((json.dumps({"conversations":short},ensure_ascii=False).encode(),cp))
    balance["copy",kind,en,order]+=1

for mode,n in (("tool",128),("copy",64)):
    cells=[v for k,v in balance.items() if k[0]==mode]
    assert len(cells)==16 and set(cells)=={n},balance
random.Random(60).shuffle(batch)
sample=[m for row,m in batch]
assert Counter(m["group"] for m in sample)=={g:12 for g in range(256)}
assert Counter(m["call"]["name"] if m["call"] else "copy" for m in sample)==dict(
    calculate_math=1024,unit_converter=1024,copy=1024)
assert len({m["id"] for m in sample})==1536
assert len({(m["id"],tuple(m["order"])) for m in sample})==3072
assert all(key(m["prompt"])==m["id"] and m["id"] not in blocked for m in sample)
with open("../full.jsonl","xb") as f,open("../full.meta.jsonl","x") as h:
    for row,m in batch:
        f.write(row+b"\n")
        print(json.dumps(m,ensure_ascii=False),file=h)
print("Full3072 | 256 groups | math 1024 | unit 1024 | copy 1024")
print("Dev group and ID overlap 0 | Agent exact ID overlap 0")
'''+s[at("post"):]

change("tool_sft_pilot640","tool_sft_full3072",4)
change("--data_path ../pilot.jsonl","--data_path ../full.jsonl")
change("pilot.jsonl indices.json","full.jsonl full.meta.jsonl")
change("--save_interval 160","--save_interval 768")
change("range(640)","range(3072)")
change('{"post":640,"eos":1152}','{"post":3072,"eos":5120}')
change("640 rows | 1152 assistant EOS","3072 rows | 5120 assistant EOS")
change(r"/160\)",r"/768\)")
change("range(1,161)","range(1,769)")
i=s.index("for i in range(0,160,40):")
s=s[:i]+'''for i in range(0,768,192):
    print(f"Steps {i+1}-{i+192} mean loss {sum(loss[i:i+192])/192:.6f}")
'''+s[s.index('print("Mean loss",',i):]
change("(0,160)","(0,768)")
change("for s in states}=={40}","for s in states}=={192}")
change("160 microbatches | 40 optimizer updates","768 microbatches | 192 optimizer updates")
change("STEP 54 TOOL SFT PILOT PASS","STEP 60 TOOL SFT FULL3072 PASS")

def block(t):
    return s.split("<<'"+t+"'",1)[1].split("\n",1)[1].split("\n"+t+"\n",1)[0]

for code in (s,block("P16V")):
    subprocess.run(["bash","-n"],input=code,text=True,check=True)
for t in ("TRAIN","VERIFY"):
    compile(block(t),t,"exec")
with open(sys.argv[1],"x") as f: f.write(s)
print("Step 54 SHA256, Bash and Python syntax PASS")
