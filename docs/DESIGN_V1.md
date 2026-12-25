# Dit v1.0 Minimal Engineering Design (`0.13.0-alpha` Baseline)

This document specifies the minimal, zero-bloat implementation path inside Dit's existing architecture (`src/dit.s`, `compiler/ditc.dt`, and `dit llvm`) for the four core v1.0 capabilities. Every addition reuses existing buffers, fixed tables, arena layout, and `f<id>` conventions.

## 1. Generics & Trait Monomorphization

- **Syntax extension** (backwards-compatible with `SPEC.md`): allow single-letter type params `A`/`B` in declarations (`f<id> <ptypes>><ret>[@<eff>] <expr>`) and explicit call-site instantiation `c<id><<type_args>>` (e.g. `c4<i,i>`). Default unannotated calls remain monomorphic `f0`..`f63`.
- **Specialization table**: add a fixed-size table next to `fn_exists` / `fn_arity` / `fn_body_ptr` in `src/dit.s` (and a companion arena struct in `ditc.dt`):
  - `mono_tab`: 128 entries × 16 bytes (`base_id: u8`, `n_targs: u8`, `targs[4]: u8`, `mangled_id: u16`, `body_ptr: u64`).
  - Expand `fn_exists` / `fn_arity` / `fn_body_ptr` index range from `64` to `192` (`0..63` user functions, `64..191` synthesized specializations).
- **ID mangling**: deterministic hash-free slot assignment on first call-site encounter. Internal/LLVM symbol is `@dit_f<id>_<targs>` (e.g. `@dit_f4_ii`); ARM64 label is `_dit_f<id>_<targs>`. Deduplicate by scanning `(base_id, targs[0..3])`.
- **Trait dispatch (static only)**: encode traits as required method signatures (`f<id>`) stored in a compile-time vtable-free lookup table (`trait_impl[trait_id][type_tag] -> fn_id`). At a generic call site, substitute `A`/`B` → concrete type tag, resolve the impl `fn_id`, and emit a direct call into the specialized clone. No runtime dictionaries or boxing.
- **Pass ordering**: run monomorphization immediately after `resolve_imports` and `scan_fn_arities`, before `cmd_check_exec` / `cmd_compile_exec` / `cmd_llvm_exec`. All backends automatically consume specialized `f64..f191` bodies with zero backend changes.

## 2. Native IEEE-754 `f32` / `f64`

- **Type tags & literals**: add `f` (`f32`) and `F` (`f64`) to `SPEC.md` and `cur_ptypes`. Reuse `#` with decimal/exponent parsing (`#<digits>.<digits>` or suffix `f`/`F`); keep existing `#<int>` fast-path unchanged.
- **ARM64 backend (`src/dit.s`)**:
  - Map local slots `0`..`7` for float-typed locals onto NEON/FP callee-saved/scratch registers `s0`..`s7` (`f32`) and `d0`..`d7` (`f64`), leaving `w19`..`w26` intact for integer slots. Use `s0`/`d0` as the expression result register when `cur_rtype` is `f`/`F`.
  - Lower `+ - * /` to `fadd`/`fsub`/`fmul`/`fdiv`, comparisons `= ! < >` to `fcmp` + `cset`, and add explicit bit/scalar casts via existing `K` or a single-byte opcode (avoid implicit int↔float coercion).
  - Arena storage in `dit_mem`: store `f32` directly in a 32-bit slot (`str s0, [x10, w9, uxtw #2]`) and `f64` across two consecutive 32-bit slots (little-endian `lo`/`hi` with bounds check `idx + 1 < 65536`).
- **LLVM IR backend (`dit llvm` & `ditc.dt`)**:
  - Emit `float` / `double` in function signatures, `alloca float` / `alloca double` for float-typed `%s0`..`%s7`, and `fadd`/`fsub`/`fmul`/`fdiv`/`fcmp oeq|one|olt|ogt`.
  - Use `bitcast i32 <-> float` for single-slot `dit_mem` loads/stores and `bitcast double -> i64` split into two `i32` slots for `f64`.
- **Effect & checking**: float arithmetic is pure (no effect bit required); checked ops `+?`/`-?`/`*?`/`/?` remain integer-only unless extended to trap on NaN/Inf via `@llvm.trap()`.

## 3. OS-Level Concurrency & Atomics

- **Surface**: reuse the effect system by reserving `@m` (currently declared in `SPEC.md` as mutable state) for shared-memory concurrency/atomics. Keep core opcodes minimal:
  - Spawn / join: `X <fn_id> <arg>` → `thread_handle: i32` (`@m`), `J <handle>` → `i32` (blocks until exit, returns thread result).
  - Atomics on `dit_mem` indices: `@+ <idx> <delta>` (atomic fetch-add, `seq_cst`), `@= <idx> <expected> <desired>` (CAS, returns old value).
- **LLVM IR backend (`dit llvm` & `ditc.dt`)**:
  - Declare `i32 @pthread_create(ptr, ptr, ptr, ptr)` and `i32 @pthread_join(i32, ptr)` (or wrap in a 15-line `@dit_spawn` / `@dit_join` runtime stub over a fixed `pthread_t[64]` table using POSIX threads).
  - Emit native LLVM atomic instructions directly against `@dit_mem`:
    - `atomicrmw add ptr %p, i32 %delta seq_cst`
    - `cmpxchg ptr %p, i32 %exp, i32 %des seq_cst seq_cst` (extract value element `0`).
  - No `libc` beyond standard `libpthread` / POSIX system symbols already present on macOS and Linux.
- **Native ARM64 & Linux backends**:
  - macOS (`src/dit.s`): link/call libSystem `pthread_create` / `pthread_join` (Darwin forbids raw kernel thread creation without pthread TLS setup).
  - Linux (`ditc-linux-arm64.dt` / `ditc-linux-x86_64.dt`): raw `clone` syscall (`220` on AArch64, `56` on x86_64) with `CLONE_VM|CLONE_FS|CLONE_FILES|CLONE_SIGHAND|CLONE_THREAD`, using a 64 KB stack slice carved from a static BSS pool, plus `futex` for `J`.
  - ARM64 atomic instructions: `ldaddal w1, w0, [x2]` (LSE) or `ldaxr`/`add`/`stlxr` retry loop for baseline ARMv8.0 compatibility.
- **Safety invariant**: a spawned function `f<id>` may only take a scalar `i32` arg (or arena index) and cannot capture caller stack slots `0`..`7`. Ownership checker (`M`) marks any moved arena handle unavailable in the parent until `J`.

## 4. Full Static Type Checker, `--json`, and Imports (`u`) in `compiler/ditc.dt`

Currently `compiler/ditc.dt` (15.9 KB, `f0`..`f9`) compiles itself to `compiler/ditc.ll` with effect-bit checking (`@i`=1, `@f`=2, `@t`=4), single-digit functions `f0`..`f9`, and plain-text `ERROR:` messages.

To achieve feature parity with `src/dit.s` without breaking the self-hosted fixed-point (`stage1.ll == stage2.ll`):

1. **Type table & expression type inference** (expand state struct `H#8` → `H#16`):
   - Store per-function metadata in `dit_mem`: `fn_exists[64]`, `fn_arity[64]`, `fn_ptypes[64*4]`, `fn_rtype[64]`, `fn_eff[64]`.
   - Extend `f1` to return a packed `(ssa_ref, type_tag)` pair (or record last-emitted type in state slot `.8`). Validate slot types on `L`/`M`, operand types on `+ - * / = ! < >`, checked ops, branch arms in `~`, and call arg count/types in `c<id>`.
   - Extend `slot_moved[8]` in `dit_mem` to mirror `src/dit.s`'s flow-sensitive move check across `~` branches.
2. **Multi-digit function IDs (`f0`..`f63`) & arity `0`..`4`**:
   - Replace single-digit `g .0 0 .1 0` reads after `f`/`c` with a decimal loop helper (matching `parse_i32_dec` in `src/dit.s`).
   - Emit LLVM function headers with dynamic parameter lists based on `fn_arity[id]` instead of hardcoded `(i32 %p0, i32 %p1)`.
3. **Structured `--json` diagnostics**:
   - Track 1-based line counter in state slot `.9` (increment on byte `10` in `f4`/whitespace skip).
   - Add a `json_mode` flag in state slot `.10`. On success/error, emit the exact schema used by `src/dit.s`:
     - OK: `{"ok":true,"functions":<n>,"errors":[]}`
     - Error: `{"ok":false,"error":"<msg>","fn":<id>,"line":<ln>}`
4. **Module imports (`u <path.dt> [+<offset>]`)**:
   - Add a pre-pass function `f10` that scans `D#32768` source buffer for lines starting with `u `, tracks seen paths in an arena string table (max 32 modules, deduplicated), reads each file via `fopen`/`fgetc`/`fclose` (reusing `@f` effect), and splices imported `f...` / `u...` lines into a secondary `D` buffer.
   - Run up to 8 passes to match `resolve_imports` in `src/dit.s`, preserving optional `+<offset>` function ID shifting during splice.
5. **Bootstrap verification**:
   - Keep every new helper pure Dit using only the existing `0.13.0-alpha` opcode set so `ditc.dt` compiles itself directly before enabling new features in its own source (`stage1.ll == stage2.ll` gate on every step).

## Implementation Order

| Step | Component | Primary Files | Verification Gate |
|---|---|---|---|
| 1 | `ditc.dt` type checker, `f0..f63`, `--json`, `u` imports | `compiler/ditc.dt` | `stage1.ll == stage2.ll` + `--json` diff vs `src/dit.s` |
| 2 | Native `f32`/`f64` | `src/dit.s`, `compiler/ditc.dt` | `dit compile` + `dit llvm` parity tests |
| 3 | Generics & trait monomorphization | `src/dit.s`, `compiler/ditc.dt` | Specialized call-site & dedup tests |
| 4 | OS concurrency (`X`/`J`) & atomics (`@+`/`@=`) | `src/dit.s`, `compiler/ditc.dt`, Linux backends | Multi-thread counter & race-free CAS test |
