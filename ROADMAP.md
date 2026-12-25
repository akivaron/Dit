# Dit Roadmap

## Completed (`v0.13.0-alpha` — 72/72 tests passing)
- **Pure ARM64 macOS compiler** (`src/dit.s`, **55 KB**, zero C, direct `svc #0x80` syscalls) + **native `kqueue` watcher** (`tools/dit-watch.s`, **17 KB**, 0% CPU idle).
- **3-view lossless format**: `.dtu` (`compact`/`expand`) ↔ `.dt` (canonical AI source) ↔ Rust-like (`render`/`pack --map`).
- **Multi-digit functions & modules**: `f0`–`f63` / `c0`–`c63`, recursive transitive `u <path.dt>` imports with deduplication and `+<offset>` namespacing.
- **Turing-complete core**: `L` (register `let`/assign), `W` (`while`), `~` (`if/else`), `S` (sequence), `c` (calls & recursion), `TCO`, register peephole, `O(1)` Gauss reduction.
- **Memory & ownership safety**: 64 KB arena allocator (`H`), bounds-checked arrays (`[`/`]`) and struct fields (`.`/`:`) trapping OOB with exit `2`, plus zero-cost compile-time move checker (`M`).
- **Enforced typed effects & real syscalls**: `@i` (`P`, `p`, `I`, `A`), `@f` (`R`, `O`), `@t` (`T`), `@n` (`N`), plus line-numbered `dit check --json`.
- **Dual backend**: native ARM64 (`dit compile`) + LLVM IR (`dit llvm`, verified by `clang -O3` with `if/else` `br i1` + `phi`).
- **Expanded `dit pack`**: `P`, `I`, `R`, `O`, `p`, `N`, `H`, `M`, `~`, checked ops, and binary ops.

## Remaining milestones toward v1.0 (general-purpose)
1. Variable-arity function calls & >4 local slots.
2. `enum` / tagged unions, generics, and dynamic `String`/`Vec`.
3. Full recursive `dit pack` for nested `S`/`L`/`W`/`[`/`]`/`.`.
4. Full TCP connect/read/write HTTP client & server under `@n`.
5. `L`/`W` lowering in `dit llvm`, Linux/x86_64 targets, and self-hosting compiler.
