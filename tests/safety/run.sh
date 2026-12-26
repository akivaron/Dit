#!/bin/sh
# tests/safety/run.sh — Dit memory-safety suite (staged model: docs/MEMORY_SAFETY_V1.md).
#
# Artifacts go to build/safety/** only (build/ is git-ignored), named
# <category>_<name>.* to prevent basename collisions across categories.
# This script reads ${DIT:-./build/dit} and the .dt cases below tests/safety/;
# it does not modify tests/run_tests.sh, compiler sources, std/, examples/, or
# any existing file. Not wired into the Makefile (outside this task's scope).
#
# Categories:
#   positive/  checker MUST accept: rc==0 AND "ok":true            -> pass/fail
#   negative/  checker MUST reject: rc==1 AND exact error JSON     -> pass/fail
#   runtime/   compiled binary MUST exit 2                         -> pass/fail/skip
#   llvm/      paired native-vs-LLVM execution (stage-0 `dit llvm` + clang):
#              llvm_case = both backends MUST match expected exit codes (pass/fail);
#              llvm_hole = backend divergence, informational ONLY when both
#              exit codes match the documented values, else FAIL.
#              LLVM cases use single-expression, p-free bodies because the
#              stage-0 LLVM emitter supports no `p` and silently skips trailing
#              body tokens (skip_to_eol) — see docs/MEMORY_SAFETY_V1.md §1.2.
#   holes/     checker ACCEPTS today (rc==0 AND "ok":true); demonstrates
#              documented holes (doc section 2). Informational ONLY when
#              positively verified; clean rejection, crash, missing binary,
#              bad JSON, harness failure, or runtime drift is FAIL.
#   future/    proposed syntax/rules; MUST be rejected today with rc==1 AND
#              the exact {"ok":false,"error":"syntax error",...} JSON.
#              rc==0, rc>128, empty output, or a different error is FAIL.
#
# Harness rules:
#   - every dit invocation captures stdout+rc (run_check); no pipeline
#     discards dit's exit code
#   - all JSON/error matching uses grep -qF (literal strings)
#   - compile_run returns 100 (dit compile) / 101 (as) / 102 (ld) on tool
#     failure, with diagnostics in build/safety/*.log — distinct from program
#     exit codes (this suite's programs exit 0 or 2 only); rc>128 = crash
#   - output comparison appends a \036 sentinel inside the captured stream so
#     trailing newlines cannot be stripped into a false pass; `want` lists
#     expected lines without trailing newline (exactly one trailing \n expected)
#   - DIT environment variable overrides the compiler path (default ./build/dit)
#
# Usage: sh tests/safety/run.sh   (from anywhere; cds to repo root)
set -u
ulimit -c 0 2>/dev/null || true   # no core files from intentional-crash probes

cd "$(dirname "$0")/../.." || exit 1
DIT=${DIT:-./build/dit}
OUT=./build/safety
mkdir -p "$OUT"

pass=0; fail=0; skip=0; info=0
ok()   { pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; }
skipped() { skip=$((skip+1)); printf 'skip %s\n' "$1"; }
note() { info=$((info+1)); printf 'info %s\n' "$1"; }

# --- toolchain detection (native compile+link+run) -------------------------
TOOLCHAIN=0
SDK=
if [ "$(uname -s)" = "Darwin" ] && [ "$(uname -m)" = "arm64" ] \
   && command -v as >/dev/null 2>&1 && command -v ld >/dev/null 2>&1 \
   && command -v xcrun >/dev/null 2>&1; then
    SDK=$(xcrun -sdk macosx --show-sdk-path 2>/dev/null)
    [ -n "$SDK" ] && TOOLCHAIN=1
fi

# --- LLVM backend detection (stage-0 dit llvm + clang) ---------------------
HAVE_CLANG=0
command -v clang >/dev/null 2>&1 && HAVE_CLANG=1

# run_check <file> -> sets CHK_OUT (stdout+stderr) and CHK_RC. Never loses rc.
run_check() {
    CHK_OUT=$("$DIT" check --json "$1" 2>&1)
    CHK_RC=$?
}

# compile_run <file> -> stdout: program output + \036 sentinel.
# rc: program exit code, or 100 (dit compile failed) / 101 (as failed) /
# 102 (ld failed). Diagnostics preserved in $OUT/<category>_<name>.{compile,as,ld}.log.
compile_run() {
    CR_F=$1
    CR_REL=${CR_F#tests/safety/}
    CR_CAT=${CR_REL%%/*}
    CR_N=$(basename "$CR_F" .dt)
    CR_BASE="$OUT/${CR_CAT}_${CR_N}"
    if ! "$DIT" compile "$CR_F" > "$CR_BASE.s" 2> "$CR_BASE.compile.log"; then
        return 100
    fi
    if ! as -arch arm64 -o "$CR_BASE.o" "$CR_BASE.s" 2> "$CR_BASE.as.log"; then
        return 101
    fi
    if ! ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$CR_BASE.bin" "$CR_BASE.o" 2> "$CR_BASE.ld.log"; then
        return 102
    fi
    "$CR_BASE.bin"
    CR_RC=$?
    printf '\036'
    return "$CR_RC"
}

# match_output <want> <actual-with-sentinel> -> 0 on exact match.
# Sentinel makes trailing-newline differences visible (no false passes).
match_output() {
    if [ -z "$1" ]; then
        MO_EXP=$(printf '\036')
    else
        MO_EXP=$(printf '%s\n\036' "$1")
    fi
    [ "$2" = "$MO_EXP" ]
}

# llvm_run <file> -> stdout: program output + \036 sentinel; rc: program exit
# code, or 100 (dit llvm failed) / 101 (clang failed). Artifacts
# $OUT/<category>_<name>.ll / .llbin; diagnostics in .llvm.log / .clang.log.
llvm_run() {
    LR_F=$1
    LR_REL=${LR_F#tests/safety/}
    LR_CAT=${LR_REL%%/*}
    LR_N=$(basename "$LR_F" .dt)
    LR_BASE="$OUT/${LR_CAT}_${LR_N}"
    if ! "$DIT" llvm "$LR_F" > "$LR_BASE.ll" 2> "$LR_BASE.llvm.log"; then
        return 100
    fi
    if ! clang -O3 -x ir "$LR_BASE.ll" -o "$LR_BASE.llbin" 2> "$LR_BASE.clang.log"; then
        return 101
    fi
    "$LR_BASE.llbin"
    LR_RC=$?
    printf '\036'
    return "$LR_RC"
}

# run_both <file> -> sets BOTH_LRC (LLVM rc) and BOTH_NRC (native rc).
# Returns 0 on success, 1 after bad(), 2 when skipped (toolchain missing).
# Harness codes 100/101/102 are caught here and never reach rc comparison.
run_both() {
    RB_F=$1
    if [ ! -x "$DIT" ]; then bad "$RB_F — $DIT missing or not executable"; return 1; fi
    if [ "$HAVE_CLANG" != 1 ] || [ "$TOOLCHAIN" != 1 ]; then
        skipped "$RB_F — paired case skipped (needs clang + macOS arm64 toolchain)"; return 2
    fi
    run_check "$RB_F"
    if [ "$CHK_RC" != 0 ] || ! printf '%s' "$CHK_OUT" | grep -qF '"ok":true'; then
        bad "$RB_F — checker rejected a paired case (rc=$CHK_RC): $(first_line "$CHK_OUT")"; return 1
    fi
    RB_LOUT=$(llvm_run "$RB_F"); BOTH_LRC=$?
    case $BOTH_LRC in
        100|101) bad "$RB_F — harness: dit llvm/clang failed (rc=$BOTH_LRC); see $(art_base "$RB_F").*.log"; return 1;;
    esac
    RB_NOUT=$(compile_run "$RB_F"); BOTH_NRC=$?
    case $BOTH_NRC in
        100|101|102) bad "$RB_F — harness: native compile/as/ld failed (rc=$BOTH_NRC); see $(art_base "$RB_F").*.log"; return 1;;
    esac
    return 0
}

# llvm_case <file> <expected_llvm_rc> <expected_native_rc> — pass/fail:
# both backends executed, exit codes compared exactly (rc>128 values such as
# 133/138 are compared like any other; they are only ever expected in
# llvm_hole divergence cases).
llvm_case() {
    f=$1; wl=$2; wn=$3
    run_both "$f"; r=$?
    [ "$r" != 0 ] && return
    if [ "$BOTH_LRC" = "$wl" ] && [ "$BOTH_NRC" = "$wn" ]; then
        ok "$f — llvm rc=$BOTH_LRC, native rc=$BOTH_NRC (both as documented)"
    else
        bad "$f — rc mismatch: llvm=$BOTH_LRC (want $wl), native=$BOTH_NRC (want $wn)"
    fi
}

# llvm_hole <file> <expected_llvm_rc> <expected_native_rc> <note> —
# informational ONLY when both backends reproduce the documented divergence
# exactly; any drift (including an unexpected crash) is FAIL (doc may be stale).
llvm_hole() {
    f=$1; wl=$2; wn=$3; txt=$4
    run_both "$f"; r=$?
    [ "$r" != 0 ] && return
    if [ "$BOTH_LRC" = "$wl" ] && [ "$BOTH_NRC" = "$wn" ]; then
        note "$f — HOLE confirmed on both backends: llvm rc=$BOTH_LRC, native rc=$BOTH_NRC ($txt)"
    else
        bad "$f — divergence drifted: llvm=$BOTH_LRC (want $wl), native=$BOTH_NRC (want $wn); doc may be stale"
    fi
}

# first_line <string> -> first line, for messages
first_line() { printf '%s' "$1" | head -1; }

# art_base <file> -> artifact base path $OUT/<category>_<name> (no extension)
art_base() {
    AB_REL=${1#tests/safety/}
    AB_CAT=${AB_REL%%/*}
    printf '%s/%s_%s' "$OUT" "$AB_CAT" "$(basename "$1" .dt)"
}

# --- assertion helpers -----------------------------------------------------

# check_ok <file> [expected_stdout] — checker accepts (rc==0 AND "ok":true);
# with expected_stdout, also compile+run and require rc==0 + exact stdout.
check_ok() {
    f=$1; want=${2:-}
    if [ ! -x "$DIT" ]; then bad "$f — $DIT missing or not executable (run make first)"; return; fi
    run_check "$f"
    if [ "$CHK_RC" != 0 ]; then
        bad "$f — checker rc=$CHK_RC (want 0): $(first_line "$CHK_OUT")"; return
    fi
    if ! printf '%s' "$CHK_OUT" | grep -qF '"ok":true'; then
        bad "$f — checker rc=0 but output lacks \"ok\":true: $(first_line "$CHK_OUT")"; return
    fi
    if [ -z "$want" ]; then ok "$f — check ok (rc=0, ok:true)"; return; fi
    if [ "$TOOLCHAIN" != 1 ]; then
        skipped "$f — check ok; runtime skipped (no macOS arm64 toolchain)"; return
    fi
    out=$(compile_run "$f"); rc=$?
    case $rc in
        100|101|102) bad "$f — harness: compile/as/ld failed (rc=$rc); see $(art_base "$f").*.log"; return;;
    esac
    if [ "$rc" -gt 128 ]; then bad "$f — program crashed (rc=$rc)"; return; fi
    if [ "$rc" != 0 ]; then bad "$f — program rc=$rc (want 0)"; return; fi
    if match_output "$want" "$out"; then
        ok "$f — check ok; run rc=0, stdout exact match (sentinel-strict)"
    else
        bad "$f — stdout mismatch: got [$(first_line "$out")] want [$want]"
    fi
}

# check_err <file> <exact error> — checker rejects: rc==1 AND JSON contains
# both "ok":false and "error":"<exact error>" (literal grep -qF).
check_err() {
    f=$1; msg=$2
    if [ ! -x "$DIT" ]; then bad "$f — $DIT missing or not executable"; return; fi
    run_check "$f"
    if [ "$CHK_RC" != 1 ]; then
        bad "$f — checker rc=$CHK_RC (want exactly 1): $(first_line "$CHK_OUT")"; return
    fi
    if ! printf '%s' "$CHK_OUT" | grep -qF '"ok":false'; then
        bad "$f — rc=1 but output lacks \"ok\":false: $(first_line "$CHK_OUT")"; return
    fi
    if printf '%s' "$CHK_OUT" | grep -qF "\"error\":\"$msg\""; then
        ok "$f — rejected rc=1 with \"$msg\""
    else
        bad "$f — want error \"$msg\", got: $(first_line "$CHK_OUT")"
    fi
}

# run_exit2 <file> — compiles, runs, expects program exit code 2.
# Missing compiler is FAIL (guarded before any toolchain skip).
run_exit2() {
    f=$1
    if [ ! -x "$DIT" ]; then bad "$f — $DIT missing or not executable (run make first)"; return; fi
    if [ "$TOOLCHAIN" != 1 ]; then skipped "$f — runtime case skipped (no macOS arm64 toolchain)"; return; fi
    run_check "$f"
    if [ "$CHK_RC" != 0 ] || ! printf '%s' "$CHK_OUT" | grep -qF '"ok":true'; then
        bad "$f — checker rejected a runtime case (rc=$CHK_RC): $(first_line "$CHK_OUT")"; return
    fi
    out=$(compile_run "$f"); rc=$?
    case $rc in
        100|101|102) bad "$f — harness: compile/as/ld failed (rc=$rc); see $(art_base "$f").*.log"; return;;
    esac
    if [ "$rc" -gt 128 ]; then bad "$f — program crashed (rc=$rc)"; return; fi
    if [ "$rc" = 2 ]; then ok "$f — traps cleanly (exit 2)"
    else bad "$f — expected exit 2, got rc=$rc"; fi
}

# hole <file> [expected_stdout] — informational ONLY when positively verified:
# checker accepts (rc==0 AND "ok":true). A clean rejection (rc==1 + ok:false
# JSON), crash, missing binary, non-JSON output, harness failure, non-zero
# program rc, or stdout drift from the doc is FAIL (doc may be stale).
hole() {
    f=$1; want=${2:-}
    if [ ! -x "$DIT" ]; then bad "$f — $DIT missing or not executable"; return; fi
    run_check "$f"
    if [ "$CHK_RC" = 1 ] && printf '%s' "$CHK_OUT" | grep -qF '"ok":false'; then
        bad "$f — checker now REJECTS cleanly (rc=1, ok:false); doc hole list may be stale: $(first_line "$CHK_OUT")"; return
    fi
    if [ "$CHK_RC" != 0 ]; then
        bad "$f — checker rc=$CHK_RC (crash/harness failure; want 0): $(first_line "$CHK_OUT")"; return
    fi
    if ! printf '%s' "$CHK_OUT" | grep -qF '"ok":true'; then
        bad "$f — checker rc=0 but output is not ok:true JSON: $(first_line "$CHK_OUT")"; return
    fi
    # Expected condition positively verified: checker accepts.
    if [ -z "$want" ]; then
        note "$f — HOLE confirmed: checker accepts (rc=0, ok:true); see doc section 2"; return
    fi
    if [ "$TOOLCHAIN" != 1 ]; then
        note "$f — HOLE confirmed: checker accepts; runtime evidence skipped (no toolchain)"; return
    fi
    out=$(compile_run "$f"); rc=$?
    case $rc in
        100|101|102) bad "$f — harness: compile/as/ld failed (rc=$rc) although checker accepted; see $(art_base "$f").*.log"; return;;
    esac
    if [ "$rc" -gt 128 ]; then bad "$f — program crashed (rc=$rc)"; return; fi
    if [ "$rc" != 0 ]; then
        bad "$f — checker accepts but program rc=$rc (want 0); doc evidence may be stale"; return
    fi
    if match_output "$want" "$out"; then
        note "$f — HOLE confirmed: checker accepts; run rc=0, stdout matches doc (sentinel-strict)"
    else
        bad "$f — checker accepts but stdout drifted from doc: got [$(first_line "$out")] want [$want]"
    fi
}

# future <file> <proposed rule> — informational ONLY when positively verified:
# checker rejects with rc==1 AND the exact {"ok":false,"error":"syntax error",...}
# JSON. rc==0, rc>128 (crash), other rc, empty output, or a different error is FAIL.
future() {
    f=$1; rule=$2
    if [ ! -x "$DIT" ]; then bad "$f — $DIT missing or not executable"; return; fi
    run_check "$f"
    if [ "$CHK_RC" -gt 128 ]; then bad "$f — checker crashed (rc=$CHK_RC)"; return; fi
    if [ "$CHK_RC" = 0 ]; then
        bad "$f — UNEXPECTED: checker accepts (rc=0): $(first_line "$CHK_OUT")"; return
    fi
    if [ "$CHK_RC" != 1 ]; then
        bad "$f — checker rc=$CHK_RC (want exactly 1): $(first_line "$CHK_OUT")"; return
    fi
    if [ -z "$CHK_OUT" ]; then bad "$f — empty checker output (rc=1)"; return; fi
    if printf '%s' "$CHK_OUT" | grep -qF '{"ok":false,"error":"syntax error"'; then
        note "$f — future/unsupported today (rc=1, exact syntax-error JSON); proposed: $rule"
    else
        bad "$f — rc=1 but not the exact syntax-error JSON: $(first_line "$CHK_OUT")"
    fi
}

# --- cases -----------------------------------------------------------------
# Positive: supported by the current checker (v0.13.0-alpha, src/dit.s).
check_ok tests/safety/positive/move_single.dt
check_ok tests/safety/positive/move_reassign.dt
check_ok tests/safety/positive/move_branch_disjoint.dt
check_ok tests/safety/positive/arena_bounds_ok.dt '42'
check_ok tests/safety/positive/vec_fixed_ok.dt '3'
check_ok tests/safety/positive/vec_dynamic_ok.dt '3
30'
check_ok tests/safety/positive/enum_ok.dt '42'
check_ok tests/safety/positive/scope_k_contained.dt '42'

# Negative: supported rejections with exact checker errors.
# slot_oob.dt exercises the documented 0..7 slot bound on the declaration
# path (L rejects slot 8); uninit_slot_read.dt exercises the read path
# (slot 2 read with only slots 0..1 declared).
check_err tests/safety/negative/move_use_after_move.dt 'use after move'
check_err tests/safety/negative/move_double_move.dt 'use after move'
check_err tests/safety/negative/move_branch_merge.dt 'use after move'
check_err tests/safety/negative/move_in_loop_persists.dt 'use after move'
check_err tests/safety/negative/slot_oob.dt 'slot index out of bounds'
check_err tests/safety/negative/uninit_slot_read.dt 'slot index out of bounds'

# Runtime traps: current runtime behavior (exit 2), native macOS arm64 only.
run_exit2 tests/safety/runtime/oob_array_load.dt
run_exit2 tests/safety/runtime/vec_push_overflow.dt
run_exit2 tests/safety/runtime/neg_alloc.dt
run_exit2 tests/safety/runtime/kdiv_zero.dt

# Holes: accepted today; each maps to a documented hole (doc section 2).
hole tests/safety/holes/scope_alias.dt '77
77'
hole tests/safety/holes/handle_fabricate.dt '99'
hole tests/safety/holes/struct_field_oob.dt '99'
hole tests/safety/holes/vec_stale_index.dt '99
10'
hole tests/safety/holes/enum_tag_confusion.dt '42'
# Check-only holes (checker accepts programs the backends cannot honor):
hole tests/safety/holes/arity5_declared.dt
hole tests/safety/holes/slot9_read.dt

# LLVM backend (stage-0 dit llvm + clang), paired with native execution.
# Consistent traps — pass/fail (llvm rc, native rc):
llvm_case tests/safety/llvm/h_neg.dt 2 2
llvm_case tests/safety/llvm/e_oob.dt 2 2
llvm_case tests/safety/llvm/d_oob.dt 2 2
llvm_case tests/safety/llvm/array_oob.dt 2 2
llvm_case tests/safety/llvm/fget_oob.dt 2 2
llvm_case tests/safety/llvm/kdiv0.dt 2 2
# Backend divergences — informational only when both rcs match the doc:
llvm_hole tests/safety/llvm/vpush_no_cap_check.dt 0 2 'LLVM ^ push loads no cap (doc H8)'
llvm_hole tests/safety/llvm/g_no_len_check.dt 0 2 'LLVM g loads no len (doc H9)'
llvm_hole tests/safety/llvm/vnew_no_neg_check.dt 0 2 'LLVM V-new lacks negative-cap check (doc H10)'
llvm_hole tests/safety/llvm/dnew_clamp_divergence.dt 2 0 'native D clamps negative cap; LLVM traps via @dit_ensure at base 0 (doc H11)'
llvm_hole tests/safety/llvm/g_forged_header.dt 2 138 'native g final data load uncapped: forged header -> SIGBUS; LLVM @dit_ptr traps cleanly (doc H12)'
llvm_hole tests/safety/llvm/chkops_trap_divergence.dt 133 0 'checked ops: native Option pair vs LLVM llvm.trap (SIGTRAP) (doc H13)'

# Future: proposed borrow/lifetime syntax & rules (doc sections 4-6).
# Tokens C (shared borrow) and m (mutable borrow) are verified unassigned as of
# the 2026-12-25 review; earlier choices B and b were concurrently assigned
# (TCP listen, byte-string) and the suite caught both by FAILing. If future
# work assigns C or m, these cases FAIL loudly instead of falsely reporting
# "unsupported" — tokens are NOT permanently free.
future tests/safety/future/borrow_shared.dt 'C <slot> <body> shared-borrow scope (stage 3)'
future tests/safety/future/borrow_mut.dt 'm <slot> <body> mutable-borrow scope (stage 3)'
future tests/safety/future/move_while_borrowed.dt 'error: cannot move while borrowed (stage 3)'
future tests/safety/future/grow_while_borrowed.dt 'error: cannot grow Vec while borrowed (stage 3, doc section 6)'

# --- summary ---------------------------------------------------------------
printf '\n safety suite: %d passed, %d failed, %d skipped, %d informational\n' \
    "$pass" "$fail" "$skip" "$info"
[ "$fail" = 0 ]
