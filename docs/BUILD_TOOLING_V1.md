# Dit Build Tooling v1

Status: **proposal + current-state reference** (`0.13.0-alpha` baseline). This document describes the build/test tooling that exists today, the new `dit doctor` prerequisite checker, the current macOS-only test limits, and a proposed cross-platform CI/tooling path. No CI workflows are added by this document.

## 1. Current Tooling

| Piece | Role | Requires |
|---|---|---|
| `Makefile` | `make` builds `build/dit` + `build/dit-watch` from pure ARM64 assembly; `make test` runs the suite (binary sizes vary by toolchain — the 93 KB / 17 KB figures quoted in `README.md` are historical, not current measurements) | macOS ARM64, `as`, `ld`, `xcrun` (SDK path) |
| `src/dit.s` | Stage-0 native compiler, pure macOS ARM64 Mach-O assembly | `as -arch arm64`, `ld -arch arm64 -lSystem -syslibroot $(SDK) -e _main` |
| `tools/dit-watch.s` | Native `kqueue` hot-reload watcher | macOS (`kqueue` is BSD/macOS-specific) |
| `tests/run_tests.sh` | 75 sections / 120 end-to-end assertions | `build/dit`, `build/dit-watch`, `as`, `ld`, `xcrun`, `clang` (LLVM IR tests) |
| `compiler/ditc.ll` | Committed portable LLVM IR bootstrap of the self-hosted compiler | `clang -O3 -x ir` (macOS / Linux / Windows) |
| `compiler/ditc-linux-arm64.dt`, `compiler/ditc-linux-x86_64.dt` | Linux ELF64 backends written in **Dit source** — not prebuilt binaries; the repo ships no `ditc-linux` executables, so a bootstrap compiler must compile these `.dt` files to assembly first | bootstrap compiler (`build/dit` or `ditc`), then Linux + `as`/`ld` for the assemble/link step |
| `tools/dit-lsp.py` | Zero-dependency stdio LSP server | `python3` + `build/dit` |
| `tools/dit-run.sh` | check → compile → assemble → link → run one `.dt` file | macOS ARM64, `as`, `ld`, `xcrun` |
| `tools/dit_doctor.py` | **New:** host prerequisite checker (this task) | `python3` only |
| `tests/test_dit_doctor.py` | **New:** doctor unit tests (mocks/temp dirs, host-independent) | `python3` only |

## 2. `dit doctor` (`tools/dit_doctor.py`)

Zero-dependency Python 3 (stdlib only). It reports, for the current host:

- **Host:** OS, OS version, architecture.
- **Tools:** presence, path, and version of `python3`, `clang`, `as`, `ld`, `xcrun` — each marked required/optional/not-applicable per platform. Version probes try multiple invocations (`ld --version` fails on macOS, so `ld -v` is the fallback) and never crash on failure. If a configured version pattern does not match the banner, `version` is `null` and the first line is kept only in `version_raw` (clearly labeled raw output, never presented as a parsed version). `python3` is probed under the candidate names `python3` then `python` (Windows often ships `python.exe` without `python3.exe`); `resolved_name` records which candidate was found.
- **Build artifacts:** whether `build/dit` exists, is executable, and actually runs (`build/dit version`, honoring the `DIT` env var override, same convention as `tools/dit-lsp.py`); whether `build/dit-watch` is present (not executed — it blocks).
- **Verification steps:** which of `make`, `make test`, `build/dit version` (smoke), the portable LLVM bootstrap (`clang -O3 -x ir compiler/ditc.ll`), and `python3 tests/test_dit_doctor.py` are available on this host, with a reason when not.

### Usage

```sh
python3 tools/dit_doctor.py            # human-readable report
python3 tools/dit_doctor.py --json     # machine-readable report (automation)
python3 tools/dit_doctor.py --repo DIR # check another checkout
python3 tests/test_dit_doctor.py       # doctor self-tests (57 tests)
```

### Exit status

| Code | Meaning |
|---|---|
| `0` | All required prerequisites for this host are present (a not-yet-built `build/dit` is **not** a failure — the report says `run make`) |
| `1` | A required tool is missing, or `build/dit` exists but does not run |
| `2` | Usage error |

Required-tool matrix used for the exit code:

| Tool | macOS | Linux | Windows |
|---|---|---|---|
| `python3` | required | required | required (probed as `python3` then `python`) |
| `clang` | required (test suite + LLVM bootstrap; plain `make` can live without it) | required | required |
| `as` | required (native build) | optional (Linux ELF flow) | n/a |
| `ld` | required (native build) | optional (Linux ELF flow) | n/a |
| `xcrun` | required (SDK path) | n/a | n/a |

"Missing tool" reasons in the verification steps are gated on *applicable AND required* for the host: e.g. on Linux the absence of `xcrun` (not applicable) or `as`/`ld` (optional) never produces a "required tool missing" reason, while a missing `clang` (required on every platform) does.

### JSON schema (top level)

```json
{
  "tool": "dit-doctor", "version": "0.1.0", "repo_root": "...",
  "host": {"platform": "macos", "system": "Darwin", "arch": "arm64", "os_version": "26.6.2"},
  "tools": [{"name": "clang", "applicable": true, "required": true, "found": true,
             "path": "/usr/bin/clang", "resolved_name": "clang", "version": "21.0.0",
             "version_raw": null, "purpose": "..."}],
  "build": {"dit": {"exists": true, "executable": true, "runs": true,
                    "version": "0.13.0-alpha", "target": "arm64-apple-darwin"},
            "dit_watch": {"exists": true, "executable": true, "runs": null}},
  "verification": [{"id": "native-build", "command": "make", "available": true, "reason": "ok"}],
  "missing_required": [], "dit_broken": false, "ok": true
}
```

## 3. Current Platform Limits (macOS-only tests)

The full suite (`make test` → `tests/run_tests.sh`) currently requires **macOS on Apple Silicon**:

1. **Native backend is Mach-O ARM64 assembly.** `src/dit.s` emits/uses macOS segment/section directives, and the Makefile links with `-lSystem -syslibroot $(xcrun -sdk macosx --show-sdk-path) -e _main`. None of that exists on Linux/Windows, and Intel macOS cannot assemble the ARM64 source.
2. **`kqueue` watcher.** `tools/dit-watch.s` uses `kqueue`/`kevent`, which is BSD/macOS-specific (Linux would need `inotify`/epoll, Windows `ReadDirectoryChangesW`).
3. **Test script coupling.** `tests/run_tests.sh` drives `./build/dit` and `tools/dit-run.sh` (which shells out to `as`/`ld`/`xcrun`) for the native compile-link-run tests, and `clang -O3` for the LLVM IR tests — so even the "portable" assertions are presently gated behind the macOS native binary existing.
4. **Doctor portability is not build portability.** `tools/dit_doctor.py` and `tests/test_dit_doctor.py` run on any host with Python (`python3`, or `python` on Windows where `python3.exe` may not exist — candidate names are probed, but a real Windows host has not been tested from this environment). On non-macOS hosts the doctor marks the native steps unavailable with reasons, **but it still exits 1 when host-required tools are missing** — `clang` is required on every platform (LLVM bootstrap + test suite), so a Linux/Windows host without `clang` fails the doctor just like a macOS host without `xcrun`.

Observed reference host (example values, not minimums): macOS 26.6.2, arm64, Python 3.14.6, Apple clang 21.0.0, `ld-1267`, xcrun 72.

## 4. Proposed Cross-Platform CI/Tooling Path

Proposed only — no workflows were added in this task.

- **Phase 1 — preflight everywhere.** Run `python3 tools/dit_doctor.py --json` as the first step of any CI job; fail fast with the structured `missing_required` list, and skip platform-inapplicable steps using `verification[].available` instead of hardcoding runner assumptions.
- **Phase 2 — portable LLVM job (Linux + Windows + macOS).** Build the self-hosted compiler from the committed IR: `clang -O3 -x ir compiler/ditc.ll -o ditc`, then verify the fixed point (`stage1.ll == stage2.ll`) and run the `dit llvm`-based assertions that do not require Mach-O. The README documents this bootstrap as portable across macOS/Linux/Windows; that portability is **plausible but unverified here** — these commands were not executed on Linux or Windows from this environment, and no non-macOS run of any kind is claimed in this document.
- **Phase 3 — split the test suite.** Split `tests/run_tests.sh` into (a) a portable suite — `check`/`render`/`pack`/`map`/`llvm` assertions driven through `ditc` from `compiler/ditc.ll` — runnable on Linux x86_64/ARM64 and Windows, and (b) a native suite — `compile` → `as` → `ld` → execute, plus the `kqueue` watcher tests — kept on macOS ARM64 runners. The Linux ELF backends (`compiler/ditc-linux-*.dt`) are **Dit source files, not ready prebuilt binaries**: the repository contains no `ditc-linux` executables, so they must first be compiled by a bootstrap compiler (`build/dit`, or `ditc` built from `compiler/ditc.ll`) into assembly; only that final assemble/link step uses plain `as`/`ld` with no `clang`/`libc`.
- **Phase 4 — runners.** GitHub-hosted `macos-14`/`macos-15` (ARM64) for the native suite; `ubuntu-24.04-arm64` for Linux ARM64 ELF backend tests; QEMU `aarch64` as a fallback where native ARM64 runners are unavailable. Cache `build/` keyed on `src/dit.s` + `tools/dit-watch.s` hashes.
- **Tooling conventions to keep:** helper scripts stay zero-dependency (`python3` stdlib or POSIX `sh`); machine-readable output via `--json` (pattern already established by `dit check --json` and now `dit_doctor.py --json`); the doctor remains the single place that encodes the required-tool matrix, so CI and humans never disagree about prerequisites.
