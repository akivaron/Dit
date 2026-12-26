#!/bin/sh
# Negative control for the x19-x28 callee-saved sentinel mechanism.
#
# Assembles tests/abi/negative_control.s (whose _dit_neg_clobber deliberately
# clobbers x19 and x28 while still returning a+b), links it with
# tests/abi/negative_control.c and tests/abi/call_checked.s, and requires the
# runner to detect the exact clobber mask 0x201 (bit 0 = x19, bit 9 = x28) at
# both -O0 and -O2. Exit 0 = the sentinel mechanism is proven non-vacuous on
# this run; a zero or mis-mapped mask fails loudly.
#
# The stub's clobbering is contained inside call_checked's own stack frame
# (it saves/restores x19-x28), so the runner process survives to report.
# Artifacts: build/abi/. See docs/C_ABI_V1.md.
set -eu

cd "$(dirname "$0")/../.."
OUT=build/abi

[ "$(uname -s)" = "Darwin" ] || { echo "error: requires macOS (Darwin)" >&2; exit 1; }
[ "$(uname -m)" = "arm64" ] || { echo "error: requires arm64" >&2; exit 1; }

mkdir -p "$OUT"

echo "== as -arch arm64 tests/abi/negative_control.s tests/abi/call_checked.s -> $OUT =="
as -arch arm64 -o "$OUT/negative_control.o" tests/abi/negative_control.s
as -arch arm64 -o "$OUT/call_checked.o" tests/abi/call_checked.s

for opt in -O0 -O2; do
    bin="$OUT/negative_control$opt"
    rm -f "$bin" # never run a stale binary
    echo "== xcrun clang -arch arm64 $opt tests/abi/negative_control.c $OUT/negative_control.o $OUT/call_checked.o -> $bin =="
    xcrun clang -arch arm64 "$opt" -Wall -Wextra -o "$bin" \
        tests/abi/negative_control.c "$OUT/negative_control.o" "$OUT/call_checked.o"
    echo "== run $bin =="
    "$bin"
done

echo "PASS: negative control (sentinel mechanism non-vacuous, x19-x28)"
