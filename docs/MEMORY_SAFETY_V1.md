# Dit Memory Safety Model v1 (Staged Path)

Status: **audit (verified) + proposal (not implemented)**. No compiler source was modified by this document's author; all proposed stages are design only.

## Baseline & evidence tiers

- **Baseline commit:** HEAD `1c6ea87` (repo state at first-review dispatch).
- **Review-2 working tree (2026-12-25):** the working tree moves concurrently — uncommitted additions landed between reviews (TCP ops `B`/`Y`/`r`/`s`/`x`, a byte-string op `b`, `docs/SEMANTICS_V1.md`, `docs/BACKEND_PARITY.md`, `docs/C_ABI_V1.md`, `docs/TYPED_IR_V1.md`, `tests/abi/`, `tests/parity/`, `tools/dit_ir.py`). `build/dit` was rebuilt from that tree. **All `[executed]` evidence in this revision was gathered on 2026-12-25 against that rebuilt binary (Darwin arm64)**; first-review evidence was re-verified, not assumed.
- **Evidence tiers used below:**
  - `[executed]` — run by `sh tests/safety/run.sh` or by the focused probes in the Appendix (exact commands + results listed there).
  - `[source]` — derived from reading `src/dit.s` / `compiler/ditc.dt` (file:line cited); not executed by this harness.
  - `[SEMANTICS]` — cross-cited to the concurrent `docs/SEMANTICS_V1.md`; where it and this document's executed probes disagree, the discrepancy is called out explicitly.
- **Backends executed by this harness:** native ARM64 (`dit compile` + `as`/`ld`) and stage-0 LLVM IR (`dit llvm` + `clang`). **Not executed here:** the self-hosted `compiler/ditc.dt`/`ditc.ll` runtime and the `dit test` evaluator — claims about them are `[source]`/`[SEMANTICS]` only.
- **Proposed-token rationale (recorded per review request):** review 1 proposed `B`/`b` for borrows; concurrent work then assigned `B` to TCP listen (`@n`) and, during review 2, `b` to a byte-string op (`.Lce_not_bstr`). The hardened `future()` cases **caught both collisions by FAILing** instead of falsely reporting "unsupported". Current tokens: **`C`** (shared borrow) and **`m`** (mutable borrow), verified unassigned on 2026-12-25 with their exact case programs (each yields exactly `{"ok":false,"error":"syntax error",...}`, rc=1). They are **not permanently free** — if future work assigns them, the suite FAILs loudly by design.

Goals: (1) state precisely what is guaranteed today, per backend, and where the holes are; (2) define a safe Dit subset usable with today's checker plus discipline; (3) stage ownership / borrow / lifetime rules that close the holes incrementally, ending at a safe/unsafe boundary that maps cleanly onto later Rust-level guarantees.

---

## 1. Current guarantees [today]

### 1.1 Compile-time checks (`dit check`, `src/dit.s` checker only)

| Check | Mechanism | Evidence |
|---|---|---|
| Use-after-move | `M <slot>` sets `slot_moved[slot]`; any later slot read errors `"use after move"`. Flow-sensitive, zero runtime cost. | `[executed]` `tests/safety/negative/move_use_after_move.dt`, `move_double_move.dt` |
| Move re-assignment | `L <slot> <val>` clears `slot_moved[slot]` (ownership restored). | `[executed]` `tests/safety/positive/move_reassign.dt` |
| Cross-branch merge | `~ <c> <t> <e>` saves pre-branch `slot_moved`, checks both arms, merges with **union** (`then \| else`) — a may-analysis: a slot moved on any path is moved after the merge. | `[executed]` `positive/move_branch_disjoint.dt`, `negative/move_branch_merge.dt`; `[SEMANTICS]` §5 |
| Loop conservatism | `W <cond> <body>` checks the body once, inline: moves inside the body persist after the loop even if it runs zero times. | `[executed]` `negative/move_in_loop_persists.dt` |
| **Slot rule (precise — not a universal 0..7 read rule)** | **Reads:** a slot digit `0..9` is accepted iff it is < the *declared* slot count (`nparams` = declared param count, grown by `L` assignments). The checker accepts up to **10 declared params** (11 → `"syntax error"`), so reads of slots 8–9 can pass check. **`L` targets** are capped at `0..7` (`cmp #7`). **`M` targets** are checked against the declared count in the checker, but native codegen caps **all** slot ops at 7 and rejects slot 8/9 reads/moves at compile time (`"dit: syntax error"`, rc=1). **Native prologue** initializes only `w19..w22` from `w0..w3` (4 params); slots 4–7 read callee-saved registers never initialized from params; slots 8–9 have no register mapping at all. | `[executed]` see below; `[source]` checker `check_expr` slot/`L`/`M` handlers, native `cg_fn_pro`, `.Lcm_not_move` |
| Type & effect tags | Operand/return type matching; `@i @f @t @n` enforced (`"missing required effect @X"`) by `dit check` and the self-hosted `ditc` only — `dit compile`/`dit llvm` do not consult effect flags. | `[executed]` `tests/run_tests.sh` §4, §12–19; `[SEMANTICS]` §4 |

Slot-rule executed evidence (all in Appendix): `negative/slot_oob.dt` (`S L8 #9 +08`) exercises the **`L`-target cap** (declaration path); `negative/uninit_slot_read.dt` (`+02` with only slots 0..1 declared) exercises the **read-path declared-count bound**; `f0 iiiii>i 4` (5 declared params) passes check while the emitted native body reads slot 4 as `mov w0, w23` — a driver probe passing param5=5 in `w4` and sentinel 999 in `w23` got back **999**, proving declared ≠ initialized beyond arity 4 (hole H14); `f0 iiiiiiiiii>i 9` (10 params, slot-9 read) passes check but native compile fails rc=1 (hole H15); 11 params → `"syntax error"` rc=1.

Scope limit: the move table tracks **8 register slots only**. Arena handles (results of `H`/`V`/`D`/`E`) are plain `i32` values and are **not** tracked (see §2).

### 1.2 Runtime checks — per backend (no blanket "all backends" claim)

Trap channel: native `_dit_oob` = `exit(2)`; LLVM runtimes call `exit(2)`. **Every row states its verification status.** "LLVM" below means the **stage-0** `dit llvm` backend; the self-hosted `ditc` runtime is `[source]`-equivalent per `[SEMANTICS]` §6.2 but not executed here.

| Check | Native ARM64 (`dit compile`) | Stage-0 LLVM (`dit llvm`) | Status |
|---|---|---|---|
| Array `[`/`]` vs arena cap | `cg_aset`/`cg_aget`: idx ≥ `dit_mem_cap` → exit 2 | all mem access via `@dit_ptr`: idx ≥ cap → exit(2) | `[executed]` both: `llvm/array_oob.dt` (rc=2/rc=2), `runtime/oob_array_load.dt` (native) |
| Struct `:`/`.` (base+field) | `cg_add_off` then the same array cap check | `llvm_emit_add_const` + mem load/store via `@dit_ptr` | `[executed]` both: `llvm/fget_oob.dt` (rc=2/rc=2); `[source]` emission |
| Enum `e`/`d` | `e`→`cg_aget`, `d`→`cg_vlen` — **both arena-cap-checked** (not absent) | `e`/`d` via mem load → `@dit_ptr` cap-checked (not absent) | `[executed]` both: `llvm/e_oob.dt`, `llvm/d_oob.dt` (rc=2/rc=2). **Note:** `[SEMANTICS]` §10 row 14 says "e/d not cap-checked" — contradicted by source + these executed probes; what is missing on both backends is *object-size/tag* validation (H5), not arena-cap checks |
| `V` new, negative cap | `_dit_vnew_n` `tbnz w0,#31` → exit 2 | **inline `hp` + `@dit_ensure(next)` path, no `@dit_alloc`, no explicit cap check** — traps only when `base+cap+2 < 0` | `[executed]` native rc=2 (`vneg0` probe); LLVM rc=2 at base 0 but **rc=0 at base 10** (`llvm/vnew_no_neg_check.dt`) → hole H10 |
| `^` fixed-Vec push (`len >= cap`) | `cg_vpush` loads cap+len, traps → exit 2 | **emission loads len only; no cap load, no `len >= cap` check** | `[executed]` native rc=2 (`runtime/vec_push_overflow.dt`); LLVM **rc=0** (`llvm/vpush_no_cap_check.dt`) → hole H8; `[source]` `.Lle_not_vpush` |
| `l` Vec len | `cg_vlen` cap-checks the header slot | mem load via `@dit_ptr` | `[source]` both |
| `D` new, negative cap | **clamped to ≥ 1 via `csinc` — silent, no trap** (`_dit_dnew_n`) | inline `hp` + `@dit_ensure(base+cap+3)`: traps at base 0 (`ensure(-2)`), no trap at base 10 | `[executed]` native rc=0 (`llvm/dnew_clamp_divergence.dt`; probe prints `1`,`7` after `D#-5` + push); LLVM rc=2 at base 0 / rc=0 at base 10 → hole H11; `[source]` `_dit_dnew_n`, `.Lle_not_dnew` |
| `G` dynamic-Vec push | `_dit_dpush`/`_dit_dgrow`: header cap-checked; tail-extend in place if `ptr+cap == dit_hp`, else alloc-copy | emits `call @dit_dpush` (full runtime checks incl. grow) | `[source]` both; `[executed]` native via `holes/vec_stale_index.dt` |
| `g` dynamic-Vec get | header cap-check **and** `idx < len` → exit 2; **final data load at `ptr+idx` is NOT re-checked against cap** (relies on `len ≤ cap`; headers forgeable via `[`/`]`) | **no len load/check**; final load via `@dit_ptr` (cap-checked) | `[executed]` native rc=2 on `idx ≥ len` (`llvm/g_no_len_check.dt` native side); native **rc=138 (SIGBUS)** on forged header (`llvm/g_forged_header.dt`) → hole H12; LLVM **rc=0** on `idx ≥ len` → hole H9, but rc=2 on forged header (final load cap-checked); `[source]` `cg_dget`, `.Lle_not_dget` |
| `E` enum new | `_dit_enew_n` (2 slots) | inline `hp` + `@dit_ensure(base+2)` | `[source]` both |
| `H` alloc, negative count | `_dit_alloc_n` `tbnz` → exit 2 | `@dit_alloc` negative → exit(2) | `[executed]` both: `runtime/neg_alloc.dt` (native), `llvm/h_neg.dt` (rc=2/rc=2) |
| Heap growth beyond 2³⁰ slots | `_dit_ensure` → `_dit_oob` | `@dit_ensure` need > 2³⁰ → exit(2) | `[source]` both; `[SEMANTICS]` §6 |
| Heap syscall/alloc failure | mmap/mprotect/munmap failure → `_dit_oob` exit 2 | `calloc`/`realloc` null → exit(2) | `[source]` `cg_mem_helper`, `ll_header`; `[SEMANTICS]` §6.1–6.2 |
| `K a b c` division by zero | `cg_muldiv64` → exit 2 | `@dit_muldiv64` c==0 → exit(2) | `[executed]` both: `runtime/kdiv_zero.dt` (native), `llvm/kdiv0.dt` (rc=2/rc=2) |
| Checked ops `+? -? *? /?` | return **Option pair** `(w0=value, w1=is_some)`; no trap | `llvm.s*.with.overflow` + `llvm.trap()` → **SIGTRAP (rc=133), not exit 2, not Option** | `[executed]` `llvm/chkops_trap_divergence.dt` (native rc=0 / LLVM rc=133) → hole H13; `[SEMANTICS]` §2.2; `[source]` `cg_op_c*`, `.Lle_checked_op` |
| Unchecked `/` by zero | ARM64 `sdiv` → 0 (no trap) | plain `sdiv i32` → **LLVM UB** | `[source]` `cg_op_div`, `ll_sdiv`; `[SEMANTICS]` §2.1; hole H7b |
| File-op failure (`R` missing file) | silent: rc=0, no output, no trap channel | n/a (not executed) | `[executed]` native probe (Appendix); noted for completeness — not a memory-safety trap |

**Stage-0 LLVM emitter limitations that constrain executability** `[executed]` (Appendix control probes): no `p` (println) support — `f0 >v@i p #1` → rc=1 `"dit: syntax error"`; exactly **one** body expression is emitted, then `skip_to_eol` **silently drops trailing tokens** (a trailing `p l 0` vanished without error); `_main` is emitted only for `f0` with a `>v…` return; every function gets a hardcoded `(i32 %p0, i32 %p1)` signature `[source]` `cmd_llvm_exec`, `ll_fn_2`. Consequently all `tests/safety/llvm/` cases use single-expression, `p`-free, `L`-wrapped bodies that pass `dit check` and emit cleanly.

### 1.3 Memory layout [today]

- Single global arena `dit_mem` of `i32` slots; bump allocator `dit_hp`; capacity doubles from 65,536 slots toward 2³⁰ slots (4 GiB). Native: 512 MiB `PROT_NONE` virtual reservation + `mprotect` commit, mmap-copy fallback past the reservation, **any syscall failure → `_dit_oob` exit 2** `[source]`; LLVM: `calloc`/`realloc`, null → exit(2) `[source]`.
- `H <n>` → base index, advances `dit_hp` by `n`. `k <expr>` saves/restores `dit_hp` (RAII scope).
- Fixed `Vec` (`V <cap>`): `[base]=cap, [base+1]=len, data inline at base+2` (allocates `cap+2`).
- Dynamic `Vec` (`D <cap>`): `[base]=cap, [base+1]=len, [base+2]=data_ptr`, buffer separate (allocates `cap+3`; native clamps cap to ≥ 1). `G` push grows by doubling: **tail-extend in place** if `ptr+cap == dit_hp`, else **alloc-copy** to a fresh buffer and update `[base+2]`; the old buffer is abandoned (never freed except by `k` restore).
- `Enum` (`E <tag> <payload>`): `[base]=tag, [base+1]=payload`; `e` reads tag, `d` reads payload.
- Struct fields (`:`/`.`) at `[base+field]`.
- **Headers live inside `dit_mem` and are writable via `[`/`]`** `[source]` `cg_aset`; `[SEMANTICS]` §6.1 "integrity gap" — see H12.

---

## 2. Current holes [today — verified]

Holes H1–H7 live in `tests/safety/holes/` (native execution; the checker **accepts** them — that is the hole). Holes H8–H13 are **backend divergences** in `tests/safety/llvm/`, executed on **both** backends by `llvm_hole` (informational only when both exit codes match this table). H14–H15 are check-only holes in `tests/safety/holes/`.

| # | Hole | Case | Observed `[executed]` |
|---|---|---|---|
| H1 | **Handles are plain `i32`**: fabricable from literals/arithmetic; `[`/`]` accept any in-capacity index, so writes can land in not-yet-allocated arena slots and later allocations return dirty data. | `holes/handle_fabricate.dt` | prints `99` |
| H2 | **`k` scope escape → aliasing**: handles produced inside `k <expr>` dangle after `dit_hp` restore; a later `H` reuses the same indices while the old handle is still usable. | `holes/scope_alias.dt` | prints `77` `77` |
| H3 | **Struct field store (`:`) is bounds-checked only against arena capacity, not object size**. | `holes/struct_field_oob.dt` | prints `99` |
| H4 | **Dynamic-Vec growth invalidates raw element indices** (native): after an alloc-copy grow, a cached raw index silently reads the abandoned buffer. | `holes/vec_stale_index.dt` | prints `99` then `10` |
| H5 | **Enum payload extract `d` has no tag/object validation**; any `i32` is accepted as an enum handle. Arena-cap checks on `e`/`d` **do exist** on both backends (§1.2) — what is missing is tag validation. | `holes/enum_tag_confusion.dt` | prints `42` |
| H6 | **Move checker exists only in `src/dit.s`**: self-hosted `compiler/ditc.dt`/`ditc.ll` treats `M` as a plain slot load and accepts use-after-move. | Appendix command | `ditc` rc=0 vs `dit check` rc=1 |
| H7 | **Conservatism / cross-backend gaps**: (a) moves in `W` bodies persist after the loop; (b) plain `/` ÷0 → 0 on ARM64 native but **UB** in LLVM IR `[SEMANTICS]` §2.1; (c) plain `+ - *` wrap silently. | `negative/move_in_loop_persists.dt` | rejected today (conservative) |
| H8 | **Stage-0 LLVM `^` push loads no cap** — push past capacity is silent. | `llvm/vpush_no_cap_check.dt` | LLVM rc=0 vs native rc=2 |
| H9 | **Stage-0 LLVM `g` loads no len** — `idx ≥ len` reads in-arena garbage silently. | `llvm/g_no_len_check.dt` | LLVM rc=0 vs native rc=2 |
| H10 | **Stage-0 LLVM `V`/`D`-new lack a negative-cap check** (inline `hp`+`@dit_ensure` path): `V#-5` at base 10 moves `hp` backwards silently. | `llvm/vnew_no_neg_check.dt` | LLVM rc=0 vs native rc=2 |
| H11 | **Native `D` clamps negative cap to 1** (no trap) while stage-0 LLVM traps at base 0 via `@dit_ensure` — backends disagree on `D#-5`. | `llvm/dnew_clamp_divergence.dt` | LLVM rc=2 vs native rc=0 (native probe prints `1`,`7`) |
| H12 | **Native `g` final data load is not cap-checked**: forging a Vec header via `[`/`]` (`len=100000`, `ptr=70000`) turns `g 0 #0` into a **hardware fault (SIGBUS, rc=138)** instead of exit 2; stage-0 LLVM traps cleanly (rc=2) because its final load goes through `@dit_ptr`. | `llvm/g_forged_header.dt` | LLVM rc=2 vs native rc=138 |
| H13 | **Checked ops diverge**: native returns an Option pair (no trap); stage-0 LLVM emits `llvm.trap()` → **SIGTRAP rc=133**, not exit 2 and not Option. | `llvm/chkops_trap_divergence.dt` | LLVM rc=133 vs native rc=0; `[SEMANTICS]` §2.2 |
| H14 | **Checker accepts more declared params than the native prologue initializes**: up to 10 params pass check; the prologue loads only `w0..w3`→`w19..w22`, so slot 4–7 reads yield uninitialized registers. | `holes/arity5_declared.dt` (check-only) | check ok; driver probe: param5=5 in `w4`, slot-4 read returned `w23` sentinel **999** |
| H15 | **Checker accepts slot 8/9 reads/moves** (digit ≤ 9 < declared count) that native codegen rejects at compile time. | `holes/slot9_read.dt` (check-only) | check ok; `dit compile` rc=1 `"dit: syntax error"`; same for `M8` |

H6 reproduction (builds to /tmp, no repo changes):

```sh
clang -O3 -x ir compiler/ditc.ll -o /tmp/ditc_portable
echo 'f0 i>i + M0 0' | /tmp/ditc_portable > /dev/null   # rc=0: accepted (hole)
echo 'f0 i>i + M0 0' | ./build/dit check --json          # rc=1: "use after move"
```

---

## 3. Safe Dit subset [today — discipline, not yet enforced]

With today's checker plus the following rules, programs avoid every hole in §2 on the backends noted. Rules S1–S5, S8–S10 are **not** machine-checked yet; they are the baseline that stages 2–4 will enforce.

- **S1** Bind every handle (`H`/`V`/`D`/`E` result) to a slot with `L` immediately; never construct indices from literals or arithmetic (kills H1).
- **S2** Never use a handle after the `k` scope that produced it exits; keep `k` bodies handle-contained (kills H2). `tests/safety/positive/scope_k_contained.dt` is the pattern.
- **S3** Access dynamic-Vec elements only via `g <vec> <idx>` on the **native** backend (re-reads `[base+2]` fresh, checks `idx < len`); never cache raw element indices across a `G` push (kills H4; on stage-0 LLVM `g` has no len check — H9 — so prefer native).
- **S4** Use struct field indices only within the object's declared size, as literals (kills H3).
- **S5** Extract enum payload (`d`) only after a tag check (`~ = e <v> #<tag> ...`) (kills H5). `tests/safety/positive/enum_ok.dt` is the pattern.
- **S6** Use `M`/`L` discipline for slot ownership: move explicitly, re-assign before reuse (supported today).
- **S7** Compute indices with checked arithmetic `+? -? *? /?` where overflow is possible — on **native** (LLVM traps instead of returning Option, H13).
- **S8** Never use plain `/` with a possibly-zero divisor; use `/?` (kills H7b).
- **S9** Run memory-intensive programs on the **native** backend: stage-0 LLVM currently lacks `^` cap checks (H8), `g` len checks (H9), and V/D-new negative-cap checks (H10), and traps checked ops (H13).
- **S10** Never write Vec/enum header slots (`[base]`, `[base+1]`, `[base+2]`) via `[`/`]` — header forgery defeats `g`'s len check and turns the native final data load into a hardware fault (kills H12).
- **S11** Keep declared arity ≤ 4 and slot reads within initialized registers (kills H14/H15).

---

## 4. Proposed ownership & arena-handle rules (stage 2) [proposed — design only]

Closes H1–H3, H5, H12 at the type level; fits the existing checker structure (`slot_moved` table + per-slot type table in `src/dit.s`, mirrored later in `ditc.dt` per DESIGN_V1.md §4).

- **Handle types.** Add type tags distinct from `i`: `h` (raw arena handle from `H`), `V` (fixed Vec), `D` (dynamic Vec), `E` (enum). `H`/`V`/`D`/`E` return handle types; `[` `]` `:` `.` `^` `l` `G` `g` `e` `d` require the matching handle type. Arithmetic/comparison on handle-typed values is a compile error (`"handle arithmetic"`) — handles can no longer be fabricated or offset (kills H1).
- **Affine handles.** Handle-typed slots are affine: `M <slot>` moves (existing checker), copying requires an explicit proposed clone op; implicit slot reads of handle type are borrows (stage 3), not copies.
- **Region tagging for `k`.** Every allocation records its region = `dit_hp` value at alloc time (compile-time abstract value). `k <expr>` closes the region on exit; any use of a handle whose region was closed errors `"handle escapes scope"` (kills H2). Regions nest lexically, so this is a pure compile-time check over the existing `k` syntax.
- **Object-size metadata + tamper-proof headers.** `H <n>`, `V`, `D`, `E` record their slot footprint in a compile-time side table; `:`/`.` field access checks `field < footprint` (kills H3); `d` requires the value's type to be `E` and (with stage 3) a dominating tag check (kills H5); Vec headers move out of `[`/`]`-writable space or are re-validated (`ptr + idx < cap`) on every access (kills H12; `[SEMANTICS]` §9 item 8 proposes the same).

---

## 5. Proposed borrow/lifetime syntax & checking algorithm (stage 3) [proposed — design only]

Syntax (prefix, single-byte ops, matching Dit conventions). Tokens must be unassigned by the checker — **`C`** (shared) and **`m`** (mutable) verified unassigned on 2026-12-25 with their exact case programs (each yields exactly `{"ok":false,"error":"syntax error",...}`, rc=1). History: `B` was taken by TCP listen and `b` by a byte-string op in concurrent working-tree work; the suite's `future()` cases caught both by FAILing. **Tokens are not permanently free** — re-verify against the current checker whenever the compiler changes (see Baseline & evidence tiers).

| Op | Meaning | Render view |
|---|---|---|
| `C <slot> <body>` | Shared borrow scope: read-only access to `<slot>` inside `<body>`; any number coexist. | `{ let r = &x; <body> }` |
| `m <slot> <body>` | Mutable borrow scope: exclusive read/write access inside `<body>`. | `{ let r = &mut x; <body> }` |

Rules:

- **R1** While any borrow of slot `s` is live, `M s` (move) and `L s` (re-assign) are errors (`"cannot move while borrowed"` / `"cannot assign while borrowed"`).
- **R2** `m s` requires no other live borrow of `s`; `C s` requires no live mutable borrow of `s` (`"conflicting borrow"`).
- **R3** Borrows are lexical scopes with NLL-style shortening: a borrow ends at its last use inside the body, not necessarily at scope end.
- **R4** Handle-typed slots may be borrowed like any slot; `g`/`e`/`d`/`l` (reads) require a shared borrow, `G`/`^`/`:` (writes) require a mutable borrow of the handle slot.

Checking algorithm (extends today's `slot_moved[8]` flow-sensitive pass in `src/dit.s`):

1. Per-slot state machine: `Owned | Moved | Shared(n) | Mut` (replaces the single moved byte; still one word per function, reset per function as today).
2. Straight-line code: single forward pass, exactly like today's `check_expr`.
3. `~` branches: save pre-state, check both arms, merge with union per slot (sound may-analysis, same as today's move merge); `Shared(n)` merges by `max`, `Mut` dominates.
4. `W` loops: check body once with pre-loop state, merge body-exit state back (conservative single pass, as today; a fixpoint is a later refinement — see H7a).
5. Borrow scopes push/pop borrow records on a small fixed stack (depth ≤ 8, matching slot count); violations emit the R1/R2 errors with the existing `{"ok":false,...}` JSON schema.

Future cases (rejected today with exact syntax-error JSON, accepted/errored under this proposal): `tests/safety/future/borrow_shared.dt`, `borrow_mut.dt`, `move_while_borrowed.dt`, `grow_while_borrowed.dt`.

---

## 6. Invalidation during heap/Vec growth (stage 3 rules) [proposed — design only]

Today (H4, native): a `G` push may alloc-copy the element buffer; raw indices cached before the push silently read the abandoned buffer afterwards. The invalidation happens only on the alloc-copy path (tail-extend is in-place), but a type rule must not depend on runtime layout, so the rule is conservative:

- **G1** `G <vec> <val>` (and `^` on fixed Vec) requires a **mutable borrow** of the Vec handle slot and **no outstanding shared borrows** of it — error `"cannot grow while borrowed"` otherwise. Example: `tests/safety/future/grow_while_borrowed.dt`.
- **G2** Under stage-2 handle typing, element indices are never raw `i32`: they exist only as borrow-scoped values derived inside a `C`/`m` body (proposed `at` op returning a borrow-bound element reference). Because R1 forbids moving/assigning the handle while borrowed and G1 forbids growing while borrowed, no element reference can survive a growth — invalidation becomes unrepresentable.
- **G3** `k` region restore (stage 2) invalidates all buffers allocated in the region, including Vec data buffers; G1–G2 plus region tagging make stale-buffer reads a compile error instead of a silent wrong-value read (H4, H2).

---

## 7. Safe/unsafe boundary (stage 4) [proposed — design only]

Goal: a boundary that maps 1:1 onto later Rust-level guarantees (`safe Dit` ↔ Rust safe subset; `unsafe Dit` ↔ Rust `unsafe` blocks), while keeping today's runtime bounds checks as defense-in-depth in both worlds.

- **Safe Dit** = stage-2 handle typing + stage-3 borrow rules + subset rules S1–S11 enforced by the checker, on backends that have reached parity (see Implementation order). Everything in `tests/safety/positive/` and the S-rules is safe; all §2 holes become compile errors.
- **Unsafe ops** (each requires an explicit marker): raw `[`/`]`/`:`/`.` with non-handle-derived indices, handle arithmetic, header writes via `[`/`]`, `k` with escaping handles, plain `/` with unknown divisor, and any future FFI/raw-pointer op. Proposed marker: effect tag **`@s`** (mirrors the existing `@i/@f/@t/@n` mechanism — same checker path, same JSON error `"missing required effect @s"`), so `unsafe` code is greppable per function exactly like effectful code is today.
- **Runtime traps stay**: `exit(2)` bounds checks remain enabled in safe and unsafe code (unlike Rust, Dit keeps dynamic bounds checks as a second line of defense; stage 4 may make them elidable under `@s` for proven-in-bounds accesses). Note today's trap channel is not yet uniform: LLVM checked-ops trap via SIGTRAP (H13) and native `g` can fault with SIGBUS on forged headers (H12) — uniformity is part of the parity work below `[SEMANTICS]` §9 item 9.
- **Rust mapping for later**: safe-Dit functions translate to safe Rust with `&`/`&mut` from `C`/`m`; `@s` functions translate to `unsafe fn`/`unsafe {}` blocks; the arena becomes a `&mut [i32]`-backed region allocator whose region lifetimes are exactly the stage-2 region tags.

---

## 8. Verification

`sh tests/safety/run.sh` (artifacts in `build/safety/`, git-ignored, named `<category>_<name>.*`; compiler overridable via `DIT=/path/to/dit`; `ulimit -c 0` set so intentional-crash probes leave no core files):

| Category | Meaning | Count at writing (2026-12-25) |
|---|---|---|
| `positive/` | checker accepts: rc==0 AND `"ok":true` (+ native run, sentinel-strict stdout) | 8 ok |
| `negative/` | checker rejects: rc==1 AND exact `"error":"..."` JSON | 6 ok |
| `runtime/` | native compiled binary exits 2 (macOS arm64 toolchain; missing compiler is FAIL, never skip) | 4 ok |
| `llvm/` `llvm_case` | **paired execution**: stage-0 LLVM (`dit llvm`+clang) AND native both run; exit codes compared exactly | 6 ok |
| `llvm/` `llvm_hole` | backend divergence; informational ONLY when both rcs match this doc, else FAIL | 6 informational |
| `holes/` | checker accepts today (rc==0 AND `"ok":true`) — H1–H5 with native runtime evidence, H14–H15 check-only; informational ONLY when positively verified, else FAIL | 7 informational |
| `future/` | proposed syntax/rules — must be rejected today with rc==1 AND the exact `"syntax error"` JSON; informational ONLY when positively verified, else FAIL | 4 informational |

Result at writing: **24 passed, 0 failed, 0 skipped, 17 informational** (Darwin arm64, 2026-12-25 working-tree `build/dit`). The suite is standalone: it does not modify `tests/run_tests.sh` or any compiler/std/example file, is not wired into the Makefile (out of scope), and `build/` is git-ignored. `tests/run_tests.sh` separately passes 123/123 on the same tree (count grows with concurrent work).

Harness guarantees (hardened across two independent reviews; fake-compiler probes via the `DIT` override re-run against this revision — counts in Appendix):

- Every `dit` invocation captures stdout+rc (`run_check`); no pipeline discards dit's exit code; all JSON/error matching is literal (`grep -qF`).
- `future()` requires rc==1 AND the exact `{"ok":false,"error":"syntax error",...}` JSON — rc==0, rc>128, empty output, or a different error is FAIL. `hole()` requires rc==0 AND `"ok":true` — clean rejection, crash, missing binary, non-JSON output, harness failure, non-zero program rc, or stdout drift is FAIL.
- `compile_run` returns 100/101/102 (dit-compile/`as`/`ld`); `llvm_run` returns 100/101 (dit-llvm/clang); diagnostics preserved in `build/safety/<category>_<name>.{compile,as,ld,llvm,clang}.log`. Harness codes are caught before any rc comparison, so they cannot be confused with program exits.
- `llvm_case`/`llvm_hole` compare exit codes **exactly** on both backends (values >128 such as 133/138 are compared like any other — they are expected only in documented divergence cases); `run_both` gates on checker acceptance, clang, and the native toolchain (missing compiler is FAIL; missing toolchain is skip).
- Output comparison appends a `\036` sentinel inside the captured stream, so trailing-newline stripping cannot produce false passes.

### Appendix — exact evidence commands (all run 2026-12-25, Darwin arm64, working-tree `build/dit`)

```sh
# Move checker (native src/dit.s checker)
echo 'f0 i>i + M0 0'        | ./build/dit check --json   # {"ok":false,"error":"use after move","fn":0,"line":1}  rc=1
echo 'f0 i>i S M0 M0'       | ./build/dit check --json   # "use after move"  rc=1
echo 'f0 ii>i ~<01 M0 M0'   | ./build/dit check --json   # {"ok":true,...}   rc=0
echo 'f0 ii>i S ~<01 M0 #0 0' | ./build/dit check --json # "use after move"  rc=1 (union merge)
echo 'f0 i>i S W <0#1 M0 0' | ./build/dit check --json   # "use after move"  rc=1 (loop conservatism)
echo 'f0 i>i S L0 M0 0'     | ./build/dit check --json   # {"ok":true,...}   rc=0 (L restores)

# Slot rule — precise bounds (H14/H15 evidence)
printf '%s\n' 'f0 ii>i S L8 #9 +08'   | ./build/dit check --json  # "slot index out of bounds" rc=1 (L-target cap 7)
printf '%s\n' 'f0 ii>i +02'           | ./build/dit check --json  # "slot index out of bounds" rc=1 (read >= declared count 2)
printf '%s\n' 'f0 ii>i S L7 #9 +07'   | ./build/dit check --json  # ok rc=0 (slot 7 valid)
printf '%s\n' 'f0 iiiii>i 4'          | ./build/dit check --json  # ok rc=0 (5 declared params accepted)
printf '%s\n' 'f0 iiiiiiiiii>i 9'     | ./build/dit check --json  # ok rc=0 (slot-9 read accepted!)
printf '%s\n' 'f0 iiiiiiiiii>i 9'     | ./build/dit compile >/dev/null  # rc=1 "dit: syntax error" (codegen caps at 7)
printf '%s\n' 'f0 iiiiiiiiiii>i 0'    | ./build/dit check --json  # "syntax error" rc=1 (11 params over cap)
printf '%s\n' 'f0 iiiiiiiiii>i M8'    | ./build/dit check --json  # ok rc=0; compile rc=1 (M bound divergence)
# H14 driver proof: 5 params passed in w0..w4 (param5=5), w23 sentinel 999;
# slot-4 read returned 0x3e7 = 999 (raw 4-byte LE write(2) probe), not 5.

# Proposed borrow tokens (verified unassigned 2026-12-25; B and b were taken concurrently)
printf '%s\n' 'f0 i>i C0 0'          | ./build/dit check --json  # exact syntax-error JSON rc=1
printf '%s\n' 'f0 i>i m0 S L0#9 0'   | ./build/dit check --json  # exact syntax-error JSON rc=1
printf '%s\n' 'f0 i>i C0 M0'         | ./build/dit check --json  # exact syntax-error JSON rc=1
printf '%s\n' 'f0 >v@i S L0 D#2 C0 G0 #1' | ./build/dit check --json  # exact syntax-error JSON rc=1

# Paired native-vs-LLVM executed probes (program | native rc | LLVM rc):
#   f0 >v@i S L0 V#1 S ^0 #1 ^0 #2                        | 2 | 0   (H8: LLVM ^ no cap check)
#   f0 >v@i S L0 D#2 S G0 #10 S G0 #20 S G0 #30 L1 g 0 #5 | 2 | 0   (H9: LLVM g no len check)
#   f0 >v@i S L0 V#-5 L1 #0                                | 2 | 2   (LLVM traps via @dit_ensure(-3))
#   f0 >v@i S L1 H#10 S L0 V#-5 L2 #0                     | 2 | 0   (H10: LLVM V-new no neg-cap check)
#   f0 >v@i S L0 D#-5 L1 #0                                | 0 | 2   (H11: native clamps; LLVM ensure(-2))
#   f0 >v@i S L1 H#10 S L0 D#-5 L2 #0                     | 0 | 0   (native clamps; LLVM no trap at base 10)
#   f0 >v@i S L0 H#-5 L1 #0                                | 2 | 2   (H negative rejected both)
#   f0 >v@i S L0 H#2 L1 e #70000                           | 2 | 2   (e cap-checked both — NOT absent)
#   f0 >v@i S L0 H#2 L1 d #70000                           | 2 | 2   (d cap-checked both — NOT absent)
#   f0 >v@i S L0 H#2 L1 ]#65536                            | 2 | 2   (array cap-checked both)
#   f0 >v@i S L1 H#65530 S L0 H#2 L2 .9 0                  | 2 | 2   (struct field cap-checked both)
#   f0 >v@i S L0 K #1 #2 #0 L1 #0                          | 2 | 2   (K div0 both)
#   f0 >v@i S L0 D#2 S [#1 #100000 S [#2 #70000 L1 g 0 #0  | 138 | 2 (H12: native SIGBUS; LLVM @dit_ptr)
#   f0 >v@i S L0 +? #2147483647 #1 L1 #0                   | 0 | 133 (H13: Option vs llvm.trap SIGTRAP)
#   f0 >v@i S L0 D#-5 S G0 #7 S p l 0 p g 0 #0             | 0, prints "1","7" (native D clamp, native only)
#   f0 >v@f R"/tmp/definitely_missing_12345.txt"           | 0, no output (file-op failure silent, native)

# Stage-0 LLVM emitter limitations (why llvm/ cases are p-free single-expression):
printf '%s\n' 'f0 >v@i p #1' | ./build/dit llvm >/dev/null        # rc=1 "dit: syntax error" (no p support)
printf '%s\n' 'f0 >v@i S L0 V#1 S ^0 #1 ^0 #2 p l 0' | ./build/dit llvm | grep -c dit_println  # 0: trailing "p l 0" silently dropped (skip_to_eol), rc=0

# H6: self-hosted ditc lacks the move checker
clang -O3 -x ir compiler/ditc.ll -o /tmp/ditc_portable
echo 'f0 i>i + M0 0' | /tmp/ditc_portable >/dev/null     # rc=0 (accepted — hole)
printf '%s\n' 'f0 >v P"hi"' | /tmp/ditc_portable >/dev/null  # rc=2 "ERROR: missing required effect @i"

# Native holes (compile + run; full outputs via tests/safety/run.sh)
# holes/scope_alias.dt        -> 77, 77    holes/handle_fabricate.dt  -> 99
# holes/struct_field_oob.dt   -> 99        holes/vec_stale_index.dt   -> 99, 10
# holes/enum_tag_confusion.dt -> 42

# Harness self-probes (fake compilers in /tmp, via DIT override; re-run 2026-12-25 against this 41-case revision; each suite rc=1):
# DIT=/tmp/fake-accept     sh tests/safety/run.sh   # 3 passed, 36 failed, 2 informational (the 2 check-only holes verify "accepted"; harness rc=101 failures distinguished from program exits)
# DIT=/tmp/fake-reject     sh tests/safety/run.sh   # 0 passed, 37 failed, 4 informational (holes FAIL as clean rejections; the 4 future cases are info only because the fake reproduced their exact expected condition)
# DIT=/tmp/fake-crash      sh tests/safety/run.sh   # 0 passed, 41 failed, 0 informational (rc=137; no false info)
# DIT=/tmp/fake-wrongerror sh tests/safety/run.sh   # 4 passed, 37 failed, 0 informational (future FAIL on wrong error JSON; the 4 "use after move" negatives pass because the fake emits exactly that error)
# DIT=/nonexistent         sh tests/safety/run.sh   # 0 passed, 41 failed, 0 skipped (missing-binary guard precedes every toolchain skip)
```

## Implementation order (suggested)

| Step | Content | Gate |
|---|---|---|
| 1 | Stage 2 handle types + region tagging + tamper-proof headers in `src/dit.s` checker | `tests/safety/holes/*` flip from accepted to rejected; `positive/` stay green |
| 2 | Port move + handle checks to `compiler/ditc.dt` (closes H6) | `stage1.ll == stage2.ll` fixed point preserved |
| 3 | Stage-0 LLVM backend parity: `^` cap check, `g` len check, V/D-new negative-cap check, checked-op Option materialization, uniform exit-2 trap channel (closes H8–H13; `[SEMANTICS]` §9 items 3–4, 8–9) | `tests/safety/llvm/*` divergence cases flip to consistent rc on both backends |
| 4 | Stage 3 `C`/`m` borrows + G1–G3 | `tests/safety/future/*` behave as annotated |
| 5 | Stage 4 `@s` unsafe boundary | safe subset = zero holes; doc update |
