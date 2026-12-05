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

`job.sh` watches a single `sbatch` submission and repeats the same command once
after a 10-minute cooldown if the job times out, exits `135:0`, or exits `1:0`
with a readable storage I/O error (`errno 5`) in its Slurm logs. The retry has a
new job ID. Use `%j` in custom log paths to keep both attempts' output.

```bash
wget -O job.sh https://raw.githubusercontent.com/Moa1er/daic-setup/main/job.sh
source ./job.sh
job sbatch --exclude=gpu31 my_job.sh "argument with spaces"
```

Run the wrapper on a DAIC login node, in a `screen` session if disconnecting.
It accepts single-job batch files or `--wrap` commands. A replay starts the same
script from its entry point, so checkpoint recovery and handling partial outputs
belong in that script. Use ordinary `sbatch` for arrays and heterogeneous jobs.

`slurm_retry_demo.sh` uses a shared marker directory to exit `135` after 20
seconds on its first attempt and succeed on the retry. From a shared directory,
create a fresh marker path for every demonstration:

```bash
wget -O slurm_retry_demo.sh https://raw.githubusercontent.com/Moa1er/daic-setup/main/slurm_retry_demo.sh
demo_dir=$(mktemp -d "$PWD/retry-demo.XXXXXX")
job sbatch --account=YOUR_ACCOUNT --partition=YOUR_PARTITION \
    slurm_retry_demo.sh "$demo_dir/first-attempt"
```

Written with OpenAI Codex. Released under the [MIT License](LICENSE).
