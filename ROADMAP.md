# Dit Roadmap

## What works today (v0.6.0-stage0)
- **Pure ARM64 macOS bootstrap** (`src/dit.s`) — 30 KB binary, zero C code, direct `svc #0x80` syscalls.
- **3-view lossless pipeline**:
  - `dit compact` / `dit expand` — ultra-compact `.dtu` (5–10× shorter than Rust/Blood) ↔ canonical `.dt`.
  - `dit render` / `dit pack --map` — canonical `.dt` + `*.dt.map` ↔ human-editable Rust-like code.
- **AI-first CLI (inspired by `anomalyco/blood`)**:
  - `dit map` — signature-only overview.
  - `dit show <id>` — single-function inspection.
  - `dit guide` — built-in grammar cheat sheet.
  - `dit check [--json]` — static checker for IDs, types, effects (`@i/@f/@n/@t/@m`), and slot bounds.
  - `skills/dit/SKILL.md` — concise coding-agent skill.
- **Recursive prefix expressions**: nesting, signed 32-bit literals (`#<n>`), `if/else` (`~`), function calls & recursion (`c<id>`).
- **Built-in test runner**: `dit test` with hardware overflow and division-by-zero checks.
- **Native ARM64 backend**: `dit compile` emits AAPCS64 assembly verified by assembling, linking, and running real native binaries (`make test`: 20/20 passing).

## Remaining milestones before production (v1.0)
1. **Full `pack` support (v0.6b)**: parse nested expressions, `if/else`, and calls in `dit pack` (currently flat functions).
2. **Statements & data types (v0.7)**: `let` bindings, loops, `struct`/`enum`, generics, strings/slices.
3. **Memory safety (v0.8)**: compile-time ownership/move checker without `'a` lifetime annotations.
4. **Incremental store & stdlib (v0.9)**: `.dit/store` definition-addressed cache, enforced effects for `@i/@f/@n/@t`.
5. **Self-hosting (v1.0)**: rewrite the Dit compiler in Dit itself + optimizing backend / cross-platform targets.
