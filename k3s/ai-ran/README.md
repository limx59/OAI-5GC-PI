# MiniMind training on P16v WSL2

See [the original pretraining guide](PRETRAIN-20261214.md) for the installation,
datasets, benchmarks and the original 01–04 scripts. Its progress figures
are historical. The new scripts reconstruct the recorded commands.

## Architecture

```mermaid
flowchart TD
    Pi["Raspberry Pi · Git"] -->|"SSH"| W["P16v WSL2 · RTX 2000 Ada"]
    W --> P["Pretrain"]
    P --> A["SFT 1"]
    A --> B["SFT 2"]
    B -->|"Policy and reference"| D["DPO"]
    F["Preference pairs"] -->|"Train"| D
    F -->|"Holdout"| V["Validation pending"]
    D --> V
```

## Setup

The recorded checkout used commit 96de892, Python 3.11, torch 2.6.0+cu126,
BF16, 8 layers, hidden size 768, 63,912,192 parameters and one GPU.

Use ~/minimind on WSL, ~/.venv-minimind-train and ~/minimind-runs.

To install the scripts on a fresh WSL host, run this on the Pi.

```bash
cd "$HOME/Work/oai-5gc-pi-review"
git archive HEAD:k3s/ai-ran scripts |
  ssh limx59@10.203.53.3 'mkdir "$HOME/minimind-tools" && tar -xf - -C "$HOME/minimind-tools"'
```

## Training records

| Stage | Batch × accumulation | Length | LR | Microbatches / updates |
|---|---|---:|---:|---:|
| Pretrain | 4 × 4 | 768 | 5e-4 | 317560 / 79390 |
| SFT 1 · seed 42 | 4 × 4 | 768 | 1e-5 | 226430 / 56608 |
| SFT 2 · seed 43 | 4 × 4 | 768 | 5e-6 | 226430 / 56608 |
| DPO · beta 0.15 | 2 × 2 | 1024 | 4e-8 | 7917 / 3959 planned |

Pretraining completed on December 15, 2026 at 06:06 PST.

SFT 1 finished at 20:56 after recovery from step 24576.

SFT 2 used the first export with a new optimizer and finished on
December 16 at 09:02 after recovery from step 45056.

Full DPO reached 20/7917 at the last recorded check.
The first DPO log showed loss 0.7501.
Completion remains unconfirmed.

## Replay on WSL

Use a clean training workspace. Run the commands separately.

Short tests stay in the foreground. Full runs start in detached tmux.
Wait for DONE and exit.code 0 before continuing.

Check train.log, gpu.csv and SHA256SUMS under the job folder.

Outputs use out/PREFIX_768.pth and checkpoints/PREFIX_768_resume.pth
under ~/minimind.

### Pretraining verification and SFT round 1

```bash
cd "$HOME/minimind-tools/scripts"
bash 05-verify-pretrain.sh
bash 06-sft-dataset.sh
bash 07-sft-smoke32.sh
bash 08-sft-pilot512.sh
bash 09-sft-b4-01.sh
```

Both full SFT stages use 905718 conversations and save every 4096 steps.

### SFT round 2

After sft_b4_01 completes, start the second round.

```bash
bash 11-sft-b4-02.sh
```

### SFT comparison and DPO preparation

After sft_b4_02 completes, compare both exports and prepare DPO.

```bash
bash 13-compare-sft.sh
bash 14-dpo-dataset.sh
bash 15-dpo-smoke32.sh
bash 16-dpo-pilot512.sh
bash 17-dpo-split.sh
```

Of 17166 pairs, 21 had identical answers, 467 exceeded the token limit
and one had a known math error.

The historical split used 15834 training and 843 validation pairs,
with zero overlapping prompt groups.

New pilot selections may change the split.

### Full DPO training

Use the absolute directory printed by script 17.
The example below uses the original split.

DPO saves every 512 steps.

```bash
data="$HOME/minimind-runs/dpo_data_01_T2RJBRSI"
bash 18-dpo-b2-01.sh "$data"
```

### Final DPO verification and comparison

Only after DPO completes, verify the final checkpoint and compare chat
outputs on 15 fixed questions.

Greedy decoding uses up to 128 tokens.
Held-out preference scoring remains a separate evaluation.

```bash
bash 20-verify-dpo.sh "$data" && bash 21-compare-dpo.sh
```

## Recovery

Choose only the matching recovery command after a confirmed interruption.

These require settings.json from the new launcher, consistent inputs and
a valid checkpoint. Older historical jobs retain their original recovery
procedure.

Each recovery backs up the checkpoint before resuming.

```bash
bash 10-resume-sft-b4-01.sh
bash 12-resume-sft-b4-02.sh
bash 19-resume-dpo-b2-01.sh "$data"
```

## Monitoring

Monitor independently. Ctrl+C in a monitor exits that monitor.

Do not interrupt the trainer pane. A reboot stops tmux.

```bash
bash 22-watch-gpu.sh
bash 23-follow-log.sh dpo_b2_01
```

## Artifact management

Keep models, corpora, checkpoints and logs on WSL.

K3s integration and Docker Hub publication are future work.
