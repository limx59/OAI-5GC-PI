#!/usr/bin/env bash
set -euo pipefail
umask 077
ulimit -c 0
unset DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH
export DOCKER_HOST=unix:///var/run/docker.sock LC_ALL=C.UTF-8
if [[ $# == 0 ]]; then
  j=$(mktemp -d "$HOME/minimind-runs/privacy117a4_XXXXXXXX")
  echo "Local report $j"
  nohup setsid -f bash "$0" "$j" </dev/null >"$j/review.log" 2>&1
  for i in {1..30}; do [[ -s "$j/pid" ]] && break; sleep 0.1; done
  tail --pid="$(cat "$j/pid")" -n +1 -f "$j/review.log"
  exit "$(cat "$j/exit.code")"
fi
[[ "$1" == "$HOME"/minimind-runs/privacy117a4_???????? && ! -L "$1" ]]
export REVIEW_DIR="$1"
echo $$ > "$1/pid"
trap 'echo "$?" > "$REVIEW_DIR/exit.code"' EXIT
cd "$HOME/docker/minimind/scripts"
d="$HOME/minimind-runs/privacy117a3_dwAUIeaj"
[[ ! -L "$d" && $(cat "$d/exit.code") == 0 ]]
(cd "$d" && sha256sum --strict -c SHA256SUMS)
"$HOME/.venv-minimind-vllm/bin/python" -IBu - "$d" <<'PY'
from pathlib import Path
import os,sys,json,hashlib,re
sys.excepthook=lambda t,e,b: print('INCOMPLETE | HOLD',t.__name__,b.tb_lineno)
old=Path(sys.argv.pop())
a=Path('117a2-privacy-audit.sh').read_bytes()
assert hashlib.sha256(a).hexdigest()=='58f6ff0fffe00ce03c49ab1a4b74d384d04328f4718183e521210f816b0a953b'
s=a.decode().split("<<'PY117'",1)[1].split('\n',1)[1].split('if len(tags)',1)[0]
hook='            flags=set(scan(norm([name'
assert s.count(hook)==1
exec(s.replace(hook,'            visit(r,i,j,m,name,tar)\n            if not own: continue\n'+hook))
x=json.loads((old/'triage.json').read_bytes())
assert x['counts']['gpu.other']['secret']==3937 and x['counts']['agent.other']['secret']==113
assert not x['differences'] and x['release'] is False
job=Path(os.environ['REVIEW_DIR'])
os.chdir(job)
priority='secret.key_header secret.jwt_like secret.assigned_prefix secret.token_prefix secret.url_auth sensitive_path id_number secret.embedded_prefix'.split()
idx={(k.split('.')[0],*p):set(h) for k,p,h in x['events'] if k.startswith(('agent.','gpu.'))}
with open('data-rows.txt','w') as out:
    for k,row,h in x['events']:
        if k.startswith('data.'): print(k,row,*h,file=out)
seen=set()
shown=Counter()
def visit(r,i,j,m,n,tar):
    pos=(r,i,j)
    if pos not in idx: return
    seen.add(pos)
    h=idx[pos]
    path='[masked]' if set(scan(n)) or re.search(r'(^|/)(home|users)/|[A-Za-z0-9_-]{36,}',n,re.I) else json.dumps('/'+n,ensure_ascii=True)
    loc=f'{r} L{i}:{j} {path} {m.size}B'
    print(loc,*sorted(h),file=listing)
    focus=[k for k in priority if k in h]
    for k in ('email','phone','identity_field','secret.assignment','user_path','private_net','local_id'):
        if k in h and (shown[r,k]<2 or n in allowed):
            focus.append(k)
            shown[r,k]+=1
    if not focus: return
    info=set()
    if re.search(r'/(tests?|examples?|fixtures?|docs?)/',n): info.add('test-or-doc-path')
    if 'sensitive_path' in h:
        info.add('code-path' if n.endswith(('.py','.pyc','.pyi')) else 'check-path')
    if not m.isfile(): info.add('directory-or-link')
    elif m.size>16*M: info.add('over-16MiB-index-only')
    else:
        b=tar.extractfile(m).read()
        text=b.decode('latin1' if b'\0' in b[:8192] else 'utf8','replace')
        if b'\0' in b[:8192]: info.add('binary')
        if 'secret.key_header' in h:
            full=re.search(r'-----BEGIN ([A-Z0-9 ]{0,35}PRIVATE KEY)-----[A-Za-z0-9+/=\s]{64,32768}-----END \1-----',text.replace('\\n','\n'),re.I)
            info.add('PEM-body+footer' if full else 'PEM-unconfirmed')
        if 'private_net' in h and n in ('opt/minimind/requirements.txt','tmp/freeze'):
            for v in text.splitlines():
                if set(scan(v))=={'private_net'} and re.fullmatch(r'[\w.-]+==[\d.]+',v): info.add(v)
        for match in secret.finditer(text.lower()):
            v=match[0]
            if v.startswith('-----'): kind='key-header'
            elif v.startswith('eyj'): kind='JWT'
            elif v.startswith('://'): kind='URL-login'
            elif (z:=re.search(r'(hf_|sk-|gh[pousr]_|github_pat_|glpat-|dckr_pat_|xox[baprs]-)[a-z0-9_-]{20,}',v)): kind=z[1]+'***'
            elif 'secret.assignment' in focus:
                kind='assignment-masked'
            else: continue
            line=text.count('\n',0,match.start())+1
            info.add(f'{kind}@{line}({len(v)} chars)')
            if len(info)>14: break
        for k,pat in [('email',r'[\w.+-]{1,64}@[\w.-]{1,120}\.[a-zA-Z]{2,24}'),('phone',r'(?<!\d)(?:1[3-9]\d[ -]?\d{4}[ -]?\d{4}|[2-9]\d{2}[ .-]?[2-9]\d{2}[ .-]?\d{4})(?!\d)'),('id_number',r'\d{3}-\d\d-\d{4}|\d{6}(?:19|20)\d{9}[\dxX]')]:
            if k in focus and (v:=re.search(pat,text)):
                masked='***@***' if k=='email' else '***'+v[0][-2:]
                info.add(k+'='+masked+'@'+str(text.count('\n',0,v.start())+1))
    lines.append((min((priority.index(k) for k in focus if k in priority),default=9),loc+' '+' '.join(focus+sorted(info))))
for r,t in zip(pins,tags):
    lines=[]
    with open(r+'.index','w') as listing: inspect(r,t)
    assert not gaps and images[r]['id']=='sha256:'+pins[r]
    assert all(p in seen for p in idx if p[0]==r)
    assert set(counts)<={'gpu.project'} and (r!='gpu' or counts['gpu.project']=={'private_net':2})
    Path(r+'.txt').write_text(''.join(v+'\n' for k,v in sorted(lines)))
    print(r,'review rows',len(lines))
assert seen==set(idx) and seen
print('=== Private review ===')
for r in ('gpu','agent'):
    for line in Path(r+'.txt').read_text().splitlines():
        if any(q in line for q in ('key_header','jwt_like','assigned_prefix','sensitive_path','id_number','==','URL-login')): print(line)
PY
cd "$REVIEW_DIR"
sha256sum *.txt *.index > SHA256SUMS
sha256sum --strict -c SHA256SUMS
echo "STEP 117a4 REVIEW | HOLD | no push | $PWD"
