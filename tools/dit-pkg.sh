#!/bin/sh
# Minimal POSIX shell helper for listing and importing Dit modules.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

usage() {
    echo "usage: dit-pkg.sh list | add <mod> <target.dt> [+<offset>] | init [name] | lock | verify" >&2
    exit 1
}

sha256_file() {
    if command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$1" | awk '{print $1}'
    elif command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{print $1}'
    else
        echo "dit-pkg: neither shasum nor sha256sum found" >&2
        exit 1
    fi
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
    init)
        if [ -e dit.toml ]; then
            echo "dit-pkg: dit.toml already exists" >&2
            exit 1
        fi
        if [ $# -ge 2 ] && [ -n "$2" ]; then
            name=$2
        else
            name=$(basename "$(pwd)")
        fi
        printf '[package]\nname = "%s"\nversion = "0.1.0"\n\n[dependencies]\n' "$name" > dit.toml
        ;;
    lock)
        tmp=$(mktemp)
        trap 'rm -f "$tmp"' EXIT HUP INT TERM
        for f in "$ROOT/std"/*.dt; do
            [ -f "$f" ] || continue
            rel="std/$(basename "$f")"
            hash=$(sha256_file "$f")
            printf '%s  %s\n' "$hash" "$rel"
        done | LC_ALL=C sort -k2,2 > "$tmp"
        mv "$tmp" dit.lock
        trap - EXIT HUP INT TERM
        ;;
    verify)
        if [ ! -f dit.lock ]; then
            echo "dit-pkg: dit.lock not found" >&2
            exit 1
        fi
        failed=0
        while read -r expected path; do
            case "${expected:-}" in
                ''|'#'*) continue ;;
            esac
            if [ -z "${path:-}" ]; then
                echo "dit-pkg: invalid lock entry: $expected" >&2
                failed=1
                continue
            fi
            if [ -f "$path" ]; then
                target_path=$path
            elif [ -f "$ROOT/$path" ]; then
                target_path="$ROOT/$path"
            else
                echo "dit-pkg: missing file: $path" >&2
                failed=1
                continue
            fi
            actual=$(sha256_file "$target_path")
            if [ "$actual" != "$expected" ]; then
                echo "dit-pkg: checksum mismatch: $path (expected $expected, got $actual)" >&2
                failed=1
            fi
        done < dit.lock
        if [ "$failed" -ne 0 ]; then
            exit 1
        fi
        ;;
    *)
        usage
        ;;
esac
