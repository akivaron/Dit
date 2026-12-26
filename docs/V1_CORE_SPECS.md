# Dit v1.0 Core Compiler & Runtime Specs

**Status: implementation-ready design (not yet implemented).**
Baseline: `v0.13.0-alpha` (`arm64-apple-darwin`, `src/dit.s`, `compiler/ditc.dt`, `dit llvm`).
Companion docs: [C_ABI_V1.md](C_ABI_V1.md) (AAPCS64 gaps, open `x18` hazard), [TYPED_IR_V1.md](TYPED_IR_V1.md) (type/effect rules), [MEMORY_SAFETY_V1.md](MEMORY_SAFETY_V1.md) (holes H1–H15, `@s` boundary), [DESIGN_V1.md](DESIGN_V1.md) (pass order & tables).

> **Pre-req gate:** Close the `x18` clobber on main ([C_ABI_V1.md](C_ABI_V1.md) §3.11) and align checker arity to `0..4` / slots `0..7` (H14/H15) before enabling cross-language float or FFI calls.

---

## 1. Native IEEE-754 Float (`f32` / `f64`)

- **Types & literals:** Add `f` (`f32`) and `F` (`f64`) to `cur_ptypes` and [TYPED_IR_V1.md](TYPED_IR_V1.md) base types. Reuse `#` with decimal/exponent syntax (`#3.14f`, `#3.14F`, default `F`); `#<int>` fast path unchanged. Pure arithmetic (no effect bit).
- **ARM64 register mapping (`src/dit.s`):**
  - Keep `w19..w26` for integer/handle slots; map float-typed slots `0..7` to `s8..s15` (`f32`) / `d8..d15` (`f64`), saving/restoring only the used pairs in prologue/epilogue (`stp`/`ldp`).
  - Caller-saved scratch: `s16..s23` / `d16..d23`. Result register: `s0` (`f`) or `d0` (`F`).
- **AAPCS64 calling convention:**
  - Independent register counters: ints/handles use `w0..w3`/`x0..x3`; floats use `s0..s3`/`d0..d3` (up to 4 params, matching [C_ABI_V1.md](C_ABI_V1.md) §3.2 & §3.6). Never mix counters.
  - Lower `+ - * /` → `fadd`/`fsub`/`fmul`/`fdiv`; `= ! < >` → `fcmp` + `cset` (IEEE NaN: `= false`, `! true`, `< > false`).
  - Explicit casts only (no implicit coercion): `scvtf` / `fcvtzs` / `fcvt` (add single-byte cast op or reuse `K` overload).
  - `dit_mem` storage: `f32` fits in one 32-bit slot (`str s0, [x10, w9, uxtw #2]`); `f64` uses 2 consecutive 32-bit slots (little-endian `lo`/`hi`, bounds-check `idx + 1 < cap`).
- **LLVM IR lowering (`dit llvm` / `compiler/ditc.dt`):**
  - Types: `float` / `double`. Locals: `alloca float` / `alloca double`.
  - Opcodes: `fadd`, `fsub`, `fmul`, `fdiv`, `fcmp oeq|one|olt|ogt`.
  - Casts: `sitofp`, `fptosi`, `fpext`, `fptrunc`.
  - `dit_mem` bridge: `bitcast float <-> i32`; `bitcast double -> i64` split into two `i32` slots (`trunc` / `lshr 32`).
- **Checked ops:** `+? -? *? /?` stay integer-only initially; NaN/Inf trapping is opt-in via `@llvm.trap()` / `exit(2)` once H13 is closed.

---

## 2. Byte-packed `u8` String & Slice

Replaces `i32`-per-char `std/string.dt` (4× bloat) without expanding `dit_mem` slot width.

- **Memory layout (OS heap, outside `dit_mem`):**
  - Header struct stored in `dit_mem` (3 × `i32` = 12 bytes, or 2 × `i64` in C-ABI mode): `[ptr_lo, ptr_hi, len, cap]` (owned `Str`, 4 slots = 16 B) and `[ptr_lo, ptr_hi, len]` (borrowed `Slice`, 3 slots = 12 B).
  - Backing buffer allocated via OS `mmap` / `malloc` (aligned to 8 bytes), never inside the `i32` bump arena. Free on `k` region exit or explicit drop.
- **UTF-8 invariant:**
  - Safe constructors (`b"..."`, `from_utf8`) validate UTF-8 once (reject lone surrogates / overlong / >`0x10FFFF`, return `?Str`).
  - Raw byte slices (`&[u8]`) are allowed only via `@s` or unchecked constructor; indexing yields `u8` (`u` widened to `i32`), never mutates mid-codepoint.
- **Zero-copy views with `Q` / `r` / `s`:**
  - `Q` (byte slice/view op): returns `Slice` `[ptr + off, sub_len]` after checking `off <= len && sub_len <= len - off` (exit `2` on OOB). Zero allocation, zero copy.
  - `r` (socket `recv`) writes directly into `[ptr + len, cap - len]` of a pre-allocated `Str` buffer and advances `len`; `s` (socket `send`) reads directly from `[ptr, len]` of a `Slice` or `Str` (matching existing zero-copy send path).
- **Safety alignment ([MEMORY_SAFETY_V1.md](MEMORY_SAFETY_V1.md)):**
  - Header slots are opaque handle-typed (`s` / slice tag), not writable via `[`/`]` (prevents H12-style header forgery).
  - Under stage-3 borrows (`C`/`m`), a `Slice` holds a shared borrow of its backing `Str`, forbidding reallocation/drop while live.

---

## 3. Monomorphized Generics & Minimal Traits

Extends [DESIGN_V1.md](DESIGN_V1.md) §1 with zero runtime overhead (no vtables, no boxing, no GC).

- **Syntax (backwards-compatible with `SPEC.md`):**
  - Type params: single uppercase letters `A`/`B` in signatures (`f<id> <ptypes>><ret>[@<eff>] <body>`), e.g. `f4 AA>A +01`.
  - Call-site instantiation: `c<id><<t1>,<t2>>`, e.g. `c4<i,i>`, `c4<F,F>`. Unannotated `c<id>` remains monomorphic `f0..f63`.
  - Trait bound (minimal): `T<trait_id> f<id> ...` declares required method signature; `I<trait_id> <type> f<impl_id>` registers a concrete impl.
- **Compile-time instantiation table in `compiler/ditc.dt`:**
  - Expand `fn_exists` / `fn_arity` / `fn_ptypes` / `fn_rtype` / `fn_eff` from `64` → `192` slots (`0..63` user, `64..191` synthesized).
  - Add arena table `mono_tab` (128 entries × 16 B): `{base_id: u8, n_targs: u8, targs[4]: u8, mangled_id: u16, body_ptr: u64}`.
  - Add `trait_impl` table (`max_traits=16 × max_types=16` → `fn_id: i16`, `-1` = missing).
  - Deduplication: linear scan `(base_id, targs[0..3])`. First encounter allocates next `mangled_id`, emits `@dit_f<id>_<targs>` (ARM64: `_dit_f<id>_<targs>`).
- **Pass order & zero cost:**
  1. `resolve_imports` → `scan_fn_arities` → **monomorphize** (substitute `A`/`B` → concrete tag, resolve `trait_impl`, clone AST/source slice into `64..191`, verify types/effects per [TYPED_IR_V1.md](TYPED_IR_V1.md)).
  2. Emit only referenced specializations. Dead generics emit 0 bytes. Backends see ordinary monomorphic `f64..f191`.
- **Self-hosting constraint:** `mono_tab` and `trait_impl` live in `dit_mem` using existing `H`/`[`/`]` ops so `stage1.ll == stage2.ll` holds.

---

## 4. `kqueue` / `epoll` Async Event Loop

Brings the zero-polling `tools/dit-watch.s` Darwin `kqueue` pattern into the Dit runtime for sockets and timers.

- **Syscall constants (verified from `tools/dit-watch.s`):**
  - Darwin ARM64: `SYS_KQUEUE = 362`, `SYS_KEVENT = 363`, `struct kevent` = 32 B (`ident:u64`, `filter:i16`, `flags:u16`, `fflags:u32`, `data:i64`, `udata:ptr`).
  - Filters: `EVFILT_READ (-1)`, `EVFILT_WRITE (-2)`, `EVFILT_TIMER (-7)`, `EVFILT_VNODE (-4)`; flags `EV_ADD (0x0001) | EV_CLEAR (0x0020)` (edge-triggered).
  - Linux (`ditc-linux-*.dt`): `epoll_create1` / `epoll_ctl` / `epoll_wait` (`EPOLLET | EPOLLIN | EPOLLOUT`) + `timerfd_create`.
- **Non-blocking state machine:**
  - Each async task is a fixed-size frame in a pool (`tasks[256]`, zero heap churn): `{fd: i32, state: u8 (IDLE|WAIT_R|WAIT_W|WAIT_T|DONE), next_pc: u16, arg: i32}`.
  - `O_NONBLOCK` set on registered fds via `fcntl`. `EAGAIN`/`EWOULDBLOCK` suspends the task: save `next_pc` + local slots, register interest via `kevent` (`nchanges=1`, `EV_ADD|EV_CLEAR`), yield to loop.
  - Main pump: single blocking `kevent(kq, NULL, 0, events, 64, timeout)` (0% CPU idle, matching `tools/dit-watch.s` `.Lwait_event`). Dispatch each ready event via `udata = task_id`.
- **Effect & safety:**
  - Guarded by `@n` (network/event I/O) and `@t` (timers). No preemption; tasks run to next yield point, avoiding data races on `dit_mem` in single-threaded mode.
  - Optional worker-thread pairing uses `@m` atomics ([DESIGN_V1.md](DESIGN_V1.md) §3).

---

## 5. Minimal C-ABI `extern` FFI

Unlocks SQLite (`libsqlite3`) and TLS (OpenSSL / rustls C-ABI) without pulling C allocations into `dit_mem`.

- **Syntax (top-level declaration, requires `@s` unsafe marker per [MEMORY_SAFETY_V1.md](MEMORY_SAFETY_V1.md) §7):**
  ```text
  x<id> "<c_symbol>" <param_types>><return_type>[@<eff>]
  ```
  - Example: `x0 "sqlite3_open_v2" sPi>i@fs` (opaque ptr `P`, byte-packed `s`, `i32` flags).
  - Invoked with standard `c<id>` or dedicated `x<id>` call syntax; max 4 register params (`w0..w3`/`x0..x3`, `s0..s3`/`d0..d3`) matching [C_ABI_V1.md](C_ABI_V1.md) §3.6. Varargs (`...`) explicitly rejected.
- **Signature checking (compile time):**
  - Permitted FFI types only: `i` (`i32`), `I` (`i64`), `u` (`u32`), `U` (`u64`), `f` (`f32`), `F` (`f64`), `b` (`bool`), `s` (NUL-terminated or `ptr+len` view), `P` (opaque C pointer, `usize`, non-arithmetic), `v` (`void`).
  - Reject `?T`/`!T` in extern signatures ([C_ABI_V1.md](C_ABI_V1.md) §3.11: custom `w0+w1` ABI matches no C rule).
  - Reject by-value structs/unions ([C_ABI_V1.md](C_ABI_V1.md) §3.4: pass `P` opaque pointers instead).
- **Codegen & link model:**
  - Native ARM64 (`src/dit.s`): emit `bl _<c_symbol>` (Mach-O leading underscore) with 16-byte aligned `sp`; never touch `x18`; emit `.cfi_startproc`/`.cfi_endproc` around FFI trampolines. Suppress `_main` emission when building with `--lib` (fixes `_main` collision in [C_ABI_V1.md](C_ABI_V1.md) §3.7).
  - LLVM IR (`dit llvm` / `compiler/ditc.dt`): emit `declare <ret> @<c_symbol>(<params>)` and link `-lsqlite3` / `-lssl -lcrypto` / `-lrustls_ffi`.
- **`dit_mem` isolation rule:**
  - External libraries own their own `malloc`/heap allocations behind opaque `P` handles (e.g., `sqlite3*`, `SSL*`). Dit never passes `dit_mem` interior pointers that could be invalidated by `realloc`/growth; byte-packed `u8` `Str`/`Slice` buffers (Section 2) live on the OS heap and are safe to pass by pointer + length for the duration of the synchronous call.
  - Cleanup wrappers register destructors (`sqlite3_close`, `SSL_free`) via `k` scope hooks or explicit close calls.

---

## Implementation Sequence

| Order | Milestone | Primary Files | Gate |
|---|---|---|---|
| 0 | `x18` fix + arity/slot cap (`0..4`/`0..7`) + `--lib` flag | `src/dit.s`, `compiler/ditc.dt` | `tests/abi/run.sh` + H14/H15 closed |
| 1 | `f32` / `f64` (`f`/`F`) | `src/dit.s`, `compiler/ditc.dt` | ARM64 + LLVM float parity & C-driver test |
| 2 | Byte-packed `u8` `Str` / `Slice` (`Q`/`r`/`s`) | `src/dit.s`, `std/string.dt` | UTF-8 validation + zero-copy socket echo |
| 3 | Monomorphized generics & traits | `compiler/ditc.dt`, `src/dit.s` | `stage1.ll == stage2.ll` + dedup tests |
| 4 | `kqueue` / `epoll` event loop | `src/dit.s`, `std/task.dt`, Linux backends | Non-blocking HTTP echo, 0% CPU idle |
| 5 | Minimal `extern` FFI (`@s`) | `src/dit.s`, `compiler/ditc.dt` | SQLite open/exec/close + TLS handshake smoke |
