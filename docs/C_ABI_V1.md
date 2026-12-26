# C ABI Interop (V1): Verified Smoke Result & Gap Analysis

**Status: experimental spike.** This document records one minimal, actually-executed C-driver smoke test against the Dit native backend, plus an evidence-based gap analysis of what real C parity would require. A passing smoke test is **not** proof of full C ABI support; section 5 lists exactly what was not tested.

> **⚠ OPEN WARNING — x18 (reserved platform register) is still clobbered on main.** On the pinned baseline below, the native backend still emits `x18`/`w18` references in heap/struct/Vec code paths (`examples/struct.dt`, `vec.dt`, `arena.dt`: 9 references each; pure-arithmetic outputs: 0). Calling such Dit functions from C is **unsafe** on macOS ARM64. A candidate fix exists in an attached worktree (`fix-abi-x18-register`) but is **not integrated** into main and was not built or tested for this doc — this warning remains open until a fix lands on main and is re-verified. Details: §3.11.

## Evidence baseline (pinned)

All evidence in this doc is pinned to the following baseline, verified on this machine at **2026-12-25T22:15:28Z** (2026-12-26 06:15 local, UTC+8):

- **Repo:** `main` @ HEAD `6cb06cb271dc3e3ad9e58755a4480c173b703c80` (tracked tree clean at verification time). Commits since the original spike baseline `1c6ea87`: `430e664` (feat(net): pure-Dit socket ops), `a5b8ad2` (feat(net)), `2fac32e` (perf(net)), `6cb06cb` (docs(readme)) — **`src/dit.s` is under active concurrent development.**
- **Compiler source:** `src/dit.s` blob `29f35bc61dcc2041f78aba10a6402eb43321b284` (worktree == HEAD at verification time).
- **Compiler binary:** `build/dit` sha256 `571ccc46949edd5ea24ba4a3e92611cf78fa74d4158c432dcab5ee21f3f5c5c4`, 131376 bytes, mtime 2026-12-26 05:07 +08:00; `dit version` → `dit 0.13.0-alpha (arm64-apple-darwin)`.
- **Toolchain:** Apple clang 21.0.0 (clang-2100.1.1.101), macOS ARM64 (`arm64-apple-darwin`).
- **Re-verification:** every quoted output below was re-run and diff-checked **identical** on this baseline; earlier rounds produced identical output on older `build/dit` binaries (113168 B @ 04:22 and 113952 B @ 04:47 local). Counts and quotes are **revision-dependent** — re-run `sh tests/abi/run.sh` after any compiler change.
- **Attached worktrees (in-flight, NOT integrated; inspected read-only):** `…/Dit-1d70c27a757d/fix-abi-x18-register` (branch `vibe/fix-abi-x18-register`, based on `1c6ea87`; uncommitted `src/dit.s` +274/−4 removing x18 uses from codegen templates; not built or tested here) and `…/fix-llvm-arity-bug` (based on `1c6ea87`; uncommitted changes to `compiler/ditc.dt`, `compiler/ditc.ll`, `src/dit.s`, `tests/run_tests.sh`). This doc describes **main-repo state only** and credits none of that work.

Review rounds 2–3 hardened the spike (platform guards, whitespace-tolerant symbol checks, a static x18 guard, a persistent negative control, x27/x28 sentinel coverage, confined cleanup, baseline pinning, arity wording); each fix and its evidence is listed in section 1.4.

## 1. Verified smoke result

### 1.1 Pipeline

`sh tests/abi/run.sh` (artifacts in `build/abi/`, sources in `tests/abi/`; every output below re-verified verbatim on the pinned baseline):

1. Platform guards: `uname -s` = `Darwin` and `uname -m` = `arm64`, else exit 1.
2. `build/dit check tests/abi/add.dt` → `ok: 2 functions checked`
3. `build/dit compile tests/abi/add.dt > build/abi/add.s` → whitespace-tolerant `grep -E` checks confirm `.globl _dit_f0` / `.globl _dit_f1`
4. **Static x18 guard** on the emitted `add.s` and on the `otool -tv` disassembly of the assembled `add.o`: any `x18`/`w18` reference fails the run loudly (exit 1)
5. `as -arch arm64` → `add.o` (`T _dit_f0`, `T _dit_f1`, **zero undefined symbols**) and `call_checked.o` (sentinel wrapper, section 1.3)
6. `xcrun clang -arch arm64 -O0|-O2 -Wall -Wextra` links `driver.c` + `add.o` + `call_checked.o` into PIE executables (`otool -hv` flags: `NOUNDEFS DYLDLINK TWOLEVEL PIE`); stale binaries are removed before each build
7. Both driver binaries run with exit code 0 (output below)
8. **Negative control**: `sh tests/abi/run_negative_control.sh` assembles `negative_control.s` (deliberately clobbers x19+x28), links it with the same wrapper, and requires the exact clobber mask `0x201` at `-O0` and `-O2`

### 1.2 Output (verbatim, `-O0` and `-O2` identical)

```text
ok dit_f0(20, 22) = 42
ok dit_f0(-7, 3) = -4
ok dit_f0(0, 0) = 0
ok dit_f0(INT32_MAX, 0) = 2147483647
ok dit_f0(INT32_MIN, 0) = -2147483648
ok dit_f0(INT32_MAX, 1) wraps = -2147483648
ok dit_f1(10, 25) = -15
ok dit_f1(-5, -5) = 0
ok dit_f1(0, 0) = 0
ok dit_f0(20, 22) = 42, x19-x28 preserved
ok dit_f1(10, 25) = -15, x19-x28 preserved
PASS: all C-driver ABI smoke checks passed
```

Negative control (both `-O0` and `-O2`, exit 0):

```text
ok negative control: deliberate x19+x28 clobber detected, mask 0x201, result 42 intact
PASS: sentinel mechanism is non-vacuous (x19-x28)
```

The Dit source case (`tests/abi/add.dt`) is two pure functions of shape `f<id> ii>i` — `f0 ii>i +01` (add) and `f1 ii>i -01` (sub). `f0` has the same shape as the existing `examples/math.dt` `f1 ii>i +01` (`add:a,b`), which the repo's own assembly driver already calls with `w0`/`w1` in `tests/run_tests.sh`.

### 1.3 Verified in this spike — scoped claims only

For pure `ii>i` functions, on the pinned baseline (macOS ARM64, Apple clang) — nothing here generalizes beyond these scopes:

- C → Dit calls with **two i32 arguments** work: args arrive in `w0`/`w1`, the i32 result returns in `w0`, matching the Darwin ARM64 C convention.
- **Callee-saved `x19`–`x28` are preserved** across the call (mask `0x0`), verified at runtime by the `call_checked` wrapper (`tests/abi/call_checked.s`): it preloads `x19`–`x28` with `0x5a5a…`, calls the function, and compares afterwards (mask bit i = x(19+i)).
- **The sentinel mechanism is continuously proven non-vacuous**: the negative control stub deliberately clobbers x19 (bit 0) and x28 (bit 9) and the runner requires the exact mask `0x201` plus the correct result — a zero or mis-mapped mask fails the run. The stub's clobbering is contained inside the wrapper's own stack frame (it saves/restores `x19`–`x28`), so the runner process survives to report.
- Boundary values (`INT32_MIN`, `INT32_MAX`) pass through correctly, and Dit `+` is a **wrapping** hardware add (`dit_f0(INT32_MAX, 1) == INT32_MIN`).
- The Dit object **static-links into a default PIE C executable** and runs correctly at `-O0` and `-O2`.
- Symbol naming `_dit_f<id>` maps to C identifier `dit_f<id>` (leading underscore is the Mach-O C convention).
- The emitted `add.s`/`add.o` for this smoke case contain **no x18/w18 references** (static guard, section 3.11).

**Wrapper design note (why `call_checked.s` and not inline asm):** clang's ARM64 inline-asm register pool is 29 allocatable registers (probed on this machine: 28 clobbers + 1 register operand assembles, 29 fails; 19 clobbers + 5 memory operands assembles, 27 fails). Ten sentinel registers plus an honest full caller-saved clobber set plus operands cannot fit in one asm block, and trimming the clobber list to fit compiled but **segfaulted at -O0** (driver exit signal 11, negative control exit 139) because clang kept live values in unlisted registers. A standalone ABI-conforming wrapper has no register-model limit, contains any callee clobbering on its own frame, and is reliable at any optimization level. Additional ad-hoc verification (not committed): a 2000-iteration loop calling the wrapper on `dit_f0` and the clobbering stub at `-O0`/`-O2` produced the exact expected sum (`4002000`), mask `0x0` for `dit_f0` and `0x201` for the stub on every iteration — confirming the wrapper restores its caller's callee-saved registers and detection is stable.

### 1.4 Review round 2 fixes and evidence

| # | Fix | Implementation | Evidence (all executed) |
|---|---|---|---|
| 1 | Check `uname -s` = Darwin **and** `uname -m` = arm64 | `run.sh` + `run_negative_control.sh` guards | Present in both scripts; only exercisable on this Darwin/arm64 machine (the Darwin branch cannot be triggered here — noted as untested) |
| 2 | Whitespace-tolerant `.globl` checks | `grep -E '^[[:space:]]*\.globl[[:space:]]+_dit_fN[[:space:]]*$'` | Matches real `add.s`, leading/trailing/multiple-space variants; correctly rejects `_dit_f00` |
| 3 | Static x18 guard for the pure-arithmetic smoke case | `grep -nE '(^\|[^A-Za-z0-9_])[xw]18([^A-Za-z0-9_]\|$)'` on `add.s` and on `otool -tv add.o`; exit 1 with the offending lines printed | Clean `add.s`/`add.o`: no match. Doctored inputs detected with line numbers: `mov x18, #1`, `add x0, x18, x1`, `mov w18, w0`, and a doctored object via `otool -tv`. No false positives on `#0x18`, `#0x180`, `[x19, #0x18]`. Scope: smoke case only — see 3.11 |
| 4 | Persistent negative control | `tests/abi/negative_control.s` + `negative_control.c` + `run_negative_control.sh`, invoked by `run.sh` and runnable standalone | Every run: mask `0x201` (x19+x28) detected at `-O0` and `-O2`, result 42 intact, exit 0 — both via `run.sh` and standalone |
| 5 | Extend sentinel coverage to x27/x28 | `call_checked.s` covers x19–x28 (bits 0–9); negative control clobbers x19 **and x28** to prove the extended bits | Driver mask `0x0` at `-O0`/`-O2`; negative control mask exactly `0x201` at `-O0`/`-O2`; 2000-iteration loop probe stable (1.3) |
| 6 | Flexible cleanup confined to `build/abi` | `sh tests/abi/run.sh clean` (repo-root check, `rm -rf build/abi` only); stale binaries removed before each build; usage guard for unknown args | `clean` removed exactly the 8 artifacts in `build/abi/`; `build/` retained `dit`, `dit-watch`, `parity`, `safety`, `tests` (concurrent work untouched); rebuild after clean exit 0; bogus arg → `usage: sh tests/abi/run.sh [clean]`, exit 2 |

Round-2/3 evidence above was gathered on earlier `build/dit` binaries and **re-verified on the pinned baseline with identical results** (driver output diff-checked; negative control mask `0x201` at `-O0`/`-O2`); the guard-regex probes are compiler-independent. Round 3 additionally pinned the baseline, corrected arity wording (§3.6), and re-checked the x18 warning on current main (still open).

## 2. Observed native calling convention

From inspecting emitted assembly (`dit compile`) across `tests/abi/add.dt` and `examples/{hello,math,algo,struct,vec,arena}.dt`:

| Aspect | Observed behavior | Evidence |
|---|---|---|
| Exported symbols | `_dit_f<id>` (global `T`); runtime helpers (`_dit_alloc_n`, `_dit_mem_init`, …) and data (`dit_hp`, `dit_mem_ptr`, …) are **local** (`t`/`b`) | `nm` on compiled objects |
| Entry stub | `_main` is emitted **only** when `f0` is a zero-param `>v@<eff>` signature (e.g. `>v@i`, `>v@f`); pure or parameterized `f0` emits no `_main` | `src/dit.s` ("Detect standalone entry signature `>v@<eff...>` on f0"); compile probes |
| Integer args | Prologue moves **only `w0`–`w3`** into slots 0–3 (`mov w19, w0` … `mov w22, w3`) **regardless of declared arity** (2-, 5-, and 10-param functions emit identical prologues). SPEC intent is arity 0–4 (`SPEC.md` §2), but `dit check` accepts up to **10 declared params** (11 → syntax error) while the native backend initializes only four param registers — params 5+ are never passed; see §3.6 | emitted prologues; check/compile probes on pinned baseline; `SPEC.md` |
| i32 return | `w0` | emitted epilogues; smoke test |
| `b` (bool) return | `cset w0, …` → 0/1 in `w0` | `f0 ii>b =01` probe |
| `?T`/`!T` return | **Custom convention**: payload in `w0`, tag in `w1` (`adds w0, …; cset w1, vc`) — does not match C struct-return rules | `f0 ii>?i +?01` probe |
| Slots/locals | `w19`–`w26`; **all of `x19`–`x26` saved/restored** in every function prologue/epilogue (`stp`/`ldp`) | uniform prologues in all compiled examples |
| Callee-saved coverage in this spike | `x19`–`x28` runtime-verified preserved for the smoke case via `call_checked.s` + negative control; `x27`/`x28` are additionally never touched by Dit in the surveyed examples | smoke runs; register census |
| Frame | Fixed-size frames of 16/32/48/80/144 bytes — all multiples of 16, so `sp` stays 16-byte aligned; `x29`/`x30` saved standard | frame-size census over 6 examples |
| Scratch registers | `w9`–`w17`, `x8`–`x17` (caller-saved) — safe | register census |
| `x18` | **Clobbered** by heap/struct/Vec code — fresh census on the pinned baseline: **9 references each** in `struct`/`vec`/`arena` output (27 total; revision-dependent count), **0** in pure-arithmetic outputs — guarded for the smoke case only by the static check in `run.sh`; warning OPEN, see 3.11 | fresh census on pinned binary; guard runs |
| `I` (i64) | Params moved from **`w`**-registers and added with 32-bit `add` — upper 32 bits truncated | `f0 II>I +01` probe; runtime: `dit_f0(2^32, 1) = 1` |
| Arithmetic | Plain wrapping `add`/`sub`; checked ops (`+?`) return `?T` via the custom `w0`/`w1` convention | emitted code; smoke test |
| External refs | None: objects are self-contained, syscalls are inline `svc #0x80` with Darwin numbers (`x16`) | `nm -u` empty on 6 objects |
| Unwind/debug | No `.cfi_*`/DWARF directives at all | `grep -c` = 0 on emitted `.s` |

## 3. Requirements for real C parity (gap analysis)

Each item: current state (with evidence) → what real parity requires.

### 3.1 Integer widths
- **State:** `i` (i32) params/returns verified working from C (§1). `I` (i64) is **broken for interop**: the native backend moves params from `w`-registers and operates in 32 bits, so a C `int64_t` caller loses the upper half (`dit_f0(2^32, 1) = 1`, not `4294967297`). `u`/`U` and `b` params are untested from C (bool *return* via `cset w0` looks compatible with `_Bool`).
- **Required:** width-correct codegen — 64-bit types in `x`-registers with full 64-bit ops; defined sign/zero-extension rules for narrow args/returns; a C-side test matrix covering `i32/i64/u32/u64/bool` in both param and return position.

### 3.2 Floats
- **State:** Dit has **no float types** (`SPEC.md` §1 lists `i I u U b s v ?T !T` only). Nothing to interop with; `docs/DESIGN_V1.md` §2 proposes `f`/`F` but they are not implemented in the native backend.
- **Required:** implement `f32`/`f64` first, then follow AAPCS64 FP conventions (`s0`–`s7`/`d0`–`d7` args, `d0` result, FP/integer arg register separation) and verify from C with `float`/`double`.

### 3.3 Pointers
- **State:** no pointer type exists. Dit heap (`dit_mem`) is internal; slots are i32; there is no way to pass a C pointer into Dit or receive a Dit address in C.
- **Required:** a pointer/address type, rules for whether Dit may store and dereference C pointers (and vice versa), and how `dit_mem` addresses relate to the C address space. Until then, only scalar i32 interop is meaningful.

### 3.4 Structs/unions by value
- **State:** Dit structs are heap-allocated (`H` + `:`/`.` field ops) and enums are internal tagged unions (`E`/`e`/`d`); nothing is passed or returned by value, so no C aggregate interop exists. AAPCS64 aggregate rules (HFA, ≤16-byte register pairs, `x8` indirect result) are unimplemented.
- **Required:** decide the representation contract (by-value vs pointer-only interop), then implement and test `struct`/`union` passing in both directions, including >16-byte aggregates via memory/`x8`.

### 3.5 Alignment
- **State:** stack alignment is maintained (all observed frame sizes are multiples of 16; `x29`/`x30` standard) — necessary for calling C library functions. But there is **no C-visible data layout**: Dit arrays are i32 slots in `dit_mem` and struct field offsets are Dit-internal, so no memory shared with C has a defined layout.
- **Required:** define layout/alignment guarantees for any memory shared with C; re-verify 16-byte `sp` alignment for every frame size and for C→Dit→C call chains; test with C code that uses aligned NEON-style spills.

### 3.6 Varargs (and >4 arguments)
- **State (arity, corrected):** SPEC intent is arity 0–4 (`SPEC.md` §2: "arity 0..4"), and that is the only range with any native register mapping: the prologue initializes exactly **four** param registers (`w0`–`w3` → slots 0–3) **regardless of declared arity** (verified on the pinned baseline: 2-, 5-, and 10-param functions emit identical prologues). However, `dit check` accepts up to **10 declared params** (10 → `ok: 1 functions checked`; 11 → `error[f0:L1]: syntax error`), so checker acceptance does **not** imply native callability. Params beyond the fourth are never passed: a C caller's 5th argument arrives in `w4`, which the prologue never reads — runtime demo on the pinned baseline: `f0 iiiii>i 4` (return slot 4) called from C as `dit_f0(1,2,3,4,99)` returned **`-244172192`** (stale `w23` content), not `99`, consistently across runs. Related checker/native mismatches on the pinned baseline: body slot references are bounds-checked against declared arity in the probed instances (slot 7 → `slot index out of bounds` for a 2-param function; slot 9 accepted for a 10-param function; `L`-declared locals such as `examples/loop.dt` follow different rules — exact rule not characterized here); `check` accepts `f0 iiiiiiiiii>i 9` (exit 0) while `dit compile` rejects it (exit 1, `dit: syntax error`); bodies referencing slots 4–7 compile but read registers never initialized from arguments, while slots 8–9 fail to compile. There are no stack-passed args and no varargs; C call-test coverage in this spike is exactly **two** i32 args (3–4 untested from C; >4 not passed at all).
- **Required:** align checker arity/slot acceptance with what the native backend can actually pass (or implement AAPCS64 stack passing for >4 args); add C-side tests for 3–4 args; treat C varargs (`va_list`) as unsupported and document that, or implement the `x0`–`x7` + stack va-list convention.

### 3.7 External symbols
- **State:** C → Dit works today via the global `_dit_f<id>` symbols (verified). Dit → C **does not exist**: `c<id>` calls only Dit functions, there is no import/FFI syntax, and compiled objects have zero undefined symbols (verified `nm -u`). Hazard: a Dit module whose `f0` is zero-param `>v@<eff>` also emits `_main`, which collides with the C `main` at link time — verified verbatim: `duplicate symbol '_main' in: … ld: 1 duplicate symbols`.
- **Required:** an import mechanism plus PLT/GOT-aware codegen for Dit → C/dylib calls; resolve the `_main` emission (rename, flag-gate, or weak symbol); define symbol-visibility rules so Dit internals stay local (they already are).

### 3.8 PIC / relocations
- **State:** verified that a self-contained Dit object links into a default **PIE** executable and runs (internal data addressed PC-relative via `adrp`/`@PAGE`; raw syscalls need no PLT). Not verified: Dit objects inside dylibs, large binaries near branch-range limits, or any Dit → external call (none exist yet).
- **Required:** GOT/PLT-based codegen once external calls exist (§3.7); branch-range thunk verification; dylib-load tests; confirm no text relocations under hardened runtimes.

### 3.9 Unwind / debug info
- **State:** emitted assembly contains **no** `.cfi_*` directives and no DWARF (grep count 0). Consequence: debuggers, backtraces, crash reporters, and stack unwinding cannot traverse Dit frames; `x30`-based returns work but frame walking stops at the Dit boundary.
- **Required:** emit `.cfi_startproc`/`.cfi_def_cfa_offset`… per function plus DWARF line info, and verify backtraces through mixed C↔Dit stacks.

### 3.10 Cross-platform calling conventions
- **State:** the native backend (`src/dit.s`) targets **macOS ARM64 Mach-O only** (Darwin `svc #0x80` syscall numbers). Linux ARM64/x86-64 backends are separate compilers (`compiler/ditc-linux-*.dt`) emitting ELF with the Linux syscall ABI; Windows is reachable only via the LLVM IR bootstrap. No C-interop test exists on any non-macOS target, and conventions there (e.g. Windows x64 arg registers/shadow space, SysV AMD64 `rdi`/`rsi`…) are unverified.
- **Required:** per-OS/per-arch ABI conformance tests mirroring `tests/abi/` (Linux ARM64, Linux x86-64, Windows x64 via `dit llvm`), plus an explicit statement of which convention each backend claims to implement.

### 3.11 Additional findings (blockers discovered during this spike)
- **`x18` clobber (critical on macOS) — WARNING REMAINS OPEN on main:** `x18` is the reserved platform register in the Darwin ARM64 ABI and must never be touched by generated code. On the pinned baseline, heap/struct/Vec-using Dit functions still use `x18` as scratch (fresh census: **9 references each** in `examples/struct.dt`, `vec.dt`, `arena.dt` compiled output; **0** in pure-arithmetic outputs; counts are revision-dependent). **Calling such functions from C risks corrupting platform state (TLS/TEB access); any C interop beyond pure arithmetic functions is unsafe until this is fixed on main.** A candidate fix exists in the attached worktree `…/Dit-1d70c27a757d/fix-abi-x18-register` (branch `vibe/fix-abi-x18-register`, based on `1c6ea87`, uncommitted `src/dit.s` +274/−4 removing x18 uses from codegen templates) — **not integrated into main, not built or tested for this doc; this warning stays open** until it lands on main and is re-verified. (Found by static inspection of emitted assembly; not runtime-tested from C.)
- **Static x18 guard scope:** `run.sh` now fails loudly if the *smoke case's* emitted `add.s` or assembled `add.o` references `x18`/`w18` (regex tested against doctored inputs and hex-immediate false positives, §1.4). **This guard covers only the current pure-arithmetic `add.dt` case; it is not proof that the whole Dit runtime is x18-safe** — the heap/struct/Vec paths above still clobber x18 and remain unsafe for C calls. The `call_checked` wrapper likewise must only be used with functions verified not to touch x18.
- **`?T`/`!T` returns use a custom `w0`+`w1` convention** (payload + tag) that matches no C struct-return rule; C callers cannot receive checked-arithmetic results without a hand-written wrapper.
- **Wrapping vs UB:** Dit `+`/`-`/`*` wrap (hardware ops); C signed overflow is undefined behavior. C drivers must compute expected values without relying on C overflow (the smoke test uses constants).
- **Raw-syscall I/O:** effectful Dit functions (`@i`/`@f`/`@t`/`@n`) write via inline `svc`, bypassing libSystem stdio. Mixed C/Dit output in one process can interleave incorrectly unless C stdio is flushed first; untested from C.

## 4. Reproduce

Results are pinned to the **Evidence baseline** in the header — re-run after any compiler change (`src/dit.s` is under active concurrent development). `run.sh` includes the negative control; `run_negative_control.sh` runs it standalone.

```sh
make                                  # builds build/dit (if not already present)
sh tests/abi/run.sh                   # full pipeline incl. negative control; exit 0 = pass
sh tests/abi/run_negative_control.sh  # negative control standalone
sh tests/abi/run.sh clean             # remove only build/abi/ artifacts
```

Requirements: macOS (Darwin) ARM64 — both scripts check `uname -s` and `uname -m` — plus `xcrun clang`, `as`, `otool`. `DIT=/path/to/dit sh tests/abi/run.sh` overrides the compiler binary. Artifacts: `build/abi/` (`add.s`, `add.o`, `call_checked.o`, `add_test-O0/-O2`, `negative_control.o`, `negative_control-O0/-O2`). Unknown arguments print `usage: sh tests/abi/run.sh [clean]` and exit 2.

## 5. Limitations of this spike (explicit non-claims)

- One function shape only: pure `f<id> ii>i` (two i32 params, i32 result). No effectful, heap-using, or recursive-from-C functions were called from C; C call coverage is exactly **two** i32 args — 3–4 args are untested from C, and >4 args are not passed by the native backend at all (§3.6).
- One OS/architecture (macOS ARM64), one C compiler (Apple clang 21.0.0), two optimization levels (`-O0`, `-O2`). The `uname -s` = Darwin guard branch cannot be exercised on this machine (noted, not tested).
- **Baseline dependence:** all evidence is pinned to the header baseline; `src/dit.s`/`build/dit` change under concurrent development (HEAD moved `1c6ea87` → `6cb06cb` during this doc's lifetime, and `build/dit` was rebuilt twice), so counts and outputs must be re-verified after compiler changes. Attached worktrees contain unintegrated candidate fixes (x18 register, LLVM arity) that this doc does not credit; the x18 warning remains open on main.
- Callee-saved verification covers `x19`–`x28` for the smoke case via the `call_checked.s` wrapper plus the persistent negative control; the wrapper itself is hand-written assembly and must only be used with functions verified not to touch `x18` (clang forbids clobbering it, and Dit heap paths currently do — §3.11). The static x18 guard covers `add.dt` only.
- The i64 truncation, `?T` convention, `_main` collision, and `x18` findings are evidenced by emitted-assembly inspection and small probes, not by exhaustive testing.
- The clang inline-asm register-pool probes and the 2000-iteration wrapper loop probe were ad-hoc verification runs (in `/tmp`, not committed); the committed, continuously-reproduced evidence is `run.sh` + `run_negative_control.sh`.
- Nothing here constrains the LLVM IR backend (`dit llvm`) or the Linux backends; they were not exercised.
