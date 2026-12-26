#!/bin/sh
# C-driver ABI smoke test: assemble/link Dit native functions and call them
# from a C driver with two i32 arguments. macOS ARM64 only.
#
# usage: sh tests/abi/run.sh          build + run all checks
#        sh tests/abi/run.sh clean    remove only build/abi/ artifacts
#
# Artifacts are written to build/abi/. See docs/C_ABI_V1.md.
set -eu

cd "$(dirname "$0")/../.."
DIT=${DIT:-./build/dit}
OUT=build/abi
SRC=tests/abi/add.dt
DRIVER=tests/abi/driver.c

[ "$(uname -s)" = "Darwin" ] || { echo "error: requires macOS (Darwin)" >&2; exit 1; }
[ "$(uname -m)" = "arm64" ] || { echo "error: requires arm64" >&2; exit 1; }

# Flexible cleanup, strictly confined to the dedicated artifact directory.
if [ "${1:-}" = "clean" ]; then
    [ -f tests/abi/run.sh ] || { echo "error: clean must run from the repo root" >&2; exit 1; }
    rm -rf "$OUT"
    echo "removed $OUT/ (no other path touched)"
    exit 0
fi
[ $# -eq 0 ] || { echo "usage: sh tests/abi/run.sh [clean]" >&2; exit 2; }

[ -x "$DIT" ] || { echo "error: $DIT not found; run make first" >&2; exit 1; }

mkdir -p "$OUT"

echo "== dit check $SRC =="
"$DIT" check "$SRC"

echo "== dit compile $SRC > $OUT/add.s =="
"$DIT" compile "$SRC" > "$OUT/add.s"
grep -E '^[[:space:]]*\.globl[[:space:]]+_dit_f0[[:space:]]*$' "$OUT/add.s" > /dev/null \
    || { echo "error: _dit_f0 not exported in $OUT/add.s" >&2; exit 1; }
grep -E '^[[:space:]]*\.globl[[:space:]]+_dit_f1[[:space:]]*$' "$OUT/add.s" > /dev/null \
    || { echo "error: _dit_f1 not exported in $OUT/add.s" >&2; exit 1; }

echo "== static x18 guard on emitted $OUT/add.s (smoke case only) =="
# x18 is the reserved platform register on macOS ARM64; any use in code called
# from C is unsafe. This guard covers ONLY this pure-arithmetic smoke case
# (add.dt); it is not proof that the wider Dit runtime is x18-safe — see
# docs/C_ABI_V1.md section 3.11 (heap/struct/Vec paths do clobber x18).
if grep -nE '(^|[^A-Za-z0-9_])[xw]18([^A-Za-z0-9_]|$)' "$OUT/add.s"; then
    echo "error: emitted add.s references reserved register x18 - unsafe for C calls" >&2
    exit 1
fi
echo "ok: no x18/w18 references in emitted add.s"

echo "== as -arch arm64 -> $OUT/add.o =="
as -arch arm64 -o "$OUT/add.o" "$OUT/add.s"
if otool -tv "$OUT/add.o" | grep -nE '(^|[^A-Za-z0-9_])[xw]18([^A-Za-z0-9_]|$)'; then
    echo "error: assembled add.o references reserved register x18 - unsafe for C calls" >&2
    exit 1
fi
echo "ok: no x18/w18 references in assembled add.o disassembly"

echo "== as -arch arm64 tests/abi/call_checked.s -> $OUT/call_checked.o =="
as -arch arm64 -o "$OUT/call_checked.o" tests/abi/call_checked.s

for opt in -O0 -O2; do
    bin="$OUT/add_test$opt"
    rm -f "$bin" # never run a stale binary
    echo "== xcrun clang -arch arm64 $opt $DRIVER $OUT/add.o $OUT/call_checked.o -> $bin =="
    xcrun clang -arch arm64 "$opt" -Wall -Wextra -o "$bin" "$DRIVER" "$OUT/add.o" "$OUT/call_checked.o"
    echo "== run $bin =="
    "$bin"
done

echo "== negative control: sentinel mechanism non-vacuousness =="
sh tests/abi/run_negative_control.sh

echo "PASS: C-driver ABI smoke test (details: docs/C_ABI_V1.md)"
