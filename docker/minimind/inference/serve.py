import os,hashlib,shutil,subprocess
from pathlib import Path
WEIGHT="919751082a953870732928c1614d5313dd79c26c65febe9c4b15b6f69b3c37f2"
FILES="chat_template.jinja config.json generation_config.json model.safetensors special_tokens_map.json tokenizer.json tokenizer_config.json".split()
def digest(p):
    with p.open("rb") as f:
        return hashlib.file_digest(f,"sha256").hexdigest()
def verify(root):
    mf=root/"SHA256SUMS"
    if digest(mf)!=os.environ["MODEL_MANIFEST_SHA256"]:
        raise ValueError("Manifest mismatch")
    if {p.name for p in root.iterdir()}!=set(FILES+["SHA256SUMS"]):
        raise ValueError("Unexpected model contents")
    for n in FILES:
        p=root/n
        if p.is_symlink() or not p.is_file(): raise ValueError(n)
        h=digest(p)
        if h+"  "+n not in mf.read_text().splitlines() or (n=="model.safetensors" and h!=WEIGHT):
            raise ValueError(n)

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
