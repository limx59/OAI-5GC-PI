#!/usr/bin/env bash
set -euo pipefail
umask 077
ulimit -c 0
unset DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH
export LC_ALL=C.UTF-8 DOCKER_HOST=unix:///var/run/docker.sock
export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 TOKENIZERS_PARALLELISM=false
py="$HOME/.venv-minimind-vllm/bin/python"
[[ -x "$py" && -d "$HOME/minimind-runs" && ! -L "$HOME/minimind-runs" ]]
j=$(mktemp -d "$HOME/minimind-runs/privacy117a2_XXXXXXXX")
cd "$j"
echo "Local audit $j"
trap 'echo "$?" > exit.code' EXIT
rc=0
"$py" -IBu - "$@" 2>/dev/null <<'PY117' | tee audit.log || rc=$?
import sys,os,re,json,hashlib,tarfile,tempfile,subprocess,shutil,time,math,unicodedata,socket
from pathlib import Path
from collections import Counter,defaultdict
home=Path.home()
runs=home/'minimind-runs'
repo='limx59/oai-ai-ran-minimind:'
tags=sys.argv[1:] or ['agent-full1280','full1280-gpu-nvidia-cu132']
pins={'agent':'fa73ff27139aa96eabb9dde9a6a42d1344de880b6641a8850f15580e696f53f9',
'gpu':'381c23b79b73821014c8ab06b15837edef71421b40191f223468a8401671fc6e'}
mf='91de0a21c57d15a342c1b9c9127737fb7ec555ea8c832f9ae6fd519f1c82cff5'
model='chat_template.jinja config.json generation_config.json model.safetensors special_tokens_map.json tokenizer.json tokenizer_config.json'.split()
app={'agent':{'app/agent.py':'39899457520f884044e6a01181e74c739d7fab32a8552a9bc2ec5002170193c1',
'etc/minimind/prompt.json':'ee6d0c42bec2a178215f425cfbf4b51026b154864ed3c03fc5ad0e30cb457f2a'},
'gpu':{'opt/minimind/serve.py':'142e88c8dcc0fc12a3faa5ff9ff9f4c1f9ea1b419e2afdb87fe5c6b56997de2c',
'model/SHA256SUMS':mf,'model/model.safetensors':'919751082a953870732928c1614d5313dd79c26c65febe9c4b15b6f69b3c37f2'}}
allowed=set(app['agent'])|set(app['gpu'])|{'model/'+n for n in model}|{'opt/minimind/requirements.txt','tmp/freeze'}
M=1<<20
start=time.time()
counts=defaultdict(Counter)
where=defaultdict(list)
gaps=[]
images={}
data={}
def sha(b): return hashlib.sha256(b).hexdigest()
def note(scope,flags,pos):
    flags=set(flags)
    if 'mask_hint' in flags and len(flags)>1: flags.add('mixed_hint')
    for k in sorted(flags):
        counts[scope][k]+=1
        a=where[scope+'.'+k]
        if len(a)<8: a.append(pos)
def guard(scope,fn):
    try: fn()
    except Exception as e:
        gaps.append(scope+'.'+type(e).__name__)
        print('INCOMPLETE',gaps[-1])
markers=('limx59','thinkpadp16','p16v-wsl','t14p-wsl','raspberrypi','/minimind-runs/','oai-5gc-pi-review',socket.gethostname().lower())
secret=re.compile(r"""-----begin [a-z0-9 ]{0,35}private key-----|(?:gh[pousr]_|github_pat_|glpat-|dckr_pat_|hf_|sk-|xox[baprs]-)[a-z0-9_-]{20,}|(?:akia|asia)[a-z0-9]{16}\b|eyj[\w-]{12,}\.eyj[\w-]{12,}\.[\w-]{12,}|bearer\s+[a-z0-9_.+/=-]{16,}|(?:api[_ -]?key|password|passwd|secret|(?:access[_ -]?|auth[_ -]?)?token|密码|密钥)['" :=]{1,10}(?!os\.|getenv)[a-z0-9_+/!@.-]{8,}|://[^:/\s@]{1,80}:[^/\s@]{1,120}@""")
mask=re.compile(r'\[(?:redacted|masked|hidden|removed|phone|email|姓名|电话)\]|<redacted>|已脱敏|(?:password|token|secret|密码)[ :=]{1,6}\*{3,}|\d{2,4}[*x]{3,}\d{2,4}|\*{2,40}[\w.-]{0,64}@')
def scan(s,deep=True):
    s=s.lower().replace(repo[:-1],'').replace('limx59%2foai-ai-ran-minimind','')
    if any(x and x in s for x in markers): yield 'local_id'
    if any(x in s for x in ('-----','gh','pat','hf_','sk-','xox','akia','asia','eyj','bearer','key','password','passwd','secret','token','密码','密钥','://')) and secret.search(s): yield 'secret'
    if not deep: return
    if '@' in s and re.search(r'(?<![a-z0-9._%+*-])[a-z0-9._%+-]{1,64}@[a-z0-9.-]{1,120}\.[a-z]{2,24}\b',s): yield 'email'
    if ('/home/' in s or '/users/' in s or '\\users\\' in s) and re.search(r'/(?:home|users)/[^/\s]{1,80}/|\\users\\[^\\\s]{1,80}\\',s): yield 'user_path'
    if any(x in s for x in ('10.','192.','172.','://','.local','.corp','.internal','.lan')) and re.search(r'(?<![\d.])(?:10\.\d{1,3}|192\.168|172\.(?:1[6-9]|2\d|3[01]))(?:\.\d{1,3}){2}(?![\d.])|\.(?:local|corp|internal|lan)\b|://\[f[cd]..:',s): yield 'private_net'
    if any(x in s for x in ('*','[','xxx','脱敏','<redacted')) and mask.search(s): yield 'mask_hint'
    if re.search(r'[0-9]{3}[ .)-]?[0-9]{2}',s):
        if re.search(r'(?<![a-z0-9])(?:(?:\+?86[ -]?)?1[3-9]\d[ -]?\d{4}[ -]?\d{4}|(?:\+?1[ .-]?)?\(?[2-9]\d{2}\)?[ .-]?[2-9]\d{2}[ .-]?\d{4})(?![a-z0-9])',s): yield 'phone'
        if re.search(r'(?<![a-z0-9])(?:\d{3}-\d\d-\d{4}|\d{6}(?:19|20)\d\d[01]\d[0-3]\d{4}[\dx])(?![a-z0-9])',s): yield 'id_number'
    if any(k in s for k in ('姓名','住址','身份证','收件人','地址','full','street')) and re.search(r'(?:姓名|住址|身份证号|收件人|家庭地址|full.name|street.address)[\s:=：]{1,5}\S',s): yield 'identity_field'
risk=re.compile(r'(?i)(^|/)(\.ssh|\.kube|\.docker|\.git|\.aws|\.gnupg|\.env[^/]*|\.netrc|\.npmrc|\.git-credentials|\.pypirc|id_rsa|id_ed25519|kubeconfig|credentials[^/]*|[^/]*\.(key|p12|pfx|jsonl|kdbx|sqlite|db|log|pth)|\.[a-z]+_history|run/secrets)(/|$)')
def norm(x): return unicodedata.normalize('NFKC',str(x))
def weight(f,size,st,flags):
    b=f.read(8)
    n=int.from_bytes(b,'little')
    assert 0<n<=8*M
    h=f.read(n)
    obj=json.loads(h)
    flags.update(scan(norm(obj)))
    if obj.pop('__metadata__',{}) not in ({},{'format':'pt'}): flags.add('extra_metadata')
    p=0
    for k,v in sorted(obj.items(),key=lambda kv:kv[1]['data_offsets']):
        a,z=v['data_offsets']
        assert a==p and v['dtype']=='F32' and z-a==4*math.prod(v['shape'])
        if not re.fullmatch(r'(model\.[a-z0-9_.]+|lm_head)\.weight',k): flags.add('tensor_name')
        p=z
    assert obj and p+8+n==size
    st['fp32_tensors']=len(obj)
    d=hashlib.sha256(b+h)
    for b in iter(lambda:f.read(4*M),b''): d.update(b)
    return d.hexdigest()
def layer(f,r,i,st,known):
    print(r,'layer',i)
    with tarfile.open(fileobj=f,mode='r:*',stream=True) as tar:
        for j,m in enumerate(tar,1):
            name=m.name.removeprefix('./').rstrip('/')
            assert not name.startswith('/') and '..' not in name.split('/')
            own=name in allowed or name.startswith(('app/','model/','opt/minimind/','etc/minimind/'))
            scope=r+('.project' if own else '.other')
            flags=set(scan(norm([name,m.linkname,m.uname,m.gname,m.pax_headers])))
            if risk.search(name.replace('.wh.','')) or risk.search(m.linkname): flags.add('sensitive_path')
            if '/.wh.' in '/'+name: st['whiteouts']+=1
            if not m.isdir() and name.startswith(('home/','root/.config/')): flags.add('home_file')
            if own and not m.isdir() and (name not in allowed or not m.isfile()): flags.add('unexpected_file')
            if m.isfile():
                st['files']+=1
                st['bytes']+=m.size
                group=name.split('/')[0]
                st['dirs'][group if group in ('app','etc','usr','model','opt','tmp','home','root','var','lib') else 'other']+=1
                with tar.extractfile(m) as s:
                    if name in allowed:
                        if name=='model/model.safetensors':
                            h=weight(s,m.size,st,flags)
                            b=b''
                        else:
                            assert m.size<32*M
                            b=s.read()
                            h=sha(b)
                            flags.update(scan(b.decode('utf8','replace')))
                            if name.endswith('.json'): flags.update(scan(norm(json.loads(b))))
                        if name in known: flags.add('duplicate_project_file')
                        known[name]=(h,b)
                        st['project'].append([i,name,m.size,oct(m.mode),h])
                    else:
                        if name.endswith(('.zip','.whl','.tar','.gz','.xz','.bz2','.zst','.jar','.7z')): st['nested']+=1
                        carry=b''
                        while b:=s.read(M):
                            binary=b'\0' in b[:8192]
                            if binary: st['binary_chunks']+=1
                            flags.update(scan((carry+b).decode('latin1' if binary else 'utf8','replace'),not binary))
                            carry=b[-512:]
            note(scope,flags,[i,j])
def inspect(r,tag):
    assert re.fullmatch('[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}',tag)
    def local():
        return subprocess.check_output(['docker','image','inspect','-f','{{.Id}}',repo+tag],timeout=60).decode().strip()
    dg=local()
    assert re.fullmatch('sha256:[0-9a-f]{64}',dg)
    st=images[r]=Counter(id=dg,dirs=Counter(),project=[])
    if dg[7:]!=pins[r]: note(r,{'new_image_vs_116j'},0)
    print(r,dg,'saving locally')
    if shutil.disk_usage('.').free<16*2**30:
        gaps.append(r+'.disk_space')
        return
    known={}
    with tempfile.TemporaryFile(dir='.') as f:
        subprocess.run(['docker','image','save',repo+tag],stdout=f,check=True,timeout=3600)
        f.seek(0)
        with tarfile.open(fileobj=f,mode='r:') as tar:
            table={}
            for m in tar:
                if m.isdir(): continue
                p=m.name.removeprefix('./')
                assert m.isfile() and p not in table
                table[p]=m
            seen=set()
            def obj(p):
                if p in seen: return
                m=table[p]
                assert m.size<=64*M
                b=tar.extractfile(m).read()
                if p.startswith('blobs/'): assert p=='blobs/sha256/'+sha(b)
                v=json.loads(b)
                seen.add(p)
                flags=set(scan(norm(v)))|set(scan(b.decode()))
                if isinstance(v,dict):
                    if 'predicateType' in v: st['proofs']+=1
                    if 'rootfs' in v:
                        st['history']+=len(v.get('history',[]))
                        for e in v.get('config',{}).get('Env') or []:
                            k,_,val=e.partition('=')
                            if val and re.search('API_KEY|SECRET|TOKEN$|PASSW|CREDENTIAL|PRIVATE_KEY|^AUTH$',k,re.I): flags.add('secret_env')
                note(r+'.metadata',flags,len(seen))
                return v
            def walk(x):
                assert re.fullmatch('sha256:[0-9a-f]{64}',x['digest'])
                p='blobs/'+x['digest'].replace(':','/')
                assert table[p].size==x['size']
                if p in seen: return
                typ=x.get('mediaType','')
                if 'tar' in typ or 'layer.v1' in typ:
                    with tar.extractfile(table[p]) as s:
                        assert hashlib.file_digest(s,'sha256').hexdigest()==x['digest'][7:]
                    st['layers']+=1
                    with tar.extractfile(table[p]) as s: layer(s,r,st['layers'],st,known)
                    seen.add(p)
                else:
                    v=obj(p)
                    if not isinstance(v,dict): return
                    if 'config' in v and 'layers' in v:
                        guard(r+'.config',lambda:walk(v['config']))
                    for y in v.get('manifests',[])+v.get('layers',[]):
                        guard(r+'.blob',lambda:walk(y))
            roots=obj('index.json')['manifests']
            if [x['digest'] for x in roots]!=[dg]: gaps.append(r+'.index')
            for x in roots: guard(r+'.root',lambda:walk(x))
            for p in ['manifest.json','repositories','oci-layout']:
                if p in table: obj(p)
            st['unread']=len(set(table)-seen)
            if st['unread'] or not all(st[k] for k in ['history','layers','proofs']): gaps.append(r+'.coverage')
    if local()!=dg: gaps.append(r+'.tag_changed')
    for n,h in app[r].items():
        if n not in known or known[n][0]!=h: note(r,{'changed_or_absent'},0)
    if r=='gpu' and 'model/SHA256SUMS' in known:
        rows=known['model/SHA256SUMS'][1].decode().splitlines()
        assert len(rows)==len(model) and all(known['model/'+n][0]+'  '+n in rows for n in model)
        req=known['opt/minimind/requirements.txt'][1]
        assert req==known['tmp/freeze'][1] and req
    if r=='agent' and 'etc/minimind/prompt.json' in known:
        assert set(json.loads(known['etc/minimind/prompt.json'][1]))=={'prefix','suffix'}
sources="""
pretrain 1270238 ../minimind/dataset/pretrain_t2t_mini.jsonl 6dd6716c84ab36897bdbfc7f88e04f4441c48c1ab7ecee88ce0b0e7d4685560c
sft 905718 ../minimind/dataset/sft_t2t_mini.jsonl abb1e76b2056e14728beb78db96b7b3c491a0bef1ed3e34a9b381b28f29fa518
tool52 2560 tool_sft_data_01_Hgc4M6KY/train.jsonl 1e8a3bff9606a07466437ed107ccff48195717b33ce4dc7964fbf85d1f746c63
full60 3072 tool_sft_full3072_wRT8k5Ny/full.jsonl -
multi64 640 multicall64_52eRxk1P/train.jsonl ac8cb331221d2e09f6c3e52b60fff18f4388dd07929144eb1e76f206f0b0b4e3
replay67 1280 tool_sft_replay1280_aALX4sCS/mix.jsonl -
math 17857 agent_split_01_6Ira12KJ/math-train.jsonl 19a93b5d4ee18f0b989abb900a69dd33b9d19fc521c5e46485a640ad613cab91
online90 1024 agent_mix90_rqWPtpTi/online.jsonl b14fdf06b585dcd863e88d7f22a7952bf6142ade7f4adea9ec7438fbe4e99263
aux90 768 agent_mix90_rqWPtpTi/aux.jsonl b3f271b8b589b444728efbb6b32adca65674e8e0c2880497e252fac743296f47
plan93 11893 agent_full93_38d11894032dfc1d/plan.jsonl b4aa281ef7eb94f00cdb8ea24d00d3ac3c1a483c4aca8628580f5087a76d74ee
tape76a 32 agent_eos76a_33Efj26D/tape.jsonl ef3f5e24da9dc8cf48d78a1c183e3175f42f34e405f387ffc3538f1186ac9576
rl87 128 agent_he87_dre9yoG3/rollouts.jsonl 07086e4f7ed72be7514c4b275eeb085ed50901605cd08cd0557be7841d006dbc
rl91 1024 agent_mix91_618d72a8da2ea8fb/rollouts.jsonl 13f6d20f5d9fa0de2abc8b00ea7a923dd46938d446bdef59f13c43dbee6fb2ab
rl93 11893 agent_full93_38d11894032dfc1d/rollouts.jsonl d9419f35d8bf191d1401a6da00572b53dd157e01c4b0b0ae39befe13139267c6
""".strip().splitlines()
def source(k,num,path,pin):
    print('Source',k)
    p=Path(os.path.abspath(runs/path))
    d=data[k]=dict(rows=0,verified=False,fields=Counter(),path=path)
    assert p.resolve()==p and p.is_file()
    if k=='aux90':
        from tokenizers import Tokenizer
        root=runs/'images116e_JG1fgpfk/model-image/payload'
        a=(root/'SHA256SUMS').read_bytes()
        b=(root/'tokenizer.json').read_bytes()
        assert sha(a)==mf and sha(b)+'  tokenizer.json' in a.decode().splitlines()
        tok=Tokenizer.from_str(b.decode())
    h=hashlib.sha256()
    with p.open('rb') as f:
        for i,b in enumerate(iter(lambda:f.readline(16*M),b''),1):
            assert len(b)<16*M
            h.update(b)
            if not b.strip(): continue
            x=json.loads(b)
            assert isinstance(x,dict)
            d['rows']+=1
            for field in 'text messages conversations tools parts draws trace turns prompt gold gt'.split():
                if field in x: d['fields'][field]+=1
            if k=='aux90':
                x=[{n:v for n,v in x.items() if n!='parts'}]+[tok.decode(c+o,skip_special_tokens=False) for c,o in x['parts']]
            note('data.'+k,scan(norm(x)),i)
            if i%200000==0: print(k,i,'/',num)
    if pin=='-':
        a=p.with_name('SHA256SUMS')
        assert a.resolve()==a and h.hexdigest()+'  '+p.name in a.read_text().splitlines()
    else: assert h.hexdigest()==pin
    assert d['rows']==int(num)
    d['verified']=True
if len(tags)!=2 or not __debug__: sys.exit(2)
for r,t in zip(pins,tags): guard(r,lambda:inspect(r,t))
for row in sources:
    key=row.split()[0]
    guard(key,lambda:source(*row.split()))
def verdict(prefix):
    if any(x.startswith(prefix) for x in gaps): return 'INCOMPLETE'
    return 'REVIEW' if any(x.startswith(prefix) for x in counts) else 'NO_PATTERN_HITS'
status=verdict('')
out=['# MiniMind 本地隐私审计',time.strftime('%Y-%m-%d %H:%M:%S %z')+'  '+status+' · HOLD',
'## 镜像历史层清单','数量按层累计，包含后来被覆盖的条目。只展示已知项目路径。']
for r,s in images.items():
    out+=['### '+r+' '+verdict(r)+' '+s['id'],str({k:v for k,v in s.items() if k not in ('project','dirs','id')}),str(dict(s['dirs'])),
          '|层|项目文件|字节|权限|','|---|---|---:|---|']
    for i,n,z,m,h in s['project']: out.append(f'|{i}|/{n}|{z}|{m}|')
out+=['## 本机数据源','按历史实验范围扫描，未证明每行参与训练。命中不等于数据被装入镜像。',
      '|来源|行数|行数与摘要核对|常见字段计数|','|---|---:|---|---|']
for k,d in data.items(): out.append('|{}|{}|{}|{}|'.format(k,d['rows'],d['verified'],dict(d['fields'])))
out+=['## 脱敏检查','mask_hint 仅表示存在掩码特征。其余为待核查项，可能误报。同一范围出现两种信号不能证明已脱敏。',
      '按镜像条目、元数据对象或数据行统计。JSON 仅保留每类前八个位置。']
for k,v in sorted(counts.items()): out.append('- '+k+' '+str(dict(v)))
out+=['## 检查缺口',str(gaps),'未展开嵌套归档。二进制仅筛查部分标记。未验证权重记忆、运行时挂载、外部数据库或仓库权限。无命中也需人工复核。']
Path('report.md').write_text('\n\n'.join(out).replace('|\n\n|','|\n|')+'\n')
Path('audit.json').write_text(json.dumps(dict(status=status,release=False,images=images,sources=data,counts=counts,locations=where,gaps=gaps),indent=2)+'\n')
print('=== Step 117a2 summary ===')
for r,s in images.items(): print(r,verdict(r),'layers',s['layers'],'files',s['files'],'proofs',s['proofs'],'tensors',s['fp32_tensors'])
print('Sources',sum(d['verified'] for d in data.values()),'/',len(sources))
for k,v in sorted(counts.items()): print(k,dict(v))
print('Gaps',gaps)
print('STEP 117a2',status,'| HOLD | 0 pushes | seconds',int(time.time()-start))
sys.exit(2 if gaps else 3 if counts else 0)
PY117
[[ -s report.md && -s audit.json ]] || { echo "INCOMPLETE | HOLD"; exit 2; }
sha256sum audit.json report.md audit.log > SHA256SUMS
sha256sum --strict -c SHA256SUMS
echo "Report $j/report.md"
exit "$rc"
