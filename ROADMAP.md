# Dit Roadmap

## Completed (`v0.13.0-alpha` — 80/80 tests passing)
- **Pure ARM64 macOS compiler** (`src/dit.s`, **90 KB**, zero C, direct `svc #0x80` syscalls) + **native `kqueue` watcher** (`tools/dit-watch.s`, **17 KB**, 0% CPU idle).
- **3-view lossless format**: `.dtu` (`compact`/`expand`) ↔ `.dt` (canonical AI source) ↔ Rust-like (`render`/`pack --map`).
- **Multi-digit functions, variable arity & modules**: `f0`–`f63`, 0–4 arg calls, 8 register local slots (`0`–`7` → `w19`–`w26`), recursive deduplicated `u <path.dt> [+<offset>]` imports.
- **Turing-complete core**: `L`, `W`, `~`, `S`, `c` (recursion + TCO), register peephole, `O(1)` Gauss reduction.
- **Data, memory & ownership safety**: 64 KB arena (`H`), bounds-checked arrays (`[`/`]`), struct fields (`.`/`:`), `Vec<i32>` (`V`/`^`/`l`), tagged-union `enum` (`E`/`e`/`d`), zero-cost move checker (`M`).
- **Enforced typed effects & syscalls**: `@i` (`P`, `p`, `I`, `A`), `@f` (`R`, `O`), `@t` (`T`), `@n` (`N`, HTTP/1.1 `Z <port>`), line-numbered `dit check --json`.
- **Dual backend**: native ARM64 (`dit compile`) + LLVM IR (`dit llvm`, incl. `if/else` `br i1` + `phi` and `S`/`L`/`W` verified by `clang -O3`).
- **Expanded `dit pack`**: `P`, `I`, `R`, `O`, `p`, `N`, `H`, `M`, `~`, checked ops, and binary ops.

## Remaining milestones toward v1.0 (general-purpose)
1. Generics & dynamic `String` manipulation.
2. Full recursive `dit pack` for nested `S`/`L`/`W`/`[`/`]`/`.`/`V`/`^`/`l`/`E`/`Z`.
3. Multi-request HTTP routing under `@n`.
4. Linux/x86_64 target and self-hosting compiler.
