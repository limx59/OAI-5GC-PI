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

s=s[:at("data")]+'''data="$runs/multicall64_52eRxk1P"
full="$runs/tool_sft_full3072_wRT8k5Ny"
test -s "$full/DONE"
test "$(cat "$full/exit.code")" = 0
py="$HOME/.venv-minimind-train/bin/python"
base=out/tool_sft_full3072_768.pth
sha=6b13ca28701295fae852c7abcff6b8c2354f88aa92df8e193b221d77a9727ca9
'''+s[s.index("exec 9<"):]

i=s.index("echo \"$sha")
j=s.index("test -s \"$data/DONE\"",i)
s=s[:i]+'''echo "$sha  $full/$base" | sha256sum -c -
'''+s[j:]
change('cp --reflink=auto "$base"','cp --reflink=auto "$full/$base"')
change('$repo/$base','$full/$base')
change("--from_weight sft_p16v_b4_02","--from_weight tool_sft_full3072")
change("tool_sft_pilot640","tool_sft_multicall640",4)

i=s.index("<<'SUMS'")+len("<<'SUMS'")
s=s[:i]+'''
ac8cb331221d2e09f6c3e52b60fff18f4388dd07929144eb1e76f206f0b0b4e3  train.jsonl
7f5f04becb36b711c5b7c7eb3205fd859e51d668572d104d7bc0c979c75ce0d5  train.meta.jsonl
716f1a1fb747ad6ad6ce5bbeccf07c525df49567ae09b367defc305529cb212d  dev.jsonl
eb16a154990cc8cb0a7d211167d16a4225abbcc0c083e2cd9541d3e2ab957ee9  dev.meta.jsonl
'''+s[s.index("\nSUMS",i)+1:]

s=s[:at("rows")]+r'''
sample=list(map(json.loads,(d/"train.meta.jsonl").open()))
dev=list(map(json.loads,(d/"dev.meta.jsonl").open()))
assert len(sample)==640 and len(dev)==120
assert len({m["id"] for m in sample+dev})==760
assert Counter(len(m["gold"]) for m in sample)=={1:160,2:240,3:240}
assert Counter(len(m["gold"]) for m in dev)=={1:40,2:40,3:40}
assert Counter(m["order"].index("calculate_math") for m in sample)=={0:320,1:320}
assert len({e for m in sample+dev for e in m["gold"]})==1600
data=(d/"train.jsonl").read_bytes()
assert len(data.splitlines())==640
Path("../multicall.jsonl").write_bytes(data)
print("MultiCall640 | targets 160/240/240 | calculator positions 320/320 | dev overlap 0")
'''+s[at("post"):]

change('assert len(spans)==1+bool(sample[i]["call"])','''assert len(spans)==2,i
    n=len(sample[i]["gold"])
    assert len(chat)==4+n and spans[0][1].count("<tool_call>")==n,i
    assert all(m["role"]=="tool" for m in chat[3:-1]),i
    stats["calls"]+=n''')
change('{"post":640,"eos":1152}','{"post":640,"eos":1280,"calls":1360}')
change("1152 assistant EOS","1280 assistant EOS | 1360 calls")
change("len(seq)<=512","len(seq)<=768")
change("(512-len(seq))","(768-len(seq))")
change("[-100]*512","[-100]*768")
change("--max_seq_len 512","--max_seq_len 768")
change("--data_path ../pilot.jsonl","--data_path ../multicall.jsonl")
change("pilot.jsonl indices.json","multicall.jsonl base.sha256")
change('git rev-parse HEAD > "$run/source.commit"','''echo "$sha  $base" > "$run/base.sha256"
git rev-parse HEAD > "$run/source.commit"''')
change('date -Is > DONE','''cmp "$data/train.jsonl" multicall.jsonl
sha256sum --strict -c base.sha256
date -Is > DONE''')
change("STEP 54 TOOL SFT PILOT PASS","STEP 65 MULTICALL640 SFT PASS")

def block(t):
    return s.split("<<'"+t+"'",1)[1].split("\n",1)[1].split("\n"+t+"\n",1)[0]

for code in (s,block("P16V")):
    subprocess.run(["bash","-n"],input=code,text=True,check=True)
for t in ("TRAIN","VERIFY"):
    compile(block(t),t,"exec")
with open(sys.argv[1],"x") as f: f.write(s)
print("Step 54 SHA256, Bash and Python syntax PASS")
