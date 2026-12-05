#!/usr/bin/env bash

# locate the batch checker once, before a caller changes directory.
sretry_directory=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P) || return 1

# check the installation before submitting an original job.
sretry_check_available() {
    if [[ ! -r "$sretry_directory/slurm_retry_check.sh" ]]; then
        printf 'missing retry checker: %s/slurm_retry_check.sh\n' "$sretry_directory" >&2
        return 1
    fi
}

# submit one local job and return its Slurm job ID.
sretry_submit_batch() {
    local submitted
    submitted=$(SBATCH_WAIT=0 command sbatch --parsable "$@" </dev/null) || return
    if [[ ! "$submitted" =~ ^[0-9]+$ ]]; then
        printf 'expected a local Slurm job ID, got %s\n' "$submitted" >&2
        return 1
    fi
    printf '%s\n' "$submitted"
}

# queue a CPU-only check using the original job's account and partition.
sretry_submit_check() (
    local original_id=$1 log_path=$2 job_record record_id account partition original_name variable
    shift 2
    job_record=$(command squeue --jobs="$original_id" --states=all --noheader --format='%i|%a|%P|%j') || exit
    IFS='|' read -r record_id account partition original_name <<< "$job_record"
    if [[ "$record_id" != "$original_id" || "$job_record" == *$'\n'* || -z "$account" || -z "$partition" || -z "$original_name" ]]; then
        printf 'could not read the name, account and partition for a single local job %s\n' "$original_id" >&2
        exit 1
    fi

    # keep inherited submission settings from adding resources or dependencies to the checker.
    for variable in "${!SBATCH_@}"; do
        unset "$variable"
    done
    sretry_submit_batch --job-name="check_$original_name" --account="$account" --partition="$partition" \
        --dependency="afternotok:$original_id" --kill-on-invalid-dep=yes \
        --output="$log_path" "$sretry_directory/slurm_retry_check.sh" "$original_id" "$@"
)

# reject modes that conflict with scheduling an independent retry on the same cluster.
sretry_validate_arguments() {
    local argument option reserved short
    for argument; do
        case "$argument" in
            --) return 0 ;;
            --*)
                option=${argument%%=*}
                for reserved in --array --clusters --dependency --kill-on-invalid-dep --test-only --wait; do
                    if [[ "$reserved" == "$option"* ]]; then
                        printf 'sretry owns the retry dependency and requires an ordinary local submission; unsupported option: %s\n' "$argument" >&2
                        return 2
                    fi
                done
                ;;
            -?*)
                short=${argument#-}
                while [[ -n "$short" ]]; do
                    case "${short:0:1}" in
                        a|d|M|W)
                            printf 'sretry does not support this sbatch option: %s\n' "$argument" >&2
                            return 2
                            ;;
                        H|O|Q|k|s|v) short=${short:1} ;;
                        *) break ;;
                    esac
                done
                ;;
            :)
                printf 'sretry requires one Slurm allocation\n' >&2
                return 2
                ;;
        esac
    done
}

# queue one ordinary batch job and one conditional replay of its arguments.
sretry() (
    if (( $# == 0 )); then
        printf 'usage: sretry [sbatch options] script [script arguments]\n' >&2
        exit 2
    fi
    sretry_validate_arguments "$@" || exit
    sretry_check_available || exit

    local original_id check_id retry_id
    original_id=$(sretry_submit_batch "$@") || exit
    printf 'submitted original job %s\n' "$original_id"
    check_id=$(sretry_submit_check "$original_id" "$PWD/slurm-retry-check-%j.log") || exit
    printf 'submitted retry check %s for %s\n' "$check_id" "$original_id"
    retry_id=$(sretry_submit_batch --dependency="afterok:$check_id" --kill-on-invalid-dep=yes "$@") || exit
    printf 'submitted conditional retry %s for %s\n' "$retry_id" "$original_id"
)

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    sretry "$@"
fi
