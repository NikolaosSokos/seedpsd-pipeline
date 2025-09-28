#!/bin/bash
set -euo pipefail

# ---------------- CONFIG ----------------
SCRIPT="/darrays/qc-working/scripts/update_data.sh"
MAX_JOBS=4   # how many years to process in parallel

# ---------------- USAGE ----------------
if [[ $# -ne 2 ]]; then
    echo "Usage: $0 START_YEAR END_YEAR"
    echo "Example: $0 2008 2023"
    exit 1
fi

START_YEAR=$1
END_YEAR=$2

# ---------------- CHECK ----------------
if [[ ! -x "$SCRIPT" ]]; then
    echo "ERROR: $SCRIPT not found or not executable"
    exit 1
fi

# ---------------- RUN ----------------
echo "Running update_data.sh for years $START_YEAR to $END_YEAR (max $MAX_JOBS in parallel)"

YEARS=$(seq $START_YEAR $END_YEAR)

if command -v parallel >/dev/null 2>&1; then
    echo "Using GNU parallel..."
    echo "$YEARS" | parallel -j "$MAX_JOBS" "bash $SCRIPT --year {}"
else
    echo "GNU parallel not found, using xargs..."
    echo "$YEARS" | xargs -n1 -P"$MAX_JOBS" -I{} bash "$SCRIPT" --year {}
fi
