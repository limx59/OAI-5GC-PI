# AI-RAN — MiniMind Training Platform

**Training status · December 16, 2026**

Pretraining, both SFT rounds and DPO passed. GRPO started on December 16.

- [Part I — Platform and Installation](#1-overview)
- [Part II — Pretraining](#10-pretraining-dataset)
- [Part III — Training Scripts and Verification](#24-training-workflow)
- [Part IV — Supervised Fine-Tuning](#26-supervised-fine-tuning)
- [Part V — Direct Preference Optimization](#28-direct-preference-optimization)
- [Part VI — Monitoring, Recovery and Results](#30-monitoring-and-recovery)
- [Part VII — RLAIF and GRPO](#32-rlaif-data-and-reward-model)

---

**Part I — Platform and Installation**

## 1. Overview

This guide covers installation, pretraining, two rounds of supervised fine-tuning and direct preference optimization on the ThinkPad P16v. For a fresh run with the scripts, start with Section 24.2. Sections 1–23 document the original setup and pretraining procedure.

The objective is to establish a lightweight Large Language Model (LLM)
training environment for future AI-RAN research, model experimentation,
inference and integration with the existing OAI and K3s infrastructure.

The initial deployment uses a single NVIDIA GPU under WSL2.

| Item | Description |
|---|---|
| Deployment date | 2026-12-14 |
| Project | MiniMind |
| Training node | p16v-wsl |
| Management node | Raspberry Pi 5 |
| Model architecture | MiniMind Dense |
| Model parameters | 63.91M |
| Training method | Pretraining from scratch, two SFT rounds and DPO |
| Training precision | BF16 |
| Deployment mode | Native WSL2 |
| Training status | Pretraining, both SFT rounds and DPO passed. GRPO started on December 16. |

Upstream project

https://github.com/jingyaogong/minimind

---

## 2. System Architecture

### 2.1 Physical and Logical Architecture

```mermaid
flowchart TD
    subgraph Management["Management Layer"]
        RPI["Raspberry Pi 5 · example-host-1.example"]
        SSH["SSH Terminal"]
        RPI --> SSH
    end

    subgraph Network["Network Layer"]
        WG["WireGuard VPN"]
    end

    subgraph Compute["ThinkPad P16v"]
        WIN["Windows Host"]
        WSL["Ubuntu 26.04 WSL2 · example-host-2.example"]
        TMUX["tmux session mm-b4-01"]
        ENV["Python 3.11 Virtual Environment"]
        TORCH["PyTorch 2.6.0 CUDA 12.6"]
        MODEL["MiniMind 63.91M"]
        GPU["NVIDIA RTX 2000 Ada 8GB"]

        WIN --> WSL
        WSL --> TMUX
        TMUX --> ENV
        ENV --> TORCH
        TORCH --> MODEL
        MODEL --> GPU
    end

    subgraph Storage["Training Storage"]
        DATA["Pretraining Dataset"]
        CKPT["Training Checkpoints"]
        WEIGHT["Model Weights"]
        LOG["Training and GPU Logs"]
    end

    SSH --> WG
    WG --> WSL
    DATA --> MODEL
    MODEL --> CKPT
    MODEL --> WEIGHT
    MODEL --> LOG
```

### 2.2 Deployment Design

The Raspberry Pi acts as the remote management terminal.

The ThinkPad P16v provides GPU computing resources through WSL2.
Training runs directly inside the Linux environment using PyTorch
and CUDA.

The P16v is also a member of the existing K3s cluster. The current
MiniMind training process runs independently of Kubernetes scheduling.

| Component | Responsibility |
|---|---|
| Raspberry Pi 5 | Remote management and monitoring |
| WireGuard | Private network connectivity |
| Windows | Physical GPU and NVIDIA driver |
| WSL2 | Linux computing environment |
| uv | Python environment management |
| PyTorch | Deep learning framework |
| CUDA | GPU acceleration |
| MiniMind | Language model training |
| tmux | Persistent terminal session |
| NVIDIA-SMI | GPU monitoring |

---

## 3. Hardware and Software Environment

### 3.1 Hardware Configuration

| Component | Specification |
|---|---|
| Computer | ThinkPad P16v |
| Logical CPU cores | 20 |
| System memory | 31 GiB |
| Swap | 8 GiB |
| WSL disk capacity | 251 GB |
| Initial available disk | 234 GB |
| GPU | NVIDIA RTX 2000 Ada Generation Laptop GPU |
| GPU memory | 8188 MiB |
| GPU compute capability | 8.9 |
| GPU power limit | 35 W |
| BF16 support | Yes |

### 3.2 Software Configuration

| Software | Version |
|---|---|
| Operating system | Ubuntu 26.04.1 LTS |
| WSL kernel | 6.18.33.2-microsoft-standard-WSL2 |
| NVIDIA driver | 596.58 |
| NVIDIA-SMI | 595.78 |
| Driver CUDA capability | 13.2 |
| PyTorch CUDA runtime | 12.6 |
| System Python | 3.14.4 |
| Training Python | 3.11.18 |
| uv | 0.13.13 |
| PyTorch | 2.6.0+cu126 |
| NumPy | 1.26.4 |
| Transformers | 4.57.6 |
| Datasets | 3.6.0 |
| PyArrow | 20.0.0 |
| Jinja2 | 3.1.6 |

---

## 4. Remote Access and Environment Inspection

Connect to the GPU computing node from the Raspberry Pi.

```bash
ssh developer@example-host-2.example
```

Check the operating system, CPU, memory and disk resources.

```bash
hostname
uname -r
cat /etc/os-release
nproc
free -h
df -h "$HOME"
```

Check GPU availability.

```bash
/usr/lib/wsl/lib/nvidia-smi
```

Check Python and uv.

```bash
python3 --version
"$HOME/.local/bin/uv" --version
```

The initial inspection confirmed that GPU acceleration was available
inside WSL2.

---

## 5. MiniMind Source Code

The MiniMind repository was already available on the P16v node before
the training environment was configured.

### 5.1 Repository Information

| Item | Value |
|---|---|
| Repository | jingyaogong/minimind |
| Local directory | ~/minimind |
| Git revision | 96de892 |
| Commit | Merge pull request #960 |
| Change | fix/warmup-one-based-steps |

Verify the existing repository.

```bash
git -C "$HOME/minimind" log -1 --oneline
```

Expected output.

```text
96de892 Merge pull request #960 from kustcl/fix/warmup-one-based-steps
```

For a new installation, the same revision can be obtained using
the following commands.

```bash
cd "$HOME"

git clone https://github.com/jingyaogong/minimind.git

cd minimind

git checkout --detach 96de892
```

### 5.2 Working Directories

| Directory | Purpose |
|---|---|
| ~/minimind | MiniMind source code |
| ~/minimind/model | Model definition and tokenizer |
| ~/minimind/trainer | Training scripts |
| ~/minimind/dataset | Training datasets |
| ~/minimind/out | Model weights |
| ~/minimind/checkpoints | Training checkpoints |
| ~/minimind-runs | Experiment results |
| ~/minimind-runs/logs | Installation logs |
| ~/.venv-minimind-train | Training environment |
| ~/.venv-minimind-vllm | Separate inference environment |

---

## 6. Python Training Environment

A dedicated Python virtual environment was created to isolate
the training dependencies from the existing vLLM environment.

### 6.1 Create the Virtual Environment

```bash
export PATH="$HOME/.local/bin:$PATH"

venv="$HOME/.venv-minimind-train"

uv venv --no-project --python 3.11 "$venv"

printf "p16v-train-v1\n" > "$venv/.p16v-train"

"$venv/bin/python" --version

cat "$venv/pyvenv.cfg"
```

Validation result.

```text
Python 3.11.18
Virtual environment creation: PASS
```

### 6.2 Create the Experiment Directory

```bash
mkdir -p "$HOME/minimind-runs/logs"
```

---

## 7. PyTorch and CUDA Installation

### 7.1 Install PyTorch

The CUDA 12.6 build of PyTorch was selected for this experiment.

```bash
export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH"

py="$HOME/.venv-minimind-train/bin/python"

log="$HOME/minimind-runs/logs/pytorch-install.log"

uv pip install \
  --python "$py" \
  --torch-backend=cu126 \
  "torch==2.6.0+cu126" \
  "numpy==1.26.4" \
  2>&1 | tee -a "$log"
```

### 7.2 Validate Dependencies

```bash
uv pip check --python "$py"
```

Validation result.

```text
Installed packages: 24
All installed packages are compatible
```

### 7.3 GPU Forward and Backward Propagation Test

A matrix multiplication test was performed to validate CUDA
availability, BF16 precision and gradient computation.

```python
import torch
import numpy as np

print("PyTorch:", torch.__version__)
print("NumPy:", np.__version__)
print("CUDA Runtime:", torch.version.cuda)
print("CUDA Available:", torch.cuda.is_available())

assert torch.cuda.is_available()

print("GPU:", torch.cuda.get_device_name(0))
print("GPU Count:", torch.cuda.device_count())
print("Compute Capability:", torch.cuda.get_device_capability(0))
print("BF16 Supported:", torch.cuda.is_bf16_supported())

dtype = (
    torch.bfloat16
    if torch.cuda.is_bf16_supported()
    else torch.float16
)

x = torch.randn(
    1024,
    1024,
    device="cuda",
    requires_grad=True
)

with torch.autocast(device_type="cuda", dtype=dtype):
    y = x @ x.T / 32

loss = y.float().square().mean()

loss.backward()

torch.cuda.synchronize()

assert torch.isfinite(loss)
assert torch.isfinite(x.grad).all()

print("Loss:", loss.item())
print("CUDA TRAINING TEST: PASS")
```

### 7.4 Validation Results

| Test | Result |
|---|---|
| CUDA availability | PASS |
| GPU detection | PASS |
| BF16 support | PASS |
| Forward propagation | PASS |
| Backward propagation | PASS |
| GPU memory allocated | 26.25 MiB |
| Test loss | 2.004571 |

---

## 8. MiniMind Dependencies

### 8.1 Install Training Dependencies

```bash
export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH"

cd "$HOME/minimind"

py="$HOME/.venv-minimind-train/bin/python"

log="$HOME/minimind-runs/logs/minimind-dependencies.log"

uv pip install \
  --python "$py" \
  "numpy==1.26.4" \
  "transformers==4.57.6" \
  "datasets==3.6.0" \
  "pyarrow==20.0.0" \
  "jinja2==3.1.6" \
  2>&1 | tee -a "$log"
```

### 8.2 Verify Dependency Compatibility

```bash
uv pip check --python "$py"
```

Validation result.

```text
Checked 54 packages
All installed packages are compatible
```

---

## 9. Model Initialization

### 9.1 Tokenizer Validation

The tokenizer included in the MiniMind source repository was used.

```python
from transformers import AutoTokenizer

tokenizer = AutoTokenizer.from_pretrained(
    "./model",
    local_files_only=True
)

print("Vocabulary Size:", len(tokenizer))

text = "你好，欢迎使用MiniMind训练平台。"

tokens = tokenizer.encode(
    text,
    add_special_tokens=False
)

print("Input:", text)
print("Tokens:", tokens)
print("Decoded:", tokenizer.decode(tokens))
```

Observed vocabulary size.

```text
6400
```

### 9.2 Initialize the Dense Model

```python
import torch

from model.model_minimind import (
    MiniMindConfig,
    MiniMindForCausalLM
)

config = MiniMindConfig(
    hidden_size=768,
    num_hidden_layers=8,
    use_moe=False
)

model = MiniMindForCausalLM(config)

model = model.to("cuda:0")

total = sum(
    p.numel()
    for p in model.parameters()
)

trainable = sum(
    p.numel()
    for p in model.parameters()
    if p.requires_grad
)

print("Total Parameters:", total)
print("Trainable Parameters:", trainable)
print("Model Device:", next(model.parameters()).device)
```

### 9.3 Model Configuration

| Parameter | Value |
|---|---|
| Architecture | Dense Transformer |
| Hidden size | 768 |
| Hidden layers | 8 |
| Vocabulary size | 6400 |
| Mixture of Experts | Disabled |
| Total parameters | 63,912,192 |
| Trainable parameters | 63,912,192 |
| Initial GPU allocation | 270.06 MiB |
| Device | cuda:0 |

Model initialization completed successfully.

---

**Part II — Pretraining**

## 10. Pretraining Dataset

### 10.1 Dataset Information

Dataset repository

https://huggingface.co/datasets/jingyaogong/minimind_dataset

| Item | Value |
|---|---|
| Dataset | pretrain_t2t_mini.jsonl |
| Format | JSON Lines |
| File size | 1.2 GB |
| Exact size | 1,241,043,656 bytes |
| Training records | 1,270,238 |
| Encoding | UTF-8 |
| Data field | text |

### 10.2 Download Dataset

```bash
cd "$HOME/minimind/dataset"

file="pretrain_t2t_mini.jsonl"

url="https://huggingface.co/datasets/jingyaogong/minimind_dataset/resolve/main"

hash="6dd6716c84ab36897bdbfc7f88e04f4441c48c1ab7ecee88ce0b0e7d4685560c"

if [ ! -e "$file" ]; then
  if [ ! -f "$file.part" ] ||
     [ "$(stat -c %s "$file.part")" -lt 1241043656 ]; then
    curl -fL --retry 5 \
      --connect-timeout 30 \
      --continue-at - \
      "$url/$file" \
      -o "$file.part"
  fi

  printf "%s  %s\n" "$hash" "$file.part" |
    sha256sum -c - &&
    mv -n "$file.part" "$file"
fi
```

### 10.3 Verify Dataset Integrity

```bash
printf "%s  %s\n" "$hash" "$file" |
  sha256sum -c -

ls -lh "$file"

stat -c "%n %s bytes" "$file"

wc -l "$file"
```

Expected SHA256.

```text
6dd6716c84ab36897bdbfc7f88e04f4441c48c1ab7ecee88ce0b0e7d4685560c
```

### 10.4 Validate Dataset Format

The first 1,000 records were checked for valid JSON structure
and the required text field.

```python
import json
from itertools import islice

path = "pretrain_t2t_mini.jsonl"

with open(path, encoding="utf-8") as f:
    for i, line in enumerate(islice(f, 1000), 1):
        data = json.loads(line)

        assert "text" in data
        assert isinstance(data["text"], str)

assert i == 1000

print("Validated Records:", i)
print("DATASET VALIDATION: PASS")
```

Validation results.

| Check | Result |
|---|---|
| Download | PASS |
| SHA256 | PASS |
| File size | PASS |
| Record count | PASS |
| JSON validation | PASS |
| Text field validation | PASS |

---

## 11. Training Validation Workflow

```mermaid
flowchart TD
    A["Environment validation"] --> B["CUDA validation"]
    B --> C["Model initialization"]
    C --> D["Dataset verification"]
    D --> E["32-sample smoke test"]
    E --> F["512-sample pilot"]
    F --> G["Batch size 4 benchmark"]
    F --> H["Batch size 8 benchmark"]
    G --> I["Performance comparison"]
    H --> I
    I --> J["Select batch size 4"]
    J --> K["Full pretraining"]
    K --> L["Checkpoint validation"]
    L --> M["Future supervised fine-tuning"]
```

---

## 12. Smoke Test

A small training experiment was performed before starting
the full pretraining workload.

### 12.1 Prepare 32 Samples

```bash
cd "$HOME/minimind/trainer"

run=$(mktemp -d "$HOME/minimind-runs/smoke32_XXXXXXXX")

head -n 32 ../dataset/pretrain_t2t_mini.jsonl \
  > "$run/data.jsonl"

wc -l "$run/data.jsonl"
```

### 12.2 Training Configuration

| Parameter | Value |
|---|---|
| Samples | 32 |
| Batch size | 2 |
| Gradient accumulation | 4 |
| Sequence length | 256 |
| Hidden size | 768 |
| Hidden layers | 8 |
| Precision | BF16 |
| Epochs | 1 |
| Microbatches | 16 |
| Optimizer updates | 4 |

### 12.3 Test Results

| Metric | Result |
|---|---|
| Elapsed time | 8.89 seconds |
| Samples per second | 3.60 |
| Peak allocated GPU memory | 1406.5 MiB |
| Peak reserved GPU memory | 1508 MiB |
| Initial loss | 8.9108 |
| Final loss | 8.4539 |
| Model weight validation | PASS |
| Checkpoint validation | PASS |

Experiment directory.

```text
/home/developer/minimind-runs/smoke32_HoVWLeuB
```

---

## 13. Pilot Training

A 512-sample pilot was used to measure training throughput
and estimate the full pretraining duration.

### 13.1 Prepare Pilot Dataset

```bash
cd "$HOME/minimind/trainer"

run=$(mktemp -d "$HOME/minimind-runs/pilot512_XXXXXXXX")

head -n 512 ../dataset/pretrain_t2t_mini.jsonl \
  > "$run/data.jsonl"
```

### 13.2 Pilot Results

| Metric | Value |
|---|---|
| Samples | 512 |
| Batch size | 2 |
| Gradient accumulation | 8 |
| Effective batch size | 16 |
| Optimizer updates | 32 |
| Training duration | 25.84 seconds |
| Peak allocated memory | 1882.3 MiB |
| Peak reserved memory | 1988 MiB |
| Steady throughput | 28.80 samples/s |
| Estimated compute time | 12.25 hours |
| Checkpoint verification | PASS |

Experiment directory.

```text
/home/developer/minimind-runs/pilot512_kjB4Bpwu
```

---

## 14. Batch Size Performance Benchmark

### 14.1 Benchmark Strategy

Different microbatch sizes were evaluated while maintaining
an effective batch size of 16.

```text
Effective Batch Size =
    Microbatch Size × Gradient Accumulation × GPU Count
```

| Batch size | Gradient accumulation | Effective batch |
|---:|---:|---:|
| 2 | 8 | 16 |
| 4 | 4 | 16 |
| 8 | 2 | 16 |

### 14.2 Benchmark Execution

The original benchmark script was created in the following directory.

```text
~/minimind-runs/bench_Jtp5UGJz/test.sh
```

Individual benchmark commands.

```bash
bash "$HOME/minimind-runs/bench_Jtp5UGJz/test.sh" 4
```

```bash
bash "$HOME/minimind-runs/bench_Jtp5UGJz/test.sh" 8
```

Repeated benchmark execution.

```bash
script="$HOME/minimind-runs/bench_Jtp5UGJz/test.sh"

for batch in 8 4 4 8; do
  echo "Batch Size $batch"

  bash "$script" "$batch" |
    sed -u '/^Epoch:/d'
done
```

### 14.3 Benchmark Results

| Run | Batch | Accumulation | Samples/s | Peak allocated MiB | Estimated hours |
|---|---:|---:|---:|---:|---:|
| Pilot | 2 | 8 | 28.80 | 1882.3 | 12.25 |
| B4-1 | 4 | 4 | 33.45 | 2617.7 | 10.55 |
| B8-1 | 8 | 2 | 31.55 | 4042.8 | 11.18 |
| B8-2 | 8 | 2 | 31.59 | 4042.8 | 11.17 |
| B4-2 | 4 | 4 | 31.61 | 2617.7 | 11.16 |
| B4-3 | 4 | 4 | 29.94 | 2617.7 | 11.79 |
| B8-3 | 8 | 2 | 27.90 | 4042.8 | 12.64 |

### 14.4 Average Performance

| Metric | Batch 4 | Batch 8 |
|---|---:|---:|
| Average throughput | 31.67 samples/s | 30.35 samples/s |
| Median throughput | 31.61 samples/s | 31.55 samples/s |
| Peak allocated memory | 2617.7 MiB | 4042.8 MiB |
| Peak reserved memory | 2768 MiB | 4358 MiB |
| Observed GPU memory usage | 2897 MiB | 4487 MiB |

### 14.5 Selected Configuration

Batch size 4 was selected for full pretraining.

The decision was based on the following observations.

- Higher average throughput in the recorded experiments.
- Approximately 35% lower peak allocated GPU memory than batch 8.
- Additional GPU memory available for runtime fluctuations.
- Consistent effective batch size of 16.

GPU power varied during the benchmarks, so the results remain
specific to the tested system and operating conditions.

---

## 15. Full Pretraining

### 15.1 Training Configuration

| Parameter | Value |
|---|---|
| Training node | p16v-wsl |
| Experiment ID | full_b4_01 |
| Start time | 2026-12-14 15:30:20 PST |
| Model parameters | 63,912,192 |
| Dataset records | 1,270,238 |
| Epochs | 1 |
| Batch size | 4 |
| Gradient accumulation | 4 |
| Effective batch size | 16 |
| Sequence length | 768 |
| Hidden size | 768 |
| Hidden layers | 8 |
| Initial learning rate | 0.0005 |
| Precision | BF16 |
| MoE | Disabled |
| Torch compile | Disabled |
| Data loader workers | 0 |
| Log interval | 100 |
| Checkpoint interval | 4096 |
| Total microbatches | 317,560 |
| Expected optimizer updates | 79,390 |

### 15.2 Training Command

The following command documents the training parameters from
the saved B4 launcher.

The experiment has already been started. Do not execute this
command again while the existing training process is active.

```bash
cd "$HOME/minimind/trainer"

py="$HOME/.venv-minimind-train/bin/python"

run="$HOME/minimind-runs/full_b4_01"

name="pretrain_p16v_b4_01"

"$py" -u train_pretrain.py \
  --data_path ../dataset/pretrain_t2t_mini.jsonl \
  --save_dir ../out \
  --save_weight "$name" \
  --from_weight none \
  --from_resume 0 \
  --device cuda:0 \
  --dtype bfloat16 \
  --hidden_size 768 \
  --num_hidden_layers 8 \
  --use_moe 0 \
  --epochs 1 \
  --batch_size 4 \
  --accumulation_steps 4 \
  --max_seq_len 768 \
  --learning_rate 5e-4 \
  --num_workers 0 \
  --use_compile 0 \
  --log_interval 100 \
  --save_interval 4096 \
  2>&1 | tee -a "$run/train.log"
```

---

## 16. Persistent Training Session

The training workload was launched inside tmux to allow remote
management through SSH without maintaining a permanent client
connection.

### 16.1 Session Information

| Item | Value |
|---|---|
| Session manager | tmux |
| Session name | mm-b4-01 |
| Training directory | ~/minimind-runs/full_b4_01 |
| Training host | example-host-2.example |

### 16.2 List Sessions

```bash
ssh developer@example-host-2.example 'tmux ls'
```

### 16.3 Reconnect to Training

```bash
ssh -t developer@example-host-2.example \
  'tmux attach-session -t mm-b4-01'
```

### 16.4 Detach from Training

Press the following keys sequentially.

```text
Ctrl+B
D
```

Use lowercase `d` to detach.

The training process continues after the SSH connection or
Raspberry Pi terminal is closed.

A Windows or WSL restart terminates the tmux session.

### 16.5 Enable Mouse Scrolling

```bash
ssh developer@example-host-2.example \
  'tmux set-option -t mm-b4-01 mouse on'
```

Manual scrollback mode.

```text
Ctrl+B
[
```

Press `q` to exit scrollback mode.

---

## 17. Training Monitoring

### 17.1 View Training Progress

```bash
ssh developer@example-host-2.example \
  'tail -n 20 "$HOME/minimind-runs/full_b4_01/train.log"'
```

### 17.2 Monitor Training in Real Time

```bash
ssh developer@example-host-2.example \
  'tail -f "$HOME/minimind-runs/full_b4_01/train.log"'
```

### 17.3 Monitor GPU Status

```bash
ssh -t developer@example-host-2.example \
  'watch -n 2 /usr/lib/wsl/lib/nvidia-smi'
```

### 17.4 Query Detailed GPU Metrics

```bash
/usr/lib/wsl/lib/nvidia-smi \
  --query-gpu=timestamp,name,temperature.gpu,utilization.gpu,memory.used,memory.total,power.draw,power.limit,pstate,clocks.sm \
  --format=csv
```

### 17.5 View Historical GPU Statistics

```bash
ssh developer@example-host-2.example \
  'tail -n 20 "$HOME/minimind-runs/full_b4_01/gpu.csv"'
```

### 17.6 Observed GPU Performance

The following measurements were recorded during full pretraining.

| Metric | Observed value |
|---|---|
| GPU utilization | 88–98% |
| GPU temperature | 57–58 °C |
| GPU memory usage | Approximately 2925 MiB |
| GPU power consumption | Approximately 22–23 W |
| GPU power limit | 35 W |
| GPU performance state | P4 |
| SM clock | 930 MHz |
| Monitoring interval | 10 seconds |

---

## 18. Initial Training Results

> Historical snapshot from December 14, 2026. See Section 25 for the completed run.

The following loss measurements were collected during the initial
phase of full pretraining.

| Microbatch | Training loss |
|---:|---:|
| 100 | 7.2544 |
| 500 | 6.5501 |
| 1000 | 6.6929 |
| 1500 | 6.1542 |
| 2000 | 4.9077 |
| 2500 | 5.8538 |
| 2800 | 5.3832 |
| 8000 | 3.2453 |
| 8100 | 3.6731 |
| 8200 | 4.6011 |
| 8300 | 3.6780 |
| 8400 | 3.8186 |
| 8500 | 3.7774 |
| 8600 | 3.7923 |
| 8700 | 3.2311 |
| 8800 | 3.5849 |
| 8900 | 3.1430 |

The initial training loss showed an overall downward trend,
with fluctuations between individual microbatches.

### 18.1 Recorded Progress Snapshot

| Item | Value |
|---|---|
| Observation time | 2026-12-14 15:54:44 PST |
| Completed microbatches | 8,900 |
| Total microbatches | 317,560 |
| Completion percentage | 2.80% |
| Recorded loss | 3.1430 |
| Learning rate | 0.00049913 |
| Reported remaining time | 833 minutes |

This table represents a historical observation. Training continued
after this snapshot.

---

## 19. Model Weights and Checkpoints

### 19.1 Output Files

| File | Purpose | Observed size |
|---|---|---:|
| pretrain_p16v_b4_01_768.pth | Model weights | 132 MB |
| pretrain_p16v_b4_01_768_resume.pth | Resume checkpoint | 751 MB |
| train.log | Training progress | Growing |
| gpu.csv | GPU performance history | Growing |

### 19.2 Check Model Weights

```bash
ls -lh \
  "$HOME/minimind/out/pretrain_p16v_b4_01_768.pth"
```

### 19.3 Check Training Checkpoint

```bash
ls -lh \
  "$HOME/minimind/checkpoints/pretrain_p16v_b4_01_768_resume.pth"
```

### 19.4 Check Disk Space

```bash
df -h "$HOME"
```

At the recorded inspection, approximately 217 GB of disk space
remained available.

---

## 20. Training Recovery Strategy

The training process periodically saves model weights and
optimizer state.

If the P16v host restarts unexpectedly, the recovery procedure
should include the following steps.

1. Restore Windows and WSL2.
2. Verify WireGuard connectivity.
3. Verify NVIDIA GPU availability.
4. Confirm that no existing training process is active.
5. Inspect the latest training checkpoint.
6. Preserve a backup of the existing checkpoint.
7. Resume using the original training configuration.

The MiniMind resume parameter is recorded below.

```bash
--from_resume 1
```

Recovery requires an intact checkpoint containing the model
and optimizer state.

Checkpoint recovery has not yet been validated for the current
full pretraining experiment.

---

## 21. Deployment Summary

| Deployment stage | Status |
|---|---|
| Hardware inspection | PASS |
| WSL2 GPU availability | PASS |
| Python virtual environment | PASS |
| PyTorch installation | PASS |
| CUDA validation | PASS |
| BF16 validation | PASS |
| MiniMind dependencies | PASS |
| Tokenizer initialization | PASS |
| Model initialization | PASS |
| Dataset download | PASS |
| Dataset integrity verification | PASS |
| Dataset format validation | PASS |
| 32-sample smoke test | PASS |
| 512-sample pilot | PASS |
| Batch size benchmark | PASS |
| Training parameter selection | COMPLETE |
| tmux deployment | PASS |
| GPU monitoring | PASS |
| Intermediate checkpoint creation | PASS |
| Full pretraining | PASS |
| Final model verification | PASS (pretraining) |
| Model inference validation | PASS (pretraining generation test) |

---

## 22. Future Work

The original roadmap is retained below. Checked items have recorded results. See Section 29 for DPO validation.

- [x] Final model weight verification.
- [ ] Training loss and throughput analysis.
- [x] Model inference validation.
- [x] Supervised fine-tuning (SFT).
- [ ] Custom telecommunications dataset preparation.
- [ ] vLLM inference deployment.
- [ ] Kubernetes GPU workload integration.
- [ ] AI-RAN research and experimentation.
- [ ] Integration with OpenAirInterface and network telemetry.

---

## 23. References

- [MiniMind GitHub Repository](https://github.com/jingyaogong/minimind)
- [MiniMind Dataset](https://huggingface.co/datasets/jingyaogong/minimind_dataset)
- [PyTorch](https://pytorch.org/)
- [Hugging Face Transformers](https://huggingface.co/docs/transformers/)
- [uv](https://docs.astral.sh/uv/)
- [tmux](https://github.com/tmux/tmux)

---

**Part III — Training Scripts and Verification**

## 24. Training Workflow

### 24.1 Training Stages

Two SFT rounds followed pretraining. The second SFT export initialized
the policy and reference models for DPO. GRPO used the verified DPO export.

```mermaid
flowchart TD
  P[Pretrain] --> A[SFT 1] --> B[SFT 2]
  B -->|Policy and reference| D[DPO]
  F[Filtered pairs] -->|Train| D
  F -->|Holdout| V[Held-out preference evaluation]
  D --> V
  B --> C[Chat comparison]
  D --> C
```

### 24.2 Script Installation and Environment Checks

See the [script guide](scripts/README.md) for execution order, arguments and recovery.

Run the examples from `k3s/ai-ran/scripts`.
Parts I and II document the original deployment.

The [source lock](../../third_party/sources.lock.json) pins MiniMind to
`96de8920ad12d888fb5c1c8ab4a42065f4c2ed98`.

The recorded environment used Python 3.11, PyTorch 2.6.0+cu126 and Transformers 4.57.6.

On a fresh host, run [01](scripts/minimind/01-install.sh) before [00a](scripts/minimind/00a-verify-source.sh).

Verify BF16 support with [01a](scripts/minimind/01a-environment-check.sh).

### 24.3 Pretraining Scripts

| Script | Command | What to check |
|---|---|---|
| [02-dataset.sh](scripts/minimind/02-dataset.sh) | `bash 02-dataset.sh` | Verify `pretrain_t2t_mini.jsonl` in `~/minimind/dataset`. |
| [03-pretrain.sh](scripts/minimind/03-pretrain.sh) | `bash 03-pretrain.sh` | Start `full_b4_01` once. Check that the step counter advances. |
| [04-monitor.sh](scripts/minimind/04-monitor.sh) | `bash 04-monitor.sh` | Monitor separately until step 317560, `PRETRAIN PASS` and `DONE`. |

---

## 25. Final Pretraining Results

### 25.1 Completion and Inference

Pretraining finished on December 15, 2026 at 06:06:31 PST. The final logged loss was 2.3018 after 317,560 microbatches and 79,390 optimizer updates. The CPU forward pass returned logits of shape `(1, 2, 6400)`. Six GPU generation tests produced 410 tokens in 4.96 seconds. These checks confirm execution only.

### 25.2 Weight and Checkpoint Verification

Run steps **05–23 on the training host**. The numbered scripts reconstruct the training commands. Verify each stage before starting the next. After pretraining, [05](scripts/minimind/05-verify-pretrain.sh) checks the final step, optimizer count, 91 finite tensors and FP16 export against the checkpoint. A fresh export can have a different hash. The next stage accepts a locally verified parent with `DONE` and an absolute-path checksum entry. Preserve any existing manifest.

```bash
(
  set -euo pipefail
  bash 05-verify-pretrain.sh
  d="$HOME/minimind-runs/full_b4_01"
  w="$HOME/minimind/out/pretrain_p16v_b4_01_768.pth"
  c="$HOME/minimind/checkpoints/pretrain_p16v_b4_01_768_resume.pth"
  test -f "$d/DONE"
  cd "$d"
  if [ ! -e SHA256SUMS ] && [ ! -L SHA256SUMS ]; then
    tmp=$(mktemp .sums.XXXXXXXX)
    trap 'rm -f -- "$tmp"' EXIT
    sha256sum "$w" "$c" > "$tmp"
    ln "$tmp" SHA256SUMS
  fi
  sha256sum -c SHA256SUMS
  grep -Fx -- "$(sha256sum "$w")" SHA256SUMS
)
```

---

**Part IV — Supervised Fine-Tuning**

## 26. Supervised Fine-Tuning

### 26.1 Dataset, Smoke Test and Pilot

Use `k3s/ai-ran/scripts` in each terminal. Smoke tests and pilots run in the foreground. Full jobs start in detached tmux sessions. Wait for each job to pass before using its export.

| Script | Command | What to check |
|---|---|---|
| [06-sft-dataset.sh](scripts/minimind/06-sft-dataset.sh) | `bash 06-sft-dataset.sh` | Download or verify `sft_t2t_mini.jsonl`. Expect 905718 conversations. |
| [07-sft-smoke32.sh](scripts/minimind/07-sft-smoke32.sh) | `bash 07-sft-smoke32.sh` | Train on 32 examples. Expect 8 microbatches and 2 updates. |
| [08-sft-pilot512.sh](scripts/minimind/08-sft-pilot512.sh) | `bash 08-sft-pilot512.sh` | Benchmark 512 examples. Expect 128 microbatches and 32 updates. |

The 512-example pilot reached 29.71 examples/s during its steady interval. Peak allocated GPU memory was 2,614 MiB.

### 26.2 Full Training and Model Comparison

Use the completion checks in Section 27.1 after each round. Round 2 starts from the first export with a fresh optimizer.

| Script | Command | What to check |
|---|---|---|
| [09-sft-b4-01.sh](scripts/minimind/09-sft-b4-01.sh) | `bash 09-sft-b4-01.sh` | Start round 1 from the verified pretraining export. Check `sft_b4_01` below. |
| [11-sft-b4-02.sh](scripts/minimind/11-sft-b4-02.sh) | `bash 11-sft-b4-02.sh` | After round 1 passes, start round 2 from its weights with a new optimizer. Check `sft_b4_02`. |
| [13-compare-sft.sh](scripts/minimind/13-compare-sft.sh) | `bash 13-compare-sft.sh` | After round 2 passes, compare both SFT exports on 15 fixed prompts. |

---

## 27. SFT Validation and Recovery History

### 27.1 Completion Checks for SFT and DPO

Run this on the training host after the trainer exits. Set `job` to `sft_b4_01`, `sft_b4_02` or `dpo_b2_01` as appropriate. Confirm the final step in the log. A previous interrupted run reported exit code zero.

```bash
(
  set -euo pipefail
  job=sft_b4_01
  cd "$HOME/minimind-runs/$job"
  tail -n 15 train.log
  test -s DONE
  test "$(cat exit.code)" = 0
  sha256sum -c SHA256SUMS
)
```

### 27.2 Recorded Interruptions

| Round | Interruption | Restored step | Restored updates | Completed (PST) |
|---|---|---:|---:|---|
| SFT 1 | Ctrl+C in trainer | 24576 | 6144 | Dec 15, 20:56 |
| SFT 2 | Windows reboot | 45056 | 11264 | Dec 16, 09:02 |

Both rounds used 905,718 conversations each. See Section 30.2 for recovery instructions.

---

**Part V — Direct Preference Optimization**

## 28. Direct Preference Optimization

### 28.1 Dataset and Pilot Runs

| Script | Command | What to check |
|---|---|---|
| [14-dpo-dataset.sh](scripts/minimind/14-dpo-dataset.sh) | `bash 14-dpo-dataset.sh` | Download or verify `dpo.jsonl`. Expect 17166 preference pairs. |
| [15-dpo-smoke32.sh](scripts/minimind/15-dpo-smoke32.sh) | `bash 15-dpo-smoke32.sh` | Check 32 pairs using the second SFT export. Expect 8 updates. |
| [16-dpo-pilot512.sh](scripts/minimind/16-dpo-pilot512.sh) | `bash 16-dpo-pilot512.sh` | Benchmark 512 pairs. Expect 128 updates. Retain both pilot subsets. |

The 512-pair pilot completed 128 optimizer updates in 66.54 seconds. The steady rate was 8.569 pairs/s. Peak allocated GPU memory was 3,456 MiB.

### 28.2 Training and Validation Split

Run [17-dpo-split.sh](scripts/minimind/17-dpo-split.sh) once. The recorded split excluded 21 identical answers, 467 overlength pairs and one known arithmetic error. Of 16677 valid pairs, 15834 went to training and 843 to validation. The 828 validation prompt groups had zero overlap with training or pilot prompts. Pilot selection can change the counts.

Only `train.jsonl` feeds training. Save the printed directory and reuse it for steps 18, 19, 20 and 21b. After reconnecting, restore `data` to that absolute path. The original experiment used `~/minimind-runs/dpo_data_01_T2RJBRSI`.

```bash
unset data
if report=$(bash 17-dpo-split.sh); then
  printf '%s\n' "$report"
  split=$(printf '%s\n' "$report" | awk '$1=="Train" && $5=="Directory" {print $6}')
  if [[ "$split" == "$HOME"/minimind-runs/dpo_data_01_* ]] && (cd "$split" && sha256sum -c SHA256SUMS); then
    data="$split"
    printf 'data=%q\n' "$data"
  fi
fi
```

Continue only when the command prints `data=...` and each checksum passes.

---

## 29. DPO Training and Evaluation

### 29.1 Full Training

Initialize the policy and reference from SFT 2. Use beta 0.15, learning rate 4e-8 and an effective batch of four pairs. For the recorded split, expect 7,917 microbatches and 3,959 updates.

### 29.2 Verification and Comparison

| Script | Command | What to check |
|---|---|---|
| [18-dpo-b2-01.sh](scripts/minimind/18-dpo-b2-01.sh) | `bash 18-dpo-b2-01.sh "$data"` | Start DPO from SFT 2. Check `dpo_b2_01` using the checks in Section 27.1. |
| [20-verify-dpo.sh](scripts/minimind/20-verify-dpo.sh) | `bash 20-verify-dpo.sh "$data"` | After completion, verify the split, final step, optimizer state and exported weights. |
| [21-compare-dpo.sh](scripts/minimind/21-compare-dpo.sh) | `bash 21-compare-dpo.sh` | Compare SFT 2 and DPO using greedy FP16 decoding, thinking disabled, up to 128 new tokens. |

The chat comparison is qualitative. Review factual errors, repetition, instruction following and truncation across the same questions. Held-out preference scoring requires a separate evaluation.

### 29.3 Held-out Results

DPO finished on December 16 at 13:23 PST after 7,917 microbatches and 3,959 updates.

The exported model and checkpoint passed verification.

Run `./21b-dpo-heldout.sh "$data"` with the directory from Section 28.2.

The script guide calls this same directory `$split`.

| Metric | Recorded value |
|---|---:|
| Validation pairs / prompt groups | 843 / 828 |
| Reference loss | 0.69314718 |
| DPO loss | 0.68960186 |
| Relative wins / ties / losses | 573 / 0 / 270 |
| Mean reward margin | 0.00715761 |

DPO increased the preference margin over SFT on 67.97% of pairs.

Answer accuracy requires a separate evaluation.

---

**Part VI — Monitoring, Recovery and Results**

## 30. Monitoring and Recovery

### 30.1 Independent Monitoring

Open a separate terminal and change to `k3s/ai-ran/scripts`. Ctrl+C stops the monitor in this terminal. Inside the trainer pane, use the default tmux detach sequence Ctrl+B then D.

| Script | Command | What to check |
|---|---|---|
| [22-watch-gpu.sh](scripts/minimind/22-watch-gpu.sh) | `bash 22-watch-gpu.sh` | Watch GPU temperature, utilization, memory and power every two seconds. |
| [23-follow-log.sh](scripts/minimind/23-follow-log.sh) | `bash 23-follow-log.sh dpo_b2_01` | Follow the log. Substitute `full_b4_01`, `sft_b4_01` or `sft_b4_02` for other jobs. |

Run files live in `~/minimind-runs/JOB`. Inspect `train.log`, `gpu.csv` and the printed launcher log if the session exits early. The training host stores exports in `~/minimind/out/PREFIX_768.pth` and optimizer checkpoints in `~/minimind/checkpoints/PREFIX_768_resume.pth`.

| Job | tmux session | Export prefix | Checkpoint interval |
|---|---|---|---:|
| `full_b4_01` | `mm-b4-01` | `pretrain_p16v_b4_01` | 4096 |
| `sft_b4_01` | `mm-sft-b4-01` | `sft_p16v_b4_01` | 4096 |
| `sft_b4_02` | `mm-sft-b4-02` | `sft_p16v_b4_02` | 4096 |
| `dpo_b2_01` | `mm-dpo-b2-01` | `dpo_p16v_b2_01` | 512 |
| `grpo_b1_01` | `mm-grpo-b1-01` | `grpo_p16v_b1_01` | 256 |

Set `job` to the run you want to inspect.

```bash
(
  job=dpo_b2_01
  cd "$HOME/minimind-runs/$job" || exit 1
  date
  tmux ls || true
  pgrep -af '[t]rain_(pretrain|full_sft|dpo|grpo)[.]py' || true
  tail -n 15 train.log
  tail -n 3 gpu.csv
  for f in exit.code DONE; do
    if [ -f "$f" ]; then echo "$f"; cat "$f"; fi
  done
)
```

### 30.2 Checkpoint Recovery

**Recovery only.** A host reboot ends tmux. Confirm the trainer stopped, `DONE` is absent and the original `settings.json` exists. Choose exactly one matching command. For historical runs without that file, use their original recovery procedure. Preserve the same inputs and trainer.

| Script | Command | What to check |
|---|---|---|
| [10-resume-sft-b4-01.sh](scripts/minimind/10-resume-sft-b4-01.sh) | `bash 10-resume-sft-b4-01.sh` | Resume SFT 1 in `mm-sft-b4-01`. |
| [12-resume-sft-b4-02.sh](scripts/minimind/12-resume-sft-b4-02.sh) | `bash 12-resume-sft-b4-02.sh` | Resume SFT 2 in `mm-sft-b4-02`. |
| [19-resume-dpo-b2-01.sh](scripts/minimind/19-resume-dpo-b2-01.sh) | `bash 19-resume-dpo-b2-01.sh "$data"` | Resume DPO in `mm-dpo-b2-01` using the original split. |

The recovery scripts check the saved step and optimizer, then back up the checkpoint and available run files before resuming. The table gives intervals in microbatches. Work since the checkpoint is recomputed. Random preprocessing can change after recovery.

---

## 31. Training Records

### 31.1 Training Parameters and Outcomes

Each stage uses one epoch, BF16, a dense 8-layer model with hidden size 768 and 63,912,192 parameters. Updates include the last partial accumulation window.

| Run | Batch × accumulation | Tokens | Initial LR | Microbatches / updates | Observed result (PST) |
|---|---|---:|---:|---:|---|
| `full_b4_01` | 4 × 4 | 768 | 5e-4 | 317560 / 79390 | Passed Dec 15, 06:06 |
| `sft_b4_01` · seed 42 | 4 × 4 | 768 | 1e-5 | 226430 / 56608 | Resumed at 24576, passed Dec 15, 20:56 |
| `sft_b4_02` · seed 43 | 4 × 4 | 768 | 5e-6 | 226430 / 56608 | Resumed at 45056, passed Dec 16, 09:02 |
| `dpo_b2_01` · beta 0.15 | 2 × 2 | 1024 | 4e-8 | 7917 / 3959 | Passed Dec 16, 13:23 |

### 31.2 Export Checksums

These SHA-256 digests identify the recorded weights. Independent runs can produce different values. Verify fresh outputs against their own manifests.

| Export | SHA-256 |
|---|---|
| Pretraining | `b6f966d06d3d03e5c4291ca521f2bef76e5facf4d3f063e1d49e1d5b7d000851` |
| SFT 1 | `c5c6854e4e56080620bf0d0beabb4e115e2434fa11eb39e130e67199304ddec0` |
| SFT 2 | `cef5adbaec120d042599058fc309945f6d23c8cf3626b60fe13268e359b5eb36` |
| DPO | `33bd21c127388d32bc20c2071c9055d0d64a68b1bebfcc2e2d4a5dbb87249cc8` |

### 31.3 Artifact Storage

Keep datasets, model exports, optimizer checkpoints and logs on the training host. The [original pretraining guide](PRETRAIN-20261214.md) remains available for comparison.

---

**Part VII — RLAIF and GRPO**

## 32. RLAIF Data and Reward Model

Scripts 24a–24d checked 19,502 conversations. Two had empty user prompts and four
had consecutive assistant turns at the end. Filtering left 19,496 prompts.
Only 32 exceeded the 768-token input limit.

Scripts 24e and 24f prepared InternLM2-1.8B-Reward and tested four answer pairs.

The preferred answer scored higher in all four cases.
The arithmetic margin was only 0.0322.

---

## 33. GRPO Pilot Results

After a four-prompt smoke test, each pilot started from the DPO export and sampled
two responses for each of the same 64 prompts.

| Token cap | Reached cap without EOS | Seconds per prompt | Peak allocated MiB |
|---:|---:|---:|---:|
| 128 | 47/128 (36.72%) | 1.526 | 5,306 |
| 256 | 33/128 (25.78%) | 2.089 | 5,417 |
| 512 | 10/128 (7.81%) | 2.800 | 5,677 |

The full run used 256 tokens to balance generation time and truncation.

In the 512-token pilot, 72.39% of four-grams in positions 385–512 were repeats.

These figures come from the original pilots. Script 24k checks sample consistency
and displays recent length statistics.

---

## 34. GRPO Training and Monitoring

[25](scripts/minimind/25-grpo-split.sh) requires the trial datasets from 24g–24j.

The recorded split contained 18,521 training and 975 validation prompts.
Validation shared no prompt groups with training or the trials.

[26](scripts/minimind/26-grpo-b1-01.sh) starts a new run in `mm-grpo-b1-01`.

It uses BF16, batch size 1, two responses per prompt, learning rate 3e-7,
beta 0.1 and checkpoints every 256 steps.

[27](scripts/minimind/27-monitor-grpo-b1-01.sh) monitors `grpo_b1_01`.

The December 16, 20:25 PST snapshot showed step 60 of 18,521.

Completion remains unverified. Check the final step, `DONE`, zero exit code and
artifact checksums before reporting success.

Script 26 cannot resume an interrupted job.

---

Document date: 2026-12-14

Last updated: 2026-12-16

Deployment platform: ThinkPad P16v WSL2

Training status: Pretraining, both SFT rounds and DPO passed. GRPO started on December 16.


---

## 35. Extended Training and Agentic Learning

### 35.1 Training Architecture

```mermaid
flowchart TD
    A["Developer-supplied datasets"] --> B["Data validation and preparation"]
    B --> C["Pretraining"]
    C --> D["Supervised fine-tuning"]
    D --> E["DPO"]
    E --> F["GRPO"]
    E --> G["PPO"]
    D --> H["Tool-call supervised fine-tuning"]
    H --> I["Multi-call training"]
    I --> J["Agentic optimization"]
    F --> K["Comparative evaluation"]
    G --> K
    J --> K
    K --> L["Selected checkpoint"]
    L --> M["Hugging Face export"]
    M --> N["vLLM GPU inference"]
    N --> O["Agent API and tool execution"]
```

The reinforcement-learning branches represent research alternatives
and comparisons, not a requirement to train every algorithm sequentially.

### 35.2 Repository Layout

```text
k3s/ai-ran/
├── README.md
├── experiments/
└── scripts/
    ├── README.md
    ├── minimind/
    │   ├── 00-inventory.sh
    │   ├── 01-install.sh
    │   ├── ...
    │   ├── 113-agent-api.sh
    │   └── SHA256SUMS
    └── local/                 # Local only; excluded from Git

docker/minimind/
├── README.md
├── model-image/
├── inference/
├── agent/
├── scripts/
└── public/
    ├── model/
    ├── inference/
    ├── agent/
    ├── scripts/
    └── docs/
```

The canonical training sources are stored in
[`scripts/minimind/`](scripts/minimind/).
Docker build and release sources are maintained separately.

The repository does not distribute private training datasets, trained
checkpoints, runtime logs, credentials or personal machine configurations.

### 35.3 Training Environment

The reference training environment used:

| Component | Reference configuration |
|---|---|
| GPU | NVIDIA RTX 2000 Ada Laptop GPU |
| GPU memory | 8 GiB |
| Precision | BF16 |
| Python | 3.11.18 |
| PyTorch | 2.6.0+cu126 |
| NumPy | 1.26.4 |
| Model architecture | Dense |
| Hidden size | 768 |
| Hidden layers | 8 |

The training and inference environments are independent.
Do not install inference dependencies into the training environment.

### 35.4 Script Entry Point

Run the following from the root of this Git repository on the GPU host:

```bash
cd k3s/ai-ran/scripts/minimind
sha256sum --strict -c SHA256SUMS
bash 00-inventory.sh
```

On a new host, continue with the installation and source validation
scripts in the following order:

```bash
bash 01-install.sh
bash 00a-verify-source.sh
bash 01a-environment-check.sh
```

Run GPU training jobs one at a time.
Wait for successful completion before launching a dependent stage.

## 36. Developer-Owned Data and Training Artifacts

### 36.1 Asset Management

Store developer-owned datasets and training outputs outside the Git checkout.
The reference environment uses these local paths:

| Asset | Reference path |
|---|---|
| Upstream source | `$HOME/minimind` |
| Training environment | `$HOME/.venv-minimind-train` |
| Datasets | `$HOME/minimind/dataset` |
| Model weights | `$HOME/minimind/out` |
| Checkpoints | `$HOME/minimind/checkpoints` |
| Training records | `$HOME/minimind-runs` |
| Inference environment | `$HOME/.venv-minimind-vllm` |

Dataset filenames and schemas must match the selected trainer.
Use the dataset preparation and inspection scripts to understand
the expected schema before training.

### 36.2 Dataset Categories

| Stage | Required semantic content |
|---|---|
| Pretraining | Raw text samples |
| SFT | Conversation or instruction-response examples |
| DPO | Preferred and rejected responses to equivalent prompts |
| GRPO and PPO | Prompts and reward evaluation inputs |
| Tool-call SFT | Tool names, arguments and expected call structure |
| Agentic evaluation | Independently verified answers and tool trajectories |

The table describes semantic requirements, not a universal JSONL schema.
Different trainers use different field names and formatting.

Create an independent validation split before full training.
Retain dataset checksums locally and prevent overlap between
training, pilot and held-out evaluation samples.

Historical fixed dataset hashes must not be bypassed when replacing
a historical dataset with a developer-owned dataset. Create a new
experiment with its own input manifest instead.

### 36.3 Reference Pretraining Command

After environment setup, verify the selected upstream trainer:

```bash
cd "$HOME/minimind/trainer"
"$HOME/.venv-minimind-train/bin/python" train_pretrain.py --help
```

The following is an example for a developer-owned dataset in the
schema supported by that trainer. It uses a unique output directory.
The example is not a separately validated training run.

```bash
(
    set -euo pipefail
    cd "$HOME/minimind/trainer"

    read -r -p "Absolute pretraining dataset path: " data
    test -f "$data"

    data=$(realpath "$data")
    run=$(mktemp -d "$HOME/minimind-runs/custom-pretrain_XXXXXXXX")
    name=$(basename "$run" | tr '-' '_')

    "$HOME/.venv-minimind-train/bin/python" -u train_pretrain.py \
        --data_path "$data" \
        --device cuda:0 \
        --dtype bfloat16 \
        --hidden_size 768 \
        --num_hidden_layers 8 \
        --use_moe 0 \
        --batch_size 4 \
        --max_seq_len 768 \
        --epochs 1 \
        --learning_rate 5e-4 \
        --from_weight none \
        --from_resume 0 \
        --save_dir "$run" \
        --save_weight "$name" 2>&1 | tee "$run/train.log"
)
```

Check the trainer's actual argument interface and its checkpoint
behavior before starting a custom experiment. For SFT, preference
optimization and agent training, use the preceding stage's compatible
checkpoint and a separately prepared dataset.

## 37. Complete Reference Training Sequence

Run the numbered reference scripts from `scripts/minimind/`.
The early training sequence preserves the historical settings.

| Stage | Reference scripts |
|---|---|
| Pretraining | 02, 02a, 02b, 03, 05, 05a |
| SFT round 1 | 06, 07, 08, 09 |
| SFT round 2 | 10a, 11, 12b, 13 |
| DPO | 14, 15, 16, 17, 18, 20, 21a, 21, 21b |
| GRPO | 24a–24k, 25, 26, 27, 28 |
| Model comparison | 29–34 |
| Additional SFT | 35–40 |
| PPO | 41–47 |
| Agentic preparation | 48–52 |
| Tool-call SFT | 53–61 |
| Math reward and multi-call training | 62–68 |
| Agentic optimization | 69–93 |
| Agentic evaluation and export | 94–100 and experiment sources |
| vLLM and Agent API | 101–114 and experiment sources |

See the [complete script reference](scripts/README.md)
for exact filenames and original command arguments.

### 37.1 Pretraining

```bash
bash 02-dataset.sh
bash 02a-pretrain-smoke.sh
bash 02b-pretrain-pilot.sh
bash 03-pretrain.sh
```

After completion:

```bash
bash 05-verify-pretrain.sh
bash 05a-pretrain-forward.sh
```

### 37.2 Supervised Fine-Tuning

```bash
bash 06-sft-dataset.sh
bash 07-sft-smoke32.sh
bash 08-sft-pilot512.sh
bash 09-sft-b4-01.sh
```

After round 1:

```bash
bash 10a-sft-round2-preflight.sh
bash 11-sft-b4-02.sh
```

After round 2:

```bash
bash 12b-verify-sft-runs.sh
bash 13-compare-sft.sh
```

### 37.3 Direct Preference Optimization

```bash
bash 14-dpo-dataset.sh
bash 15-dpo-smoke32.sh
bash 16-dpo-pilot512.sh
bash 17-dpo-split.sh
```

Use the absolute split directory printed by Step 17:

```bash
read -r -p "DPO split directory: " split
bash 18-dpo-b2-01.sh "$split"
```

After completion:

```bash
bash 20-verify-dpo.sh "$split"
bash 21a-dpo-final-check.sh
bash 21-compare-dpo.sh
bash 21b-dpo-heldout.sh "$split"
```

### 37.4 RLAIF and GRPO

Execute Steps 24a through 24k individually. Verify reward margins,
pilot completion and generation-length limits before creating
the final training split.

```bash
bash 25-grpo-split.sh
bash 26-grpo-b1-01.sh
```

Monitor the job from a separate terminal:

```bash
bash 27-monitor-grpo-b1-01.sh
```

The historical reference split contains 18,521 training and
975 validation prompts. The selected GRPO configuration uses
two generations per prompt, a 256-token generation limit,
learning rate 3e-7 and beta 0.1.

Do not reuse these counts as expected results for a different dataset.

## 38. PPO and Agentic Training Research

### 38.1 PPO

The historical PPO research followed:

1. Preflight validation.
2. Four-sample smoke test.
3. A 64-sample pilot with a 256-token generation limit.
4. A 64-sample pilot with a 384-token generation limit.
5. Full PPO training.
6. Model verification and comparison against DPO and GRPO.

Relevant sources include `41-ppo-preflight.sh`,
`42-ppo-smoke4.sh`, `43-ppo-pilot64-g256.sh`,
`44-ppo-pilot64-g384.sh`, `45-ppo-b1-01.sh`,
`46-verify-ppo.sh` and `47-compare-dpo-grpo-ppo.sh`.

### 38.2 Tool-Call Training

The agent research first evaluated the model's tool selection and
argument generation behavior, then prepared tool-call SFT datasets.

The sequence progressed from 80-sample smoke tests to 640-sample
pilots, paired comparisons and a 3,072-sample SFT experiment.

The reference full tool-call SFT used:

| Parameter | Value |
|---|---|
| Batch size | 4 |
| Gradient accumulation | 4 |
| Maximum sequence length | 512 |
| Learning rate | 5e-6 |
| Epochs | 1 |

Subsequent experiments investigated multi-call generation,
replay, reward calculation, sequence boundaries, EOS behavior,
cross-entropy objectives and regression testing.

### 38.3 Agentic Optimization

```mermaid
flowchart LR
    A["Prompt"] --> B["Actor model"]
    B --> C["Tool-call generation"]
    C --> D["Parse and validate arguments"]
    D --> E["Deterministic tool execution"]
    E --> F["Reward and answer verification"]
    F --> G["Training objective"]
    G --> H["Parameter update"]
    H --> B
    F --> I["Held-out evaluation"]
```

Use Steps 69–93 as research references for sampling,
backpropagation, paired evaluation, boundary behavior,
checkpoint selection and regression analysis.

The historical full agentic experiment planned 11,893 prompt
groups, 47,572 trajectories and 1,487 updates.
These figures describe the reference experiment plan rather
than independent validation of a new training run.

### 38.4 Historical Replay and Source Generators

Scripts numbered 29 and later may retain fixed experiment
identifiers, input hashes and checkpoint dependencies.

Some historical replay scripts require:

- `MINIMIND_REPLAY_ROOT`: external historical experiment assets.
- `MINIMIND_LEGACY_SOURCE_ROOT`: original source templates for
  historical `build.py` generators.

These variables are not required by every script.
Inspect the selected source before running it.

The original templates and private experiment assets are not
distributed in this repository. Do not execute all numbered
scripts as an unconditional batch.

A developer-owned experiment requires new input manifests,
appropriate data preparation and explicit checkpoint selection.

## 39. Model Export and GPU Inference

### 39.1 Hugging Face Export

Reference export source:

- `scripts/minimind/96-agentic-export-full1280.sh`
- `experiments/agent_export96_7IhQZwzL/export.py`

A deployment payload includes:

```text
config.json
generation_config.json
tokenizer.json
tokenizer_config.json
special_tokens_map.json
chat_template.jinja
model.safetensors
SHA256SUMS
```

The developer supplies the trained `model.safetensors` externally.
The public metadata image does not contain the private trained
MiniMind checkpoint.

### 39.2 Inference Runtime

| Component | Validated reference version |
|---|---|
| Python | 3.14.4 |
| CUDA runtime | 13.2 |
| PyTorch | 2.14.0+cu132 |
| vLLM | 0.35.0 |
| Transformers | 5.25.1 |
| Precision | BF16 |
| Maximum model length | 2048 |
| Maximum concurrent sequences | 1 |

Relevant scripts cover environment preparation, inference installation,
completion API tests, multi-call validation, mathematical answer
checking and the Agent API.

## 40. Container Architecture and Image Publication

```mermaid
flowchart TD
    A["External trained model weights"] --> V["Model volume"]
    B["Model metadata image"] --> V
    V -->|"Read-only model mount"| C["NVIDIA GPU inference image"]
    C -->|"Internal API: 8000"| D["Agent image"]
    U["Application client"] -->|"Authenticated API: 8001"| D
    D --> E["Math tool execution"]
    E --> D
    D --> U
```

Three independently versioned image tags share the public repository:

`docker.io/limx59/oai-ai-minimind-public`

| Tag | Purpose |
|---|---|
| `model-weightless-v1` | Model configuration and tokenizer |
| `inference-gpu-nvidia-cu132-weightless-v1` | CUDA and vLLM runtime |
| `agent-weightless-v1` | Agent orchestration and math tool API |

The public image tags do not package the private trained
MiniMind checkpoint.

Container build instructions, exact SHA-256 image digests,
security review, local integration tests and publication
records are documented in the
[container development guide](../../docker/minimind/README.md).

### 40.1 End-to-End Validation

The reference three-image integration test verified:

- Model metadata initialization and idempotence.
- External model file integrity.
- NVIDIA GPU availability and native BF16 support.
- Inference and Agent service readiness.
- Internal container network connectivity.
- Authenticated and unauthorized API requests.
- Real model inference and deterministic tool execution.
- Mathematical results of 9000, -588 and 1022.

The tested Agent returned all three correct answers with
`verified=true` and one retry.

### 40.2 Release Status

The three public images were published and their remote manifest
digests matched the approved local candidates. Anonymous manifest
access was verified for all three tags.

The automated privacy review retained unresolved pattern findings,
although archive-processing hard blocks were cleared.
Publication proceeded under separate manual authorization.
This must not be described as a zero-finding automated secret audit.

### 40.3 Future K3s Integration

A future deployment should use externally managed model storage,
digest-pinned images, Kubernetes Secrets, GPU node selection,
readiness checks, resource limits and appropriate network policies.

The Docker integration test does not establish that a K3s deployment
has already been completed.

## 41. Development and Reproducibility Rules

- Keep original local scripts outside Git.
- Keep datasets, weights, checkpoints and runtime logs outside Git.
- Separate training dependencies from inference dependencies.
- Review each stage's artifacts before launching dependent jobs.
- Use new run directories and manifests for new experiments.
- Never replace historical input hashes merely to force a script to run.
- Validate generated scripts before execution.
- Run a local end-to-end test before publishing container images.
- Require explicit release authorization before public publication.
- Do not commit authentication credentials or local network configuration.


---

### Documentation Portability Note

The historical infrastructure examples use fictional hostnames
under the reserved `.example` domain and a generic `developer`
account. Replace these placeholders with the appropriate local
environment values when necessary.

SSH is optional and is not part of the MiniMind training
requirements. Developers can run the documented training commands
directly on their GPU host.

Personal SSH configuration, actual private network addresses,
VPN configuration and credentials are not distributed with
the project.

<!-- MINIMIND-K3S-BASELINE-20261224 -->

## MiniMind Kubernetes Deployment Baseline

The trained MiniMind model has been integrated into
the K3s platform using independent weightless container
images and Operator V3.

The December 24, 2026 acceptance suite validated GPU
inference, agent authentication, mathematical tool
execution, targeted retry and independent-client E2E.

- [Deployment architecture and acceptance](deployment/minimind/README.md)
- [Public image inventory](../../docker/minimind/public/README.md)

Future work includes natural-language generalization,
experience collection, incremental training, model
evaluation and controlled model promotion.
