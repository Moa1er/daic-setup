# DAIC job utilities

## Job statistics

`run_stats.sh` reads Slurm accounting records for your completed and timed-out jobs, including individual array tasks. It prints them in start-date order with the wall-clock time, CPU use, RAM and GPU memory reported by Slurm.

### Download and run

On a Slurm login node, download the script with `wget` and run it with Bash. The script uses `sacct`, Python 3.6 or newer, and `column`.

```bash
wget -O run_stats.sh https://raw.githubusercontent.com/Moa1er/daic-setup/main/run_stats.sh
bash run_stats.sh
```

To make `run_stats` available in your current Bash session, source the downloaded file.

```bash
source ./run_stats.sh
run_stats
```

### Reading the report

- `WALL%` is elapsed time divided by the time limit. `CPU%` is recorded CPU time divided by elapsed time times allocated CPUs. Slurm can undercount CPU time for steps killed by a timeout.
- `MAX_RAM_GiB` is the largest step-level `mem` total Slurm reports. That total adds task high-water marks, which can occur at different times. `RAM%` divides this value by the job's allocated memory.
- `MAX_VRAM_GiB` is the largest reported `gres/gpumem` high-water mark across steps. This depends on GPU accounting support. Unavailable or unrecorded memory values display as `n/a`.

The report stays in your terminal unless you redirect it. For field definitions, see the [Slurm accounting manual](https://slurm.schedmd.com/sacct.html) and [GPU accounting documentation](https://slurm.schedmd.com/gres.html#Accounting).

## Retry a failed job once

`sretry` submits one Slurm job and queues one conditional replay. It returns
the three job IDs after submission, so you can disconnect. If the original
fails, a CPU-only check approves a timeout, `FAILED 135:0`, or `FAILED 1:0`
with a readable storage I/O error (`errno 5`). It releases the retry at least
10 minutes after the failure. Successful originals have both dependent jobs
cancelled automatically.

```bash
mkdir -p "$HOME/.config/daic"
wget -O "$HOME/.config/daic/sretry.sh" https://raw.githubusercontent.com/Moa1er/daic-setup/main/sretry.sh
wget -O "$HOME/.config/daic/slurm_retry_check.sh" https://raw.githubusercontent.com/Moa1er/daic-setup/main/slurm_retry_check.sh
source "$HOME/.config/daic/sretry.sh"
sretry --exclude=gpu31 my_job.sh
```

Run the submission on a DAIC login node. `sretry` takes a single local batch
file or `--wrap` command. Use ordinary `sbatch` for arrays, heterogeneous
jobs, `--wait`, or custom submission dependencies. Put `--` before the batch
file if a script argument uses a reserved Slurm option name.

Each original has two extra pending jobs. The check uses the original account
and partition and needs access to Slurm accounting and the original logs. A
replay starts the script at its entry point. Keep the inputs available and let
the script handle saved checkpoints and partial outputs. Use `%j` in custom
log paths to keep logs for both attempts.

Written with OpenAI Codex. Released under the [MIT License](LICENSE).
