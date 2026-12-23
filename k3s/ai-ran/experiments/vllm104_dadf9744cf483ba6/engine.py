import sys,os,json
if __name__=="__main__":
    out=os.fdopen(os.dup(1),"w",1)
    os.dup2(2,1)
    from vllm import LLM,SamplingParams
    llm=LLM(model=sys.argv[1],trust_remote_code=False,dtype="bfloat16",enforce_eager=True,
        gpu_memory_utilization=0.45,max_model_len=2048,max_num_seqs=1,
        max_num_batched_tokens=2048,enable_prefix_caching=False,generation_config="vllm")
    sp=SamplingParams(temperature=0,max_tokens=256,stop_token_ids=[2],detokenize=False)
    print("Engine ready | vLLM BF16 greedy")
    for line in sys.stdin:
        p=json.loads(line)
        assert len(p)+256<=2048
        o,=llm.generate([{"prompt_token_ids":p}],sp,use_tqdm=False)
        y,=o.outputs
        assert list(o.prompt_token_ids)==p and y.finish_reason in ("stop","length")
        print(json.dumps(list(y.token_ids)),file=out,flush=True)
