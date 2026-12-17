# AI-RAN — MiniMind Training Platform

## 1. Overview

This document describes the installation, configuration and initial
pretraining of MiniMind on the ThinkPad P16v GPU computing node.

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
| Training method | Pretraining from scratch |
| Training precision | BF16 |
| Deployment mode | Native WSL2 |
| Training status | IN PROGRESS |

Upstream project

https://github.com/jingyaogong/minimind

---

## 2. System Architecture

### 2.1 Physical and Logical Architecture

```mermaid
flowchart TD
    subgraph Management["Management Layer"]
        RPI["Raspberry Pi 5 · 10.203.53.1"]
        SSH["SSH Terminal"]
        RPI --> SSH
    end

    subgraph Network["Network Layer"]
        WG["WireGuard VPN"]
    end

    subgraph Compute["ThinkPad P16v"]
        WIN["Windows Host"]
        WSL["Ubuntu 26.04 WSL2 · 10.203.53.3"]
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
ssh limx59@10.203.53.3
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
/home/limx59/minimind-runs/smoke32_HoVWLeuB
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
/home/limx59/minimind-runs/pilot512_kjB4Bpwu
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
| Training host | 10.203.53.3 |

### 16.2 List Sessions

```bash
ssh limx59@10.203.53.3 'tmux ls'
```

### 16.3 Reconnect to Training

```bash
ssh -t limx59@10.203.53.3 \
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
ssh limx59@10.203.53.3 \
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
ssh limx59@10.203.53.3 \
  'tail -n 20 "$HOME/minimind-runs/full_b4_01/train.log"'
```

### 17.2 Monitor Training in Real Time

```bash
ssh limx59@10.203.53.3 \
  'tail -f "$HOME/minimind-runs/full_b4_01/train.log"'
```

### 17.3 Monitor GPU Status

```bash
ssh -t limx59@10.203.53.3 \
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
ssh limx59@10.203.53.3 \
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
| Full pretraining | IN PROGRESS |
| Final model verification | PENDING |
| Model inference validation | PENDING |

---

## 22. Future Work

The following activities are planned after pretraining completes.

- Final model weight verification.
- Training loss and throughput analysis.
- Model inference validation.
- Supervised fine-tuning (SFT).
- Custom telecommunications dataset preparation.
- vLLM inference deployment.
- Kubernetes GPU workload integration.
- AI-RAN research and experimentation.
- Integration with OpenAirInterface and network telemetry.

---

## 23. References

- [MiniMind GitHub Repository](https://github.com/jingyaogong/minimind)
- [MiniMind Dataset](https://huggingface.co/datasets/jingyaogong/minimind_dataset)
- [PyTorch](https://pytorch.org/)
- [Hugging Face Transformers](https://huggingface.co/docs/transformers/)
- [uv](https://docs.astral.sh/uv/)
- [tmux](https://github.com/tmux/tmux)

---

Document date: 2026-12-14

Deployment platform: ThinkPad P16v WSL2

Training status: IN PROGRESS
