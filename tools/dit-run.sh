#!/bin/sh
# Compile, link, and execute a standalone Dit (.dt) program on macOS ARM64.
set -eu
FILE=${1:?usage: dit-run.sh <file.dt>}
DIT=${DIT:-./build/dit}
SDK=$(xcrun -sdk macosx --show-sdk-path)
mkdir -p build
"$DIT" check "$FILE"
"$DIT" compile "$FILE" > build/run.s
as -arch arm64 -o build/run.o build/run.s
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o build/run_bin build/run.o
./build/run_bin
