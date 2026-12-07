#!/usr/bin/env bash
# Generate the CCDE background trajectories for integer x and v in (-15, -5).
set -euo pipefail

repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$repo_dir"

base_ini=gravity_models/CCDE.ini
output_dir=output/phase_space_negative_alpha

if [[ ! -x ./class ]]; then
    printf 'Build hi_class first with make class in %s.\n' "$repo_dir" >&2
    exit 1
fi

mkdir -p "$output_dir"
lock_dir="$output_dir/.running"
if ! mkdir "$lock_dir" 2>/dev/null; then
    printf 'Another sweep may be using %s.\n' "$output_dir" >&2
    exit 1
fi
trap 'rmdir "$lock_dir"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

finished=0
skipped=0
failed=0
for (( x = -14; x <= -6; x++ )); do
    for (( v = -14; v <= -6; v++ )); do
        run_dir="$output_dir/x${x}_v${v}"
        mkdir -p "$run_dir"
        next_ini="$run_dir/input.next.ini"
        ini="$run_dir/input.ini"
        background="$run_dir/run_background.dat"
        complete="$run_dir/.complete"

        # Start with the active CCDE example and replace only sweep/output settings.
        awk '!/^[[:space:]]*(parameters_smg|root|overwrite_root|output|k_output_values|write_background|output_background_smg)[[:space:]]*=/' "$base_ini" > "$next_ini"
        {
            printf '\nparameters_smg = %d, %d, 1., 1.0, -0.05, 2.1\n' "$x" "$v"
            printf 'root = %s/run\n' "$run_dir"
            printf 'overwrite_root = yes\nwrite_background = yes\noutput_background_smg = 2\n'
        } >> "$next_ini"

        if [[ -f "$complete" && -s "$background" ]] && cmp -s "$ini" "$next_ini"; then
            rm -f "$next_ini"
            skipped=$((skipped + 1))
            printf 'x=%3d v=%3d  already complete\n' "$x" "$v"
            continue
        fi

        rm -f "$complete" "$background"
        mv "$next_ini" "$ini"
        if ./class "$ini" > "$run_dir/class.log" 2>&1 && [[ -s "$background" ]]; then
            touch "$complete"
            finished=$((finished + 1))
            printf 'x=%3d v=%3d  complete\n' "$x" "$v"
        else
            failed=$((failed + 1))
            printf 'x=%3d v=%3d  failed (%s/class.log)\n' "$x" "$v" "$run_dir" >&2
        fi
    done
done

printf '\n%s completed, %s already present, %s failed. Outputs in %s/%s\n' \
    "$finished" "$skipped" "$failed" "$repo_dir" "$output_dir"
if (( failed > 0 )); then
    exit 1
fi
