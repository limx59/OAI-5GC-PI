import os,hashlib,shutil,subprocess,re
from pathlib import Path

FILES="chat_template.jinja config.json generation_config.json model.safetensors special_tokens_map.json tokenizer.json tokenizer_config.json".split()

def digest(p):
    with p.open("rb") as f:
        return hashlib.file_digest(f,"sha256").hexdigest()

def expected_sha(name):
    value=os.environ.get(name,"")
    if not re.fullmatch(r"[0-9a-f]{64}",value):
        raise ValueError("Invalid "+name)
    return value

def verify(root):
    manifest_sha=expected_sha("MODEL_MANIFEST_SHA256")
    weight_sha=expected_sha("MODEL_WEIGHT_SHA256")

    if root.is_symlink() or not root.is_dir():
        raise ValueError("Invalid model directory")

    mf=root/"SHA256SUMS"

    if mf.is_symlink() or not mf.is_file():
        raise ValueError("Invalid manifest")

    if digest(mf)!=manifest_sha:
        raise ValueError("Manifest mismatch")

    if {p.name for p in root.iterdir()}!=set(FILES+["SHA256SUMS"]):
        raise ValueError("Unexpected model contents")

    entries={}

    for line in mf.read_text().splitlines():
        match=re.fullmatch(r"([0-9a-f]{64})  ([A-Za-z0-9_.-]+)",line)
        if not match:
            raise ValueError("Invalid manifest entry")

        h,name=match.groups()

        if name not in FILES or name in entries:
            raise ValueError("Unexpected or duplicate manifest entry")

        entries[name]=h

    if set(entries)!=set(FILES):
        raise ValueError("Incomplete manifest")

    for name in FILES:
        p=root/name

        if p.is_symlink() or not p.is_file():
            raise ValueError("Invalid model file "+name)

        h=digest(p)

        if h!=entries[name]:
            raise ValueError("Checksum mismatch "+name)

        if name=="model.safetensors" and h!=weight_sha:
            raise ValueError("Weight checksum mismatch")

    print("MODEL_INTEGRITY_VERIFIED",flush=True)

if __name__=="__main__":
    hf="/model"
    verify(Path(hf))
    if len(os.environ["VLLM_API_KEY"])<32: raise ValueError("Invalid key")
    cli=shutil.which("vllm")
    os.environ["CC"]=shutil.which("gcc") or "gcc"
    flags=subprocess.check_output([cli,"serve","--help=all"],text=True)
    cmd=[cli,"serve",hf,"--served-model-name","minimind","--host","0.0.0.0",
         "--port","8000","--dtype","bfloat16","--enforce-eager",
         "--max-model-len","2048","--max-num-seqs","1","--max-num-batched-tokens","2048",
         "--gpu-memory-utilization","0.45","--generation-config","vllm"]
    for flag in ("--disable-prefix-caching","--no-enable-prefix-caching"):
        if flag in flags:
            cmd.append(flag)
            break
    if "--default-chat-template-kwargs" in flags:
        cmd.extend(["--default-chat-template-kwargs",'{"open_thinking":false}'])
    os.execv(cli,cmd)
