# Dit Roadmap

## Completed (`v0.12.0-alpha` — 51/51 tests passing)
- **Pure ARM64 macOS compiler** (`src/dit.s`, **52 KB**, zero C, direct `svc #0x80` syscalls).
- **3-view lossless format**: `.dtu` (`compact`/`expand`) ↔ `.dt` (canonical AI source) ↔ Rust-like (`render`/`pack --map`).
- **Turing-complete core**: `L` (register `let`/assign), `W` (`while`), `~` (`if/else`), `S` (sequence), `c` (calls & recursion), `TCO`, register peephole, `O(1)` Gauss reduction.
- **Bounds-checked memory**: `[` (store) and `]` (load) over 1,024 `i32` slots with exit-`2` OOB trap.
- **Enforced typed effects & real syscalls**: `@i` (`P`, `p`, `I`, `A`), `@f` (`R`, `O`), `@t` (`T`), plus line-numbered `dit check --json`.
- **Tooling**: `map`, `show`, `guide`, `test`, deduplicated `u <path.dt>` imports, `dit llvm` (LLVM IR verified by `clang -O3`), `make run-file`, `make watch` hot reload, `skills/dit/SKILL.md`.

## Remaining milestones toward v1.0 (general-purpose)
1. Multi-digit `f<id>` & variable-arity calls (beyond `0`–`9` and 2 args).
2. `struct` / `enum`, generics, dynamic `String` / `Vec`, and heap/arena allocator.
3. Compile-time ownership / borrow checker without `'a` lifetime annotations.
4. Full recursive `dit pack` (for `S`, `L`, `W`, `~`, `c`, `[`, `]`, I/O ops).
5. Recursive module imports with namespaces.
6. `@n` networking (TCP/HTTP) & native `kqueue` hot-reload watcher.
7. LLVM IR `--release` backend, Linux/x86_64 targets, and self-hosting compiler.
