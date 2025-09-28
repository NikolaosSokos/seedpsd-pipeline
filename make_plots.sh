#!/bin/bash
set -euo pipefail

# Force unbuffered output (so progress prints immediately)
if [ -z "${UNBUFFERED:-}" ]; then
    SCRIPT_PATH="$(realpath "$0")"
    export UNBUFFERED=1
    exec stdbuf -oL -eL "$SCRIPT_PATH" "$@"
fi

# ---------------- CONFIG ----------------
IMAGES_ROOT="/darrays/qc-working/images"
LOGDIR="/darrays/qc-working/logs"
DPI="110"
CHANNEL_REGEX='\.((HH|BH|EH|HN|BN|EN)[A-Z0-9]*)$'
CHANNEL_START_JSON="/darrays/qc-working/scripts/channel_start.json"

mkdir -p "$IMAGES_ROOT" "$LOGDIR"

MAX_JOBS=$(command -v nproc >/dev/null 2>&1 && nproc || echo 4)

start_time=$(date)
LOGFILE="$LOGDIR/make_plots_$(date +%Y%m%d_%H%M%S).log"
echo "==== Channel plot generation started at $start_time ===="
echo "Using $MAX_JOBS parallel jobs"
echo "Full log at: $LOGFILE"
echo

NET_FILTER="${1:-}"
LIMIT="${2:-}"

# ---------------- GET ADVERTISED CHANNELS ----------------
echo "Fetching advertised channels... (see log for details)"
uv run /darrays/qc-working/scripts/parse_all.py \
    > "$LOGDIR/parse_all_$(date +%Y%m%d_%H%M%S).log" 2>&1

if [[ ! -f advertised_channels.txt ]]; then
    echo "ERROR: advertised_channels.txt not created"
    exit 1
fi
if [[ ! -f "$CHANNEL_START_JSON" ]]; then
    echo "ERROR: $CHANNEL_START_JSON not created by parse_all.py"
    exit 1
fi

grep -E "$CHANNEL_REGEX" advertised_channels.txt > /tmp/advertised_filtered.txt

seedpsd-cli content list-source \
  | awk -F'|' '{print $2}' | awk '{print $1}' \
  > /tmp/seedpsd_channels.txt

comm -12 <(sort /tmp/advertised_filtered.txt) <(sort /tmp/seedpsd_channels.txt) > /tmp/nscl_pairs.txt

if [ -n "$NET_FILTER" ]; then
    grep "^${NET_FILTER}\." /tmp/nscl_pairs.txt > /tmp/nscl_pairs.filtered
    mv /tmp/nscl_pairs.filtered /tmp/nscl_pairs.txt
fi

if [ -n "$LIMIT" ]; then
    head -n "$LIMIT" /tmp/nscl_pairs.txt > /tmp/nscl_pairs.head
    mv /tmp/nscl_pairs.head /tmp/nscl_pairs.txt
fi

total_channels=$(wc -l < /tmp/nscl_pairs.txt)
echo "Collected $total_channels valid advertised+ingested channel(s)."
echo

# ---------------- DATE RANGES ----------------
END_DATE=$(date -d "7 days ago" +%Y-%m-%d)
WEEK_START=$(date -d "$END_DATE -6 days" +%Y-%m-%d)
TWO_WEEKS_START=$(date -d "$END_DATE -13 days" +%Y-%m-%d)
MONTH_START=$(date -d "$END_DATE -29 days" +%Y-%m-%d)
YEAR_START=$(date -d "$END_DATE -364 days" +%Y-%m-%d)

# ---------------- PROGRESS COUNTER ----------------
PROGRESS_FILE="/tmp/make_plots_progress"
echo 0 > "$PROGRESS_FILE"

# ---------------- FUNCTIONS ----------------
run_plot () {
  local NET="$1" STA="$2" LOC="$3" CHA="$4" OUTPATH="$5" FROM="$6" TO="$7" FINAL="$8"
  local TMPDIR="$OUTPATH/image_tmp"
  mkdir -p "$TMPDIR"

  seedpsd-cli psd histogram "$NET" "$STA" "$LOC" "$CHA" "$FROM" "$TO" \
    --output "$TMPDIR" --format jpg --outdated >>"$LOGFILE" 2>&1

  local NEWIMG
  NEWIMG="$(ls -1t "$TMPDIR"/*histogram*.jpg 2>/dev/null | head -n 1 || true)"
  if [ -n "$NEWIMG" ]; then
    mv -f "$NEWIMG" "$OUTPATH/$FINAL"
    echo "[OK] $NET.$STA.$LOC.$CHA ? $FINAL" >>"$LOGFILE"
  else
    echo "[WARN] No new image for $NET.$STA.$LOC.$CHA ($FINAL)" >>"$LOGFILE"
  fi

  rm -rf "$TMPDIR"
}

gen_channel () {
  local NSCL="$1"
  local NET STA LOC CHA
  NET="$(echo "$NSCL" | cut -d. -f1)"
  STA="$(echo "$NSCL" | cut -d. -f2)"
  LOC="$(echo "$NSCL" | cut -d. -f3)"
  CHA="$(echo "$NSCL" | cut -d. -f4)"

  local OUTPATH="$IMAGES_ROOT/$NET/$STA/$CHA"
  mkdir -p "$OUTPATH"

  # Lookup channel-specific full start date (fallback: 2000-01-01)
  FULL_START=$(jq -r --arg key "$NET.$STA.$LOC.$CHA" '.[$key] // "2000-01-01"' "$CHANNEL_START_JSON")

  run_plot "$NET" "$STA" "$LOC" "$CHA" "$OUTPATH" "$WEEK_START"      "$END_DATE" "week.jpg"
  run_plot "$NET" "$STA" "$LOC" "$CHA" "$OUTPATH" "$TWO_WEEKS_START" "$END_DATE" "two_weeks.jpg"
  run_plot "$NET" "$STA" "$LOC" "$CHA" "$OUTPATH" "$MONTH_START"     "$END_DATE" "month.jpg"
  run_plot "$NET" "$STA" "$LOC" "$CHA" "$OUTPATH" "$YEAR_START"      "$END_DATE" "year.jpg"
  run_plot "$NET" "$STA" "$LOC" "$CHA" "$OUTPATH" "$FULL_START"      "$END_DATE" "full.jpg"

  # Update progress counter
  {
    flock -x 200
    local done=$(($(cat "$PROGRESS_FILE") + 1))
    echo $done > "$PROGRESS_FILE"
    local percent=$(awk "BEGIN {printf \"%.1f\", ($done/$total_channels)*100}")
    printf "[PROGRESS] %s / %s (%.1f%%) completed: %s.%s.%s.%s\n" \
      "$done" "$total_channels" "$percent" "$NET" "$STA" "$LOC" "$CHA" >&2
  } 200>"$PROGRESS_FILE.lock"
}

export -f gen_channel run_plot
export IMAGES_ROOT LOGFILE END_DATE WEEK_START TWO_WEEKS_START MONTH_START YEAR_START
export total_channels PROGRESS_FILE CHANNEL_START_JSON

# ---------------- RUN ----------------
if command -v parallel >/dev/null 2>&1; then
  if parallel --help 2>&1 | grep -q -- "--lb"; then
    parallel --lb -j "$MAX_JOBS" gen_channel {} :::: /tmp/nscl_pairs.txt
  else
    parallel --ungroup -j "$MAX_JOBS" gen_channel {} :::: /tmp/nscl_pairs.txt
  fi
else
  xargs -I{} -n1 -P"$MAX_JOBS" bash -lc 'gen_channel "$@"' _ {} < /tmp/nscl_pairs.txt
fi

# ---------------- SUMMARY ----------------
completed=$(grep -c "\[OK\]" "$LOGFILE" || true)
warnings=$(grep -c "\[WARN\]" "$LOGFILE" || true)
end_time=$(date)

echo
echo "==== Channel plot generation finished at $end_time ===="
echo "Started at:  $start_time"
echo "Finished at: $end_time"
echo "Channels total: $total_channels"
echo "Completed:      $completed"
echo "Warnings:       $warnings"
echo "Log:            $LOGFILE"
