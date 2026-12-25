# Dit Roadmap

## Completed (`v0.13.0-alpha` — 91/91 tests passing)
- **Pure ARM64 macOS compiler** (`src/dit.s`, **92 KB**, zero C, direct `svc #0x80` syscalls) + **native `kqueue` watcher** (`tools/dit-watch.s`, **17 KB**, 0% CPU idle).
- **3-view lossless format**: `.dtu` (`compact`/`expand`) ↔ `.dt` (canonical AI source) ↔ Rust-like (`render`/`pack --map`).
- **Multi-digit functions, variable arity & modules**: `f0`–`f63`, 0–4 arg calls, 8 register local slots (`0`–`7` → `w19`–`w26`), recursive deduplicated `u <path.dt> [+<offset>]` imports.
- **Turing-complete core**: `L`, `W`, `~`, `S`, `c` (recursion + TCO), register peephole, `O(1)` Gauss reduction.
- **Data, memory & ownership safety**: 64 KB arena (`H`), bounds-checked arrays (`[`/`]`), struct fields (`.`/`:`), fixed `Vec<i32>` (`V`/`^`/`l`), dynamic auto-resizing `Vec<i32>` (`D`/`G`/`g`), tagged-union `enum` (`E`/`e`/`d`), zero-cost move checker (`M`).
- **Enforced typed effects & syscalls**: `@i` (`P`, `p`, `I`, `A`, `q`, `w`), `@f` (`R`, `O`), `@t` (`T`), `@n` (`N`, multi-request HTTP/1.1 `Z <port>` with `/health` routing), line-numbered `dit check --json`.
- **Dual backend**: native ARM64 (`dit compile`) + LLVM IR (`dit llvm`, incl. `~` `br i1` + `phi`, `S`/`L`/`W`, `M`, `H`/`[`/`]`, `:`/`.`, `V`/`^`/`l`, `D`/`G`/`g` via `@dit_dpush`, `E`/`e`/`d`, and checked ops `+?`/`-?`/`*?`/`/?` with `@llvm.trap()`, all verified by `clang -O3`).
- **Self-hosted `ditc` prototype**: `compiler/ditc.dt` (**612 bytes**, pure Dit) compiles `.dt` functions (`#lit`, `+`/`-`/`*`/`/`) to valid LLVM IR verified by `clang -O3`.
- **Recursive `dit pack`**: `S`/`L`/`W`/`[`/`]`/`:`/`.`/`V`/`^`/`l`/`E`/`e`/`d`/`Z`/`P`/`I`/`R`/`O`/`p`/`N`/`H`/`M`/`~`, checked ops, and binary ops.

## Remaining milestones toward v1.0 (general-purpose)
1. Generics, dynamic `String` manipulation, `Vec` auto-resize, and `HashMap`.
2. Stronger cross-branch ownership / borrow checking & RAII scope reset.
3. Linux/x86_64 target and self-hosting compiler.
