# MiniMind scripts for Linux

[Platform guide](../README.md) · [Script checksums](SHA256SUMS)

Run one command at a time from this directory on the Linux GPU host.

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
| [00](./00-inventory.sh) | `./00-inventory.sh` | Verify the 62 script checksums. |
| [01](./01-install.sh) | `./01-install.sh` | Prepare the pinned source, Python 3.11 environment and CUDA dependencies. |
| [00a](./00a-verify-source.sh) | `./00a-verify-source.sh` | Verify the source revision and tracked training files after 01. |
| [01a](./01a-environment-check.sh) | `./01a-environment-check.sh` | Test BF16 forward and backward computation. |

## Pretraining

| Source | Command | Purpose |
|---|---|---|
| [02](./02-dataset.sh) | `./02-dataset.sh` | Download or verify the pretraining dataset. |
| [02a](./02a-pretrain-smoke.sh) | `./02a-pretrain-smoke.sh` | Smoke test on 32 samples. |
| [02b](./02b-pretrain-pilot.sh) | `./02b-pretrain-pilot.sh` | Pilot on 512 samples. |
| [02c](./02c-pretrain-benchmark.sh) | `./02c-pretrain-benchmark.sh` | Optional benchmark of batch sizes 4 and 8. |
| [03](./03-pretrain.sh) | `./03-pretrain.sh` | Start full pretraining in tmux. |
| [04](./04-monitor.sh) | `./04-monitor.sh` | Follow the training log. |
| [04a](./04a-attach-readonly.sh) | `./04a-attach-readonly.sh` | Attach read-only to tmux. Detach with Ctrl+B then D. |
| [04b](./04b-pretrain-throughput.sh) | `./04b-pretrain-throughput.sh` | Measure throughput over 180 seconds while training. |
| [04c](./04c-inspect-pretrain-recovery.sh) | `./04c-inspect-pretrain-recovery.sh` | Inspect logs and checkpoint steps before recovery. |
| [05](./05-verify-pretrain.sh) | `./05-verify-pretrain.sh` | Verify exported weights, checkpoint and optimizer updates. |
| [05a](./05a-pretrain-forward.sh) | `./05a-pretrain-forward.sh` | Check the forward pass for finite logits. |

## Supervised fine-tuning

| Source | Command | Purpose |
|---|---|---|
| [06](./06-sft-dataset.sh) | `./06-sft-dataset.sh` | Fetch and verify the SFT dataset. |
| [07](./07-sft-smoke32.sh) | `./07-sft-smoke32.sh` | Smoke test on 32 samples. |
| [08](./08-sft-pilot512.sh) | `./08-sft-pilot512.sh` | Pilot on 512 samples. |
| [09](./09-sft-b4-01.sh) | `./09-sft-b4-01.sh` | Start round 1 from pretraining. |
| [09a](./09a-sft-official-inference.sh) | `./09a-sft-official-inference.sh` | Run upstream inference on round 1. |
| [09b](./09b-sft-temperature.sh) | `./09b-sft-temperature.sh` | Compare sampling temperatures. |
| [09c](./09c-sft-repetition.sh) | `./09c-sft-repetition.sh` | Compare repetition penalties. |
| [10](./10-resume-sft-b4-01.sh) | `./10-resume-sft-b4-01.sh` | Resume interrupted round 1 only. |
| [10a](./10a-sft-round2-preflight.sh) | `./10a-sft-round2-preflight.sh` | Verify the inputs for round 2. |
| [11](./11-sft-b4-02.sh) | `./11-sft-b4-02.sh` | Start round 2 from round 1. |
| [11a](./11a-inspect-sft-b4-02.sh) | `./11a-inspect-sft-b4-02.sh` | Inspect round 2 progress and checkpoint. |
| [11b](./11b-linux-events.sh) | `./11b-linux-events.sh` | Inspect Linux reboot history and kernel logs. |
| [12](./12-resume-sft-b4-02.sh) | `./12-resume-sft-b4-02.sh` | Resume interrupted round 2 only. |
| [12a](./12a-cluster-health.sh) | `./12a-cluster-health.sh` | Optional cluster checks with configured kubectl. |
| [12b](./12b-verify-sft-runs.sh) | `./12b-verify-sft-runs.sh` | Verify both completed SFT runs. |
| [13](./13-compare-sft.sh) | `./13-compare-sft.sh` | Compare outputs from both rounds. |
| [13a](./13a-sft-comparison-report.sh) | `./13a-sft-comparison-report.sh` | Show the latest comparison log. |

## Direct preference optimization

| Source | Command | Purpose |
|---|---|---|
| [14](./14-dpo-dataset.sh) | `./14-dpo-dataset.sh` | Fetch and verify the preference dataset. |
| [14a](./14a-dpo-inspect.sh) | `./14a-dpo-inspect.sh` | Inspect pair count and trainer options. |
| [15](./15-dpo-smoke32.sh) | `./15-dpo-smoke32.sh` | Smoke test on 32 pairs. |
| [16](./16-dpo-pilot512.sh) | `./16-dpo-pilot512.sh` | Pilot on 512 pairs. |
| [16a](./16a-pilot-reports.sh) | `./16a-pilot-reports.sh` | Read all four SFT and DPO trial logs. |
| [17](./17-dpo-split.sh) | `./17-dpo-split.sh` | Create a held-out split using both 15 and 16 to exclude pilot prompts from validation. |
| [18](./18-dpo-b2-01.sh) | `./18-dpo-b2-01.sh "$split"` | Start DPO from SFT round 2. |
| [19](./19-resume-dpo-b2-01.sh) | `./19-resume-dpo-b2-01.sh "$split"` | Resume interrupted DPO only. |
| [20](./20-verify-dpo.sh) | `./20-verify-dpo.sh "$split"` | Validate DPO artifacts against the split. |
| [21](./21-compare-dpo.sh) | `./21-compare-dpo.sh` | Compare SFT and DPO outputs. |
| [21a](./21a-dpo-final-check.sh) | `./21a-dpo-final-check.sh` | Check DPO completion and hashes. |
| [21b](./21b-dpo-heldout.sh) | `./21b-dpo-heldout.sh "$split"` | Measure held-out loss, relative wins and margin. |

## Monitoring

| Source | Command | Purpose |
|---|---|---|
| [22](./22-watch-gpu.sh) | `./22-watch-gpu.sh` | Watch GPU usage. |
| [23](./23-follow-log.sh) | `./23-follow-log.sh sft_b4_02` | Follow a run by name. Default is dpo_b2_01. |
| [23a](./23a-run-status.sh) | `./23a-run-status.sh` | Show tmux, GPU and recent job logs. |
| [23b](./23b-follow-grpo-log.sh) | `./23b-follow-grpo-log.sh` | Follow the full GRPO log. |

## AI feedback and group relative policy optimization

| Source | Command | Purpose |
|---|---|---|
| [24a](./24a-rlaif-preflight.sh) | `./24a-rlaif-preflight.sh` | Check DPO weights, disk and GPU. |
| [24b](./24b-rlaif-download.sh) | `./24b-rlaif-download.sh` | Download and verify RLAIF data. |
| [24c](./24c-rlaif-inspect.sh) | `./24c-rlaif-inspect.sh` | Inspect the six malformed records. |
| [24d](./24d-rlaif-clean.sh) | `./24d-rlaif-clean.sh` | Remove six invalid rows and prepare trial samples from 19,496 prompts. |
| [24e](./24e-reward-download.sh) | `./24e-reward-download.sh` | Fetch and verify the InternLM2 reward model. |
| [24f](./24f-reward-score.sh) | `./24f-reward-score.sh` | Prepare scoring dependencies and inspect four margins. Positive favors the preferred answer. |
| [24g](./24g-grpo-smoke4.sh) | `./24g-grpo-smoke4.sh` | Smoke test on four prompts. |
| [24h](./24h-grpo-pilot64-g128.sh) | `./24h-grpo-pilot64-g128.sh` | Pilot on 64 prompts with a 128-token cap. |
| [24i](./24i-grpo-pilot64-g256.sh) | `./24i-grpo-pilot64-g256.sh` | Repeat with a 256-token cap. |
| [24j](./24j-grpo-pilot64-g512.sh) | `./24j-grpo-pilot64-g512.sh` | Repeat with a 512-token cap. |
| [24k](./24k-grpo-compare.sh) | `./24k-grpo-compare.sh` | Check identical pilot inputs and compare recent response lengths. |
| [25](./25-grpo-split.sh) | `./25-grpo-split.sh` | Use samples from 24g through 24j to split 18,521 training and 975 validation prompts. |
| [26](./26-grpo-b1-01.sh) | `./26-grpo-b1-01.sh` | Start a new GRPO run with two responses per prompt, a 256-token cap and checkpoints every 256 steps. |
| [27](./27-monitor-grpo-b1-01.sh) | `./27-monitor-grpo-b1-01.sh` | Watch GRPO progress, GPU and checkpoints. Ctrl+C exits the monitor. |
