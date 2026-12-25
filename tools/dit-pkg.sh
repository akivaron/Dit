#!/bin/sh
# Minimal POSIX shell helper for listing and importing Dit modules.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

usage() {
    echo "usage: dit-pkg.sh list | add <mod> <target.dt> [+<offset>]" >&2
    exit 1
}

cmd=${1:-}
case "$cmd" in
    list)
        for dir in std examples; do
            for f in "$ROOT/$dir"/*.dt; do
                [ -f "$f" ] || continue
                echo "$dir/$(basename "$f")"
            done
        done
        ;;
    add)
        [ $# -ge 3 ] || usage
        mod=$2
        target=$3
        offset=${4:-}
        mod_path="std/$mod.dt"
        if [ ! -f "$ROOT/$mod_path" ]; then
            echo "dit-pkg: module not found: $mod_path" >&2
            exit 1
        fi
        import_line="u $mod_path"
        if [ -n "$offset" ]; then
            import_line="$import_line $offset"
        fi
        if [ -f "$target" ] && grep -Eq "^u[[:space:]]+std/${mod}\.dt([[:space:]]|$)" "$target"; then
            exit 0
        fi
        if [ -f "$target" ]; then
            tmp=$(mktemp)
            trap 'rm -f "$tmp"' EXIT HUP INT TERM
            {
                printf '%s\n' "$import_line"
                cat "$target"
            } > "$tmp"
            mv "$tmp" "$target"
            trap - EXIT HUP INT TERM
        else
            printf '%s\n' "$import_line" > "$target"
        fi
        ;;
    *)
        usage
        ;;
esac
