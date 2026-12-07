#!/usr/bin/env bash
# Compute unlensed and lensed CMB TT for the negative-alpha phase-space grid.
set -euo pipefail

repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$repo_dir"

base_ini=gravity_models/CCDE.ini
cmb_ini=DataGenerator/cmb/CCDE_CMB.ini
output_dir=output/phase_space_tt_negative_alpha
l_max=2500

if [[ ! -x ./class ]]; then
    printf 'Build hi_class first with make class in %s.\n' "$repo_dir" >&2
    exit 1
fi

# Use the existing CMB precision settings with the phase-space model inputs.
precision_keys='k_per_decade_for_pk|l_logstep|l_linstep|perturbations_sampling_stepsize|l_switch_limber|accurate_lensing|delta_l_max|k_max_tau0_over_l_max'
precision=$(awk -v keys="$precision_keys" '$0 ~ ("^[[:space:]]*(" keys ")[[:space:]]*=")' "$cmb_ini")
overrides="parameters_smg|root|overwrite_root|output|lensing|l_max_scalars|format|k_output_values|write_background|output_background_smg|$precision_keys"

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
        ini="$run_dir/input.ini"
        next_ini="$run_dir/input.next.ini"
        unlensed="$run_dir/run_cl.dat"
        lensed="$run_dir/run_cl_lensed.dat"
        complete="$run_dir/.complete"

        awk -v keys="$overrides" '$0 !~ ("^[[:space:]]*(" keys ")[[:space:]]*=")' "$base_ini" > "$next_ini"
        {
            printf '\nparameters_smg = %d, %d, 1., 1.0, -0.05, 2.1\n' "$x" "$v"
            printf 'root = %s/run\noverwrite_root = yes\n' "$run_dir"
            printf 'output = tCl,pCl,lCl\nlensing = yes\nl_max_scalars = %d\n' "$l_max"
            # CAMB output puts TT D_ell directly in microkelvin squared.
            printf 'format = camb\nwrite_background = no\n%s\n' "$precision"
        } >> "$next_ini"

        if [[ -f "$complete" && -s "$unlensed" && -s "$lensed" ]] && cmp -s "$ini" "$next_ini"; then
            rm -f "$next_ini"
            skipped=$((skipped + 1))
            printf 'x=%3d v=%3d  already complete\n' "$x" "$v"
            continue
        fi

        rm -f "$complete" "$unlensed" "$lensed"
        mv "$next_ini" "$ini"
        if ./class "$ini" > "$run_dir/class.log" 2>&1 && [[ -s "$unlensed" && -s "$lensed" ]]; then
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
