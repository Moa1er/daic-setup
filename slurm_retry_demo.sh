#!/usr/bin/env bash
#SBATCH --job-name=retry-demo
#SBATCH --cpus-per-task=2
#SBATCH --mem=512M
#SBATCH --time=00:02:00
#SBATCH --exclude=gpu31

# fail after 20 seconds on the first attempt and succeed on the retry.
set -eu

marker=${1-}
if [[ "$#" != 1 || -z "$marker" ]]; then
    printf 'usage: sbatch slurm_retry_demo.sh /shared/path/first-attempt\n' >&2
    exit 2
fi

if mkdir -- "$marker" 2>/dev/null; then
    printf 'first attempt: waiting 20 seconds before exiting 135\n'
    sleep 20
    exit 135
elif [[ -d "$marker" ]]; then
    printf 'second attempt: found the first attempt marker; success\n'
else
    printf 'could not create the attempt marker at %s\n' "$marker" >&2
    exit 2
fi
