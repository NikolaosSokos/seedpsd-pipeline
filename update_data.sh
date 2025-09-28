#!/bin/bash
set -euo pipefail

# ---------------- CONFIG ----------------
SDS_DIR="/darrays/delldata3-thiseio"
BATCH_SIZE=1000   # smaller batches for daily updates
MAX_CPU=6
TMPDIR="/tmp/update_daily"

# Logging
LOGDIR="/darrays/qc-working/logs"
mkdir -p "$LOGDIR"
SCRIPT_NAME=$(basename "$0" .sh)
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOGFILE="$LOGDIR/${SCRIPT_NAME}_${TIMESTAMP}.log"

# Regex filter for seismic channels
CHANNEL_REGEX='(HH|BH|EH|HN|BN|EN)'

# ---------------- PARSE ARGS ----------------
MODE="yesterday"
TARGET_DATE=""
TARGET_YEAR=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --date)
            TARGET_DATE="$2"
            MODE="date"
            shift 2
            ;;
        --year)
            TARGET_YEAR="$2"
            MODE="year"
            shift 2
            ;;
        *)
            echo "Unknown option: $1"
            echo "Usage: $0 [--date YYYY-MM-DD] [--year YYYY]"
            exit 1
            ;;
    esac
done

# ---------------- FETCH CHANNEL LIST ----------------
echo "[$(date)] Fetching advertised channels..." | tee -a "$LOGFILE"
uv run /darrays/qc-working/scripts/parse_channels.py

if [[ ! -f valid_channels.txt ]]; then
    echo "[$(date)] ERROR: valid_channels.txt not created" | tee -a "$LOGFILE"
    exit 1
fi

grep -E "\.${CHANNEL_REGEX}" valid_channels.txt > "$TMPDIR/filtered_channels.txt" || true
TOTAL_CHANNELS=$(wc -l <"$TMPDIR/filtered_channels.txt")

echo "[$(date)] Channels matching regex: $TOTAL_CHANNELS" | tee -a "$LOGFILE"
if [[ "$TOTAL_CHANNELS" -eq 0 ]]; then
    echo "[$(date)] No valid channels found. Exiting." | tee -a "$LOGFILE"
    exit 0
fi

# ---------------- FUNCTIONS ----------------
process_day() {
    local DATE_STR="$1"
    local YMD=$(date -d "$DATE_STR" +"%Y-%m-%d")
    local YJ=$(date -d "$DATE_STR" +"%Y.%j")
    local YEAR=$(echo "$YJ" | cut -d. -f1)
    local DOY=$(echo "$YJ" | cut -d. -f2)

    echo "[$(date)] Processing $YMD (YEAR=$YEAR, DOY=$DOY)" | tee -a "$LOGFILE"

    TMPFILE="$TMPDIR/mseed_${YEAR}_${DOY}.txt"
    : > "$TMPFILE"

    while read -r code; do
        NET=$(echo "$code" | cut -d. -f1)
        STA=$(echo "$code" | cut -d. -f2)
        LOC=$(echo "$code" | cut -d. -f3)
        CHA=$(echo "$code" | cut -d. -f4)

        find "$SDS_DIR/$YEAR/$NET/$STA" \
            -type f -name "${NET}.${STA}.${LOC}.${CHA}.D.${YEAR}.${DOY}" \
            >> "$TMPFILE" || true
    done < "$TMPDIR/filtered_channels.txt"

    TOTAL_FILES=$(wc -l <"$TMPFILE")
    echo "[$(date)] Found $TOTAL_FILES MiniSEED files for $YMD." | tee -a "$LOGFILE"

    if [[ "$TOTAL_FILES" -eq 0 ]]; then
        return
    fi

    rm -f "$TMPDIR"/mseed_batch_* || true
    split -l "$BATCH_SIZE" "$TMPFILE" "$TMPDIR/mseed_batch_"
    BATCHES=$(ls "$TMPDIR"/mseed_batch_* | wc -l)
    echo "[$(date)] Created $BATCHES batch files for $YMD." | tee -a "$LOGFILE"

    i=0
    for BATCH in "$TMPDIR"/mseed_batch_*; do
        i=$((i+1))
        echo "[$(date)] Processing batch $i/$BATCHES ..." | tee -a "$LOGFILE"
        if seedpsd-cli data mseed --list "$BATCH" --parallel --max-cpu "$MAX_CPU" >>"$LOGFILE" 2>&1; then
            echo "[$(date)] Success batch $i" | tee -a "$LOGFILE"
        else
            echo "[$(date)] Failed batch $i" | tee -a "$LOGFILE"
        fi
    done
}

# ---------------- MAIN ----------------
case "$MODE" in
    yesterday)
        process_day "yesterday"
        ;;
    date)
        process_day "$TARGET_DATE"
        ;;
    year)
        DAYS=$(seq 1 366)
        for d in $DAYS; do
            DATE_STR="$TARGET_YEAR-01-01 +$((d-1)) days"
            # stop if date goes beyond year
            Y=$(date -d "$DATE_STR" +%Y)
            [[ "$Y" != "$TARGET_YEAR" ]] && break
            process_day "$DATE_STR"
        done
        ;;
esac

echo "[$(date)] Update complete." | tee -a "$LOGFILE"
