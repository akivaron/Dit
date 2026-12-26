#!/bin/sh
# dit-ffi.sh — Build a Dit library (--lib, no _main) and link with a C driver or native libs (e.g. -lsqlite3).
set -eu
if [ "$#" -lt 3 ]; then
    echo "usage: dit-ffi.sh <module.dt> <driver.c> <out_bin> [link_flags...]" >&2
    exit 2
fi
DT="$1"
DRV="$2"
OUT="$3"
shift 3
DIT=${DIT:-./build/dit}
SDK=$(xcrun -sdk macosx --show-sdk-path)
mkdir -p build
"$DIT" compile --lib "$DT" > build/ffi_mod.s
as -arch arm64 -o build/ffi_mod.o build/ffi_mod.s
clang -O2 -arch arm64 -isysroot "$SDK" "$DRV" build/ffi_mod.o "$@" -o "$OUT"
