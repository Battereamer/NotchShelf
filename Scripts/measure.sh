#!/bin/bash
# Read only the named app's CPU time and RSS. Keep the same PID throughout.
set -euo pipefail
pid=$(pgrep -x NotchShelf)
[[ "$pid" =~ ^[0-9]+$ ]] || exit 1
for step in {0..12}; do
    if [[ "$step" -ne 0 ]]; then sleep 5; fi
    ps -p "$pid" -o time=,rss=
done | awk '{
    split($1,t,":")
    c=t[1]*60+t[2]
    if (NR==1) { first=c }
    rss+=$2
    if ($2>peak) peak=$2
    print NR,$1,$2
    fflush()
} END {
    if (NR==13) printf "60s: CPU %.3f%%, mean RSS %.1f MiB, max RSS %.1f MiB\n",100*(c-first)/60,rss/NR/1024,peak/1024
    else exit 1
}'
