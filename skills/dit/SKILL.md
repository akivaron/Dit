---
name: dit
description: Write, check, test, compact, expand, render, pack, and compile ultra-compact AI-native Dit (.dt / .dtu) programs.
---

# Dit v0.13.0-alpha

Pure ARM64 macOS compiler (`build/dit`, 55 KB, zero C) + native `kqueue` watcher (`build/dit-watch`, 17 KB). 72/72 end-to-end tests passing.

## Commands
- `dit map file.dt` | `dit show <id> file.dt` | `dit guide`
- `dit check [--json] file.dt` (line-numbered errors, use-after-move, enforced `@i`, `@f`, `@t`, `@n`)
- `dit test file.dt` (hardware overflow + div-by-zero checks)
- `dit compact file.dt` / `dit expand file.dtu`
- `dit render file.dt file.dt.map` / `dit pack --map file.dt.map edited.rs`
- `dit compile file.dt` (AAPCS64 + TCO + register peephole + `O(1)` Gauss reduction)
- `dit llvm file.dt` (LLVM IR verified by `clang -O3`, incl. `br i1` + `phi` for `if/else`)
- `make run-file FILE=file.dt` | `make watch FILE=file.dt` | `./build/dit-watch file.dt`

## Syntax Summary
- Module: `u path.dt [+<offset>]` (recursive, deduplicated, namespaced)
- Func: `f<id> <ptypes>><ret>[@eff] <expr>` (`id`: `0`–`63`)
- Test: `t<id> <fn> <a0> <a1> <exp|none>`
- Types: `i` `i32`, `I` `i64`, `u` `u32`, `U` `u64`, `b` `bool`, `s` `String`, `v` `()`, `?T`, `!T`
- Effects: `@i` stdio/stdin/argv, `@f` fs read/write, `@t` clock, `@n` net/TCP
- Control/Data: `0..3` slots, `#<n>` int, `S` seq, `L <slot> <val>` let/assign, `M <slot>` move, `W <c> <b>` while, `~ <c> <t> <e>` if/else, `c<id> <a> <b>` call
- Memory: `H <n>` arena alloc (64 KB), `[ <i> <v>` store, `] <i>` load, `:<f> <b> <v>` field store, `.<f> <b>` field load (OOB exit `2`)
- Ops: `+? -? *? /?` checked, `+ - * /` arith, `= ! < >` cmp
- Syscalls: `P"..."` print, `p <e>` println int, `I` stdin->stdout, `a` argc, `A` print argv[1], `R"p"` cat, `O"p" "d"` write, `T` unix time, `N` tcp probe
