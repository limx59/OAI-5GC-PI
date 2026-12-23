# MiniMind scripts for Linux

[Platform guide](../README.md) · [Script checksums](minimind/SHA256SUMS)

Run one command at a time from the `minimind/` subdirectory on the Linux GPU host.

Use Bash, Git, uv, curl, tmux, flock and a CUDA GPU with BF16 support.
Setup and downloads need network access. Training uses device `cuda:0`.

Run `./00-inventory.sh` first. On a fresh host run 01 before 00a.
Run one GPU job at a time.

## First run

| Stage | Recommended order | When to continue |
|---|---|---|
| Setup | 00 → 01 → 00a → 01a | Source and BF16 checks pass |
| Pretraining | 02 → 02a → 02b → 03 | Wait for completion, then run 05 and 05a |
| SFT | 06 → 07 → 08 → 09 | Wait for round 1, then run 10a and 11. After round 2 run 12b and 13 |
| DPO | 14 → 15 → 16 → 17 → 18 | Wait for completion, then run 20, 21a, 21 and 21b |
| RLAIF and GRPO | 24a through 24k → 25 → 26 | Check 24f margins and 24k logs before 26. Monitor with 27 |

### Passing the DPO split

After 17, run `read -r -p 'DPO split directory > ' split` in Bash.

Paste only the absolute path printed after `Directory`.

Reuse it for 18, 19, 20 and 21b.

Set it again after opening a new shell. Use 19 only after an interruption.
Keep the same split for validation.

### Monitoring and recovery

Full jobs run in detached tmux sessions. Check the worker log after launch.

Check `$HOME/minimind-runs/<run>/train.log`, `DONE`, `exit.code` (0)
and `SHA256SUMS` before starting a dependent job.

Check the printed launcher log if startup fails.

Run names are `full_b4_01`, `sft_b4_01`, `sft_b4_02`,
`dpo_b2_01` and `grpo_b1_01`.

Weights and checkpoints live under `$HOME/minimind/out`
and `$HOME/minimind/checkpoints`.

Keep datasets, weights, logs and private scripts out of Git.

Before resuming, confirm the worker has stopped and the checkpoint is valid.

Keep the original dataset, settings and base weights.

For pretraining, inspect with 04c and run `./03-pretrain.sh --resume`.

Use 10, 12 or 19 only for the matching interrupted job.

There is no GRPO resume entry point here.
Preserve existing outputs after an interruption.

## Environment

| Source | Command | Purpose |
|---|---|---|
| [00](./minimind/00-inventory.sh) | `./00-inventory.sh` | Verify the 62 script checksums. |
| [01](./minimind/01-install.sh) | `./01-install.sh` | Prepare the pinned source, Python 3.11 environment and CUDA dependencies. |
| [00a](./minimind/00a-verify-source.sh) | `./00a-verify-source.sh` | Verify the source revision and tracked training files after 01. |
| [01a](./minimind/01a-environment-check.sh) | `./01a-environment-check.sh` | Test BF16 forward and backward computation. |

## Pretraining

| Source | Command | Purpose |
|---|---|---|
| [02](./minimind/02-dataset.sh) | `./02-dataset.sh` | Download or verify the pretraining dataset. |
| [02a](./minimind/02a-pretrain-smoke.sh) | `./02a-pretrain-smoke.sh` | Smoke test on 32 samples. |
| [02b](./minimind/02b-pretrain-pilot.sh) | `./02b-pretrain-pilot.sh` | Pilot on 512 samples. |
| [02c](./minimind/02c-pretrain-benchmark.sh) | `./02c-pretrain-benchmark.sh` | Optional benchmark of batch sizes 4 and 8. |
| [03](./minimind/03-pretrain.sh) | `./03-pretrain.sh` | Start full pretraining in tmux. |
| [04](./minimind/04-monitor.sh) | `./04-monitor.sh` | Follow the training log. |
| [04a](./minimind/04a-attach-readonly.sh) | `./04a-attach-readonly.sh` | Attach read-only to tmux. Detach with Ctrl+B then D. |
| [04b](./minimind/04b-pretrain-throughput.sh) | `./04b-pretrain-throughput.sh` | Measure throughput over 180 seconds while training. |
| [04c](./minimind/04c-inspect-pretrain-recovery.sh) | `./04c-inspect-pretrain-recovery.sh` | Inspect logs and checkpoint steps before recovery. |
| [05](./minimind/05-verify-pretrain.sh) | `./05-verify-pretrain.sh` | Verify exported weights, checkpoint and optimizer updates. |
| [05a](./minimind/05a-pretrain-forward.sh) | `./05a-pretrain-forward.sh` | Check the forward pass for finite logits. |

## Supervised fine-tuning

| Source | Command | Purpose |
|---|---|---|
| [06](./minimind/06-sft-dataset.sh) | `./06-sft-dataset.sh` | Fetch and verify the SFT dataset. |
| [07](./minimind/07-sft-smoke32.sh) | `./07-sft-smoke32.sh` | Smoke test on 32 samples. |
| [08](./minimind/08-sft-pilot512.sh) | `./08-sft-pilot512.sh` | Pilot on 512 samples. |
| [09](./minimind/09-sft-b4-01.sh) | `./09-sft-b4-01.sh` | Start round 1 from pretraining. |
| [09a](./minimind/09a-sft-official-inference.sh) | `./09a-sft-official-inference.sh` | Run upstream inference on round 1. |
| [09b](./minimind/09b-sft-temperature.sh) | `./09b-sft-temperature.sh` | Compare sampling temperatures. |
| [09c](./minimind/09c-sft-repetition.sh) | `./09c-sft-repetition.sh` | Compare repetition penalties. |
| [10](./minimind/10-resume-sft-b4-01.sh) | `./10-resume-sft-b4-01.sh` | Resume interrupted round 1 only. |
| [10a](./minimind/10a-sft-round2-preflight.sh) | `./10a-sft-round2-preflight.sh` | Verify the inputs for round 2. |
| [11](./minimind/11-sft-b4-02.sh) | `./11-sft-b4-02.sh` | Start round 2 from round 1. |
| [11a](./minimind/11a-inspect-sft-b4-02.sh) | `./11a-inspect-sft-b4-02.sh` | Inspect round 2 progress and checkpoint. |
| [11b](./minimind/11b-linux-events.sh) | `./11b-linux-events.sh` | Inspect Linux reboot history and kernel logs. |
| [12](./minimind/12-resume-sft-b4-02.sh) | `./12-resume-sft-b4-02.sh` | Resume interrupted round 2 only. |
| [12a](./minimind/12a-cluster-health.sh) | `./12a-cluster-health.sh` | Optional cluster checks with configured kubectl. |
| [12b](./minimind/12b-verify-sft-runs.sh) | `./12b-verify-sft-runs.sh` | Verify both completed SFT runs. |
| [13](./minimind/13-compare-sft.sh) | `./13-compare-sft.sh` | Compare outputs from both rounds. |
| [13a](./minimind/13a-sft-comparison-report.sh) | `./13a-sft-comparison-report.sh` | Show the latest comparison log. |

## Direct preference optimization

| Source | Command | Purpose |
|---|---|---|
| [14](./minimind/14-dpo-dataset.sh) | `./14-dpo-dataset.sh` | Fetch and verify the preference dataset. |
| [14a](./minimind/14a-dpo-inspect.sh) | `./14a-dpo-inspect.sh` | Inspect pair count and trainer options. |
| [15](./minimind/15-dpo-smoke32.sh) | `./15-dpo-smoke32.sh` | Smoke test on 32 pairs. |
| [16](./minimind/16-dpo-pilot512.sh) | `./16-dpo-pilot512.sh` | Pilot on 512 pairs. |
| [16a](./minimind/16a-pilot-reports.sh) | `./16a-pilot-reports.sh` | Read all four SFT and DPO trial logs. |
| [17](./minimind/17-dpo-split.sh) | `./17-dpo-split.sh` | Create a held-out split using both 15 and 16 to exclude pilot prompts from validation. |
| [18](./minimind/18-dpo-b2-01.sh) | `./18-dpo-b2-01.sh "$split"` | Start DPO from SFT round 2. |
| [19](./minimind/19-resume-dpo-b2-01.sh) | `./19-resume-dpo-b2-01.sh "$split"` | Resume interrupted DPO only. |
| [20](./minimind/20-verify-dpo.sh) | `./20-verify-dpo.sh "$split"` | Validate DPO artifacts against the split. |
| [21](./minimind/21-compare-dpo.sh) | `./21-compare-dpo.sh` | Compare SFT and DPO outputs. |
| [21a](./minimind/21a-dpo-final-check.sh) | `./21a-dpo-final-check.sh` | Check DPO completion and hashes. |
| [21b](./minimind/21b-dpo-heldout.sh) | `./21b-dpo-heldout.sh "$split"` | Measure held-out loss, relative wins and margin. |

## Monitoring

| Source | Command | Purpose |
|---|---|---|
| [22](./minimind/22-watch-gpu.sh) | `./22-watch-gpu.sh` | Watch GPU usage. |
| [23](./minimind/23-follow-log.sh) | `./23-follow-log.sh sft_b4_02` | Follow a run by name. Default is dpo_b2_01. |
| [23a](./minimind/23a-run-status.sh) | `./23a-run-status.sh` | Show tmux, GPU and recent job logs. |
| [23b](./minimind/23b-follow-grpo-log.sh) | `./23b-follow-grpo-log.sh` | Follow the full GRPO log. |

## AI feedback and group relative policy optimization

| Source | Command | Purpose |
|---|---|---|
| [24a](./minimind/24a-rlaif-preflight.sh) | `./24a-rlaif-preflight.sh` | Check DPO weights, disk and GPU. |
| [24b](./minimind/24b-rlaif-download.sh) | `./24b-rlaif-download.sh` | Download and verify RLAIF data. |
| [24c](./minimind/24c-rlaif-inspect.sh) | `./24c-rlaif-inspect.sh` | Inspect the six malformed records. |
| [24d](./minimind/24d-rlaif-clean.sh) | `./24d-rlaif-clean.sh` | Remove six invalid rows and prepare trial samples from 19,496 prompts. |
| [24e](./minimind/24e-reward-download.sh) | `./24e-reward-download.sh` | Fetch and verify the InternLM2 reward model. |
| [24f](./minimind/24f-reward-score.sh) | `./24f-reward-score.sh` | Prepare scoring dependencies and inspect four margins. Positive favors the preferred answer. |
| [24g](./minimind/24g-grpo-smoke4.sh) | `./24g-grpo-smoke4.sh` | Smoke test on four prompts. |
| [24h](./minimind/24h-grpo-pilot64-g128.sh) | `./24h-grpo-pilot64-g128.sh` | Pilot on 64 prompts with a 128-token cap. |
| [24i](./minimind/24i-grpo-pilot64-g256.sh) | `./24i-grpo-pilot64-g256.sh` | Repeat with a 256-token cap. |
| [24j](./minimind/24j-grpo-pilot64-g512.sh) | `./24j-grpo-pilot64-g512.sh` | Repeat with a 512-token cap. |
| [24k](./minimind/24k-grpo-compare.sh) | `./24k-grpo-compare.sh` | Check identical pilot inputs and compare recent response lengths. |
| [25](./minimind/25-grpo-split.sh) | `./25-grpo-split.sh` | Use samples from 24g through 24j to split 18,521 training and 975 validation prompts. |
| [26](./minimind/26-grpo-b1-01.sh) | `./26-grpo-b1-01.sh` | Start a new GRPO run with two responses per prompt, a 256-token cap and checkpoints every 256 steps. |
| [27](./minimind/27-monitor-grpo-b1-01.sh) | `./27-monitor-grpo-b1-01.sh` | Watch GRPO progress, GPU and checkpoints. Ctrl+C exits the monitor. |


---

## Complete MiniMind Source Index

All formal training and inference scripts are maintained in the
`minimind/` directory. The table below is generated from the actual
organized source tree.

Use `bash` for shell scripts and the appropriate Python environment
for Python helpers. A listed research source is not necessarily a
standalone executable training entry point.

Numbered scripts after Step 28 may require historical experiment
assets or original source templates. Inspect their inputs, required
arguments and dependencies before execution.

Verify the canonical source checksums:

```bash
cd minimind
sha256sum --strict -c SHA256SUMS
```

### Environment and source verification

| Source | Type |
|---|---|
| [00-inventory.sh](minimind/00-inventory.sh) | Reference shell script |
| [00a-verify-source.sh](minimind/00a-verify-source.sh) | Reference shell script |
| [01-install.sh](minimind/01-install.sh) | Reference shell script |
| [01a-environment-check.sh](minimind/01a-environment-check.sh) | Reference shell script |

### Pretraining and recovery

| Source | Type |
|---|---|
| [02-dataset.sh](minimind/02-dataset.sh) | Reference shell script |
| [02a-pretrain-smoke.sh](minimind/02a-pretrain-smoke.sh) | Reference shell script |
| [02b-pretrain-pilot.sh](minimind/02b-pretrain-pilot.sh) | Reference shell script |
| [02c-pretrain-benchmark.sh](minimind/02c-pretrain-benchmark.sh) | Reference shell script |
| [03-pretrain.sh](minimind/03-pretrain.sh) | Reference shell script |
| [04-monitor.sh](minimind/04-monitor.sh) | Reference shell script |
| [04a-attach-readonly.sh](minimind/04a-attach-readonly.sh) | Reference shell script |
| [04b-pretrain-throughput.sh](minimind/04b-pretrain-throughput.sh) | Reference shell script |
| [04c-inspect-pretrain-recovery.sh](minimind/04c-inspect-pretrain-recovery.sh) | Reference shell script |
| [05-verify-pretrain.sh](minimind/05-verify-pretrain.sh) | Reference shell script |
| [05a-pretrain-forward.sh](minimind/05a-pretrain-forward.sh) | Reference shell script |

### Supervised fine-tuning

| Source | Type |
|---|---|
| [06-sft-dataset.sh](minimind/06-sft-dataset.sh) | Reference shell script |
| [07-sft-smoke32.sh](minimind/07-sft-smoke32.sh) | Reference shell script |
| [08-sft-pilot512.sh](minimind/08-sft-pilot512.sh) | Reference shell script |
| [09-sft-b4-01.sh](minimind/09-sft-b4-01.sh) | Reference shell script |
| [09a-sft-official-inference.sh](minimind/09a-sft-official-inference.sh) | Reference shell script |
| [09b-sft-temperature.sh](minimind/09b-sft-temperature.sh) | Reference shell script |
| [09c-sft-repetition.sh](minimind/09c-sft-repetition.sh) | Reference shell script |
| [10-resume-sft-b4-01.sh](minimind/10-resume-sft-b4-01.sh) | Reference shell script |
| [10a-sft-round2-preflight.sh](minimind/10a-sft-round2-preflight.sh) | Reference shell script |
| [11-sft-b4-02.sh](minimind/11-sft-b4-02.sh) | Reference shell script |
| [11a-inspect-sft-b4-02.sh](minimind/11a-inspect-sft-b4-02.sh) | Reference shell script |
| [11b-linux-events.sh](minimind/11b-linux-events.sh) | Reference shell script |
| [12-resume-sft-b4-02.sh](minimind/12-resume-sft-b4-02.sh) | Reference shell script |
| [12a-cluster-health.sh](minimind/12a-cluster-health.sh) | Reference shell script |
| [12b-verify-sft-runs.sh](minimind/12b-verify-sft-runs.sh) | Reference shell script |
| [13-compare-sft.sh](minimind/13-compare-sft.sh) | Reference shell script |
| [13a-sft-comparison-report.sh](minimind/13a-sft-comparison-report.sh) | Reference shell script |

### Direct preference optimization

| Source | Type |
|---|---|
| [14-dpo-dataset.sh](minimind/14-dpo-dataset.sh) | Reference shell script |
| [14a-dpo-inspect.sh](minimind/14a-dpo-inspect.sh) | Reference shell script |
| [15-dpo-smoke32.sh](minimind/15-dpo-smoke32.sh) | Reference shell script |
| [16-dpo-pilot512.sh](minimind/16-dpo-pilot512.sh) | Reference shell script |
| [16a-pilot-reports.sh](minimind/16a-pilot-reports.sh) | Reference shell script |
| [17-dpo-split.sh](minimind/17-dpo-split.sh) | Reference shell script |
| [18-dpo-b2-01.sh](minimind/18-dpo-b2-01.sh) | Reference shell script |
| [19-resume-dpo-b2-01.sh](minimind/19-resume-dpo-b2-01.sh) | Reference shell script |
| [20-verify-dpo.sh](minimind/20-verify-dpo.sh) | Reference shell script |
| [21-compare-dpo.sh](minimind/21-compare-dpo.sh) | Reference shell script |
| [21a-dpo-final-check.sh](minimind/21a-dpo-final-check.sh) | Reference shell script |
| [21b-dpo-heldout.sh](minimind/21b-dpo-heldout.sh) | Reference shell script |

### Monitoring

| Source | Type |
|---|---|
| [22-watch-gpu.sh](minimind/22-watch-gpu.sh) | Reference shell script |
| [23-follow-log.sh](minimind/23-follow-log.sh) | Reference shell script |
| [23a-run-status.sh](minimind/23a-run-status.sh) | Reference shell script |
| [23b-follow-grpo-log.sh](minimind/23b-follow-grpo-log.sh) | Reference shell script |

### RLAIF and GRPO

| Source | Type |
|---|---|
| [24a-rlaif-preflight.sh](minimind/24a-rlaif-preflight.sh) | Reference shell script |
| [24b-rlaif-download.sh](minimind/24b-rlaif-download.sh) | Reference shell script |
| [24c-rlaif-inspect.sh](minimind/24c-rlaif-inspect.sh) | Reference shell script |
| [24d-rlaif-clean.sh](minimind/24d-rlaif-clean.sh) | Reference shell script |
| [24e-reward-download.sh](minimind/24e-reward-download.sh) | Reference shell script |
| [24f-reward-score.sh](minimind/24f-reward-score.sh) | Reference shell script |
| [24g-grpo-smoke4.sh](minimind/24g-grpo-smoke4.sh) | Reference shell script |
| [24h-grpo-pilot64-g128.sh](minimind/24h-grpo-pilot64-g128.sh) | Reference shell script |
| [24i-grpo-pilot64-g256.sh](minimind/24i-grpo-pilot64-g256.sh) | Reference shell script |
| [24j-grpo-pilot64-g512.sh](minimind/24j-grpo-pilot64-g512.sh) | Reference shell script |
| [24k-grpo-compare.sh](minimind/24k-grpo-compare.sh) | Reference shell script |
| [25-grpo-split.sh](minimind/25-grpo-split.sh) | Reference shell script |
| [26-grpo-b1-01.sh](minimind/26-grpo-b1-01.sh) | Reference shell script |
| [27-monitor-grpo-b1-01.sh](minimind/27-monitor-grpo-b1-01.sh) | Reference shell script |
| [28-verify-grpo.sh](minimind/28-verify-grpo.sh) | Reference shell script |

### Model comparison and additional SFT

| Source | Type |
|---|---|
| [29-compare-dpo-grpo.sh](minimind/29-compare-dpo-grpo.sh) | Reference shell script |
| [30-compare-sft-dpo-grpo.sh](minimind/30-compare-sft-dpo-grpo.sh) | Reference shell script |
| [31-direct-qa.sh](minimind/31-direct-qa.sh) | Reference shell script |
| [32-audit-sft.sh](minimind/32-audit-sft.sh) | Reference shell script |
| [33-prefix-ab.sh](minimind/33-prefix-ab.sh) | Reference shell script |
| [34-freeze-baseline.sh](minimind/34-freeze-baseline.sh) | Reference shell script |
| [35-prepare-sft-extra.sh](minimind/35-prepare-sft-extra.sh) | Reference shell script |
| [36-sft-extra-smoke32.sh](minimind/36-sft-extra-smoke32.sh) | Reference shell script |
| [37-sft-extra-pilot512.sh](minimind/37-sft-extra-pilot512.sh) | Reference shell script |
| [38-compare-sft2-pilot512.sh](minimind/38-compare-sft2-pilot512.sh) | Reference shell script |
| [39-sft-extra-full.sh](minimind/39-sft-extra-full.sh) | Reference shell script |
| [40-evaluate-sft.sh](minimind/40-evaluate-sft.sh) | Reference shell script |

### Proximal policy optimization

| Source | Type |
|---|---|
| [41-ppo-preflight.sh](minimind/41-ppo-preflight.sh) | Reference shell script |
| [42-ppo-smoke4.sh](minimind/42-ppo-smoke4.sh) | Reference shell script |
| [43-build.py](minimind/43-build.py) | Historical source generator |
| [43-ppo-pilot64-g256.sh](minimind/43-ppo-pilot64-g256.sh) | Reference shell script |
| [44-build.py](minimind/44-build.py) | Historical source generator |
| [44-ppo-pilot64-g384.sh](minimind/44-ppo-pilot64-g384.sh) | Reference shell script |
| [45-ppo-b1-01.sh](minimind/45-ppo-b1-01.sh) | Reference shell script |
| [45a-monitor-ppo-b1-01.sh](minimind/45a-monitor-ppo-b1-01.sh) | Reference shell script |
| [45b-ppo-status.sh](minimind/45b-ppo-status.sh) | Reference shell script |
| [46-verify-ppo.sh](minimind/46-verify-ppo.sh) | Reference shell script |
| [47-compare-dpo-grpo-ppo.sh](minimind/47-compare-dpo-grpo-ppo.sh) | Reference shell script |

### Agentic data and tool-call SFT

| Source | Type |
|---|---|
| [48-agentic-preflight.sh](minimind/48-agentic-preflight.sh) | Reference shell script |
| [49-agentic-data.sh](minimind/49-agentic-data.sh) | Reference shell script |
| [50-agentic-audit.sh](minimind/50-agentic-audit.sh) | Reference shell script |
| [50a-agentic-split.sh](minimind/50a-agentic-split.sh) | Reference shell script |
| [51-agentic-baseline.sh](minimind/51-agentic-baseline.sh) | Reference shell script |
| [51a-agentic-review.sh](minimind/51a-agentic-review.sh) | Reference shell script |
| [51b-tool-sft-preflight.sh](minimind/51b-tool-sft-preflight.sh) | Reference shell script |
| [51c-sft-coverage.sh](minimind/51c-sft-coverage.sh) | Reference shell script |
| [52-tool-sft-data.sh](minimind/52-tool-sft-data.sh) | Reference shell script |
| [53-tool-sft-smoke80.sh](minimind/53-tool-sft-smoke80.sh) | Reference shell script |
| [54-build.py](minimind/54-build.py) | Historical source generator |
| [54-tool-sft-pilot640.sh](minimind/54-tool-sft-pilot640.sh) | Reference shell script |
| [55-build.py](minimind/55-build.py) | Historical source generator |
| [55-eval-tool-pilot640.sh](minimind/55-eval-tool-pilot640.sh) | Reference shell script |
| [55a-review-tool-pilot640.sh](minimind/55a-review-tool-pilot640.sh) | Reference shell script |
| [56-build.py](minimind/56-build.py) | Historical source generator |
| [56-tool-sft-pair640.sh](minimind/56-tool-sft-pair640.sh) | Reference shell script |
| [57-build.py](minimind/57-build.py) | Historical source generator |
| [57-eval-tool-pair640.sh](minimind/57-eval-tool-pair640.sh) | Reference shell script |
| [58-build.py](minimind/58-build.py) | Historical source generator |
| [58-tool-sft-match640.sh](minimind/58-tool-sft-match640.sh) | Reference shell script |
| [59-build.py](minimind/59-build.py) | Historical source generator |
| [59-eval-tool-match640.sh](minimind/59-eval-tool-match640.sh) | Reference shell script |
| [60-build.py](minimind/60-build.py) | Historical source generator |
| [60-tool-sft-full3072.sh](minimind/60-tool-sft-full3072.sh) | Reference shell script |
| [61-build.py](minimind/61-build.py) | Historical source generator |
| [61-eval-tool-full3072.sh](minimind/61-eval-tool-full3072.sh) | Reference shell script |

### Math rewards and multi-call training

| Source | Type |
|---|---|
| [62-agentic-reward-audit.sh](minimind/62-agentic-reward-audit.sh) | Reference shell script |
| [63-math-reward-check.sh](minimind/63-math-reward-check.sh) | Reference shell script |
| [64-multicall-data.sh](minimind/64-multicall-data.sh) | Reference shell script |
| [65-build.py](minimind/65-build.py) | Historical source generator |
| [65-tool-sft-multicall640.sh](minimind/65-tool-sft-multicall640.sh) | Reference shell script |
| [66-build.py](minimind/66-build.py) | Historical source generator |
| [66-eval-multicall640.sh](minimind/66-eval-multicall640.sh) | Reference shell script |
| [66a-multicall-review.sh](minimind/66a-multicall-review.sh) | Reference shell script |
| [67-build.py](minimind/67-build.py) | Historical source generator |
| [67-tool-sft-replay1280.sh](minimind/67-tool-sft-replay1280.sh) | Reference shell script |
| [68-build.py](minimind/68-build.py) | Historical source generator |
| [68-eval-replay1280.sh](minimind/68-eval-replay1280.sh) | Reference shell script |

### Agentic optimization and evaluation

| Source | Type |
|---|---|
| [69-agentic-sampling.sh](minimind/69-agentic-sampling.sh) | Reference shell script |
| [70-agentic-backward.sh](minimind/70-agentic-backward.sh) | Reference shell script |
| [70-build.py](minimind/70-build.py) | Historical source generator |
| [71-agentic-update1.sh](minimind/71-agentic-update1.sh) | Reference shell script |
| [71-build.py](minimind/71-build.py) | Historical source generator |
| [72-agentic-pilot32.sh](minimind/72-agentic-pilot32.sh) | Reference shell script |
| [72-build.py](minimind/72-build.py) | Historical source generator |
| [73-agentic-paired.sh](minimind/73-agentic-paired.sh) | Reference shell script |
| [73-build.py](minimind/73-build.py) | Historical source generator |
| [74-agentic-error-review.sh](minimind/74-agentic-error-review.sh) | Reference shell script |
| [75-agentic-final-boundary.sh](minimind/75-agentic-final-boundary.sh) | Reference shell script |
| [75-build.py](minimind/75-build.py) | Historical source generator |
| [76-agentic-eos-ab.sh](minimind/76-agentic-eos-ab.sh) | Reference shell script |
| [76-build.py](minimind/76-build.py) | Historical source generator |
| [76a-agentic-eos-paired.sh](minimind/76a-agentic-eos-paired.sh) | Reference shell script |
| [76a-build.py](minimind/76a-build.py) | Historical source generator |
| [77-agentic-boundary-audit.sh](minimind/77-agentic-boundary-audit.sh) | Reference shell script |
| [78-agentic-final-ce.sh](minimind/78-agentic-final-ce.sh) | Reference shell script |
| [78-build.py](minimind/78-build.py) | Historical source generator |
| [79-agentic-ce6.sh](minimind/79-agentic-ce6.sh) | Reference shell script |
| [79-build.py](minimind/79-build.py) | Historical source generator |
| [80-agentic-pair-audit.sh](minimind/80-agentic-pair-audit.sh) | Reference shell script |
| [81-agentic-lf.sh](minimind/81-agentic-lf.sh) | Reference shell script |
| [81-build.py](minimind/81-build.py) | Historical source generator |
| [82-agentic-lf-audit.sh](minimind/82-agentic-lf-audit.sh) | Reference shell script |
| [83-agentic-lf-eos.sh](minimind/83-agentic-lf-eos.sh) | Reference shell script |
| [83-build.py](minimind/83-build.py) | Historical source generator |
| [84-agentic-he-validation.sh](minimind/84-agentic-he-validation.sh) | Reference shell script |
| [84-build.py](minimind/84-build.py) | Historical source generator |
| [85-agentic-he-regression.sh](minimind/85-agentic-he-regression.sh) | Reference shell script |
| [85-build.py](minimind/85-build.py) | Historical source generator |
| [86-agentic-regression-audit.sh](minimind/86-agentic-regression-audit.sh) | Reference shell script |
| [87-agentic-he-online128.sh](minimind/87-agentic-he-online128.sh) | Reference shell script |
| [87-build.py](minimind/87-build.py) | Historical source generator |
| [88-agentic-he-checkpoints.sh](minimind/88-agentic-he-checkpoints.sh) | Reference shell script |
| [88-build.py](minimind/88-build.py) | Historical source generator |
| [89-agentic-on30-audit.sh](minimind/89-agentic-on30-audit.sh) | Reference shell script |
| [90-agentic-mix1024.sh](minimind/90-agentic-mix1024.sh) | Reference shell script |
| [91-agentic-mix1024.sh](minimind/91-agentic-mix1024.sh) | Reference shell script |
| [91-build.py](minimind/91-build.py) | Historical source generator |
| [92-agentic-eval-mix1024.sh](minimind/92-agentic-eval-mix1024.sh) | Reference shell script |
| [92-build.py](minimind/92-build.py) | Historical source generator |
| [93-agentic-full-math.sh](minimind/93-agentic-full-math.sh) | Reference shell script |
| [93-build.py](minimind/93-build.py) | Historical source generator |
| [93a-resume.sh](minimind/93a-resume.sh) | Reference shell script |
| [94-build.py](minimind/94-build.py) | Historical source generator |
| [95-agentic-paired-audit.sh](minimind/95-agentic-paired-audit.sh) | Reference shell script |

### Model export and data filtering

| Source | Type |
|---|---|
| [96-agentic-export-full1280.sh](minimind/96-agentic-export-full1280.sh) | Reference shell script |
| [97-build.py](minimind/97-build.py) | Historical source generator |
| [98-chat-language-audit.sh](minimind/98-chat-language-audit.sh) | Reference shell script |
| [99-hangul-source-audit.sh](minimind/99-hangul-source-audit.sh) | Reference shell script |
| [100-prepare-filtered-data.sh](minimind/100-prepare-filtered-data.sh) | Reference shell script |

### vLLM inference and Agent API

| Source | Type |
|---|---|
| [101-vllm-preflight.sh](minimind/101-vllm-preflight.sh) | Reference shell script |
| [102-install-vllm.sh](minimind/102-install-vllm.sh) | Reference shell script |
| [103-vllm-smoke.sh](minimind/103-vllm-smoke.sh) | Reference shell script |
| [103a-tmux-log.sh](minimind/103a-tmux-log.sh) | Reference shell script |
| [103b-tmux-scroll.sh](minimind/103b-tmux-scroll.sh) | Reference shell script |
| [104-build.py](minimind/104-build.py) | Historical source generator |
| [104-vllm-eval.sh](minimind/104-vllm-eval.sh) | Reference shell script |
| [105-vllm-serve.sh](minimind/105-vllm-serve.sh) | Reference shell script |
| [106-vllm-tools.sh](minimind/106-vllm-tools.sh) | Reference shell script |
| [107-minimind-console.sh](minimind/107-minimind-console.sh) | Reference shell script |
| [108-vllm-triple-audit.sh](minimind/108-vllm-triple-audit.sh) | Reference shell script |
| [109-vllm-repair.sh](minimind/109-vllm-repair.sh) | Reference shell script |
| [110-minimind-console.sh](minimind/110-minimind-console.sh) | Reference shell script |
| [111-vllm-paired.sh](minimind/111-vllm-paired.sh) | Reference shell script |
| [112-vllm-audit.sh](minimind/112-vllm-audit.sh) | Reference shell script |
| [113-agent-api.sh](minimind/113-agent-api.sh) | Reference shell script |


## Historical Experiment Sources

| Experiment | Preserved source |
|---|---|
| Step 94 evaluation | [eval.sh](../experiments/tmux94_tUzrzexe/eval.sh) |
| Step 97 inference | [eval.sh](../experiments/tmux97_Tdil83AV/eval.sh) |
| Step 103c smoke test | [smoke.py](../experiments/vllm103c_KGTaXD3I/smoke.py) |
| Step 104 engine | [engine.py](../experiments/vllm104_dadf9744cf483ba6/engine.py) |
| Step 104 evaluation | [eval.sh](../experiments/vllm104_job_dadf9744cf483ba6/eval.sh) |
| Step 114 Agent client | [client.py](../experiments/vllm114_nx0GmvwY/client.py) |

Private SSH launchers and personal environment setup files remain
in the ignored local directory.

For the complete training architecture and development workflow,
see the [platform guide](../README.md).
