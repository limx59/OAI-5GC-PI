#!/usr/bin/env bash
set -euo pipefail
umask 077
ulimit -c 0
unset DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH
export DOCKER_HOST=unix:///var/run/docker.sock
j=$(mktemp -d "$HOME/minimind-runs/push117b_XXXXXXXX")
echo "Log $j/push.log"
trap 'echo "$?" > "$j/exit.code"' EXIT
exec 9>"$HOME/minimind-runs/.push117b.lock"
flock -n 9 || { echo "Already running"; exit 1; }
python3 -IBu - <<'PY' 2>&1 | tee "$j/push.log"
import base64,getpass,hashlib,http.client,json,subprocess as sp,sys,warnings
warnings.simplefilter("error",getpass.GetPassWarning)
sys.excepthook=lambda t,e,b: print("STOP",t.__name__,"line",b.tb_lineno)
src="limx59/oai-ai-ran-minimind:"
repo="limx59/minimind"
pins={
"agent-full1280":"sha256:fa73ff27139aa96eabb9dde9a6a42d1344de880b6641a8850f15580e696f53f9",
"full1280-gpu-nvidia-cu132":"sha256:381c23b79b73821014c8ab06b15837edef71421b40191f223468a8401671fc6e"}
def require(ok,msg):
    if not ok: sys.exit("STOP | "+msg)
def local(ref):
    return sp.check_output(["docker","image","ls","--no-trunc","-q",ref],text=True).strip()
for t,h in pins.items():
    require(local(src+t)==h,"source mismatch "+t)
    require(local(repo+":"+t) in ("",h),"local tag conflict "+t)
print("Step 116j IDs OK | target",repo)
pat=getpass.getpass("Docker Hub read PAT (hidden): ").strip()
require(bool(pat),"empty PAT")
def request(host,path,auth="",body=None,accept="application/json",missing=False):
    c=http.client.HTTPSConnection(host,timeout=30)
    headers={"Accept":accept,"Content-Type":"application/json"}
    if auth: headers["Authorization"]=auth
    try:
        c.request("POST" if body else "GET",path,json.dumps(body) if body else None,headers)
        r=c.getresponse()
        b=r.read()
        if missing and r.status==404: return None
        require(r.status==200,host+" HTTP "+str(r.status))
        return b
    finally: c.close()
hub="hub.docker.com"
path="/v2/namespaces/limx59/repositories/minimind"
def private():
    token=json.loads(request(hub,"/v2/auth/token",body=dict(identifier="limx59",secret=pat)))["access_token"]
    d=json.loads(request(hub,path,"Bearer "+token))
    require((d.get("namespace"),d.get("name"))==("limx59","minimind") and d.get("is_private") is True,"PRIVATE not confirmed")
    print("PRIVATE verified",repo)
def remote(t):
    auth="Basic "+base64.b64encode(("limx59:"+pat).encode()).decode()
    url="/token?service=registry.docker.io&scope=repository:"+repo+":pull"
    a=json.loads(request("auth.docker.io",url,auth))
    accept="application/vnd.oci.image.index.v1+json,application/vnd.docker.distribution.manifest.list.v2+json,application/vnd.oci.image.manifest.v1+json,application/vnd.docker.distribution.manifest.v2+json"
    b=request("registry-1.docker.io","/v2/"+repo+"/manifests/"+t,"Bearer "+(a.get("token") or a["access_token"]),accept=accept,missing=True)
    return None if b is None else "sha256:"+hashlib.sha256(b).hexdigest()
private()
for t,h in pins.items():
    require(remote(t) in (None,h),"remote conflict "+t)
for t,h in pins.items():
    dest=repo+":"+t
    digest=remote(t)
    if digest==h:
        print("Already present",dest)
        continue
    require(digest is None,"remote conflict "+t)
    require(local(dest) in ("",h),"local conflict "+t)
    sp.run(["docker","image","tag",h,dest],check=True)
    require(local(dest)==h,"wrong target "+t)
    private()
    print("Pushing",dest)
    sp.run(["docker","image","push",dest],check=True)
    require(remote(t)==h,"remote verification failed "+t)
    print("Verified",dest,h)
private()
for t,h in pins.items():
    require(remote(t)==h,"final mismatch "+t)
    print("Remote OK",t,h)
print("STEP 117b PASS | limx59/minimind | PRIVATE | 2/2")
PY
