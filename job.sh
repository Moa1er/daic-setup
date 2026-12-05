#!/usr/bin/env bash

# replay one eligible failed sbatch submission after a cooldown.
job() (
    if [[ $# -lt 2 || $1 != sbatch ]]; then
        printf 'usage: job sbatch [options] script [script arguments]\n' >&2
        exit 2
    fi
    shift

    # submit the original argument list and normalize Slurm's job ID response.
    submit_job() {
        local submitted result=0
        submitted=$(command sbatch --parsable "$@" </dev/null) || result=$?
        if [[ "$submitted" =~ ^[0-9]+(\;[[:alnum:]_.-]+)?$ ]]; then
            printf '%s\n' "$submitted"
            return 0
        fi
        printf 'sbatch did not return a job ID: %s\n' "$submitted" >&2
        (( result )) && return "$result"
        return 2
    }

    # recognize states whose current attempt has ended.
    job_finished() {
        case "${1%% *}" in
            COMPLETED|FAILED|TIMEOUT|CANCELLED|OUT_OF_MEMORY|NODE_FAIL|BOOT_FAIL|DEADLINE|PREEMPTED|REVOKED) return 0 ;;
            *) return 1 ;;
        esac
    }

    # wait for one allocation and return its state, exit code, and end time.
    wait_for_job() {
        local id=$1 cluster=$2 queue records record_id state code end result active
        local -a target=()
        [[ -z "$cluster" ]] || target+=(--clusters="$cluster")
        while true; do
            if ! queue=$(command squeue "${target[@]}" --user="$UID" --states=all -h -o '%i|%T'); then
                sleep 15
                continue
            fi
            active=
            while IFS='|' read -r record_id state; do
                case "$record_id" in
                    "$id"_*|"$id"+*)
                        printf 'submitted job %s is an array or heterogeneous job; monitor it directly in Slurm\n' "$id" >&2
                        return 2
                        ;;
                    "$id") job_finished "$state" || active=yes ;;
                esac
            done <<< "$queue"

            if [[ -z "$active" ]] && records=$(SLURM_TIME_FORMAT=standard command sacct "${target[@]}" \
                -X -n -P -j "$id" -o JobID%40,State%32,ExitCode,End); then
                result=
                while IFS='|' read -r record_id state code end; do
                    case "$record_id" in
                        "$id"_*|"$id"+*)
                            printf 'submitted job %s is an array or heterogeneous job; monitor it directly in Slurm\n' "$id" >&2
                            return 2
                            ;;
                        "$id")
                            if job_finished "$state"; then
                                result="${state%% *}|$code|$end"
                            fi
                            ;;
                    esac
                done <<< "$records"
                if [[ -n "$result" ]]; then
                    printf '%s\n' "$result"
                    return 0
                fi
            fi
            sleep 15
        done
    }

    # confirm that exit 1 matches the known storage error in this job's own logs.
    has_storage_error() {
        local id=$1 cluster=$2 record_id directory stdout stderr log paths separator=$'\x1f'
        local -a target=()
        [[ -z "$cluster" ]] || target+=(--clusters="$cluster")
        paths=$(command sacct "${target[@]}" -X -n -P -j "$id" --expand-patterns --delimiter="$separator" \
            -o JobID%40,WorkDir%4096,StdOut%4096,StdErr%4096) || return 1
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
        done <<< "$paths"
        return 1
    }

    # decide whether a terminal record qualifies for the one automatic retry.
    can_retry() {
        case "$1" in
            TIMEOUT\|*|FAILED\|135:0\|*) return 0 ;;
            FAILED\|1:0\|*) has_storage_error "$2" "$3" ;;
            *) return 1 ;;
        esac
    }

    local submitted id cluster record latest
    submitted=$(submit_job "$@") || exit $?
    IFS=';' read -r id cluster <<< "$submitted"
    printf 'submitted job %s\n' "$id"
    record=$(wait_for_job "$id" "$cluster") || exit $?
    printf 'job %s finished (%s)\n' "$id" "$record"

    while can_retry "$record" "$id" "$cluster"; do
        printf 'waiting 10 minutes before retrying job %s\n' "$id"
        sleep 600 || exit $?
        latest=$(wait_for_job "$id" "$cluster") || exit $?
        if [[ "$record" != "$latest" ]]; then
            record=$latest
            printf 'job %s changed during the cooldown (%s)\n' "$id" "$record"
            continue
        fi
        submitted=$(submit_job "$@") || exit $?
        printf 'submitted retry %s for job %s\n' "${submitted%%;*}" "$id"
        IFS=';' read -r id cluster <<< "$submitted"
        record=$(wait_for_job "$id" "$cluster") || exit $?
        printf 'retry %s finished (%s)\n' "$id" "$record"
        break
    done

    [[ "$record" == COMPLETED\|* ]]
)

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    job "$@"
fi
