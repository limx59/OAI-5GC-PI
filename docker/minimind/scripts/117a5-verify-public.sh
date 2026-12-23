#!/usr/bin/env bash
set -euo pipefail
umask 077
unset DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH
export DOCKER_HOST=unix:///var/run/docker.sock
runs="$HOME/minimind-runs"
cd "$runs/privacy117a4_2ULDVxmm"
[[ $(cat exit.code) == 0 ]]
sha256sum --strict -c SHA256SUMS
j=$(mktemp -d "$runs/privacy117a5_XXXXXXXX")
echo "Report $j"
grep -hE 'secret\.(token_prefix|embedded_prefix)' agent.txt gpu.txt > "$j/prefixes.txt"
img=sha256:381c23b79b73821014c8ab06b15837edef71421b40191f223468a8401671fc6e
tag=limx59/oai-ai-ran-minimind:full1280-gpu-nvidia-cu132
[[ $(docker image inspect -f '{{.Id}}' "$tag") == "$img" ]]
cid=$(docker create --pull=never --network none --read-only --entrypoint /bin/false "$img")
trap 'echo "$?" > "$j/exit.code"; docker rm "$cid" >/dev/null' EXIT
cd "$j"
python3 -IBu - "$cid" <<'PY' | tee review.log
import hashlib,io,re,subprocess,sys,tarfile
from pathlib import Path
from collections import Counter
def get(name):
    path=name if name.startswith('/') else '/opt/venv/lib/python3.14/site-packages/'+name
    b=subprocess.check_output(['docker','cp',sys.argv[1]+':'+path,'-'])
    with tarfile.open(fileobj=io.BytesIO(b)) as tar:
        f,=tar.getmembers()
        assert f.isfile()
        return tar.extractfile(f).read()
def sha(v): return hashlib.sha256(v).hexdigest()
results={}
def exact(file,line,pat,digest):
    m=re.findall(pat,get(file).split(b'\n')[line-1])
    results[file]=len(m)==1 and sha(m[0])==digest
hf=rb'hf_[a-zA-Z0-9_-]{20,}'
exact('huggingface_hub/_oauth.py',446,hf,'6e0bba8b3137f23d73c8132bfeb1f8596f756f2d5a26180e1bfd29c51e295e86')
exact('transformers/testing_utils.py',225,hf,'5de261506c0ff857b7c1af7059f842fb0a36d1ca2e4895da542c5eb726f2c802')
exact('pyjwt-2.15.1.dist-info/METADATA',77,rb'eyJ[\w-]+\.[\w-]+\.[\w-]+','bf145d9380bbe05bdc1a72525796b224f8a8c93ae0e9e102eafbc255ac1af9e8')
results['libgio file']=sha(get('/usr/lib/x86_64-linux-gnu/libgio-2.0.so.0.8400.4'))=='ada55aa768da50c23a114736ac39dd8d8c62f77a5519747f99e8836e86a1fd35'
results['mpmath file']=sha(get('mpmath/function_docs.py'))=='8383cff27e882d798770bc80e74b312ba4e6a7f678fe944dfb00c4ad4f03d62e'
b=get('cryptography/hazmat/primitives/serialization/ssh.py')
results['OpenSSH marker']=b.split(b'\n')[79].strip()==b'_SK_START = b"-----BEGIN OPENSSH PRIVATE KEY-----"' and b.count(b'-----BEGIN OPENSSH PRIVATE KEY-----')==1
for name,ok in results.items(): print(name,'MATCH' if ok else 'REVIEW')
rows=Path('prefixes.txt').read_text().splitlines()
print('Extra prefix rows',len(rows),'index only',sum('index-only' in x for x in rows))
print('Sampled prefix types',dict(Counter(p for x in rows for p in set(re.findall(r'([a-z_-]+)\*\*\*@',x)))))
print('STEP 117a5',sum(results.values()),'/ 6 | HOLD | no push')
PY
sha256sum prefixes.txt review.log > SHA256SUMS
sha256sum --strict -c SHA256SUMS
