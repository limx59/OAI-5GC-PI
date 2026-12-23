#!/usr/bin/env bash
set -euo pipefail
umask 077
ulimit -c 0
unset DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH
export DOCKER_HOST=unix:///var/run/docker.sock CUDA_VISIBLE_DEVICES="" LC_ALL=C.UTF-8
export OLD="$HOME/minimind-runs/privacy117a2_EQIr9ne9"
[[ -d "$OLD" && ! -L "$OLD" ]]
j=$(mktemp -d "$HOME/minimind-runs/privacy117a3_XXXXXXXX")
cd "$j"
echo "P16v report $j"
trap 'echo "$?" > exit.code' EXIT
rc=0
"$HOME/.venv-minimind-vllm/bin/python" -IBu - <<'PY' | tee summary.log || rc=$?
from pathlib import Path
import hashlib,os,json,re,sys
sys.excepthook=lambda t,e,b: print('INCOMPLETE | HOLD',t.__name__,'line',b.tb_lineno)
assert __debug__
old=Path(os.environ['OLD'])
raw=(Path.home()/'docker/minimind/scripts/117a2-privacy-audit.sh').read_bytes()
assert hashlib.sha256(raw).hexdigest()=='58f6ff0fffe00ce03c49ab1a4b74d384d04328f4718183e521210f816b0a953b'
src=raw.decode().split("<<'PY117'",1)[1].split('\n',1)[1].split('if len(tags)',1)[0]
assert src.count('note(scope,flags,[i,j])')==1
a,b=src.index('def layer('),src.index('def inspect(')
part=src[a:b].replace('scan(','detail(name,')
part=part.replace('note(scope,flags,[i,j])','record(scope,flags,i,j,name,m.linkname)')
tail=src[b:].replace("note('data.'+k,scan(norm(x)),i)","classify('data.'+k,detail('',norm(x)),i)")
exec(src[:a]+part+tail)
for n in ['audit.json','audit.log','report.md']:
    p=old/n
    assert not p.is_symlink() and sha(p.read_bytes())+'  '+n in (old/'SHA256SUMS').read_text().splitlines()
prev=json.loads((old/'audit.json').read_bytes())
assert prev['status']=='REVIEW' and not prev['gaps']
assert len(prev['sources'])==14 and all(x['verified'] for x in prev['sources'].values())
assert all(prev['images'][r]['id']=='sha256:'+v for r,v in pins.items())
summary=defaultdict(Counter)
zones=defaultdict(Counter)
labels='account host gpu_node gpu_node pi_word runs_path project_name host'.split()
events=[]
tick=time.monotonic()
def detail(name,s,deep=True):
    flags=set(scan(s,deep))
    yield from flags
    if 'private_net' in flags and name in allowed:
        lines=[x for x in s.splitlines() if 'private_net' in scan(x)]
        pin=lines and all(re.fullmatch(r'[a-zA-Z0-9_.-]+==[0-9]+(?:\.[0-9]+){3,}',x) for x in lines)
        yield 'net.'+name+('.numeric_pin' if pin else '.check')
    if 'id_number' in flags:
        yield 'id.'+('dashed' if re.search(r'\d{3}-\d\d-\d{4}',s) else 'long')
    if not flags.intersection(('secret','local_id')): return
    s=s.lower().replace(repo[:-1],'').replace('limx59%2foai-ai-ran-minimind','')
    for x,k in zip(markers,labels):
        if x and x in s: yield 'local_id.'+k
    if 'secret' not in flags: return
    for m in secret.finditer(s):
        v=m[0]
        if v.startswith('-----'): k='key_header'
        elif v.startswith('://'): k='url_auth'
        elif v.startswith('bearer'): k='bearer'
        elif v.startswith('eyj'): k='jwt_like'
        elif v.startswith(('akia','asia')): k='cloud_like'
        elif v.startswith(('sk-','hf_','gh','glpat-','dckr_','xox')):
            k='embedded_prefix' if m.start() and s[m.start()-1].isalnum() else 'token_prefix'
        elif re.search(r'(?:gh[pousr]_|github_pat_|glpat-|dckr_pat_|hf_|sk-|xox[baprs]-)[a-z0-9_-]{20,}',v): k='assigned_prefix'
        elif re.search(r'(tokenizer|os\.environ|self\.|request\.|args\.|config\.)',v): k='code_like'
        else: k='assignment'
        yield 'secret.'+k
def classify(scope,flags,pos):
    global tick
    if time.monotonic()-tick>30:
        print('Progress',scope,pos)
        tick=time.monotonic()
    hits=set(flags)
    main={k for k in hits if '.' not in k}
    if not main: return
    note(scope,main,pos)
    if 'mask_hint' in main and len(main)>1: hits.add('mixed_hint')
    events.append([scope,pos,sorted(hits)])
    summary[scope].update(k for k in hits if '.' in k)
def record(scope,flags,i,j,name,link):
    if 'sensitive_path' in flags:
        match=risk.search(name.replace('.wh.','')) or risk.search(link)
        ext=Path(match[2]).suffix.lower()
        flags.add('path.'+(ext[1:] if ext in ('.log','.pth','.db','.sqlite','.jsonl','.pfx','.p12','.key','.kdbx') else 'credential_like'))
    zone='package' if '/site-packages/' in name else 'system' if name.startswith(('usr/','lib/')) else 'other'
    for k in flags.intersection(('secret','id_number','local_id','sensitive_path','user_path')):
        zones[scope][k+'.'+zone]+=1
    classify(scope,flags,[i,j])
for r,t in zip(pins,tags):
    inspect(r,t)
    assert not gaps and images[r]['id']==prev['images'][r]['id']
    for k in ('project','files','layers','proofs'): assert images[r][k]==prev['images'][r][k]
for row in sources: source(*row.split())
print('=== Step 117a3 ===')
for scope,v in sorted(summary.items()): print(scope,dict(sorted(v.items())))
for scope,v in sorted(zones.items()): print(scope,'locations',dict(sorted(v.items())))
for k,cur in [('counts',counts),('locations',where),('sources',data),('images',images)]:
    if cur!=prev[k]: gaps.append(k)
print('Differences',gaps)
Path('triage.json').write_text(json.dumps(dict(summary=summary,zones=zones,counts=counts,events=events,differences=gaps,release=False)))
print('STEP 117a3','INCOMPLETE' if gaps else 'CLASSIFIED','| HOLD | no push')
if gaps: sys.exit(2)
PY
[[ -s triage.json ]] || exit 2
sha256sum summary.log triage.json > SHA256SUMS
sha256sum --strict -c SHA256SUMS
exit "$rc"
