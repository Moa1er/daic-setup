#!/usr/bin/env bash

# summarize the current user's completed and timed-out Slurm jobs.
run_stats() (
    set -o pipefail

    local user_id
    user_id=$(id -u) || return

    SLURM_TIME_FORMAT=standard sacct --array --user="$user_id" -S 2000-01-01 -E now -n -P --noconvert \
        -s COMPLETED,TIMEOUT \
        -o JobID,State%20,Elapsed,ElapsedRaw,Timelimit,TimelimitRaw,AllocCPUS,TotalCPU,AllocTRES%512,TRESUsageInTot%512,TRESUsageInMax%512,Start,NodeList%80,JobName%80 |
    python3 -c '
import re
import sys


def memory_bytes(tres, resource, default_unit):
    """read a Slurm memory counter in bytes, for example mem=1G is 1073741824."""
    match = re.search(
        rf"(?:^|,){re.escape(resource)}=(\d+(?:\.\d+)?)([BKMGTPE]?)(?:,|$)", tres
    )
    if not match:
        return 0
    amount, unit = match.groups()
    return float(amount) * 1024 ** "BKMGTPE".index(unit or default_unit)


def seconds(duration):
    """convert a Slurm duration to seconds, for example 01:30 becomes 90."""
    days, _, clock = duration.rpartition("-")
    total = 0
    for part in clock.split(":"):
        total = 60 * total + float(part)
    return 86400 * int(days or 0) + total


def percent(used, capacity):
    """format a fraction as a percentage, for example 1 out of 4 becomes 25.0%."""
    if used is None or capacity <= 0:
        return "n/a"
    return f"{100 * used / capacity:.1f}%"


def gibibytes(byte_count):
    """format a memory peak in GiB, for example 1073741824 becomes 1.00."""
    return f"{byte_count / 1024**3:.2f}" if byte_count else "n/a"


jobs, peak_ram, peak_vram = {}, {}, {}
for line in sys.stdin:
    row = line.rstrip("\r\n").split("|", 13)
    job, _, step = row[0].partition(".")
    if step:
        ram = memory_bytes(row[9], "mem", "B")
        vram = memory_bytes(row[10], "gres/gpumem", "B")
        peak_ram[job] = max(peak_ram.get(job, 0), ram)
        peak_vram[job] = max(peak_vram.get(job, 0), vram)
    else:
        jobs[job] = row

print("JOB", "DATE", "STATE", "NODE", "RUNTIME", "LIMIT", "WALL%", "CPU%",
      "RAM%", "MAX_RAM_GiB", "MAX_VRAM_GiB", "NAME", sep="\t")
for job, row in sorted(jobs.items(), key=lambda item: item[1][11]):
    _, state, elapsed, runtime, limit, minutes, cpus, cpu, allocation, _, _, start, node, name = row
    runtime, cpus = int(runtime or 0), int(cpus or 0)
    wall_limit = 60 * int(minutes) if minutes.isdigit() and limit[:1].isdigit() else 0
    cpu_seconds = seconds(cpu) if cpu[:1].isdigit() else None
    ram = peak_ram.get(job, 0)
    name = "".join(character if character.isprintable() else " " for character in name)
    print(job, start[:10] or "n/a", state.partition(" ")[0] or "n/a", node or "n/a",
          elapsed or "n/a", limit or "n/a",
          percent(runtime, wall_limit),
          percent(cpu_seconds, runtime * cpus),
          percent(ram or None, memory_bytes(allocation, "mem", "M")),
          gibibytes(ram), gibibytes(peak_vram.get(job, 0)),
          name or "n/a", sep="\t")
' | column -t -s $'\t'
)

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    run_stats
fi
