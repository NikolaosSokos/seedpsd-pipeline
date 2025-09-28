#!/bin/bash
MAX_CPU=4

start_time=$(date)

echo "==== Metadata update started at $start_time ===="

ok=0
skipped=0
failed=0

ns_pairs=$(seedpsd-cli content list-source | awk -F'|' '{print $2}' | awk '{print $1}' \
    | cut -d. -f1,2 | sort -u)

for ns in $ns_pairs; do
    net=$(echo $ns | cut -d. -f1)
    sta=$(echo $ns | cut -d. -f2)

    echo "[ $(date) ] Updating metadata for $net.$sta ..."
    log=$(seedpsd-cli metadata update \
        --network $net --station $sta --parallel --max-cpu $MAX_CPU 2>&1)

    if echo "$log" | grep -q "No metadata found"; then
        echo "[ $(date) ] Skipped (no metadata) for $net.$sta"
        skipped=$((skipped+1))
    elif echo "$log" | grep -q "Done."; then
        echo "[ $(date) ] Success for $net.$sta"
        ok=$((ok+1))
    else
        echo "[ $(date) ] Failed for $net.$sta"
        failed=$((failed+1))
    fi
done

end_time=$(date)

echo "==== Metadata update finished at $end_time ===="
echo "SUMMARY:"
echo "  Successes: $ok"
echo "  Skipped:   $skipped"
echo "  Failed:    $failed"
echo "Started at:  $start_time"
echo "Finished at: $end_time"
