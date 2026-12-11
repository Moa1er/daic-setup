#!/usr/bin/env bash
#SBATCH --job-name=retry-check
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=2
#SBATCH --mem=512M
#SBATCH --time=00:12:00
#SBATCH --exclude=gpu03,gpu31

set -eu

# read the latest completed allocation record after Slurm releases the dependency.
read_job_outcome() {
    local id=$1 records record_id state code end
    records=$(TZ=UTC SLURM_TIME_FORMAT=standard sacct -X -n -P -j "$id" -o JobIDRaw,State%32,ExitCode,End) || return 1
    while IFS='|' read -r record_id state code end; do
        [[ "$record_id" == "$id" && "$end" == ????-??-??T??:??:?? ]] || continue
        state=${state%% *}
        case "$state" in
            COMPLETED|FAILED|TIMEOUT|CANCELLED|OUT_OF_MEMORY|NODE_FAIL|BOOT_FAIL|DEADLINE|PREEMPTED|REVOKED)
                printf '%s|%s|%s\n' "$state" "$code" "$end"
                return 0
                ;;
        esac
    done <<< "$records"
    return 1
}

# match the known storage failure in the original job's Slurm output or error log.
has_storage_error() {
    local id=$1 entries record_id directory stdout stderr log separator=$'\x1f'
    entries=$(sacct -X -n -P -j "$id" --expand-patterns --delimiter="$separator" \
        -o JobIDRaw,WorkDir%4096,StdOut%4096,StdErr%4096) || return 1
    while IFS="$separator" read -r record_id directory stdout stderr; do
        [[ "$record_id" == "$id" ]] || continue
        if [[ -z "$stdout" && -n "$directory" ]]; then
            stdout="$directory/slurm-$id.out"
        fi
        for log in "$stdout" "$stderr"; do
            if [[ -f "$log" && -r "$log" ]] &&
                grep -Eiq '(\[Errno 5\]|errno[[:space:]]*=[[:space:]]*5).*Input/output error' "$log"; then
                return 0
            fi
        done
    done <<< "$entries"
    return 1
}

# allow one replay after a timeout, exit 135, or the observed storage failure.
check_retry() {
    local id=$1 outcome="" state code end attempt end_seconds now_seconds remaining_seconds
    for ((attempt = 0; attempt < 12; attempt++)); do
        if outcome=$(read_job_outcome "$id"); then
            break
        fi
        sleep 5
    done
    if [[ -z "$outcome" ]]; then
        printf 'no terminal Slurm accounting record for job %s\n' "$id" >&2
        return 1
    fi
    IFS='|' read -r state code end <<< "$outcome"
    case "$state:$code" in
        TIMEOUT:*|FAILED:135:0) ;;
        FAILED:1:0)
            if ! has_storage_error "$id"; then
                printf 'job %s exited 1 without the known storage error\n' "$id"
                return 1
            fi
            ;;
        *)
            printf 'job %s ended as %s (%s); retry skipped\n' "$id" "$state" "$code"
            return 1
            ;;
    esac
    end_seconds=$(date -u -d "$end" +%s) || return 1
    now_seconds=$(date -u +%s) || return 1
    remaining_seconds=$((end_seconds + 600 - now_seconds))
    if (( remaining_seconds > 0 )); then
        sleep "$remaining_seconds" || return 1
        if [[ "$(read_job_outcome "$id")" != "$outcome" ]]; then
            printf 'job %s changed during the cooldown; retry skipped\n' "$id" >&2
            return 1
        fi
    fi
    printf 'retry approved for job %s (%s %s)\n' "$id" "$state" "$code"
}

original_id=${1-}
if [[ ! "$original_id" =~ ^[0-9]+$ ]]; then
    printf 'usage: slurm_retry_check.sh ORIGINAL_JOB_ID [CHECK_COMMAND [ARG ...]]\n' >&2
    exit 2
fi
shift
check_retry "$original_id" || exit 1

# let a caller add an eligibility check, for example validation of a training checkpoint.
if (( $# > 0 )); then
    "$@"
fi
