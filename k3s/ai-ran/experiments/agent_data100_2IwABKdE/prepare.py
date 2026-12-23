import hashlib,json,re,shutil,unicodedata
from pathlib import Path
from collections import Counter

data=Path.home()/"minimind/dataset"
a=Path("../agent_hf97_e6d06908bc08f458/answers.jsonl")
files=[
("pretrain",1270238,1248,"6dd6716c84ab36897bdbfc7f88e04f4441c48c1ab7ecee88ce0b0e7d4685560c"),
("sft",905718,2297,"abb1e76b2056e14728beb78db96b7b3c491a0bef1ed3e34a9b381b28f29fa518")]
def sha(p):
    with p.open("rb") as f:
        return hashlib.file_digest(f,"sha256").hexdigest()

assert sha(a)=="4da8736ef2e831d374fb24eb3e8eb01af894457a424d6abbbee29e1d7d32a33a"
def norm(s):
    if not isinstance(s,str): s=json.dumps(s or "",ensure_ascii=False)
    return " ".join(unicodedata.normalize("NFKC",s).split())

questions={}
with a.open() as f:
    for i in range(1,17):
        c=json.loads(next(f))[0]
        msg=c[3]["messages"][-1]
        assert c[0]=="chat" and msg["role"]=="user"
        questions.setdefault(norm(msg["content"]),set()).add(i)

ko=re.compile(r"[\u1100-\u11ff\u3130-\u318f\ua960-\ua97f\uac00-\ud7ff\uffa0-\uffdc]").search
def flags(obj,sft):
    hangul=bool(ko(json.dumps(obj,ensure_ascii=False)))
    hits=set()
    if sft:
        for m in obj["conversations"]:
            if m["role"]=="user":
                hits.update(questions.get(norm(m["content"]),()))
    return hangul,sorted(hits)

need=sum((data/(k+"_t2t_mini.jsonl")).stat().st_size for k,*_ in files)
print("Input GiB",round(need/2**30,2),"Free GiB",round(shutil.disk_usage(".").free/2**30,2))
assert shutil.disk_usage(".").free>need+256*2**20,"Insufficient space"
Path("staging").mkdir()
report={}
for kind,total,minimum,pin in files:
    src=data/(kind+"_t2t_mini.jsonl")
    out=Path("staging")/src.name
    sft=kind=="sft"
    count=Counter()
    seen=set()
    h=hashlib.sha256()
    kept=hashlib.sha256()
    with src.open("rb") as fin,out.open("xb") as keep,open(kind+".excluded.jsonl","x") as log:
        for n,b in enumerate(fin,1):
            h.update(b)
            if not b.strip(): continue
            hang,ids=flags(json.loads(b),sft)
            count["rows"]+=1
            count["hangul"]+=hang
            count["overlap"]+=bool(ids)
            count["both"]+=int(hang and bool(ids))
            if sft and n==504103: assert hang and 1 in ids
            if hang or ids:
                seen.update(ids)
                print(json.dumps(dict(line=n,hangul=hang,chat_ids=ids)),file=log)
                count["excluded"]+=1
            else:
                keep.write(b)
                kept.update(b)
                count["kept"]+=1
            if n%300000==0: print(kind,n,"/",total)
    assert h.hexdigest()==pin and count["rows"]==total
    assert count["hangul"]>=minimum
    assert count["excluded"]==count["hangul"]+count["overlap"]-count["both"]
    assert 0<count["kept"]==total-count["excluded"]
    if sft: assert seen==set(range(1,17))
    print(kind,dict(count),"chat IDs",sorted(seen))
    with out.open("rb") as f:
        for i,b in enumerate(f,1):
            assert flags(json.loads(b),sft)==(False,[]),(kind,i)
    assert i==count["kept"] and sha(out)==kept.hexdigest()
    report[kind]=dict(count,source=str(src),source_sha256=pin,kept_sha256=kept.hexdigest())
    print(kind,"verified retained rows",i)
Path("report.json").write_text(json.dumps(report,indent=2)+"\n")
Path("staging").rename("filtered")
