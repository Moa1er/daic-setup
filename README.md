# DAIC job statistics

`run_stats.sh` reads Slurm accounting records for your completed and timed-out jobs, including individual array tasks. It prints them in start-date order with the wall-clock time, CPU use, RAM and GPU memory reported by Slurm.

## Download and run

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

## Reading the report

- `WALL%` is elapsed time divided by the time limit. `CPU%` is recorded CPU time divided by elapsed time times allocated CPUs. Slurm can undercount CPU time for steps killed by a timeout.
- `MAX_RAM_GiB` is the largest step-level `mem` total Slurm reports. That total adds task high-water marks, which can occur at different times. `RAM%` divides this value by the job's allocated memory.
- `MAX_VRAM_GiB` is the largest reported `gres/gpumem` high-water mark across steps. This depends on GPU accounting support. Unavailable or unrecorded memory values display as `n/a`.

The report stays in your terminal unless you redirect it. For field definitions, see the [Slurm accounting manual](https://slurm.schedmd.com/sacct.html) and [GPU accounting documentation](https://slurm.schedmd.com/gres.html#Accounting).

Written with OpenAI Codex. Released under the [MIT License](LICENSE).
