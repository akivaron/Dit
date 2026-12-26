# Dit backend parity cases

A small, representative `.dt` case suite plus a shell harness
(`tests/run_parity.sh`) that runs every case through the three Dit backends and
reports **PASS**, **FAIL**, and **UNSUPPORTED** separately for each.

See [docs/BACKEND_PARITY.md](../../docs/BACKEND_PARITY.md) for the full feature
matrix, findings, and classification limitations.

## Run

```sh
sh tests/run_parity.sh              # from the repository root
sh tests/run_parity.sh --self-test  # classifier + parser self-tests (mock stages)
sh tests/run_parity.sh -v           # verbose: log each command/diagnostic to stderr
```

Exit status: `0` = no **FAIL**, `1` = at least one **FAIL**, `2` = stale stage-0
binary (see Freshness). **UNSUPPORTED** is reported but never affects the exit
status. Real miscompilations and missed rejections are **gating** (they force a
nonzero exit); they are not converted to expected-failures.

All generated artifacts are written under the active `$BUILD` directory
(default `build/parity/**`, git-ignored).

## Backends compared

| Backend | Pipeline |
|---|---|
| `native` | `$DIT compile` → `as -arch arm64` → `ld -arch arm64 -lSystem -e _main` (macOS ARM64 only) |
| `s0llvm` | `$DIT llvm` → `clang -O3 -x ir` (stage-0 LLVM IR backend) |
| `selfhost` | `clang -O3 -x ir $DITC_LL` → `ditc` → `clang -O3 -x ir` (self-hosted compiler) |

**Portability:** `native` is macOS-ARM64-only. `s0llvm` and `selfhost` are
*intended* to be portable (they emit LLVM IR built with `clang`) but have only
been **executed on macOS** in this investigation — they are not proven on every
platform with `clang`.

The self-hosted compiler is built once into `$BUILD/ditc` and cached (rebuilt
when `$DITC_LL` is newer; built to a temp file and moved so a failed rebuild
never leaves a stale binary). Delete `$BUILD/ditc` to force a rebuild.

## Environment overrides

Point the harness at an isolated snapshot without colliding with concurrent work:

```sh
DIT=/tmp/snap/dit DIT_SRC=/tmp/snap/dit.s DITC_LL=/tmp/snap/ditc.ll \
  BUILD=/tmp/snap/parity sh tests/run_parity.sh
```

`DIT` (default `./build/dit`), `DIT_SRC` (default `src/dit.s`), `DITC_LL`
(default `compiler/ditc.ll`), `BUILD` (default `build/parity`), and `CASES`
(default `tests/parity/cases`) are all overridable. Every artifact stays under
`$BUILD`.

## Freshness

The harness never silently tests a stale stage-0 binary. If `$DIT_SRC` is newer
than `$DIT`, it exits **2** with a "rebuild with `make`" error. Set
`ALLOW_STALE=1` to intentionally test a historical snapshot (a warning is
printed). It never auto-rebuilds. For an isolated snapshot, point `DIT_SRC` at
the snapshot's own source copy.

## Case file format

Each case is a `tests/parity/cases/<name>.dt` file. Lines starting with `;;` are
headers; the first non-header line begins the Dit source. Whitespace around the
header colon is optional and keys/values are trimmed. The harness strips the
headers into `$BUILD/<name>.src.dt` before compiling (stage-0 `dit` does not
accept `;;` comments) and rewrites the `@BUILD@` placeholder to the active
`$BUILD` so file-writing cases relocate with the override.

```text
;; name: arith_basic
;; category: arithmetic        # arithmetic | control | calls | memory | io | effects
;; expect: out                 # out | error
;; stdout: OK\n                # expected stdout, '\n' escapes decoded (out mode)
;; error: missing required effect @i   # required diagnostic substring (error mode)
;; stdin: A                    # optional stdin, '\n' escapes decoded
;; description: free text      # ignored by the harness
f0 >v@i ...                    # Dit source follows the headers
```

- `expect: out` — the backend must build the case and the run's stdout must match
  `stdout` byte-for-byte.
- `expect: error` — the backend must reject the case at compile time with a
  diagnostic containing the `error` substring.

Most cases are self-checking: they compute a value and print `OK` or `BAD` via
`P"..."` under a `~` conditional, so the expected stdout is just `OK\n`. This
keeps cases portable across backends that lack `p` (println).

## Classification (stage-driven)

The harness records the **stage** at which each backend fails and classifies from
it, so a clean feature rejection is never confused with a broken artifact or a
missed rejection:

| Stage | `expect: out` | `expect: error` |
|---|---|---|
| `unavailable` (tool missing / wrong platform) | UNSUPPORTED | UNSUPPORTED |
| `frontend_reject` (clean source rejection) | UNSUPPORTED | PASS if diagnostic matches, else UNSUPPORTED |
| `compiler_crash` (nonzero exit, no diagnostic) | FAIL | FAIL |
| `invalid_artifact` (compiler accepts, `as`/`clang` rejects artifact) | FAIL | FAIL |
| `link_fail` (`ld` rejects artifact) | FAIL | FAIL |
| `run_crash` (binary exits nonzero) | FAIL | FAIL |
| `run_ok` (binary exits 0) | PASS iff stdout matches, else FAIL | **FAIL (missed required rejection)** |

A backend that **cleanly rejects** is **UNSUPPORTED** (or PASS for a matching
`expect: error`); one that **accepts** and then crashes, emits an invalid
artifact, runs with wrong output, or **runs a program that must be rejected**
(missed rejection) is **FAIL**. Nothing is relabeled as a pass.

`--self-test` runs 15 mock-stage classification assertions and 7 `parse_case`
whitespace assertions against the real code paths.

## Adding a case

1. Create `tests/parity/cases/<name>.dt` with the header block above (use
   `@BUILD@` for any file path a program writes).
2. Verify the expected output on the reference backend:
   `./build/dit compile` → `as` → `ld` → run (see `tools/dit-run.sh`).
3. Re-run `sh tests/run_parity.sh` and `sh tests/run_parity.sh --self-test`.
