#!/bin/sh
# run_parity.sh — cross-backend parity harness for the Dit compiler.
#
# Compares three backends on each case in tests/parity/cases/*.dt:
#   native   : $DIT compile     -> as -arch arm64 -> ld              (macOS ARM64 only)
#   s0llvm   : $DIT llvm        -> clang -O3 -x ir                   (stage-0 LLVM IR)
#   selfhost : $DITC_LL -> clang -> ditc -> clang                    (self-hosted)
#
# Failure is tracked by STAGE so a clean feature rejection is never confused
# with a broken emitted artifact or a missed rejection:
#   unavailable       backend tool missing / wrong platform
#   frontend_reject   compiler cleanly rejects the SOURCE (diagnostic)
#   compiler_crash    compiler exits nonzero with NO diagnostic
#   invalid_artifact  compiler accepts (exit 0) but as/clang rejects the artifact
#   link_fail         ld rejects the emitted artifact (e.g. no _main)
#   run_crash         produced binary exits nonzero (crash/trap)
#   run_ok            produced binary exits 0 (output compared)
#
# Classification:
#   expect: out — unavailable/frontend_reject => UNSUPPORTED;
#                 compiler_crash/invalid_artifact/link_fail/run_crash => FAIL;
#                 run_ok => PASS iff stdout matches byte-for-byte, else FAIL.
#   expect: error — frontend_reject containing the expected diagnostic => PASS;
#                 frontend_reject with a different diagnostic => UNSUPPORTED;
#                 compiler_crash/invalid_artifact/link_fail/run_crash => FAIL;
#                 run_ok (accepted and ran a program that must be rejected)
#                 => FAIL (missed required rejection).
#
# Exit status: 0 = no FAIL, 1 = at least one FAIL, 2 = stale stage-0 binary
# (see FRESHNESS below). UNSUPPORTED never affects the exit status. Real
# miscompilations and missed rejections are GATING (never converted to
# expected-failures).
#
# FRESHNESS: never silently test a stale stage-0 binary. If $DIT_SRC is newer
# than $DIT, the harness exits 2 with a "rebuild with make" error unless
# ALLOW_STALE=1 is set (for intentionally testing a historical snapshot).
# The harness never auto-rebuilds.
#
# Environment overrides (isolated snapshots without colliding with concurrent
# work in the default locations):
#   DIT       stage-0 compiler        (default ./build/dit)
#   DIT_SRC   stage-0 source          (default src/dit.s)
#   DITC_LL   self-hosted compiler IR (default compiler/ditc.ll)
#   BUILD     artifact directory      (default build/parity)
#   CASES     case directory          (default tests/parity/cases)
#   ALLOW_STALE=1  permit a stale $DIT (default unset)
# All generated artifacts are kept under $BUILD.
#
# Usage: sh tests/run_parity.sh [--self-test] [-v]
#   --self-test  run classifier + parser self-tests (mock stages), then exit
#   -v           verbose: log each command and diagnostic to stderr

set -u
cd "$(dirname "$0")/.." || exit 1

DIT=${DIT:-./build/dit}
DIT_SRC=${DIT_SRC:-src/dit.s}
DITC_LL=${DITC_LL:-compiler/ditc.ll}
BUILD=${BUILD:-build/parity}
CASES=${CASES:-tests/parity/cases}
ALLOW_STALE=${ALLOW_STALE:-0}

MODE=run
VERBOSE=0
for arg in "$@"; do
  case "$arg" in
    --self-test) MODE=self-test ;;
    -v)          VERBOSE=1 ;;
  esac
done

mkdir -p "$BUILD"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
# Verbose logging to stderr (keeps stdout results clean).
vlog() { [ "$VERBOSE" -eq 1 ] && printf '  # %s\n' "$*" >&2; return 0; }

# First non-empty line of a file (for diagnostics).
first_line() { grep -m1 . "$1" 2>/dev/null || printf ''; }

# Replace the @BUILD@ placeholder with $BUILD (sed-escaped) on stdin.
subst_build() {
  esc=$(printf '%s' "$BUILD" | sed -e 's/[\\&|]/\\&/g')
  sed "s|@BUILD@|$esc|g"
}

# ---------------------------------------------------------------------------
# Case parsing. Header lines start with ";;". Whitespace around the key colon
# is optional and keys/values are trimmed. The first non-header line begins the
# Dit source, written to $BUILD/<name>.src.dt with @BUILD@ substituted
# (stage-0 dit does not accept ";;" comments).
# ---------------------------------------------------------------------------
parse_case() {
  CASE_FILE=$1
  CASE_NAME=""; CASE_CATEGORY=""; CASE_EXPECT="out"
  CASE_STDOUT=""; CASE_ERROR=""; CASE_STDIN=""
  CASE_SRC="$BUILD/$(basename "$CASE_FILE" .dt).src.dt"
  : > "$CASE_SRC"
  in_header=1
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      ";;"*)
        if [ "$in_header" -eq 0 ]; then
          printf '%s\n' "$line" | subst_build >> "$CASE_SRC"; continue
        fi
        kv=$(printf '%s' "$line" | sed -e 's/^;;[[:space:]]*//')
        key=$(printf '%s' "$kv" | sed -e 's/:.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
        val=$(printf '%s' "$kv" | sed -e 's/^[^:]*://' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
        case "$key" in
          name)     CASE_NAME=$val ;;
          category) CASE_CATEGORY=$val ;;
          expect)   CASE_EXPECT=$val ;;
          stdout)   CASE_STDOUT=$val ;;
          error)    CASE_ERROR=$val ;;
          stdin)    CASE_STDIN=$val ;;
          description) : ;;
        esac
        ;;
      *)
        in_header=0
        printf '%s\n' "$line" | subst_build >> "$CASE_SRC"
        ;;
    esac
  done < "$CASE_FILE"
  [ -n "$CASE_NAME" ] || CASE_NAME=$(basename "$CASE_FILE" .dt)
}

# ---------------------------------------------------------------------------
# Backend runners. Each sets B_STAGE, B_DIAG, and for run stages B_RUN_RC /
# B_RUN_OUT (path to captured stdout). Stale binaries are removed first so a
# failed build can never run a leftover artifact.
# ---------------------------------------------------------------------------
B_STAGE=""; B_DIAG=""; B_RUN_RC=0; B_RUN_OUT=""

# Classify a stage-0 tool (dit compile / dit llvm) failure.
# $1=exit code, $2=stderr file, $3=tool name. Sets B_STAGE, B_DIAG.
stage0_fail() {
  rc=$1; errfile=$2; tool=$3
  if [ "$rc" -gt 128 ]; then
    B_STAGE=compiler_crash; B_DIAG="$tool killed by signal $((rc - 128))"
  elif [ -s "$errfile" ] && grep -qiE 'error|dit:|syntax|invalid|undefined' "$errfile"; then
    B_STAGE=frontend_reject; B_DIAG="$tool: $(first_line "$errfile")"
  else
    B_STAGE=compiler_crash; B_DIAG="$tool exit $rc (no clean diagnostic)"
  fi
}

run_native() {
  B_STAGE=""; B_DIAG=""; B_RUN_RC=0; B_RUN_OUT=""
  [ "$NATIVE_OK" -eq 1 ] || { B_STAGE=unavailable; B_DIAG="native needs macOS ARM64 + $DIT"; return; }
  RB="$BUILD/$2.native"; rm -f "$RB.bin"
  vlog "native: $DIT compile $1 > $RB.s"
  "$DIT" compile "$1" > "$RB.s" 2> "$RB.err"; rc=$?
  vlog "native: dit compile exit=$rc"
  [ "$rc" -eq 0 ] || { stage0_fail "$rc" "$RB.err" "dit compile"; return; }
  vlog "native: as -arch arm64 -o $RB.o $RB.s"
  if ! as -arch arm64 -o "$RB.o" "$RB.s" 2>> "$RB.err"; then
    B_STAGE=invalid_artifact; B_DIAG="as rejected emitted .s: $(first_line "$RB.err")"; return
  fi
  vlog "native: ld -arch arm64 -e _main -o $RB.bin $RB.o"
  if ! ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$RB.bin" "$RB.o" 2>> "$RB.err"; then
    B_STAGE=link_fail; B_DIAG="ld rejected emitted artifact: $(grep -m1 -i 'undefined\|error' "$RB.err")"; return
  fi
  B_RUN_OUT="$RB.out"
  vlog "native: run $RB.bin (stdin=$(printf '%s' "$CASE_STDIN" | head -c 20))"
  printf '%b' "$CASE_STDIN" | "$RB.bin" > "$B_RUN_OUT" 2> "$RB.run.err"; B_RUN_RC=$?
  vlog "native: run exit=$B_RUN_RC"
  if [ "$B_RUN_RC" -ne 0 ]; then B_STAGE=run_crash; B_DIAG="exit $B_RUN_RC"; else B_STAGE=run_ok; fi
}

run_s0llvm() {
  B_STAGE=""; B_DIAG=""; B_RUN_RC=0; B_RUN_OUT=""
  [ "$S0LLVM_OK" -eq 1 ] || { B_STAGE=unavailable; B_DIAG="s0llvm needs $DIT + clang"; return; }
  RB="$BUILD/$2.s0llvm"; rm -f "$RB.bin"
  vlog "s0llvm: $DIT llvm $1 > $RB.ll"
  "$DIT" llvm "$1" > "$RB.ll" 2> "$RB.err"; rc=$?
  vlog "s0llvm: dit llvm exit=$rc"
  [ "$rc" -eq 0 ] || { stage0_fail "$rc" "$RB.err" "dit llvm"; return; }
  vlog "s0llvm: clang -O3 -x ir $RB.ll -o $RB.bin"
  if ! clang -O3 -x ir "$RB.ll" -o "$RB.bin" 2>> "$RB.err"; then
    B_STAGE=invalid_artifact; B_DIAG="clang rejected emitted .ll: $(grep -m1 -i 'error' "$RB.err")"; return
  fi
  B_RUN_OUT="$RB.out"
  vlog "s0llvm: run $RB.bin"
  printf '%b' "$CASE_STDIN" | "$RB.bin" > "$B_RUN_OUT" 2> "$RB.run.err"; B_RUN_RC=$?
  vlog "s0llvm: run exit=$B_RUN_RC"
  if [ "$B_RUN_RC" -ne 0 ]; then B_STAGE=run_crash; B_DIAG="exit $B_RUN_RC"; else B_STAGE=run_ok; fi
}

run_selfhost() {
  B_STAGE=""; B_DIAG=""; B_RUN_RC=0; B_RUN_OUT=""
  [ "$SELFHOST_OK" -eq 1 ] || { B_STAGE=unavailable; B_DIAG="selfhost needs clang + $DITC_LL"; return; }
  RB="$BUILD/$2.selfhost"; rm -f "$RB.bin"
  # ditc reads source on stdin, emits LLVM IR on stdout; clean rejections appear
  # on stdout as "ERROR: ..." lines.
  vlog "selfhost: $BUILD/ditc < $1 > $RB.ll"
  "$BUILD/ditc" < "$1" > "$RB.ll" 2> "$RB.err"; rc=$?
  vlog "selfhost: ditc exit=$rc"
  if grep -q "^ERROR" "$RB.ll" 2>/dev/null; then
    B_STAGE=frontend_reject; B_DIAG="ditc: $(grep -m1 '^ERROR' "$RB.ll")"; return
  fi
  if [ "$rc" -ne 0 ]; then
    B_STAGE=compiler_crash
    B_DIAG="ditc exit $rc, no clean diagnostic (emitted $(wc -l < "$RB.ll" | tr -d ' ') lines of partial IR)"
    return
  fi
  vlog "selfhost: clang -O3 -x ir $RB.ll -o $RB.bin"
  if ! clang -O3 -x ir "$RB.ll" -o "$RB.bin" 2>> "$RB.err"; then
    B_STAGE=invalid_artifact; B_DIAG="clang rejected emitted .ll: $(grep -m1 -i 'error' "$RB.err")"; return
  fi
  B_RUN_OUT="$RB.out"
  vlog "selfhost: run $RB.bin"
  printf '%b' "$CASE_STDIN" | "$RB.bin" > "$B_RUN_OUT" 2> "$RB.run.err"; B_RUN_RC=$?
  vlog "selfhost: run exit=$B_RUN_RC"
  if [ "$B_RUN_RC" -ne 0 ]; then B_STAGE=run_crash; B_DIAG="exit $B_RUN_RC"; else B_STAGE=run_ok; fi
}

# ---------------------------------------------------------------------------
# Classification (stage-driven).
# ---------------------------------------------------------------------------
RESULT=""; REASON=""
classify() {
  RESULT=""; REASON=""
  if [ "$CASE_EXPECT" = "error" ]; then
    case "$B_STAGE" in
      unavailable)      RESULT=UNSUPPORTED; REASON="$B_DIAG" ;;
      frontend_reject)
        if printf '%s' "$B_DIAG" | grep -qF "$CASE_ERROR"; then
          RESULT=PASS; REASON="rejected: $B_DIAG"
        else
          RESULT=UNSUPPORTED; REASON="rejected without '$CASE_ERROR' ($B_DIAG)"
        fi ;;
      compiler_crash)   RESULT=FAIL; REASON="[compiler_crash] crashed instead of cleanly rejecting ($B_DIAG)" ;;
      invalid_artifact) RESULT=FAIL; REASON="[invalid_artifact] accepted source, emitted invalid artifact ($B_DIAG)" ;;
      link_fail)        RESULT=FAIL; REASON="[link_fail] accepted source, emitted non-linkable artifact ($B_DIAG)" ;;
      run_crash)        RESULT=FAIL; REASON="[run_crash] accepted source that must be rejected; binary crashes ($B_DIAG)" ;;
      run_ok)           RESULT=FAIL; REASON="[run_ok] MISSED REQUIRED REJECTION: accepted and ran a program that must be rejected" ;;
      *)                RESULT=FAIL; REASON="[?] unknown stage '$B_STAGE'" ;;
    esac
    return
  fi
  # expect: out
  case "$B_STAGE" in
    unavailable)      RESULT=UNSUPPORTED; REASON="$B_DIAG" ;;
    frontend_reject)  RESULT=UNSUPPORTED; REASON="$B_DIAG" ;;
    compiler_crash)   RESULT=FAIL; REASON="[compiler_crash] compiler crashed on valid source ($B_DIAG)" ;;
    invalid_artifact) RESULT=FAIL; REASON="[invalid_artifact] $B_DIAG" ;;
    link_fail)        RESULT=FAIL; REASON="[link_fail] $B_DIAG" ;;
    run_crash)        RESULT=FAIL; REASON="[run_crash] $B_DIAG" ;;
    run_ok)
      EXP="$BUILD/$CASE_NAME.expected"
      printf '%b' "$CASE_STDOUT" > "$EXP"
      if cmp -s "$EXP" "$B_RUN_OUT"; then
        RESULT=PASS; REASON=""
      else
        RESULT=FAIL
        REASON="[run_ok] wrong output: got [$(tr '\n' '~' < "$B_RUN_OUT")] want [$(tr '\n' '~' < "$EXP")]"
      fi ;;
    *)                RESULT=FAIL; REASON="[?] unknown stage '$B_STAGE'" ;;
  esac
}

# ---------------------------------------------------------------------------
# Self-test: drive classify() with mock stages and parse_case() with whitespace
# variants. Independent of real backends. Exits nonzero on any failure.
# ---------------------------------------------------------------------------
self_test() {
  st_fail=0
  ST="$BUILD/selftest"; mkdir -p "$ST"
  # mock <desc> <mode> <stage> <run_rc> <actual_out> <diag> <exp_stdout> <case_error> <want>
  mock() {
    desc=$1; CASE_EXPECT=$2; B_STAGE=$3; B_RUN_RC=$4; actual=$5; B_DIAG=$6; CASE_STDOUT=$7; CASE_ERROR=$8; want=$9
    CASE_NAME=st; B_RUN_OUT="$ST/out"; printf '%b' "$actual" > "$B_RUN_OUT"
    classify
    if [ "$RESULT" = "$want" ]; then
      printf 'ok   - %s\n' "$desc"
    else
      printf 'FAIL - %s: got %s, want %s (stage=%s)\n' "$desc" "$RESULT" "$want" "$B_STAGE"
      st_fail=$((st_fail + 1))
    fi
  }
  # pc_check <desc> <header line> <global> <expected value>
  pc_check() {
    desc=$1; hdr=$2; gname=$3; want=$4
    f="$ST/pc.dt"; printf '%s\nf0 >v@i P"ok\\n"\n' "$hdr" > "$f"
    parse_case "$f"
    eval "got=\${$gname}"
    if [ "$got" = "$want" ]; then
      printf 'ok   - %s\n' "$desc"
    else
      printf 'FAIL - %s: got [%s] want [%s]\n' "$desc" "$got" "$want"
      st_fail=$((st_fail + 1))
    fi
  }
  E='missing required effect @i'
  printf 'self-test: classification mapping\n'
  mock "out: unavailable       -> UNSUPPORTED" out unavailable      0 ""      "backend missing"        ""    ""  UNSUPPORTED
  mock "out: frontend_reject   -> UNSUPPORTED" out frontend_reject  0 ""      "dit: syntax error"      ""    ""  UNSUPPORTED
  mock "out: compiler_crash    -> FAIL"        out compiler_crash   0 ""      "ditc exit 2"            ""    ""  FAIL
  mock "out: invalid_artifact  -> FAIL"        out invalid_artifact 0 ""      "clang rejected .ll"     ""    ""  FAIL
  mock "out: link_fail         -> FAIL"        out link_fail        0 ""      "ld: undefined _main"    ""    ""  FAIL
  mock "out: run_crash         -> FAIL"        out run_crash        133 ""    "exit 133"               ""    ""  FAIL
  mock "out: run_ok match      -> PASS"        out run_ok           0 "OK\n"  ""                       "OK\n" ""  PASS
  mock "out: run_ok mismatch   -> FAIL"        out run_ok           0 "BAD\n" ""                       "OK\n" ""  FAIL
  mock "err: reject+match      -> PASS"        error frontend_reject 0 ""     "ditc: ERROR: $E"        ""    "$E" PASS
  mock "err: reject+nomat      -> UNSUPPORTED" error frontend_reject 0 ""     "dit: syntax error"      ""    "$E" UNSUPPORTED
  mock "err: compiler_crash    -> FAIL"        error compiler_crash 0 ""      "ditc exit 2"            ""    "$E" FAIL
  mock "err: invalid_artifact  -> FAIL"        error invalid_artifact 0 ""    "clang rejected .ll"     ""    "$E" FAIL
  mock "err: link_fail         -> FAIL"        error link_fail      0 ""      "ld: undefined _main"    ""    "$E" FAIL
  mock "err: run_crash         -> FAIL"        error run_crash      133 ""    "exit 133"               ""    "$E" FAIL
  mock "err: run_ok (missed rejection) -> FAIL" error run_ok        0 "hi\n"  ""                       ""    "$E" FAIL

  printf 'self-test: parse_case whitespace tolerance\n'
  pc_check "hdr: ';; name: foo'"            ';; name: foo'              CASE_NAME     foo
  pc_check "hdr: space before colon"        ';; name : foo'             CASE_NAME     foo
  pc_check "hdr: extra whitespace trimmed"  ';; name:   foo   '         CASE_NAME     foo
  pc_check "hdr: no space after ;;"         ';;name: foo'               CASE_NAME     foo
  pc_check "hdr: padded key and value"      ';;   category   :   memory  ' CASE_CATEGORY memory
  pc_check "hdr: no space after colon"      ';; expect:error'           CASE_EXPECT   error
  pc_check "hdr: value keeps inner colon"   ';; error: see: note'       CASE_ERROR    'see: note'

  if [ "$st_fail" -eq 0 ]; then
    printf 'self-test: all checks passed\n'
    return 0
  fi
  printf 'self-test: %d failure(s)\n' "$st_fail"
  return 1
}

[ "$MODE" = "self-test" ] && { self_test; exit $?; }

# ---------------------------------------------------------------------------
# FRESHNESS: never silently test a stale stage-0 binary. Fail fast (exit 2)
# unless ALLOW_STALE=1. The harness never auto-rebuilds.
# ---------------------------------------------------------------------------
if [ -f "$DIT_SRC" ] && [ -x "$DIT" ] && [ "$DIT_SRC" -nt "$DIT" ] && [ "$ALLOW_STALE" != "1" ]; then
  printf 'error: stale stage-0 binary: %s is newer than %s\n' "$DIT_SRC" "$DIT" >&2
  printf 'rebuild with `make`, or set ALLOW_STALE=1 to intentionally test a historical snapshot.\n' >&2
  exit 2
fi
if [ "$ALLOW_STALE" = "1" ] && [ -f "$DIT_SRC" ] && [ -x "$DIT" ] && [ "$DIT_SRC" -nt "$DIT" ]; then
  printf 'warning: ALLOW_STALE=1 — %s is newer than %s; results may not reflect current source\n' "$DIT_SRC" "$DIT" >&2
fi

# ---------------------------------------------------------------------------
# Backend availability
# ---------------------------------------------------------------------------
NATIVE_OK=1
if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
  NATIVE_OK=0
fi
[ -x "$DIT" ] || NATIVE_OK=0
SDK=""
if [ "$NATIVE_OK" -eq 1 ]; then
  SDK=$(xcrun -sdk macosx --show-sdk-path 2>/dev/null) || NATIVE_OK=0
fi

S0LLVM_OK=1
[ -x "$DIT" ] || S0LLVM_OK=0
command -v clang >/dev/null 2>&1 || S0LLVM_OK=0

# Build the self-hosted compiler once (cached; rebuilt when $DITC_LL is newer).
# Build to a temp file and move on success so a failed rebuild never leaves a
# stale ditc that could be mistaken for a fresh one.
SELFHOST_OK=1
if command -v clang >/dev/null 2>&1 && [ -f "$DITC_LL" ]; then
  if [ ! -x "$BUILD/ditc" ] || [ "$DITC_LL" -nt "$BUILD/ditc" ]; then
    rm -f "$BUILD/ditc"
    if clang -O3 -x ir "$DITC_LL" -o "$BUILD/ditc.tmp" 2> "$BUILD/ditc.build.err"; then
      mv "$BUILD/ditc.tmp" "$BUILD/ditc"
    else
      rm -f "$BUILD/ditc.tmp"
      SELFHOST_OK=0
    fi
  fi
else
  SELFHOST_OK=0
fi
[ -x "$BUILD/ditc" ] || SELFHOST_OK=0

# ---------------------------------------------------------------------------
# Main loop
# ---------------------------------------------------------------------------
pass=0; fail=0; unsup=0
n_pass=0; n_fail=0; n_unsup=0
s_pass=0; s_fail=0; s_unsup=0
h_pass=0; h_fail=0; h_unsup=0

printf 'Dit backend parity — native / s0llvm / selfhost\n'
printf 'DIT=%s DIT_SRC=%s DITC_LL=%s BUILD=%s\n' "$DIT" "$DIT_SRC" "$DITC_LL" "$BUILD"
printf 'backends: native=%s s0llvm=%s selfhost=%s\n\n' \
  "$([ "$NATIVE_OK" -eq 1 ] && echo on || echo off)" \
  "$([ "$S0LLVM_OK" -eq 1 ] && echo on || echo off)" \
  "$([ "$SELFHOST_OK" -eq 1 ] && echo on || echo off)"

for f in "$CASES"/*.dt; do
  [ -e "$f" ] || continue
  parse_case "$f"
  printf '%s [%s]\n' "$CASE_NAME" "$CASE_CATEGORY"

  for backend in native s0llvm selfhost; do
    case "$backend" in
      native)   run_native   "$CASE_SRC" "$CASE_NAME" ;;
      s0llvm)   run_s0llvm   "$CASE_SRC" "$CASE_NAME" ;;
      selfhost) run_selfhost "$CASE_SRC" "$CASE_NAME" ;;
    esac
    classify
    if [ "$RESULT" = "PASS" ]; then
      printf '  %-9s %-11s\n' "$backend" "$RESULT"
    else
      printf '  %-9s %-11s %s\n' "$backend" "$RESULT" "$REASON"
    fi
    case "$backend:$RESULT" in
      native:PASS)        n_pass=$((n_pass+1)) ;;
      native:FAIL)        n_fail=$((n_fail+1)) ;;
      native:UNSUPPORTED) n_unsup=$((n_unsup+1)) ;;
      s0llvm:PASS)        s_pass=$((s_pass+1)) ;;
      s0llvm:FAIL)        s_fail=$((s_fail+1)) ;;
      s0llvm:UNSUPPORTED) s_unsup=$((s_unsup+1)) ;;
      selfhost:PASS)        h_pass=$((h_pass+1)) ;;
      selfhost:FAIL)        h_fail=$((h_fail+1)) ;;
      selfhost:UNSUPPORTED) h_unsup=$((h_unsup+1)) ;;
    esac
    case "$RESULT" in
      PASS) pass=$((pass+1)) ;;
      FAIL) fail=$((fail+1)) ;;
      UNSUPPORTED) unsup=$((unsup+1)) ;;
    esac
  done
  printf '\n'
done

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
printf '%s\n' '--------------------------------------------------------------'
printf '%-10s %6s %6s %12s\n' backend PASS FAIL UNSUPPORTED
printf '%-10s %6d %6d %12d\n' native   "$n_pass" "$n_fail" "$n_unsup"
printf '%-10s %6d %6d %12d\n' s0llvm   "$s_pass" "$s_fail" "$s_unsup"
printf '%-10s %6d %6d %12d\n' selfhost "$h_pass" "$h_fail" "$h_unsup"
printf '%s\n' '--------------------------------------------------------------'
printf 'total: %d PASS, %d FAIL, %d UNSUPPORTED\n' "$pass" "$fail" "$unsup"

if [ "$fail" -ne 0 ]; then
  printf 'result: FAIL (%d unexpected failure(s))\n' "$fail"
  exit 1
fi
printf 'result: OK (no failures; unsupported cases reported above)\n'
exit 0
