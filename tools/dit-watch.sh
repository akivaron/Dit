#!/bin/sh
# Dit hot-reload watcher (macOS) — sub-200ms check -> test -> compile loop
# Usage: sh tools/dit-watch.sh [--once] <file.dt>
set -eu

DIT=${DIT:-./build/dit}
ONCE=0
if [ "${1:-}" = "--once" ]; then
    ONCE=1
    shift
fi

FILE=${1:?usage: dit-watch.sh [--once] <file.dt>}
mkdir -p build

snapshot() {
    # Track main file and any `u <module.dt>` imports
    stat -f "%m" "$FILE" 2>/dev/null || echo 0
    awk '$1 == "u" { print $2 }' "$FILE" | while read -r mod; do
        stat -f "%m" "$mod" 2>/dev/null || echo 0
    done
}

reload() {
    t0=$(python3 -c 'import time; print(int(time.perf_counter()*1000))')
    if "$DIT" check --json "$FILE" && "$DIT" test "$FILE" && "$DIT" compile "$FILE" > build/watch.s && as -arch arm64 -o build/watch.o build/watch.s; then
        t1=$(python3 -c 'import time; print(int(time.perf_counter()*1000))')
        echo "[dit watch] ok — reloaded in $((t1 - t0)) ms"
    else
        echo "[dit watch] error — waiting for fix"
    fi
}

reload
if [ "$ONCE" -eq 1 ]; then
    exit 0
fi

echo "[dit watch] watching $FILE (Ctrl+C to stop)..."
last=$(snapshot)
while true; do
    sleep 0.2
    cur=$(snapshot)
    if [ "$cur" != "$last" ]; then
        last="$cur"
        reload
    fi
done
