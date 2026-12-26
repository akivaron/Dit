# Dit v1.0 Roadmap Progress (`v0.13.0-alpha` Baseline)

Measured directly against the current repository snapshot on macOS ARM64 (`HEAD`: `613a534`). No compiler sources or test suites were modified to produce these numbers.

## 1. Verification Suite Baseline

| Suite | Command | Exit | Pass | Fail | Unsupported / Info | XFail |
|---|---|---:|---:|---:|---:|---:|
| C-ABI smoke | `sh tests/abi/run.sh` | `0` | PASS (O0 & O2 + neg control) | 0 | 0 | 0 |
| Safety | `sh tests/safety/run.sh` | `0` | 24 | 0 | 17 informational | 0 |
| Backend parity | `sh tests/run_parity.sh` | `1` | 68 | 9 | 7 unsupported | 0 |
| Tooling & IR unit tests | `python3 -B -m unittest tests/test_dit_doctor.py tests/test_dit_ir.py` | `0` | 201 | 0 | 0 | 0 |

### 1.1 C-ABI smoke (`tests/abi/run.sh`)
- **Pass**: `dit check tests/abi/add.dt` (2 functions), zero `x18`/`w18` references in emitted `add.s` and disassembled `add.o`, C-driver calls to `dit_f0`/`dit_f1` pass at both `-O0` and `-O2` (arithmetic/wraparound checks and `x19`–`x28` preservation).
- **Non-vacuous negative control**: Deliberate `x19+x28` clobber detected (mask `0x201`) at both `-O0` and `-O2`.
- Scope note: smoke coverage only (`add.dt`); not a full ABI conformance matrix.

### 1.2 Safety (`tests/safety/run.sh`)
- **24 passed**:
  - Positive (8): `move_single`, `move_reassign`, `move_branch_disjoint`, `arena_bounds_ok`, `vec_fixed_ok`, `vec_dynamic_ok`, `enum_ok`, `scope_k_contained`.
  - Negative compile-time rejections (6): `move_use_after_move`, `move_double_move`, `move_branch_merge`, `move_in_loop_persists`, `slot_oob`, `uninit_slot_read`.
  - Runtime traps, exit `2` (4): `oob_array_load`, `vec_push_overflow`, `neg_alloc`, `kdiv_zero`.
  - LLVM/native parity traps, exit `2` (6): `h_neg`, `e_oob`, `d_oob`, `array_oob`, `fget_oob`, `kdiv0`.
- **17 informational** (documented holes / future work, **not** passing guarantees):
  - **7 checker/native holes confirmed**: `scope_alias`, `handle_fabricate`, `struct_field_oob`, `vec_stale_index`, `enum_tag_confusion`, `arity5_declared`, `slot9_read`.
  - **6 LLVM/backend-divergence holes confirmed**:
    - `vpush_no_cap_check` (H8): LLVM `^` push loads no cap (`llvm rc=0`, `native rc=2`).
    - `g_no_len_check` (H9): LLVM `g` loads no len (`llvm rc=0`, `native rc=2`).
    - `vnew_no_neg_check` (H10): LLVM `V`-new lacks negative-cap check (`llvm rc=0`, `native rc=2`).
    - `dnew_clamp_divergence` (H11): native `D` clamps negative cap (`rc=0`), LLVM traps via `@dit_ensure` (`rc=2`).
    - `g_forged_header` (H12): forged header causes native SIGBUS (`rc=138`), LLVM `@dit_ptr` traps cleanly (`rc=2`).
    - `chkops_trap_divergence` (H13): checked ops return Option pair on native (`rc=0`), trap via `llvm.trap` SIGTRAP on LLVM (`rc=133`).
  - **4 future/unsupported borrow-checking cases**: `borrow_shared`, `borrow_mut`, `move_while_borrowed`, `grow_while_borrowed` (all syntax-error `rc=1` today).

### 1.3 Backend parity (`tests/run_parity.sh`)
28 cases × 3 backends = 84 cells:

| Backend | PASS | FAIL | UNSUPPORTED |
|---|---:|---:|---:|
| `native` | 26 | 2 | 0 |
| `s0llvm` | 18 | 3 | 7 |
| `selfhost` | 24 | 4 | 0 |
| **Total** | **68** | **9** | **7** |

- **`native` (2 FAIL)**:
  - `effects_enforce_f` — missed required rejection (accepted and ran).
  - `effects_enforce_i` — missed required rejection (accepted and ran).
- **`s0llvm` (3 FAIL, 7 UNSUPPORTED)**:
  - FAIL: `calls_three` (wrong output: got `[]`, want `[OK~]`), `calls_four` (wrong output: got `[]`, want `[OK~]`), `effects_enforce_i` (missed required rejection).
  - UNSUPPORTED (clean `dit: syntax error`): `calls_zero`, `calls_one`, `effects_clock`, `effects_enforce_f` (rejected without `'missing required effect @f'`), `io_file`, `io_println`, `io_stream`.
- **`selfhost` (4 FAIL)**:
  - `calls_zero` — compiler crash (`ditc` exit `2`, partial IR 328 lines).
  - `calls_one` — compiler crash (`ditc` exit `2`, partial IR 333 lines).
  - `calls_three` — wrong output: got `[]`, want `[OK~]`.
  - `calls_four` — wrong output: got `[]`, want `[OK~]`.

### 1.4 Tooling & IR unit tests
- `python3 -B -m unittest tests/test_dit_doctor.py tests/test_dit_ir.py`: **201 passed, 0 failed** in `3.974s`.

---

## 2. Pillars Already Implemented (`v0.13.0-alpha`)

- **Pure ARM64 macOS stage-0 compiler** (`src/dit.s` → `build/dit`, zero C, direct `svc #0x80` syscalls) and native `kqueue` file watcher (`tools/dit-watch.s` → `build/dit-watch`).
- **Self-hosted cross-OS bootstrap**: `compiler/ditc.dt` compiles itself to a byte-for-byte fixed point (`stage1.ll == stage2.ll`), committed as portable LLVM IR (`compiler/ditc.ll`), alongside standalone Linux backends (`compiler/ditc-linux-arm64.dt`, `compiler/ditc-linux-x86_64.dt`).
- **3-view lossless format**: `.dtu` (`compact`/`expand`) ↔ `.dt` (canonical source) ↔ Rust-like human view (`render`/`pack --map`).
- **Core language & control flow**: multi-digit functions `f0`–`f63`, 8 local slots (`0`–`7`), recursive deduplicated `u <path.dt> [+<offset>]` imports, `S`, `L`, `W`, `~`, recursion/TCO, checked arithmetic (`+?`/`-?`/`*?`/`/?`), `K` 64-bit mul-div.
- **Memory & data structures**: OS virtual-reservation arena with `k` RAII scopes, bounds-checked arrays (`[`/`]`), structs (`:`/`.`), fixed `Vec<i32>` (`V`/`^`/`l`), dynamic auto-resizing `Vec<i32>` (`D`/`G`/`g`), tagged-union enums (`E`/`e`/`d`), and flow-sensitive move checking (`M`).
- **Effects, I/O & networking**: `@i`/`@f`/`@t`/`@n` annotations, byte/stdio/file/clock syscalls (`P`/`p`/`I`/`q`/`w`/`R`/`O`/`T`), TCP/HTTP ops (`N`/`Z`/`B`/`Y`/`r`/`s`/`x`/`F`/`b`/`Q`), zero-copy sends, and pre-fork HTTP/1.1 workers.
- **Stdlib & tooling**: `std/string.dt`, `std/hashmap.dt`, `std/i64.dt`, `std/fixed.dt`, `std/result.dt`, `std/task.dt`, `tools/dit-lsp.py`, `tools/dit-pkg.sh`, and v1.0 design specs (`docs/DESIGN_V1.md`, `docs/SEMANTICS_V1.md`, `docs/MEMORY_SAFETY_V1.md`, `docs/C_ABI_V1.md`, `docs/TYPED_IR_V1.md`, `docs/BACKEND_PARITY.md`, `docs/BUILD_TOOLING_V1.md`).

> **Note on existing gaps**: Before new v1.0 features land, the 9 parity failures (0/1/3/4-arg calls on `s0llvm`/`selfhost` and `@f`/`@i` enforcement on `native`/`s0llvm`) and the 13 confirmed safety/backend-divergence holes (H1–H13) remain open.

---

## 3. Pillars Remaining for a World-Class `v1.0`

1. **Native IEEE-754 `f32` / `f64`**: float type tags, literals, NEON/FP register allocation on ARM64, LLVM `float`/`double` lowering, explicit int↔float casts, and arena encoding (see `docs/DESIGN_V1.md` §2).
2. **Byte-packed `u8` strings**: replace `i32`-per-character storage (`std/string.dt`) with compact UTF-8/byte-packed buffers, slicing, formatting, and safe bounds checking across all backends.
3. **Generics & traits (monomorphization)**: type parameters, call-site specialization tables, deterministic symbol mangling, and static zero-vtable trait dispatch (see `docs/DESIGN_V1.md` §1).
4. **Native `kqueue` async I/O**: event-loop runtime built on `kqueue` (macOS; `epoll`/`io_uring` on Linux) exposed to Dit programs rather than only `tools/dit-watch.s`, enabling non-blocking sockets/timers and structured concurrency alongside OS threads/atomics (`docs/DESIGN_V1.md` §3).
5. **TLS & C-FFI runtime**: production-grade TLS termination/client support and a formalized, conformance-tested C-FFI boundary (calling external C libraries and exporting stable Dit ABIs beyond the `add.dt` smoke test).
6. **Package registry**: versioned package publishing/resolution, lockfiles, integrity hashes, and dependency fetching beyond the local POSIX helper `tools/dit-pkg.sh`.

### Supporting pre-v1.0 hardening (from Section 1)
- Close the 9 parity failures (`calls_zero`/`one`/`three`/`four`, `effects_enforce_f`/`i`).
- Align `native` and `llvm` safety checks across H8–H13 and close the 7 checker/native holes.
- Add borrow checking (`borrow_shared`, `borrow_mut`, `move_while_borrowed`, `grow_while_borrowed`).
- Bring `compiler/ditc.dt` to full static type checking, `--json` diagnostics, and `u` imports while preserving fixed-point self-hosting.
