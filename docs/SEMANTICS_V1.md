# Dit Language Semantics v1 (baseline: HEAD `1c6ea87`)

**Baseline and citation policy.** This document describes Dit as implemented at **HEAD `1c6ea87`** (`perf(vec): in-place tail-extend, cold grow split, and RAM benchmarks`), reviewed **2026-12-25 (UTC)**. Every `file:line` reference herein is a **baseline reference**, verifiable with `git show HEAD:<path> | sed -n '<line>p'`. At review time the working tree carried concurrent uncommitted changes (`src/dit.s` +272 lines including B/TCP and HTTP work; `tests/run_tests.sh` modified), so working-tree line numbers may differ and **nothing in this document claims to describe the moving working tree**. Sections 1-8 state observed baseline behavior with citations; section 9 states proposed target semantics, explicitly marked as proposals that invent no current guarantees.

**Backends covered** (baseline implementations; they disagree in places — those disagreements are documented, not hidden):

| Backend | Implementation | Baseline evidence |
|---|---|---|
| Stage-0 native ARM64 (`dit compile`) | `src/dit.s` `cmd_compile_exec` / `compile_emit_expr` | `src/dit.s:4086`, `src/dit.s:4373` |
| Stage-0 LLVM IR (`dit llvm`) | `src/dit.s` `cmd_llvm_exec` / `llvm_emit_expr` | `src/dit.s:2350`, `src/dit.s:2524` |
| Self-hosted (`compiler/ditc.dt` → LLVM IR) | 10 dense Dit lines: `f0` driver + runtime prelude (line 1), `f1` emitter (line 2), helpers `f2..f9` (lines 3-10) | `compiler/ditc.dt:1-2` |
| Tree-walking evaluator (`dit test`) | `src/dit.s` `cmd_test_exec` / `test_eval_expr` | `src/dit.s:6165`, `src/dit.s:6330` |
| Static checker (`dit check`) | `src/dit.s` `cmd_check_exec` / `check_expr` | `src/dit.s:1269`, `src/dit.s:1590` |

---

## 1. Evaluation Order and Prefix Grammar (baseline, observed)

**Grammar.** All expressions are prefix, no parentheses, single-token operators with fixed arity (`SPEC.md:18-44`). The checker is a recursive-descent prefix parser (`check_expr`, `src/dit.s:1590-2345`); each opcode consumes exactly its operand expressions in order. Function declarations are `f<id> <param_types>><ret_type>[@<eff>] <expr>` with id `0..63` (`SPEC.md:14`; enforced at `src/dit.s:1312-1313` on declarations and `src/dit.s:2225` on calls).

**Evaluation order is left-to-right, depth-first, in source order** in the backends verified line-by-line for this document:

- Binary ops, native codegen: lhs evaluated first and pushed, then rhs, then the op pops lhs into `w9` and rhs into `w10` (`src/dit.s:5475-5487`; emitted strings `cg_push` `src/dit.s:9392`, `cg_pop_bin` `src/dit.s:9393`).
- Binary ops, stage-0 LLVM emitter: lhs SSA values emitted before rhs (`src/dit.s:3590-3616`).
- Binary ops, evaluator: lhs evaluated, saved, then rhs (`src/dit.s:6398-6432`).
- Self-hosted emitter: follows the same recursive operand-then-operand structure (repeated `S L5 c1 0 #0 S L6 c1 0 #0 …` pattern, `compiler/ditc.dt:2`), but its dense single-line source was **not exhaustively line-verified** for this document; no stronger claim is made.
- Calls, native: arguments evaluated left-to-right, each pushed, then popped in reverse into `w0..w(arity-1)` (`src/dit.s:5354-5414`, `.Lcm_ca_push` at `src/dit.s:5373`); arity-2 fast path evaluates arg0, pushes, evaluates arg1 (`src/dit.s:5416-5435`; `cg_call_prep` `src/dit.s:9394`).
- `[ <idx> <val>`: index first, then value (`src/dit.s:4756-4779`). `:<f> <base> <val>`: base first, then value (`src/dit.s:4799-4837`).
- `S <e1> <e2>`: `e1` then `e2` (checker `src/dit.s:2113-2121`; native `src/dit.s:5219-5230`).
- `~ <c> <t> <e>`: condition, then exactly one arm (checker `src/dit.s:2164-2217`; evaluator `src/dit.s:6361-6378`).
- `W <cond> <body>`: condition re-evaluated before each iteration (`SPEC.md:31`; `examples/loop.dt`).
- No short-circuiting exists (there is no `&&`/`||`); both operands of every binary op are always evaluated.

**Sequence value.** `S e1 e2` yields the value of `e2`; the checker returns the second sub-expression's type (`src/dit.s:2113-2121`).

---

## 2. Integer, Overflow, and Division Behavior (baseline, observed)

All arithmetic is on signed 32-bit `i32` values in `w` registers / LLVM `i32`. Types `I`/`u`/`U` exist in the grammar (`SPEC.md:7`) but no baseline backend emits 64-bit or unsigned arithmetic for them; everything lowers to `i32`.

### 2.1 Unchecked `+ - * /`

| Backend | `+ - *` | `/` (division) | Baseline evidence |
|---|---|---|---|
| Native ARM64 | `add`/`sub`/`mul` — hardware wrap mod 2³² | `sdiv w0, w9, w10` — **ARM64 hardware: ÷0 yields 0, INT_MIN÷-1 yields INT_MIN, no trap** | `src/dit.s:9482-9485` |
| `dit test` evaluator | `add`/`sub`/`mul` — wrap | `sdiv` — same hardware behavior (÷0 → 0) | `src/dit.s:6433-6445` (sdiv at `src/dit.s:6443`) |
| Stage-0 `dit llvm` | plain `add`/`sub`/`mul i32` (defined wrap, no `nsw`) | plain `sdiv i32` with **no zero check — LLVM undefined behavior on ÷0 and on INT_MIN÷-1** | `src/dit.s:3743-3790` (`.Lle_div`→`ll_sdiv` `src/dit.s:9544`) |
| Self-hosted `ditc.dt` | plain `add`/`sub`/`mul i32` | plain `sdiv i32`, **no zero check — LLVM UB** | `compiler/ditc.dt:2` (emission dispatch on chars 43/45/42/47) |

So at baseline, unchecked `/` by zero **returns 0 on ARM64 native/evaluator but is undefined behavior in both LLVM backends** (and would raise SIGFPE on x86-64). This is the single largest portability hazard in the language at this baseline.

### 2.2 Checked `+? -? *? /?` (SPEC: `T, T -> ?T`, `SPEC.md:24`)

The four cases (arith overflow, ÷0, INT_MIN÷-1) behave differently per backend — the table separates them deliberately:

| Backend | `+? -? *?` on signed overflow | `/?` divisor = 0 | `/?` INT_MIN ÷ -1 | Baseline evidence |
|---|---|---|---|---|
| Native ARM64 | Returns **(value `w0`, is_some `w1`)**; `is_some=0` on overflow (`adds`+`cset w1,vc`; `smull`+sign-extend compare) | **none** (`w0=0, w1=0`) via `cbz w10 → .Lnone` | **none** via `mov w2,#0x80000000; cmp w9,w2; cmn w10,#1 → .Lnone` | `cg_op_cadd/csub/cmul` `src/dit.s:9490-9492`; `cg_op_cdiv1-7` `src/dit.s:9493-9500`; ABI confirmed by driver assertions in `tests/run_tests.sh` test #7 |
| `dit test` evaluator | **none** (`w1=0`) | **none** (`cbz w10 → .Lte_none`) | **none** (`INT_MIN`/ `-1` checks → `.Lte_none`) | `.Lte_chk` `src/dit.s:6461`, `.Lte_cadd` `src/dit.s:6473`, `.Lte_cdiv` `src/dit.s:6487-6497`; `examples/math.dt` `t1 0 2147483647 1 none`, `t6 4 10 0 none` |
| Stage-0 `dit llvm` | **Traps**: `llvm.sadd/ssub/smul.with.overflow.i32` + `br i1 flag → Ltrap` → `tail call void @llvm.trap(); unreachable` | **Traps**: `icmp eq rhs,0` → trap branch | **UB, not a trap**: only divisor zero is checked (`.Lle_cdiv` emits `icmp eq` + trap branch, then a plain `sdiv i32`); INT_MIN÷-1 is signed-overflow poison in LLVM IR | `.Lle_checked_op` `src/dit.s:3618`, `.Lle_cov_emit` `src/dit.s:3640-3700`, `.Lle_cdiv` `src/dit.s:3701-3742`; trap body `ll_trap_body` `src/dit.s:9526`; emitter `llvm_emit_trap_br` `src/dit.s:4008` |
| Self-hosted `ditc.dt` | **Traps**: calls `@dit_cadd/@dit_csub/@dit_cmul`, which `llvm.trap()` on the overflow flag | **Traps**: `@dit_cdiv` checks `%b == 0` → `llvm.trap()` | **UB, not a trap**: `@dit_cdiv` checks only `%z = icmp eq i32 %b, 0`, then executes `%v = sdiv i32 %a, %b` — no INT_MIN÷-1 check | runtime prelude `compiler/ditc.dt:1` (`@dit_cadd`…`@dit_cdiv` definitions); emission dispatch `compiler/ditc.dt:2` (`?` suffix, char 63) |

**Inconsistencies (baseline, observed):**
1. The checker types checked ops as `?T` Option (`mov w1,#'?'`, `src/dit.s:2312`), and native/evaluator implement Option, but both LLVM backends **trap on overflow/÷0 instead of producing `none`**, and leave **INT_MIN÷-1 as UB** in `/?`. The `?T` wrap is not represented in emitted LLVM IR at all (all values are `i32`).
2. `p <expr>` prints only `w0` and ignores the `is_some` flag, so `p +?#2147483647 #1` prints the wrapped value silently (native handler `src/dit.s:5201-5217`; `cg_call_pi` `src/dit.s:9452`; `cg_pi_helper` `src/dit.s:9453`).

### 2.3 Literals

`#<n>` parses an optional `-` then digits, accumulating `w0 = w0*10 + digit` in 32 bits with **no overflow check** — literals ≥ 2³¹ silently wrap mod 2³² (e.g. `#4294967296` → 0) (`parse_i32_dec`, `src/dit.s:8944-8967`).

### 2.4 `K <a> <b> <c>` — fused 64-bit mul-div

Computes `(i64(a) * i64(b)) / i64(c)` in 64 bits, truncated to `i32` with **no truncation overflow check**; `c == 0` → `exit(2)` (`cg_muldiv64` `src/dit.s:9435`; LLVM runtime `@dit_muldiv64` in `ll_header` `src/dit.s:9505` and the self-hosted prelude `compiler/ditc.dt:1`). Verified by `tests/run_tests.sh` tests #61, #70 (baseline test file).

### 2.5 Closed-form pattern optimization (native only)

`try_emit_closed_form` (`src/dit.s:6056-6160`) pattern-matches the exact body shape `~<0#1 1 c<self> -0#1 +10` (or cond `=0#0`) and emits an O(1) 64-bit Gauss sum: `cmp w19,#1; b.lt end; sxtw x2,w19; add x3,x2,#1; mul x2,x2,x3; lsr x2,x2,#1; add w20,w20,w2` (`cg_gauss_1/2/3`, `src/dit.s:9420-9422`). Equivalence with the recursive definition **relies on wrap-mod-2³² semantics of unchecked `+`** (the closed form sums in 64-bit and truncates once). For the `~=0#0` variant with negative `n`, the original recursion never terminates while the closed form returns `acc` immediately — a baseline behavioral divergence on out-of-domain input.

---

## 3. Function Calls and Arity (baseline, observed)

- **IDs**: `f0..f63`, multi-digit (`SPEC.md:14`; `src/dit.s:1312-1313`). Duplicate id → `duplicate function id` error (`src/dit.s:1315-1320`; string `e_dup` `src/dit.s:9310`).
- **Arity table**: `scan_fn_arities` (`src/dit.s:1206`) initializes `fn_arity[0..63] = 2` as a default (`.Lsfa_init` `src/dit.s:1217-1225`), then counts type characters before `>` per `f` line; table `fn_arity` `src/dit.s:9611`.
- **Checker**: `c<id>` requires id ≤ 63 (`src/dit.s:2225`), then checks exactly `fn_arity[id]` argument expressions and returns the `*` wildcard type (handler `src/dit.s:2218-2242`). It does **not** check `fn_exists[id]` — calling an undefined function passes `dit check` and fails later at assembly/link time (`bl _dit_f<id>`, `cg_bl_f` `src/dit.s:9357` / `cg_call_prep` `src/dit.s:9394`; LLVM `call i32 @dit_f<id>`).
- **Declared params**: the checker accepts up to **10** parameter types (`cmp x25, #10`, `src/dit.s:1351`) although SPEC says arity `0..4` (`SPEC.md:14`).
- **Native backend**: prologue loads only `w0..w3` into slots `w19..w22` (`cg_fn_pro` `src/dit.s:9354`); the general call path supports arity 0,1,3,4 by popping into `w0..w3` (`src/dit.s:5354-5414`). Declared arity > 4 reads uninitialized registers.
- **Stage-0 LLVM backend**: every function is emitted with the hardcoded signature `define i32 @dit_f<id>(i32 %p0, i32 %p1)` and only `%p0`/`%p1` are stored to slots (`ll_fn_2` `src/dit.s:9536`; `ll_allocas` `src/dit.s:9569`); all functions return `i32` (`ll_ret` `src/dit.s:9537`). Declared arity and return types are ignored.
- **Self-hosted `ditc.dt`**: emits the same two-parameter header `define i32 @dit_f<id>(i32 %p0, i32 %p1)` (`compiler/ditc.dt:2`, `P"(i32 %p0, i32 %p1) {\nentry:\n"`).
- **Evaluator**: `dit test` always evaluates exactly two arguments and supports only slots `0`/`1` (handler `src/dit.s:6379-6397`; slot regs `w27`/`w28` at `src/dit.s:6328-6329`).
- **TCO**: native backend guarantees tail-call optimization **only for arity-2 self-calls in tail position** (`is_tail && target == cur_fn` → `mov w20,w0; ldr w19,[sp],#16; b .Ltc_f<id>`, `src/dit.s:5436-5449`; `cg_tco_jump` `src/dit.s:9396`). Mutual recursion, arity ≠ 2 self-calls, and non-tail calls consume stack with no depth bound.
- **Imports**: `u <path.dt> [+<offset>]` splices imported `f` lines, recursively, deduplicated, with optional id shift (`SPEC.md:13`; `resolve_imports` `src/dit.s:433`; baseline `tests/run_tests.sh` tests #11, #22, #24, #33).

---

## 4. Effects (baseline, observed)

Declared as `@<eff>` after the return type; omission means pure (`SPEC.md:8`). The checker zeroes per-function flags `err_has_io/fs/time/net` (`src/dit.s:1380-1391`) and sets them from the annotation (`.Lck_eff_loop` `src/dit.s:1398-1442`); `check_expr` enforces them at each effectful opcode (flag-load sites):

| Op | Required effect | Baseline evidence (flag load) |
|---|---|---|
| `P"…"` | `@i` | `src/dit.s:1653` |
| `p` | `@i` | `src/dit.s:2105` |
| `I` | `@i` | `src/dit.s:1740` |
| `q` | `@i` | `src/dit.s:1752` |
| `w` | `@i` | `src/dit.s:1764` |
| `A` | `@i` | `src/dit.s:1791` |
| `R"…"`, `O"…" "…"` | `@f` | `src/dit.s:1681`, `src/dit.s:1728` |
| `T` | `@t` | `src/dit.s:2086` |
| `N`, `Z <port>` | `@n` | `src/dit.s:2053`, `src/dit.s:2074` |
| `a` (argc) | **none enforced** | handler `src/dit.s:1779-1786` (comment `src/dit.s:1780`; no flag check; SPEC also leaves `a` untagged, `SPEC.md:39`) |

- Violation → error `missing required effect @i/@f/@t/@n` (strings `src/dit.s:9313-9316`); baseline `tests/run_tests.sh` tests #12, #15-#19, #26, #39, #46.
- `@m` is accepted and ignored (no flag set) — reserved (`cmp w0,#'m'; b.eq .Lck_eff_ok`, `src/dit.s:1416-1417`; `SPEC.md:8`).
- Unknown effect character → `invalid effect code` (`b .Lck_err_eff`, `src/dit.s:1418`; string `src/dit.s:9312`).
- **Enforcement gap**: `err_has_*` is read only by `cmd_check_exec`/`check_expr` (`src/dit.s:1380-2106`). `dit compile` and `dit llvm` never consult them — effect violations are caught only by `dit check` (the intended pipeline `tools/dit-run.sh` runs `check` first) or by the self-hosted compiler.
- **Self-hosted `ditc.dt`** enforces effects during emission using bitmask `@i=1, @f=2, @t=4, @n=8` held in slot 7 field 0; on violation it prints `ERROR: missing required effect @<x>` to **stdout** and executes `H#-1`, which calls `@dit_alloc(-1)` → `exit(2)` (emitter + effect checks `compiler/ditc.dt:2`; `@dit_alloc` runtime in prelude `compiler/ditc.dt:1`). Verified by baseline `tests/run_tests.sh` tests #52 and #74 (exit code 2).

---

## 5. Slots and Move Checks (baseline, observed)

Slot rules are **not** a uniform "0..7" rule; the checker and the native codegen apply different gates:

- **Slot reads (checker)**: digits `0..9` parse; a read is accepted iff `slot < nparams` (`cmp w0, w25; b.hs .Lce_slot_oob`, `src/dit.s:1602-1614`), where `nparams` starts at the declared parameter count (`mov x25,#0` then param loop, `src/dit.s:1324-1351`) and grows to `slot+1` whenever `L` assigns a slot at or above it (`cmp x3,x25; add x25,x3,#1`, `src/dit.s:2142-2144`). Reads are thus gated on nparams/initialization state, **not** on a fixed 0..7 range: after `L3 …` in a 0-param function, slots 0-2 become readable although never assigned — their type bytes in `cur_ptypes` (BSS `.space 16`, `src/dit.s:9609`; **not reset per function** — only `slot_moved` is reset, `src/dit.s:1324-1331`) may be stale or zero.
- **`L` targets (checker)**: capped at 7 (`cmp w0, #7; b.hi .Lce_slot_oob`, `src/dit.s:2130-2131`; full handler `src/dit.s:2122-2149`). `L` records the value's type in `cur_ptypes[slot]` (`src/dit.s:2137`) and **restores ownership** by clearing `slot_moved[slot]` (`src/dit.s:2141`).
- **`M` targets (checker)**: gated on `nparams` like reads (`cmp w0, w25`, `src/dit.s:2037-2038`), not capped at 7; `M` marks `slot_moved[slot] = 1` and yields the slot's type (handler `src/dit.s:2029-2048`). Any later read of a moved slot → `use after move` (`.Lce_use_after_move` `src/dit.s:1615-1619`; string `src/dit.s:9317`).
- **Native codegen gates differ**: slot reads accept only digits `0..7` (comment `src/dit.s:4384`, `cmp w0,#7` `src/dit.s:4386`) and native `M` targets are capped at `0..7` (`cmp w0,#7`, `src/dit.s:5149-5150`; handler `src/dit.s:5142-5156`, zero runtime cost — just the slot load via `cg_slot_tbl` `src/dit.s:9377`). Because the checker allows up to 10 declared params (`src/dit.s:1351`), checker and native codegen **can disagree for slots 8-9** (e.g. `M8` passes check when nparams > 8 but native codegen rejects it via `.Lcm_err`).
- **Flow sensitivity across `~`**: the checker saves pre-branch `slot_moved` as one 64-bit word, checks the then-arm, restores pre-branch state for the else-arm, then merges with bitwise OR — a slot moved in *either* arm is moved after the `if` (handler `src/dit.s:2164-2217`, merge `orr` at `src/dit.s:2200`). Verified by baseline `tests/run_tests.sh` tests #29 and #58 (disjoint branch moves allowed; use after merge rejected; `L` re-assignment restores ownership).
- **Reset**: `slot_moved[0..9]` is zeroed per function (`src/dit.s:1324-1331`; table `src/dit.s:9627`).
- The evaluator (`dit test`) does not implement `M`/`L`/`S`/`W` at all — its expression subset is slots `0/1`, `#` literals, `~`, 2-arg `c`, and binary ops (`src/dit.s:6330-6505`).

---

## 6. Arena / Heap Bounds and Traps (baseline, observed)

### 6.1 Native ARM64 runtime (emitted by `dit compile`)

All in `cg_mem_helper` (`src/dit.s:9447`) unless noted:

- **Trap**: `_dit_oob` = `mov x0,#2; mov x16,#1; svc #0x80` — **exit code 2**.
- **Heap growth paths** (`_dit_ensure`): `need > 0x40000000` (2³⁰ = 1,073,741,824 i32 slots = 4 GiB) → `_dit_oob`. Capacity doubles from 65,536 slots (256 KB). The **actual syscall-failure paths are narrower than "any failure traps"**:
  - First allocation attempts a 512 MB `PROT_NONE` reservation via `mmap` (syscall 197, `0x20000000` bytes); **if that reservation fails (carry set or return `-1`), execution falls back to `.Lde_alloc`** — a plain RW `mmap` of the needed size — rather than trapping (`b.cs .Lde_alloc` / `b.eq .Lde_alloc`).
  - In-reservation growth commits with `mprotect` (syscall 74, RW); **mprotect failure (carry set or non-zero return) → `_dit_oob`** (`b.cs _dit_oob` / `cbnz x0, _dit_oob`).
  - The `.Lde_alloc` fallback `mmap` failure → `_dit_oob` (`b.cs` / `b.eq _dit_oob`); after copying old data, the fallback **`munmap` of the old region (syscall 73) is issued with no result check** — its `svc #0x80` is immediately followed by `.Lde_store`.
- **`H <count>`** → `_dit_alloc_n`: negative count (`tbnz w0,#31`) → `_dit_oob`; else bump-allocates and returns the base index (emission handler `src/dit.s:4872-4888`; `cg_alloc` `src/dit.s:9432`). Verified: `H#-5` → exit 2 (test #69); `H#200000` (800 KB) works (tests #53, #67).
- **`k <expr>`** (RAII scope): saves `dit_hp`, evaluates, restores `dit_hp` (handler `src/dit.s:4890-4910`; `cg_scope_save/rest` `src/dit.s:9433-9434`; test #60).
- **Array `[`/`]`**: index compared unsigned against `dit_mem_cap`, `b.hs _dit_oob` (`cg_aset`/`cg_aget` `src/dit.s:9429-9430`; handlers `src/dit.s:4756-4798`). 32-bit indices zero-extend, so negative indices become huge and are caught. OOB → exit 2 (test #20).
- **Struct `:<f>`/`.<f>`**: lowers to `base + field` (field digit `0..9`) then the same array check (handlers `src/dit.s:4799-4870`; `cg_add_off` `src/dit.s:9431`).
- **Fixed Vec `V/^/l`**: `_dit_vnew_n` traps on negative cap (`tbnz w0,#31`), layout `[base]=cap, [base+1]=len, data at base+2`; `^` traps when `len >= cap` (`cg_vpush` `src/dit.s:9437`) → exit 2 (test #37).
- **Dynamic Vec `D/G/g`**: `_dit_dnew_n` layout `[base]=cap, [base+1]=len, [base+2]=data_ptr`; **cap is clamped to ≥ 1 via `csinc` — negative/zero cap silently becomes 1, no trap** (inconsistent with `H`/`V`). `_dit_dgrow` doubles capacity (min 1), tail-extends in place when `ptr+cap == dit_hp`, else allocates and copies. **`g` differs per backend**:
  - *Native* `cg_dget` (`src/dit.s:9445`): checks the header is in cap (`dvec+3`) and `idx < len`, but the final data load `ldr w0,[x10,x15,lsl#2]` at `ptr+idx` is a **raw load with no cap re-check** — it relies on the `len ≤ cap` invariant.
  - *Stage-0 LLVM* `g` (handler `src/dit.s:3347-3393`): performs **no `idx < len` check at all**; every load, including the final data load, goes through `llvm_emit_mem_load` → `@dit_ptr` (helper `src/dit.s:3926`; `ll_gep` `src/dit.s:9530`), so the address is cap-checked (exit 2 if ≥ cap) but an out-of-len, in-cap read returns stale arena data instead of trapping.
  - *Self-hosted*: memory helpers `f7`/`f8` (`compiler/ditc.dt:8-9`) emit `call ptr @dit_ptr(...)` for loads/stores, so accesses are cap-checked via `@dit_ptr`; whether its `g` emission performs the native-style `idx < len` check was **not fully verified** by static inspection of the dense single-line source (`compiler/ditc.dt:2`).
- **Enum `E/e/d`**: `_dit_enew_n` allocates 2 slots `[base]=tag, [base+1]=payload` (handler `src/dit.s:5081-5105`; `cg_enew` `src/dit.s:9446`). **`e`/`d` are capacity-checked in every backend** — native `e` emits `cg_aget` (cap-checked load, `src/dit.s:9430`; handler `src/dit.s:5106-5122`) and native `d` emits `cg_vlen` (cap-checked `[val+1]` load, `src/dit.s:9438`; handler `src/dit.s:5124-5140`); stage-0 LLVM `e`/`d` go through `llvm_emit_mem_load` → `@dit_ptr` (handlers `src/dit.s:3264-3280`); self-hosted `e`/`d` go through `f7` → `@dit_ptr` (`compiler/ditc.dt:8`). **The actual gap is tag/object validation, not capacity checks**: `e`/`d` accept any `i32` and nothing verifies the index denotes an object constructed by `E` — any in-bounds arena slot (e.g. a Vec header) can be read as a tag/payload (type confusion), while out-of-cap indices trap exit 2 as usual.
- **Integrity gap (baseline)**: arena headers live inside `dit_mem` and are writable via `[`/`]`, so a program can overwrite a Vec's `len`/`cap`/`data_ptr`; combined with the native `g` raw final load (above), this can defeat the intended bounds behavior. Memory safety at baseline depends on program discipline, not enforcement.

### 6.2 LLVM runtimes (stage-0 `dit llvm` and self-hosted `ditc.dt`)

`ll_header` (`src/dit.s:9505`) and the self-hosted prelude (`compiler/ditc.dt:1`) emit a similar runtime with the same `exit(2)` trap channel: `@dit_ensure` (negative or > 2³⁰ → `exit(2)`; `calloc`/`realloc` doubling from 65,536, clamped at 2³⁰ = 1,073,741,824; null result → `exit(2)`), `@dit_ptr` (unsigned `idx >= cap` → `exit(2)`), `@dit_alloc` (negative → `exit(2)`; `hp+n > 2³⁰` → `exit(2)`), `@dit_muldiv64` (`c==0` → `exit(2)`). No virtual-reservation fast path — plain `calloc`/`realloc`. Verified by baseline tests #71, #72, #73.

### 6.3 Documentation drift (baseline)

`SPEC.md:33` still says "64 KB `dit_mem`"; the heap has been dynamic since commits `33aa294`/`e011c37`, and even the initial capacity is 65,536 i32 slots = 256 KB (baseline tests #53, #67, #68) — the SPEC figure is stale on both counts.

---

## 7. Error Channels (baseline, observed)

| Channel | Destination | Exit code | Baseline evidence |
|---|---|---|---|
| `dit check` OK | stdout: `ok: N functions checked` or `{"ok":true,"functions":N,"errors":[]}` | 0 | `.Lck_ok` `src/dit.s:1473-1495`; strings `src/dit.s:9298-9301`; dispatch `.Ldo_check` `src/dit.s:231-246` |
| `dit check` error | stdout: `error[f<id>:L<line>]: <msg>` or `{"ok":false,"error":"<msg>","fn":<id>,"line":<ln>}` | 1 | `.Lck_emit_err` `src/dit.s:1519-1574`, `.Lck_ret_err` `src/dit.s:1575`; strings `src/dit.s:9302-9308` |
| Checker messages | — | — | `duplicate function id`, `invalid type code`, `invalid effect code`, `missing required effect @i/@f/@t/@n`, `use after move`, `slot index out of bounds`, `operand type mismatch`, `return type mismatch`, `syntax error` (`src/dit.s:9310-9321`) |
| `dit compile` / `dit llvm` failure | stderr: `dit: syntax error` | 1 | `.Lerr_syntax` `src/dit.s:744-752` (message `msg_err_syntax` `src/dit.s:9594`) |
| Input file unreadable | stderr: `dit: cannot open file` | 1 | `.Lerr_open` `src/dit.s:735-743` (message `msg_err_open` `src/dit.s:9591`) |
| CLI usage, `dit help` | **stdout**: usage text | 0 | `.Lusage_ok` `src/dit.s:139-147` |
| CLI usage, unknown/missing command | **stderr**: usage text | 1 | `.Lusage` `src/dit.s:148-156` |
| `dit test` | stdout: `PASS t<n>` / `FAIL t<n>` + `passed: X, failed: Y` | 1 if any failed, else 0 | `src/dit.s:6300-6327` |
| Compiled-binary bounds/alloc trap (native) | none (silent) | **2** | `_dit_oob` `src/dit.s:9447` |
| Compiled-binary bounds/alloc trap (LLVM runtimes) | none (silent) | **2** | `exit(2)` in `src/dit.s:9505`, `compiler/ditc.dt:1` |
| Checked-arith overflow / ÷0 in stage-0 LLVM / ditc output | none (silent `llvm.trap()` → SIGILL) | signal (not 2) | `ll_trap_body` `src/dit.s:9526`; `compiler/ditc.dt:1` (`@dit_cadd`…`@dit_cdiv`) |
| Self-hosted `ditc` effect error | **stdout**: `ERROR: missing required effect @<x>` | **2** (via `H#-1` → `@dit_alloc(-1)`) | emitter `compiler/ditc.dt:2`; runtime `compiler/ditc.dt:1`; baseline tests #52, #74 |
| Undefined callee | none at check time; assembler/linker error later | build-tool dependent | `src/dit.s:2218-2242` (no `fn_exists` check) |

There is currently **no error channel** for: literal overflow (silent wrap), unchecked ÷0 on native (silent 0), arity > 4 (silent garbage), and effect violations under `dit compile`/`dit llvm` (silent).

---

## 8. Current Undefined / Unspecified Behavior (baseline, explicit)

1. **Unchecked `/` by zero**: returns 0 on ARM64 native and in the evaluator (hardware `sdiv`, `src/dit.s:9485`, `src/dit.s:6443`); undefined behavior in stage-0 LLVM and self-hosted output (plain `sdiv i32`, `src/dit.s:9544`, `compiler/ditc.dt:2`); would raise SIGFPE on x86-64.
2. **Unchecked `INT_MIN / -1`**: returns INT_MIN on ARM64 hardware; poison/UB in both LLVM backends.
3. **Checked-op result semantics disagree across backends** (§2.2): Option pair (native/evaluator) vs `llvm.trap()` on overflow and ÷0 (both LLVM backends). Additionally, **checked `/?` with INT_MIN÷-1 returns `none` on native/evaluator but is signed-overflow UB (not a trap) in both LLVM paths**, which check only divisor zero before executing `sdiv i32` (`.Lle_cdiv` `src/dit.s:3701-3742`; `@dit_cdiv` `compiler/ditc.dt:1`). The `?T` type is not materialized in LLVM IR.
4. **`p` of a checked op** ignores `is_some` and prints the wrapped value (`src/dit.s:5201-5217`).
5. **Literal overflow** ≥ 2³¹ wraps silently at parse time (`src/dit.s:8944-8967`).
6. **Undefined callee** passes `dit check` (wildcard type) and fails only at link (`src/dit.s:2218-2242`).
7. **Arity**: checker accepts 10 declared params (`src/dit.s:1351`); native loads only `w0..w3` (`src/dit.s:9354`); stage-0 LLVM and ditc hardcode 2 params (`src/dit.s:9536`, `compiler/ditc.dt:2`); `fn_arity` defaults to 2 for anything unscanned (`src/dit.s:1217-1225`). SPEC promises `0..4` (`SPEC.md:14`).
8. **Slot gates disagree between checker and native codegen** (§5): checker reads/M-targets are gated on `nparams` (digits 0..9), `L` targets capped at 7, while native codegen caps slot reads and `M` targets at 0..7; slots below nparams but never assigned are readable with possibly stale type bytes (`cur_ptypes` not reset per function, `src/dit.s:9609`).
9. **`D` with negative/zero cap** silently clamps to 1 (`csinc` in `_dit_dnew_n`, `src/dit.s:9447`) while `H`/`V` trap on negative.
10. **Vec header tampering + per-backend `g` differences** (§6.1): `[`/`]` can overwrite `len`/`cap`/`data_ptr`; native `g`'s final data load is a raw load with no cap re-check (`cg_dget` `src/dit.s:9445`), while stage-0 LLVM `g` performs no `idx < len` check but cap-checks every address via `@dit_ptr` (`src/dit.s:3347-3393`).
11. **`e`/`d` tag/object validation absent** (§6.1): capacity-checked in all backends, but any in-bounds index is accepted as an enum handle — type confusion is possible; this is a validation gap, not an absence of capacity checks.
12. **`dit test` evaluator subset**: no `L`/`S`/`W`/`M`/`H`/memory ops; slots `0/1` and 2-arg calls only (`src/dit.s:6330-6505`).
13. **Stack depth**: expression evaluation pushes operands on the machine stack with no bound (`cg_push` `src/dit.s:9392`); deep expressions or non-TCO recursion overflow the stack with a hardware fault, not exit 2. TCO covers only arity-2 self tail calls (`src/dit.s:5436-5449`).
14. **Closed-form `~=0#0` variant** diverges from the recursive definition for negative `n` (non-termination vs immediate return) — §2.5.
15. **Effects unenforced** by `dit compile` / `dit llvm` (§4).
16. **Unchecked `+ - *` overflow** wraps mod 2³² on ARM64 hardware and in LLVM IR without `nsw` — defined on today's baseline backends, but the closed-form optimization (§2.5) is only equivalent *because* of this wrap behavior; any future change to trapping unchecked arithmetic silently invalidates that optimization.
17. **`a` (argc)** reads process state with no effect tag (`src/dit.s:1779-1786`).

---

## 9. Proposed Target Semantics (for C-level portability and later Rust-level safety)

These are **proposals**, not baseline guarantees. They are chosen to be implementable in C (no ARM64-specific behavior), to keep the existing test suite meaningful, and to leave a path to Rust-level safety (no UB, no data races, enforced bounds).

1. **Evaluation order**: specify left-to-right, depth-first prefix order (matches the verified backends — §1). No change.
2. **Unchecked `+ - *`**: define as **wrapping mod 2³²** (two's complement), matching hardware and LLVM-without-`nsw` at baseline. Rationale: the closed-form optimization and existing benchmarks depend on it; document it as intentional, not accidental.
3. **Unchecked `/`**: define as **trapping** on division by zero and on `INT_MIN / -1`, with the uniform trap channel (exit 2). Remove reliance on ARM64 `sdiv`-returns-0; emit an explicit zero/sign check in every backend (stage-0 LLVM already has the trap-block machinery, `src/dit.s:4008`).
4. **Checked `+? -? *? /?`**: define uniformly as **`Option<i32>`** (some(value) / none) on overflow, ÷0, **and** INT_MIN÷-1 — matching the checker's `?T` typing, the native ABI `(w0=value, w1=is_some)`, and the evaluator. Both LLVM backends must materialize the Option (e.g. as an `{ i32, i1 }` or flattened pair) instead of trapping, and must add the missing INT_MIN÷-1 check to `/?`. Define `p` on a `?T` as a compile-time type error (printing requires unwrapping) rather than silently printing `w0`.
5. **Literals**: range-check at parse; `#n` outside `[-2³¹, 2³¹-1]` is a compile error (`syntax error` channel), never a silent wrap.
6. **Calls**: `dit check` must reject unknown callees (`fn_exists`) and enforce arity `0..4` everywhere; reject declared arity > 4 at check time (10 are accepted at baseline). All backends must emit true signatures (stage-0 LLVM/ditc hardcode two `i32` params at baseline). Specify TCO precisely: guarantee it for **all** self tail calls of any arity, or document the baseline arity-2-only limit as the spec.
7. **Effects**: enforce in **every** backend (`compile`/`llvm` must run the checker or an equivalent pass); define `@m` or remove it; decide whether `a` requires `@i` (recommended: yes, it reads process state).
8. **Slots**: unify the gates — specify one rule for reads, `L` targets, and `M` targets across checker and all codegens (baseline disagrees, §5); reset per-function slot type state (`cur_ptypes`) alongside `slot_moved`.
9. **Memory model**: specify `dit_mem` as a growable bump arena with a hard cap of 2³⁰ i32 slots (4 GiB); **every** access bounds-checked against the cap with a uniform trap = exit 2; give `g` one specified semantics (baseline native and LLVM differ, §6.1); add tag/object validation for `e`/`d` (baseline accepts any in-bounds index); make Vec/enum headers tamper-proof (separate header space, capability-style handles, or re-validation of `ptr + idx < cap` on every access) so `[`/`]` cannot forge them; make `D` trap on negative cap like `H`/`V` (remove the silent `csinc` clamp); check the fallback `munmap` result in `_dit_ensure`.
10. **Error channels**: standardize — exit 0 success, exit 1 compile/check error (diagnostics on **stderr**, JSON schema frozen), exit 2 runtime trap; self-hosted `ditc` must move its `ERROR:` messages to stderr and keep exit 2. Give silent killers (literal overflow, unknown callee, arity > 4, effect violations under `compile`) a defined channel.
11. **Move semantics**: keep the compile-time flow-sensitive check with union-merge across `~` arms and ownership restore on `L` (baseline behavior, §5) — specify it as the language rule.
12. **Stack**: define a maximum expression depth and call depth, or a checked stack limit, so runaway recursion/depth fails via the trap channel instead of a hardware fault.
13. **Optimizations**: require that pattern-matched optimizations (closed-form Gauss, fused peepholes `src/dit.s:5619-6160`) preserve the defined behavior for **all** inputs; fix or exclude the `~=0#0` negative-`n` divergence (§2.5).
14. **Portability**: no backend may rely on hardware division behavior, register side effects, or LLVM poison; the same `.dt` program must produce the same observable result (stdout, exit code) on native ARM64, LLVM/Clang, and future C/Rust backends.

---

## 10. Current (baseline) vs Target Summary

| # | Aspect | Baseline (observed, HEAD 1c6ea87) | Target (proposed) |
|---|---|---|---|
| 1 | Eval order | Left-to-right depth-first in native/LLVM/evaluator; ditc same structure, not exhaustively line-verified (§1) | Same — specify it |
| 2 | Unchecked `+ - *` | Wrap mod 2³² (hardware / LLVM no-`nsw`) | Wrapping, documented as intentional |
| 3 | Unchecked `/` ÷0 | 0 on ARM64 native/eval; **UB** in LLVM backends (§2.1) | Trap, exit 2, uniformly |
| 4 | Unchecked `INT_MIN/-1` | INT_MIN on ARM64; **UB** in LLVM backends | Trap, exit 2 |
| 5 | Checked `+? -? *?` | Option pair (native/eval) vs `llvm.trap()` (LLVM backends) (§2.2) | `Option<i32>` everywhere; LLVM backends materialize it |
| 6 | Checked `/?` ÷0 | none (native/eval) vs `llvm.trap()` (LLVM backends) | `Option<i32>` none, uniformly |
| 7 | Checked `/?` INT_MIN÷-1 | none (native/eval) vs **UB, not a trap** (LLVM backends check only ÷0) (§2.2) | `Option<i32>` none, uniformly; add the missing check |
| 8 | `p` of `?T` | Prints wrapped `w0`, ignores `is_some` | Compile-time type error |
| 9 | Literal range | Silent wrap ≥ 2³¹ (`src/dit.s:8944`) | Compile error |
| 10 | Unknown callee | Passes check, link-time failure | Check-time error |
| 11 | Arity | Checker allows 10; native loads 4; LLVM hardcodes 2; default 2 (§3) | Enforced `0..4`, true signatures in all backends |
| 12 | Slot gates | Checker: reads/M on nparams, `L` ≤ 7; native: reads/M ≤ 7; `cur_ptypes` not reset (§5) | One unified rule; per-function state reset |
| 13 | TCO | Arity-2 self tail calls only | All self tail calls, or documented limit |
| 14 | Effects | Enforced by `check` and `ditc` only; `@m` no-op; `a` untagged (§4) | Enforced in every backend; `@m` defined or removed; `a` tagged |
| 15 | Move check | Flow-sensitive, OR-merge, `L` restores (§5) | Same — specify as language rule |
| 16 | Heap cap | 2³⁰ slots native & LLVM; reservation-mmap failure falls back, fallback `munmap` unchecked (§6.1) | Same cap, specified; all syscall results checked |
| 17 | `e`/`d` bounds | Capacity-checked in all backends; **no tag/object validation** (§6.1) | Capacity checks + handle/tag validation |
| 18 | `g` bounds | Native: `idx<len` checked, final load not cap-re-checked; LLVM: no `idx<len` check, all addresses cap-checked via `@dit_ptr` (§6.1) | One specified semantics; every access cap-checked |
| 19 | `D` negative cap | Silently clamps to 1 | Trap like `H`/`V` |
| 20 | Trap channel | exit 2 (bounds/alloc) vs SIGILL (checked arith in LLVM backends) vs silent 0 (native ÷0) vs UB (LLVM `/?` INT_MIN÷-1) | Uniform exit 2 for all runtime traps |
| 21 | Diagnostics | check → stdout; compile errors → stderr; ditc errors → stdout; `.Lusage_ok` stdout/0 vs `.Lusage` stderr/1 (§7) | All diagnostics → stderr; frozen JSON schema |
| 22 | Stack depth | Unbounded; hardware fault on overflow | Defined limit or checked stack |
| 23 | Closed-form opt | Equivalent only under wrap semantics; `~=0#0` diverges for negative `n` (§2.5) | Must preserve defined behavior for all inputs |
| 24 | `dit test` evaluator | Subset: slots 0/1, 2-arg calls, no memory ops (§5) | Full expression coverage or documented subset |
| 25 | Cross-backend consistency | Native / LLVM / ditc / evaluator disagree (§2, §3, §5, §6) | Same observable result on every backend |

---

## 11. Evidence Index (all baseline references, HEAD `1c6ea87`; verify with `git show HEAD:<path>`)

- Grammar & types: `SPEC.md:7-8`, `SPEC.md:13-15`, `SPEC.md:18-44`
- Checker: `src/dit.s:1269-1587` (`cmd_check_exec`; id/dup `1312-1320`, nparams init + `slot_moved` reset `1324-1331`, param cap `1351`, effects `1380-1442`, OK `1473`, errors `1519-1575`), `src/dit.s:1590-2345` (`check_expr`; slot read `1602-1614`, use-after-move `1615-1619`, effect flag loads `1653/1681/1728/1740/1752/1764/1791/2053/2074/2086/2105`, argc `1779-1786`, `M` `2029-2048`, `S` `2113-2121`, `L` `2122-2149`, `W` `2150-2163`, `~` `2164-2217`, call `2218-2242`, binop `2243-2345`, checked wrap `2312`), arity scan `src/dit.s:1206-1265`
- Native codegen: `src/dit.s:4086-4371` (`cmd_compile_exec`), `src/dit.s:4373-5618` (`compile_emit_expr`; slot read `4384-4387`, `[` `4756`, `H` `4872`, `k` `4890`, `K` `4911`, `E` `5081`, `e` `5106-5122`, `d` `5124-5140`, `M` `5142-5156`, `p` `5201-5217`, `S` `5219-5230`, `L` `5231`, `W` `5256`, `~` `5305`, call `5354-5449`, binop `5453-5618` with lhs/rhs eval `5475-5487`), peepholes/closed-form `src/dit.s:5619-6160`
- Native runtime strings: ops `src/dit.s:9482-9486` (unchecked), `9490-9492` (checked add/sub/mul), `9493-9500` (checked div `cg_op_cdiv1-7`), array/vec `src/dit.s:9429-9438`, dynamic vec `9441-9445`, enum `9446`, heap runtime `src/dit.s:9447` (`_dit_oob`, `_dit_ensure` with reservation-fallback and unchecked `munmap`, `_dit_alloc_n`, `_dit_vnew_n`, `_dit_dnew_n`, `_dit_enew_n`, `_dit_dgrow`), print helper `src/dit.s:9452-9453`, mul-div `src/dit.s:9435`, Gauss `src/dit.s:9420-9422`, prologue `src/dit.s:9354`, call/TCO `src/dit.s:9357`, `9392-9396`
- LLVM backend: `src/dit.s:2350-2480` (`cmd_llvm_exec`), `src/dit.s:2524-4081` (`llvm_emit_expr`; `e`/`d`/`l` `3264-3280`, `g` `3347-3393`, checked ops `3618-3742`, unchecked binop `3743+`), `llvm_emit_mem_load` `src/dit.s:3926` (emits `@dit_ptr` call via `ll_gep` `src/dit.s:9530`), trap emission `llvm_emit_trap_br` `src/dit.s:4008`, runtime header `ll_header` `src/dit.s:9505`, signature strings `src/dit.s:9535-9537`, `9569`, trap body `ll_trap_body` `src/dit.s:9526`
- Evaluator: `src/dit.s:6165-6327` (`cmd_test_exec`), `src/dit.s:6330-6505` (`test_eval_expr`; `~` `6361-6378`, call `6379-6397`, binop `6398+`, unchecked `6433-6445`, checked `.Lte_chk` `6461`, `.Lte_cdiv` `6487-6497`)
- Self-hosted: `compiler/ditc.dt:1` (`f0` driver + runtime prelude incl. `@dit_ensure`/`@dit_ptr`/`@dit_alloc`, `@dit_cadd`…`@dit_cdiv` with zero-only ÷ check, `@dit_muldiv64`), `compiler/ditc.dt:2` (`f1` emitter + effect checks `ERROR: missing required effect @i/@f/@t/@n` + `H#-1` exit path), `compiler/ditc.dt:3-10` (helpers `f2..f9`; memory helpers `f7`/`f8` at lines 8-9 emit `@dit_ptr`-based accesses)
- Error strings & tables: `src/dit.s:9298-9321`, `src/dit.s:9610-9627` (`fn_exists` `9610`, `fn_arity` `9611`, `fn_body_ptr` `9612`, `err_has_io` `9614`, `slot_moved` `9627`, `cur_ptypes` `9609`)
- Literal parser: `src/dit.s:8944-8967`
- CLI exit paths: `.Lusage_ok` `src/dit.s:139-147` (stdout, 0), `.Lusage` `src/dit.s:148-156` (stderr, 1), `.Ldo_check` `src/dit.s:231-246`, `.Lerr_open` `src/dit.s:735-743`, `.Lerr_syntax` `src/dit.s:744-752`, messages `src/dit.s:9591-9594`
- Tests (baseline `tests/run_tests.sh`): #7 (native checked-op ABI incl. INT_MIN÷-1 → is_some=0), #20/#37/#69/#70/#72 (exit-2 traps), #29/#58 (move checker), #52/#74 (ditc effect errors, exit 2), #53/#67/#68/#71/#73 (dynamic heap), #60 (RAII `k`), #61 (fused `K`)
- Examples: `examples/math.dt` (checked ops + `none` assertions), `examples/algo.dt` (recursion/TCO/closed-form shape), `examples/arena.dt`, `examples/vec.dt`, `examples/struct.dt`, `examples/enum.dt`, `examples/loop.dt`

**Verification limits (honest gaps):** (a) the self-hosted emitter (`compiler/ditc.dt:2`) is dense single-line Dit; its operand order was spot-checked (repeated `L5 c1 … L6 c1 …` pattern) but not exhaustively line-verified, and the exact `idx < len` behavior of its `g` emission was not fully verified — only its `@dit_ptr`-based memory helpers (`compiler/ditc.dt:8-9`) were confirmed. (b) No binaries were built or run for this revision; all behavior claims rest on baseline source inspection and the baseline test script's own assertions. (c) Working-tree changes present at review time (B/TCP, HTTP) are deliberately out of scope; this document describes HEAD `1c6ea87` only.
