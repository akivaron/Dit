# Backend parity

Dit has three backends that turn the same `.dt` source into a runnable binary.
This document records **where they agree and where they diverge**, as measured by
the parity harness in [`tests/run_parity.sh`](../tests/run_parity.sh) and the case
suite in [`tests/parity/cases/`](../tests/parity/cases/).

## The three backends

| Backend | What it is | Pipeline |
|---|---|---|
| **native** | Stage-0 pure-ARM64 compiler (`src/dit.s` → `build/dit`), direct macOS syscalls | `dit compile` → `as -arch arm64` → `ld -arch arm64 -lSystem -e _main` |
| **s0llvm** | Stage-0 LLVM IR backend (`build/dit llvm`) | `dit llvm` → `clang -O3 -x ir` |
| **selfhost** | Self-hosted compiler (`compiler/ditc.dt` → `compiler/ditc.ll`) | `clang -O3 -x ir compiler/ditc.ll` → `ditc` → `clang -O3 -x ir` |

**Platform reach.** `native` is macOS-ARM64-only (it emits macOS assembly and
links against the macOS SDK). `s0llvm` and `selfhost` are *intended* to be
portable because they emit LLVM IR that is built with `clang` — but in this
investigation they have **only been executed on macOS**. They are **not proven**
on every platform that has `clang`; treat their portability as unverified until
run elsewhere. The harness auto-detects availability and marks an unavailable
backend **UNSUPPORTED** for every case.

## Run

```sh
sh tests/run_parity.sh              # default paths
sh tests/run_parity.sh --self-test  # classifier + parser self-tests (mock stages)
sh tests/run_parity.sh -v           # verbose: log each command/diagnostic to stderr
```

Exit status: `0` = no failures, `1` = at least one **FAIL**, `2` = stale stage-0
binary (see Freshness). **UNSUPPORTED** is reported separately and never affects
the exit status. Real miscompilations and missed rejections are **gating** (they
force a nonzero exit; they are not converted to expected-failures).

### Environment overrides (isolated snapshots)

To test an isolated snapshot without colliding with concurrent work in the
default locations, override:

```sh
DIT=/tmp/snap/dit DIT_SRC=/tmp/snap/dit.s DITC_LL=/tmp/snap/ditc.ll \
  BUILD=/tmp/snap/parity sh tests/run_parity.sh
```

| Var | Default | Purpose |
|---|---|---|
| `DIT` | `./build/dit` | stage-0 compiler binary |
| `DIT_SRC` | `src/dit.s` | stage-0 source (for the freshness check) |
| `DITC_LL` | `compiler/ditc.ll` | self-hosted compiler IR |
| `BUILD` | `build/parity` | artifact directory |
| `CASES` | `tests/parity/cases` | case directory |
| `ALLOW_STALE` | unset | set to `1` to permit a stale `$DIT` |

All generated artifacts (including the cached `ditc` and any files a case writes)
are kept under `$BUILD`. Case sources use an `@BUILD@` placeholder that the
harness rewrites to the active `$BUILD`, so file-writing cases relocate too.

### Freshness (never silently test a stale binary)

If `$DIT_SRC` is newer than `$DIT`, the harness **fails fast with exit code 2**
and a "rebuild with `make`" error, rather than silently testing a binary that may
not reflect the current source. Set `ALLOW_STALE=1` to intentionally test a
historical snapshot (a warning is printed). The harness **never auto-rebuilds**.
For an isolated snapshot, point `DIT_SRC` at the snapshot's own source copy so
the comparison is meaningful.

## Failure stages and classification

The harness tracks **the stage at which each backend fails**, so a clean feature
rejection is never confused with a broken emitted artifact or a missed rejection:

| Stage | Meaning | `expect: out` | `expect: error` |
|---|---|---|---|
| `unavailable` | backend tool missing / wrong platform | UNSUPPORTED | UNSUPPORTED |
| `frontend_reject` | compiler cleanly rejects the **source** (diagnostic) | UNSUPPORTED | PASS if diagnostic matches, else UNSUPPORTED |
| `compiler_crash` | compiler exits nonzero with **no** diagnostic | FAIL | FAIL |
| `invalid_artifact` | compiler accepts (exit 0) but `as`/`clang` rejects the **emitted artifact** | FAIL | FAIL |
| `link_fail` | `ld` rejects the emitted artifact (e.g. no `_main`) | FAIL | FAIL |
| `run_crash` | produced binary exits nonzero (crash/trap) | FAIL | FAIL |
| `run_ok` | produced binary exits 0 | PASS iff stdout matches, else FAIL | **FAIL (missed required rejection)** |

The rules that matter most:

- A backend that **cleanly rejects** a program is **UNSUPPORTED** (a genuine
  feature gap, kept separate) — or **PASS** for `expect: error` when the
  diagnostic matches.
- A backend that **accepts** a program and then crashes, emits an artifact that
  `as`/`clang`/`ld` rejects, or runs with wrong output is **FAIL**.
- For `expect: error`, a backend that **accepts and runs** a program which must
  be rejected is a **missed required rejection → FAIL** (not exit-neutral).
- Nothing is ever relabeled as a pass.

`--self-test` drives `classify()` with mock stages (15 assertions) and
`parse_case()` with whitespace variants (7 assertions), independent of the real
backends.

## Feature matrix

Measured by a fresh harness run (28 cases) on macOS ARM64 using the pre-existing
`build/dit` binary and `compiler/ditc.ll` (the harness never rebuilds compiler
sources). Re-run `sh tests/run_parity.sh` for results against the current tree.
**✓** = PASS, **✗** = UNSUPPORTED (clean rejection / feature gap),
**✗✗** = FAIL (miscompilation / crash / invalid artifact / missed rejection).
Stage in parentheses.

| Feature | native | s0llvm | selfhost |
|---|:-:|:-:|:-:|
| arithmetic `+ - * /` | ✓ | ✓ | ✓ |
| comparisons `= ! < >` | ✓ | ✓ | ✓ |
| checked `+? *?` (no overflow) | ✓ | ✓ | ✓ |
| if/else `~` | ✓ | ✓ | ✓ |
| while `W` | ✓ | ✓ | ✓ |
| seq / let `S` `L` | ✓ | ✓ | ✓ |
| call **2-arg** | ✓ | ✓ | ✓ |
| recursion | ✓ | ✓ | ✓ |
| call **0-arg** | ✓ | ✗ (frontend_reject) | ✗✗ (compiler_crash) |
| call **1-arg** | ✓ | ✗ (frontend_reject) | ✗✗ (compiler_crash) |
| call **3-arg** | ✓ | ✗✗ (run_ok, wrong output) | ✗✗ (run_ok, wrong output) |
| call **4-arg** | ✓ | ✗✗ (run_ok, wrong output) | ✗✗ (run_ok, wrong output) |
| arena `H` + array `[` `]` | ✓ | ✓ | ✓ |
| struct `:` `.` | ✓ | ✓ | ✓ |
| fixed Vec `V` `^` `l` | ✓ | ✓ | ✓ |
| dynamic Vec `D` `G` `g` | ✓ | ✓ | ✓ |
| enum `E` `e` `d` | ✓ | ✓ | ✓ |
| move `M` | ✓ | ✓ | ✓ |
| fused mul-div `K` | ✓ | ✓ | ✓ |
| RAII scope `k` | ✓ | ✓ | ✓ |
| print string `P` | ✓ | ✓ | ✓ |
| byte I/O `q` `w` | ✓ | ✓ | ✓ |
| println `p` | ✓ | ✗ (frontend_reject) | ✓ |
| stream `I` | ✓ | ✗ (frontend_reject) | ✓ |
| file `R` `O` | ✓ | ✗ (frontend_reject) | ✓ |
| clock `T` | ✓ | ✗ (frontend_reject) | ✓ |
| effect enforcement `@i` | ✗✗ (missed rejection) | ✗✗ (missed rejection) | ✓ |
| effect enforcement `@f` | ✗✗ (missed rejection) | ✗ (cannot parse `O`) | ✓ |

### Current result summary (fresh run)

```text
backend      PASS   FAIL  UNSUPPORTED
native         26      2            0
s0llvm         18      3            7
selfhost       24      4            0
total: 68 PASS, 9 FAIL, 7 UNSUPPORTED   (exit 1)
```

## Findings

### 1. Call arity is only fully correct on `native` (4 FAIL, 2 UNSUPPORTED)

The language specifies calls of **0–4 args** (`c<id> <args...>`), and `native`
compiles all of them correctly. Both LLVM backends only handle **2-arg** calls
correctly — the only arity `compiler/ditc.dt` itself uses, so the self-hosting
fixed point never exercised the others.

- **3-arg / 4-arg** calls: both LLVM backends **accept** the program and emit a
  binary that runs (exit 0) but prints nothing — they hard-code 2 params/args,
  drop the extra argument, and drop the code after the call. Stage `run_ok` with
  wrong output → **FAIL** (silent miscompilation). This is the most serious
  finding: no error is reported, yet the binary is incorrect. **These remain
  gating.**
- **0-arg / 1-arg** calls: `s0llvm` cleanly rejects them (`dit: syntax error`) →
  **UNSUPPORTED**. `selfhost` does **not** cleanly reject — `ditc` exits 2 with
  no diagnostic, leaving truncated IR (≈307–312 lines, cut off mid-function) →
  stage `compiler_crash` → **FAIL**. A crash is not a clean feature rejection, so
  it is not hidden as UNSUPPORTED.

### 2. `s0llvm` lacks the higher-level I/O ops (5 UNSUPPORTED)

The stage-0 LLVM backend implements `P`, `q`, `w` but not `p` (println), `I`
(stream), `R`/`O` (file), or `T` (clock). Programs using those are cleanly
rejected with `dit: syntax error` → **UNSUPPORTED** (frontend_reject). `native`
and `selfhost` support all of them — notably `selfhost` supports *more* I/O than
`s0llvm` here.

### 3. Effect enforcement: only `selfhost` rejects; others miss the rejection (3 FAIL, 3 UNSUPPORTED, 2 PASS)

Only the **self-hosted** compiler enforces effect tags at compile time
(`ERROR: missing required effect @i` / `@f`) → **PASS** on the `expect: error`
cases. The stage-0 `dit compile` / `dit llvm` backends do **not** enforce effects
— that check lives in the separate `dit check` command — so they **accept and
run** an effect-violating program. A missed required rejection is **FAIL**
(gating), not exit-neutral:

- `@i` case: `native` and `s0llvm` both accept and run → **FAIL** (missed
  rejection). `selfhost` rejects cleanly → **PASS**.
- `@f` case: `native` accepts and runs → **FAIL** (missed rejection). `s0llvm`
  cannot parse `O` at all, so it cleanly rejects for an unrelated reason
  (`syntax error`) → **UNSUPPORTED** (a different diagnostic). `selfhost`
  rejects cleanly → **PASS**.

The enforcement cases use a valid `>v@i` entry (`f0`) plus an *uncalled*
effect-violating function (`f1`), so they measure enforcement itself. (An earlier
draft used `f0 >v …` as the entry; that was confounded because `dit compile` only
emits a standalone `_main` for a `>v@i` entry — `src/dit.s` line 4392 — so the
link failure reflected the entry *signature*, not effect enforcement.)

Note: `dit compile` deliberately emits `_main` only for a `>v@i` `f0`. That is a
signature convention, separate from effect enforcement.

### 4. Checked-op overflow is an underspecified semantic difference

On overflow (e.g. `+?#2147483647 #1`), `native` stores the wrapped value and
**continues** (exit 0), while both LLVM backends lower the op to
`llvm.*.with.overflow` + `llvm.trap()` and **crash** (SIGTRAP, exit 133). The
language spec does not currently define which of these is correct, so this is an
**underspecified semantic difference that requires an explicit language
decision** — it is not asserted as a single-expectation harness case, and no
expected semantics is baked in until that decision is made. The non-overflow path
is covered by `arith_checked` and passes on all three.

## Classification limitations (known)

- **Silent rejection vs. codegen bug.** When a compiler exits 0 but emits a
  non-linkable artifact (`link_fail`), the harness cannot always tell a
  *deliberate* silent rejection from a *bug* without reading compiler internals.
  For `expect: out` this is FAIL (a valid program should build). For
  `expect: error` the current cases are designed so backends either cleanly
  reject (`frontend_reject`) or accept-and-run (`run_ok` → missed-rejection FAIL);
  a hypothetical error-mode `link_fail`/`invalid_artifact` is classified FAIL per
  the invalid-artifact rule.
- **Diagnostic matching is substring-based** (`grep -qF`). A near-identical but
  different message could theoretically false-match; current diagnostics are
  exact.
- **`printf '%b'` decodes backslash escapes** in the `stdout:`/`stdin:` headers;
  literal backslashes in expected output would need escaping.
- **Crash exit codes are shell-dependent** (conventionally `128 + signum`);
  stage detection treats exit > 128 as a signal crash.
- **Semantically-wrong but valid IR** (e.g. the 3/4-arg miscompilation) is
  caught at run-output comparison (`run_ok`), not at artifact validation —
  `clang` accepts the invalid-but-well-formed IR.
- `s0llvm`/`selfhost` portability is **unverified** beyond macOS (see above).
- **Freshness is mtime-based.** If `src/dit.s` and `build/dit` have equal or
  misleading mtimes (e.g. after a checkout that preserves neither), the check can
  be fooled; `ALLOW_STALE=1` is the explicit override.

## Not covered

- `a` / `A` (argc/argv): probed — `native` supports them, `s0llvm` rejects them,
  `selfhost` crashes — but not added as cases because argv is
  environment-dependent.
- `N` / `Z` (TCP/HTTP): not exercised by this suite.
- `u` module imports and `std/*` modules: out of scope for this suite.

## Interpreting the exit code

A nonzero exit means the harness found at least one **FAIL** — a backend that
accepted a valid program and produced an incorrect binary, crashed, emitted an
invalid artifact, or missed a required rejection. Exit `2` specifically means the
stage-0 binary is stale relative to `src/dit.s`. On the current tree the FAILs
are the call-arity defects (Finding 1) and the missed effect rejections (Finding
3). **UNSUPPORTED** results are expected feature gaps and do not affect the exit
code. When the underlying bugs are fixed, the corresponding cases flip to
**PASS** and the exit code returns to `0`.
