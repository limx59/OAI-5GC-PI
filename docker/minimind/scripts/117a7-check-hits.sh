#!/usr/bin/env bash
set -euo pipefail
umask 077
ulimit -c 0
unset DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH
export DOCKER_HOST=unix:///var/run/docker.sock
cd "$HOME/minimind-runs/privacy117a6_jkYHHW0a"
test "$(cat exit.code)" = 0
sha256sum --strict -c SHA256SUMS
j=$(mktemp -d "$HOME/minimind-runs/privacy117a7_XXXXXXXX")
echo "Report $j"
export TMPDIR="$j"
g=""
a=""
cleanup() {
  rc=$?
  for c in "$g" "$a"; do
    if [[ $c =~ ^[0-9a-f]{64}$ ]]; then docker rm "$c" >/dev/null || rc=1; fi
  done
  echo "$rc" > "$j/exit.code"
  exit "$rc"
}
trap cleanup EXIT
create_readonly() {
  docker create --pull=never --network none --read-only --entrypoint /bin/false "$1"
}
g=$(create_readonly sha256:381c23b79b73821014c8ab06b15837edef71421b40191f223468a8401671fc6e)
a=$(create_readonly sha256:fa73ff27139aa96eabb9dde9a6a42d1344de880b6641a8850f15580e696f53f9)
python3 -IBu - "$g" "$a" <<'PY' | tee "$j/review.log"
import ast,base64,csv,hashlib,json,mmap,re,subprocess,sys,tarfile,tempfile
from pathlib import Path
from collections import Counter
ids=dict(zip(("gpu","agent"),sys.argv[1:]))
root="/opt/venv/lib/python3.14/site-packages/"
rx=re.compile(rb"(hf_|sk-|gh[pousr]_|github_pat_|glpat-|dckr_pat_|xox[baprs]-)[a-z0-9_-]{20,200}",re.I)
url=re.compile(rb"://([^:/\s@]{1,80}):([^/\s@]{1,120})@")
def read_image(path,check=False):
    assert path.startswith(("/usr/",root)) and ".." not in path.split("/")
    with tempfile.TemporaryFile() as f:
        subprocess.run(["docker","cp",ids[role]+":"+path,"-"],stdout=f,stderr=subprocess.DEVNULL,check=True)
        f.seek(0)
        with tarfile.open(fileobj=f,mode="r:") as tar:
            m,=tar.getmembers()
            assert m.isfile()
            if check:
                h=hashlib.file_digest(tar.extractfile(m),"sha256")
                return "sha256="+base64.urlsafe_b64encode(h.digest()).decode().rstrip("=")
            with mmap.mmap(f.fileno(),0,access=mmap.ACCESS_READ) as b:
                scan(b,m.offset_data,m.offset_data+m.size,path)
def scan(b,start,end,path):
    for z in url.finditer(b,start,end):
        k="URL-check"
        if z[1].lower() in (b"user",b"username",b"foo") and z[2].lower() in (b"pass",b"password",b"bar"): k="URL-example-like"
        if any(q in z[0] for q in (b"{",b"%s",b"<")): k="URL-template-like"
        out[k]+=1
    for z in rx.finditer(b,start,end):
        i=z.start()
        left=b[max(start,i-40):i]
        low=left[-1:].isalnum() or left.endswith(b"_") or z[0].isupper()
        if low and state!="different": continue
        k="unresolved"
        if path.endswith(".dist-info/RECORD"):
            a=max(start,b.rfind(b"\n",start,i)+1)
            name,digest,size=next(csv.reader([b[a:z.end()+100].splitlines()[0].decode()]))
            if re.fullmatch(r"sha256=[\w-]{43}",digest,re.ASCII) and b[a:z.end()].endswith(b","+digest.encode()):
                k="digest-match" if read_image(root+name,True)==digest else "digest-mismatch"
        elif re.fullmatch(rb"hf_[a-z][a-z0-9_]*_[a-z0-9_]+",z[0]):
            k="identifier-like"
        if low: extra[k]+=1
        else: out[f"{z[1].lower().decode()} {k}/{len(z[0])}"]+=1
n=focus=links=0
gaps=[]
rows=Path("details.txt").read_text().splitlines()
for row in sorted(rows,key=lambda x:not x.startswith("gpu L9:24823 ")):
    role,pos,rest=row.split(" ",2)
    path,sep,tail=rest.partition(" small ")
    if not sep: path,sep,tail=rest.partition(" large ")
    state,counts=tail.split(" ",1)
    c=ast.literal_eval(counts)
    need=sum(v for k,v in c.items() if k.endswith(("/assigned","/standalone")))
    if not (need or c.get("URL") or state=="different"): continue
    n+=1
    out,extra=Counter(),Counter()
    try:
        path=json.loads(path)
        read_image(path)
        got=sum(v for k,v in out.items() if not k.startswith("URL"))
        assert got==need and sum(out.values())==need+c.get("URL",0)
        if state=="different": assert sum(extra.values())+sum(out.values())==sum(c.values())
        focus+=got
        links+=sum(out.values())-got
        kind="RECORD" if path.endswith(".dist-info/RECORD") else "code" if path.endswith(".py") else "other"
        short=Path(path).name
        if re.fullmatch(r"[a-zA-Z_]{1,24}\.py",short): kind=short
        print(role,pos,kind,state,dict(out),dict(extra) if extra else "")
    except Exception as e:
        gaps.append(pos)
        print(role,pos,"REVIEW",type(e).__name__,dict(out))
print("Selected",n,"/46 | focus",focus,"/28 | URL",links,"/68 | gaps",gaps)
if gaps or (n,focus,links)!=(46,28,68): print("INCOMPLETE | HOLD")
print("STEP 117a7 REVIEW | HOLD | no push")
PY
cd "$j"
sha256sum review.log > SHA256SUMS
sha256sum --strict -c SHA256SUMS
if grep -q "^INCOMPLETE" review.log; then exit 2; fi
