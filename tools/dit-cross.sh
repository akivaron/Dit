#!/bin/sh
# Cross-target LLVM IR compilation helper for Dit (.dt) programs.
# Emits a relocatable object file (.o) or WebAssembly object (.wasm) via clang.
set -eu

usage() {
    echo "usage: dit-cross.sh <target> <file.dt> [output]" >&2
    echo "targets: wasm32, linux-arm64, linux-x86_64, macos-arm64, macos-x86_64, or any raw LLVM triple" >&2
    exit 1
}

[ $# -ge 2 ] || usage
[ $# -le 3 ] || usage

TARGET=$1
FILE=$2
DIT=${DIT:-./build/dit}
CLANG=${CLANG:-clang}

case "$TARGET" in
    wasm32)
        TRIPLE="wasm32-unknown-unknown"
        EXT=".wasm"
        ;;
    linux-arm64|linux-aarch64)
        TRIPLE="aarch64-unknown-linux-gnu"
        EXT=".o"
        ;;
    linux-x86_64|linux-amd64)
        TRIPLE="x86_64-unknown-linux-gnu"
        EXT=".o"
        ;;
    macos-arm64|darwin-arm64)
        TRIPLE="arm64-apple-darwin"
        EXT=".o"
        ;;
    macos-x86_64|darwin-x86_64)
        TRIPLE="x86_64-apple-darwin"
        EXT=".o"
        ;;
    wasm32*)
        TRIPLE=$TARGET
        EXT=".wasm"
        ;;
    *)
        TRIPLE=$TARGET
        EXT=".o"
        ;;
esac

if [ $# -eq 3 ]; then
    OUT=$3
else
    base=$(basename "$FILE" .dt)
    OUT="${base}-${TARGET}${EXT}"
fi

if [ ! -f "$FILE" ]; then
    echo "dit-cross: input file not found: $FILE" >&2
    exit 1
fi

if [ ! -x "$DIT" ]; then
    echo "dit-cross: dit compiler not found or not executable: $DIT (run 'make' first or set DIT=...)" >&2
    exit 1
fi

if ! command -v "$CLANG" >/dev/null 2>&1; then
    echo "dit-cross: clang not found: $CLANG (set CLANG=... to a suitable LLVM clang)" >&2
    exit 1
fi

OUT_DIR=$(dirname "$OUT")
mkdir -p "$OUT_DIR"

TMP_LL=$(mktemp "${TMPDIR:-/tmp}/dit-cross.XXXXXX")
TMP_ERR=$(mktemp "${TMPDIR:-/tmp}/dit-cross-err.XXXXXX")
trap 'rm -f "$TMP_LL" "$TMP_ERR"' EXIT HUP INT TERM

if ! "$DIT" llvm "$FILE" > "$TMP_LL"; then
    echo "dit-cross: failed to generate LLVM IR for $FILE" >&2
    exit 1
fi

if ! "$CLANG" -O3 --target="$TRIPLE" -x ir -c "$TMP_LL" -o "$OUT" 2>"$TMP_ERR"; then
    cat "$TMP_ERR" >&2
    if grep -q "No available targets are compatible with triple" "$TMP_ERR"; then
        echo "dit-cross: target '$TRIPLE' is not supported by $CLANG" >&2
        echo "dit-cross: check available targets with: $CLANG -print-targets" >&2
        case "$TRIPLE" in
            wasm32*)
                echo "dit-cross: hint: Apple clang omits wasm32; install Homebrew LLVM (CLANG=/opt/homebrew/opt/llvm/bin/clang)" >&2
                ;;
        esac
    else
        echo "dit-cross: compilation failed for target '$TRIPLE'" >&2
    fi
    rm -f "$OUT"
    exit 1
fi

# Surface non-fatal warnings only if they aren't the expected module triple override.
if grep -vqE "overriding the module target triple|-Woverride-module|^1 warning generated\.$" "$TMP_ERR" 2>/dev/null; then
    cat "$TMP_ERR" >&2
fi

echo "dit-cross: wrote $OUT ($TRIPLE)"
