import sys
import sqlite3
import re
import time
from pathlib import Path

root = Path.home() / "minimind"
run = Path(__file__).resolve().parent

sys.path.insert(0, str(root))

import torch
from transformers import AutoTokenizer
from model.model_minimind import MiniMindConfig, MiniMindForCausalLM

db = run / "knowledge.db"

conn = sqlite3.connect(
    db.as_uri() + "?mode=ro",
    uri=True
)

documents = conn.execute(
    "SELECT title,keywords,content,source FROM documents"
).fetchall()

conn.close()

print("=== RAG Knowledge Base ===")
print("Documents:", len(documents))
print("Database:", db)

def retrieve(question):

    q = question.lower()
    words = set(re.findall(r"[a-z0-9_]+", q))
    matches = []

    for title, keywords, content, source in documents:

        score = 0

        for key in keywords.lower().split():

            if key.isascii():
                matched = key in words
            else:
                matched = key in q

            if matched:
                score += len(key)

        if score > 0:
            matches.append((score, title, content, source))

    matches.sort(key=lambda item: item[0], reverse=True)

    if not matches:
        return None

    return matches[0]

print("=== Load MiniMind SFT ===")

device = "cuda:0"

assert torch.cuda.is_available()

print("GPU:", torch.cuda.get_device_name(0))

tokenizer = AutoTokenizer.from_pretrained(
    str(root / "model"),
    local_files_only=True
)

config = MiniMindConfig(
    hidden_size=768,
    num_hidden_layers=8,
    use_moe=False
)

model = MiniMindForCausalLM(config)

weights = torch.load(
    root / "out/sft_p16v_b4_01_768.pth",
    map_location="cpu",
    weights_only=True
)

model.load_state_dict(weights, strict=True)

del weights

model = model.half().eval().to(device)

print("Model Parameters:", sum(p.numel() for p in model.parameters()))

def generate(question, context=None):

    content = "请用一句话回答以下问题。\n" + question

    if context:
        content = (
            "请根据以下参考资料回答问题。\n"
            + context
            + "\n\n"
            + content
        )

    prompt = tokenizer.apply_chat_template(
        [{"role": "user", "content": content}],
        tokenize=False,
        add_generation_prompt=True,
        open_thinking=False
    )

    inputs = tokenizer(
        prompt,
        return_tensors="pt"
    ).to(device)

    length = inputs["input_ids"].shape[1]

    if length + 128 > 768:
        raise ValueError("Context exceeds experiment limit")

    torch.cuda.synchronize()

    start = time.perf_counter()

    with torch.inference_mode():

        output = model.generate(
            inputs=inputs["input_ids"],
            attention_mask=inputs["attention_mask"],
            max_new_tokens=128,
            do_sample=False,
            temperature=1.0,
            top_p=1.0,
            repetition_penalty=1.0,
            eos_token_id=tokenizer.eos_token_id,
            pad_token_id=tokenizer.pad_token_id
        )

    torch.cuda.synchronize()

    elapsed = time.perf_counter() - start

    tokens = output[0, length:]

    answer = tokenizer.decode(
        tokens,
        skip_special_tokens=True
    ).strip()

    print("Answer:", answer)
    print("Input Tokens:", length)
    print("Generated Tokens:", len(tokens))
    print("Seconds:", round(elapsed, 3))

questions = sys.argv[1:] or [
    "什么是5G移动通信技术？",
    "什么是Kubernetes？",
    "一个Pod可以包含多个容器吗？",
    "sft_b4_01训练任务的优化器更新了多少次？",
    "目前我的集群有几个Ready节点？"
]

torch.cuda.reset_peak_memory_stats()

for i, question in enumerate(questions, 1):

    print("\n" + "=" * 65)
    print("TEST", i)
    print("Question:", question)
    print("=" * 65)

    print("\n=== WITHOUT RAG ===")

    generate(question)

    print("\n=== KNOWLEDGE RETRIEVAL ===")

    result = retrieve(question)

    if result is None:
        print("NO MATCHING DOCUMENT")
        print("RAG Answer: 知识库中没有相关资料，无法确认。")
        continue

    score, title, context, source = result

    print("Document:", title)
    print("Source:", source)
    print("Score:", score)
    print("Context:", context)

    print("\n=== WITH RAG ===")

    generate(question, context)

print("\n" + "=" * 65)
print("Peak GPU Memory MiB:",
      round(torch.cuda.max_memory_allocated() / 1024**2, 2))

print("RAG EXPERIMENT FINISHED")
