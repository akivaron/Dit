---
name: dit
description: Write, check, test, compact, expand, render, pack, and compile ultra-compact AI-native Dit (.dt / .dtu) programs.
---

# Dit v0.13.0-alpha

Pure ARM64 macOS compiler (`build/dit`, 93 KB, zero C) + native `kqueue` watcher (`build/dit-watch`, 17 KB) + fixed-point self-hosted bootstrap (`compiler/ditc.dt` 7.3 KB → `compiler/ditc.ll` 145 KB, `stage1 == stage2`). 92/92 end-to-end tests passing.

## Commands
- `dit map file.dt` | `dit show <id> file.dt` | `dit guide`
- `dit check [--json] file.dt` (line-numbered errors, use-after-move, enforced `@i`, `@f`, `@t`, `@n`)
- `dit test file.dt` | `dit compact` / `dit expand` | `dit render` / `dit pack --map`
- `dit compile file.dt` (AAPCS64 + TCO + peephole + `O(1)` Gauss)
- `dit llvm file.dt` (portable LLVM IR verified by `clang -O3`, incl. `~`, `S`, `L`, `W`, `M`, `H`/`[`/`]`, `:`/`.`, `V`/`^`/`l`, `D`/`G`/`g`, `E`/`e`/`d`, `q`/`w`/`P`, `+?`/`-?`/`*?`/`/?`)
- `make run-file FILE=file.dt` | `make watch FILE=file.dt` | `./build/dit-watch file.dt`

## Syntax Summary
- Module: `u path.dt [+<offset>]` | Func: `f<id> <ptypes>><ret>[@eff] <expr>` (`0..63`, 0–4 args)
- Effects: `@i` stdio/stdin/argv, `@f` fs read/write, `@t` clock, `@n` TCP/HTTP
- Core: `0..7` slots, `#<n>` int, `S` seq, `L <s> <v>` let/set, `M <s>` move, `W <c> <b>` while, `~ <c> <t> <e>` if/else, `c<id> <args...>` call
- Memory/Data: `H <n>` alloc, `[ <i> <v>`/`] <i>` array, `:<f> <b> <v>`/`.<f> <b>` struct, `V <c>`/`^ <v> <x>`/`l <v>` Vec, `E <t> <p>`/`e <v>`/`d <v>` enum
- Syscalls: `P"..."`, `p <e>`, `I`, `a`, `A`, `R"p"`, `O"p" "d"`, `T`, `N`, `Z <port>`
