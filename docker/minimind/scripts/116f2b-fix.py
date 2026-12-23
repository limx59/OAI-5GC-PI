import hashlib,os,shutil,subprocess,tempfile
from pathlib import Path
os.chdir(Path.home()/"docker/minimind")
d,g,b,a=map(Path,["inference/Dockerfile.gpu","scripts/116f1-gpu-dockerfile.sh","scripts/116f2-build-gpu.sh","scripts/116f2a-retry.sh"])
def sha(s): return hashlib.sha256(s.encode()).hexdigest()
def get(p,h):
    assert p.is_file() and not p.is_symlink(),p
    s=p.read_text()
    assert sha(s)==h,("Preserved local file",p)
    return s
old=get(d,"1de004b3dd9ef6e9dab970067b0e789a88d29563fc390f0cbd4b71a24f7e573a")
gen=get(g,"1a399c8afcd41148b5b1e0ccc8d4f68b65b9854c4260984d34aa7c75354dd5d2")
build=get(b,"fc5d4b7f22cf8589a57f0e014ff175793c4cfe5be6537db074cbb12a704bd0af")
assert gen.count(old)==1 and old.count("USER 2000:0")==1
new=old.replace("USER 2000:0","RUN ls -ldn /model && chmod 0555 /model && ls -ldn /model /model/SHA256SUMS\nUSER 2000:0")
s=build[:build.index("if [[")]+build[build.index('runs="$HOME'):]
s=s.replace(sha(old),sha(new))
s=s[:s.index("read -rp")]+s[s.index('exit "$rc"'):]
assert sha(new) in s and "tmux" not in s
files={d:new,g:gen.replace(old,new),b:s}
if a.exists() and not a.is_symlink():
    if sha(a.read_text())=="9760e684578b520098133398179c1af59b489e0c9eacdba7fd8fa5fa5506772a":
        files[a]='#!/usr/bin/env bash\nexec bash "$HOME/docker/minimind/scripts/116f2-build-gpu.sh"\n'
r=Path(tempfile.mkdtemp(prefix="fix116f2b_",dir=Path.home()/"minimind-runs"))
print("Backup",r)
with tempfile.TemporaryDirectory(dir=".") as tmp:
    for p,text in files.items():
        shutil.copy2(p,r/p.name)
        q=Path(tmp)/p.name
        q.write_text(text)
        if p!=d:
            subprocess.run(["bash","-n",q],check=True)
            q.chmod(0o700)
    for p in files:
        os.replace(Path(tmp)/p.name,p)
        print(sha(p.read_text()),p)
print("STEP 116f2b PATCH PASS")
