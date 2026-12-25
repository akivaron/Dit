# Dit Roadmap

## Completed (`v0.13.0-alpha` — 111/111 tests passing)
- **Pure ARM64 macOS compiler** (`src/dit.s`, **93 KB**, zero C, direct `svc #0x80` syscalls) + **native `kqueue` watcher** (`tools/dit-watch.s`, **17 KB**, 0% CPU idle).
- **3-view lossless format**: `.dtu` (`compact`/`expand`) ↔ `.dt` (canonical AI source) ↔ Rust-like (`render`/`pack --map`).
- **Multi-digit functions, variable arity & modules**: `f0`–`f63`, 0–4 arg calls, 8 register local slots (`0`–`7` → `w19`–`w26`), recursive deduplicated `u <path.dt> [+<offset>]` imports.
- **Turing-complete core**: `L`, `W`, `~`, `S`, `c` (recursion + TCO), register peephole, `O(1)` Gauss reduction.
- **Data, memory & ownership safety**: 256 KB arena (`H`, 65,536 `i32` slots) with RAII scope auto-drop (`k <expr>`), native 64-bit fused mul-div (`K a b c`), bounds-checked arrays (`[`/`]`), struct fields (`.`/`:`), fixed `Vec<i32>` (`V`/`^`/`l`), dynamic auto-resizing `Vec<i32>` (`D`/`G`/`g`), tagged-union `enum` (`E`/`e`/`d`), flow-sensitive cross-branch move checker (`M`).
- **Enforced typed effects & syscalls**: `@i` (`P`, `p`, `I`, `A`, `q`, `w`), `@f` (`R`, `O`), `@t` (`T`), `@n` (`N`, multi-request HTTP/1.1 `Z <port>` with `/health` routing), line-numbered `dit check --json`.
- **Dual backend**: native ARM64 (`dit compile`) + LLVM IR (`dit llvm`, incl. `~` `br i1` + `phi` with live basic-block tracking, `S`/`L`/`W`, `M`, `H`/`[`/`]`, `:`/`.`, `V`/`^`/`l`, `D`/`G`/`g` via `@dit_dpush`, `E`/`e`/`d`, `q`/`w`/`P`, and checked ops `+?`/`-?`/`*?`/`/?` with `@llvm.trap()`, all verified by `clang -O3`).
- **Self-hosted cross-OS bootstrap (fixed-point verified!)**: `compiler/ditc.dt` (**16.7 KB**, 10 pure-Dit functions with static `@i`/`@f`/`@t`/`@n` effect checking, multi-digit `f0..f63`/`c0..c63`, `#lit`, slots, `+ - * / = ! < >`, checked `+? -? *? /?`, `K` 64-bit mul-div, `k` RAII scope, `M`, `S`, `L`, `~`, `W`, `q`, `w`, `P`, `p`, `I`, `T`, `R`, `O`, `N`, `Z`, `H`, `[`, `]`, `:`, `.`, `V`, `^`, `l`, `D`, `G`, `g`, `E`, `e`, `d`) compiles **itself** (`stage1.ll == stage2.ll` byte-for-byte!) → `compiler/ditc.ll` (**334 KB**, portable LLVM IR).
- **Editor & module tooling**: `tools/dit-lsp.py` (minimal zero-dependency stdio LSP with diagnostics + hover) and `tools/dit-pkg.sh` (POSIX module helper `list`/`add`).
- **Pure Linux ARM64 ELF64 backend (zero `clang`, zero `libc`)**: `compiler/ditc-linux-arm64.dt` (**4.0 KB**, 5 pure-Dit functions) emits standalone AArch64 GNU assembly (`_start`, `svc #0` syscalls `63`/`64`/`93`).
- **Pure Linux x86_64 ELF64 backend (zero `clang`, zero `libc`)**: `compiler/ditc-linux-x86_64.dt` (**4.6 KB**, 5 pure-Dit functions) emits standalone x86_64 AT&T GNU assembly (`_start`, `syscall` `0`/`1`/`60`).
- **Standard library data structures & numerics**: `std/string.dt` (`new`/`push`/`len`/`at`/`eq`/`append`/`print`/`slice`/`contains`/`to_i32`), `std/hashmap.dt` (`HashMap<i32, i32>`), `std/i64.dt` (multi-limb 64-bit integers), `std/fixed.dt` (decimal fixed-point), `std/result.dt` (`Option`/`Result`), and `std/task.dt` (cooperative FIFO task scheduler).
- **V1.0 architecture design**: [docs/DESIGN_V1.md](docs/DESIGN_V1.md) (generics/traits monomorphization, native IEEE-754 `f32`/`f64`, OS concurrency, and `ditc.dt` full type checker/`--json`/`u` imports).
- **Recursive `dit pack`**: `S`/`L`/`W`/`[`/`]`/`:`/`.`/`V`/`^`/`l`/`E`/`e`/`d`/`Z`/`P`/`I`/`R`/`O`/`p`/`N`/`H`/`M`/`~`, checked ops, and binary ops.

## Remaining milestones toward v1.0 (general-purpose)
1. Generics, dynamic `String` manipulation, and `HashMap`.
2. Stronger cross-branch ownership / borrow checking & RAII scope reset.
3. Expand `ditc.dt` with full static type checking, JSON error reporting, and `Z`/`N` networking.
