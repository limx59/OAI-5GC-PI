#!/usr/bin/env bash
set -euo pipefail
umask 077
ulimit -c 0
unset DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH
export DOCKER_HOST=unix:///var/run/docker.sock LC_ALL=C.UTF-8
runs="$HOME/minimind-runs"
if (( $# == 0 )); then
  j=$(mktemp -d "$runs/privacy117a6_XXXXXXXX")
  echo "Report $j"
  nohup setsid -f bash "$0" "$j" </dev/null >"$j/run.log" 2>&1
  for n in {1..50}; do [[ -s "$j/pid" ]] && break; sleep .1; done
  [[ -s "$j/pid" ]] || { cat "$j/run.log"; exit 1; }
  tail --pid="$(cat "$j/pid")" -n +1 -f "$j/run.log"
  exit "$(cat "$j/exit.code")"
fi
[[ "$1" == "$runs"/privacy117a6_???????? && ! -L "$1" ]]
cd "$1"
trap 'echo "$?" > exit.code' EXIT
echo $$ > pid
for d in privacy117a4_2ULDVxmm privacy117a5_vA39yp9i; do
  (cd "$runs/$d" && test "$(cat exit.code)" = 0 && sha256sum --strict -c SHA256SUMS)
done
"$HOME/.venv-minimind-vllm/bin/python" -IBu - <<'PY' | tee review.log
import sys,hashlib
from pathlib import Path
sys.excepthook=lambda t,e,b: print("INCOMPLETE | HOLD",t.__name__,b.tb_lineno)
a=(Path.home()/"docker/minimind/scripts/117a2-privacy-audit.sh").read_bytes()
assert hashlib.sha256(a).hexdigest()=="58f6ff0fffe00ce03c49ab1a4b74d384d04328f4718183e521210f816b0a953b"
src=a.decode().split("<<'PY117'",1)[1].split("\n",1)[1].split("if len(tags)",1)[0]
hook="            flags=set(scan(norm([name"
assert src.count(hook)==1
exec(src.replace(hook,"            visit(r,i,j,m,name,tar)\n            if not own: continue\n"+hook))
old=runs/"privacy117a4_2ULDVxmm"
lines=(runs/"privacy117a5_vA39yp9i/prefixes.txt").read_text().splitlines()
urls=[x for r in pins for x in (old/(r+".txt")).read_text().splitlines() if "secret.url_auth" in x]
def ids(rows): return {" ".join(x.split()[:2]) for x in rows}
P,U=ids(lines),ids(urls)
big=ids(x for x in lines if "index-only" in x)
assert (len(P),len(big),len(U))==(102,22,26)
where4={" ".join(x.split()[:2]):re.split(r" \d+B ",x,1)[0] for x in lines+urls}
rx=re.compile(rb"(hf_|sk-|gh[pousr]_|github_pat_|glpat-|dckr_pat_|xox[baprs]-)[a-z0-9_-]{20,200}")
url=re.compile(rb"://[^:/\s@]{1,80}:[^/\s@]{1,120}@")
base=home/".venv-minimind-vllm/lib/python3.14/site-packages"
seen=set()
stats=Counter()
totals=Counter()
miss=[]
def scanpart(b,lo,hi,out):
    if b"://" in b:
        for z in url.finditer(b,lo):
            if z.start()<hi: out["URL"]+=1
    for z in rx.finditer(b.lower(),lo):
        i=z.start()
        if i>=hi: break
        v=b[i:z.end()]
        left=b[max(0,i-40):i]
        k="standalone"
        if left[-1:].isalnum() or left.endswith(b"_"): k="embedded"
        elif v.isupper(): k="upper"
        elif re.search(rb"[:=]\s*[\"']?\s*$",left): k="assigned"
        out[z[1].decode()+"/"+k]+=1
def visit(r,i,j,m,name,tar):
    loc=f"{r} L{i}:{j}"
    if loc not in P|U: return
    assert loc not in seen
    seen.add(loc)
    counts1=Counter()
    meta=norm([name,m.linkname,m.uname,m.gname,m.pax_headers]).encode()
    scanpart(meta,0,len(meta),counts1)
    state="no-ref"
    if loc in big: assert m.isfile() and m.size>16*M
    if m.isfile():
        h=hashlib.sha256()
        with tar.extractfile(m) as f:
            buf=b""
            lo=0
            while chunk:=f.read(4*M):
                h.update(chunk)
                buf+=chunk
                hi=max(lo,len(buf)-256)
                scanpart(buf,lo,hi,counts1)
                lo=min(40,hi)
                buf=buf[hi-lo:]
            scanpart(buf,lo,len(buf),counts1)
        root="opt/venv/lib/python3.14/site-packages/"
        if name.startswith(root):
            p=base/name[len(root):]
            if p.is_file() and p.resolve().is_relative_to(base.resolve()):
                with p.open("rb") as f:
                    state="same-venv" if hashlib.file_digest(f,"sha256").digest()==h.digest() else "different"
    if (loc in P and not set(counts1)-{"URL"}) or (loc in U and "URL" not in counts1): miss.append(loc)
    label="large" if m.size>16*M else "small"
    stats[state]+=1
    totals.update(counts1)
    print(where4[loc],label,state,dict(counts1),file=report,flush=True)
    if state!="same-venv" or loc in miss or any(k.endswith(("/assigned","/standalone")) for k in counts1):
        print(loc,label,state,dict(counts1))
    if len(seen)%10==0: print("Progress",len(seen),"/",len(P|U))
with open("details.txt","w") as report:
    for r,t in zip(pins,tags):
        assert subprocess.check_output(["docker","image","inspect","-f","{{.Id}}",repo+t]).decode().strip()=="sha256:"+pins[r]
        inspect(r,t)
        assert not gaps and images[r]["id"]=="sha256:"+pins[r]
print("Files",dict(stats),"prefix",len(P&seen),"large",len(big&seen),"URL",len(U&seen))
print("Patterns",dict(totals))
print("Missing",sorted((P|U)-seen),"Unreproduced",miss)
assert seen==P|U
print("STEP 117a6 REVIEW | HOLD | no push")
PY
sha256sum details.txt review.log > SHA256SUMS
sha256sum --strict -c SHA256SUMS
