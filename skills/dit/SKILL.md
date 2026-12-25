---
name: dit
description: Write, check, test, compact, expand, render, pack, and compile ultra-compact AI-native Dit (.dt / .dtu) programs.
---

# Dit v0.10.0-alpha

Pure ARM64 macOS compiler (52 KB, zero C). 49/49 end-to-end tests passing.

## Commands
- `dit map file.dt` | `dit show <id> file.dt` | `dit guide`
- `dit check [--json] file.dt` (line-numbered errors + enforced `@i`, `@f`, `@t` effects)
- `dit test file.dt` (hardware overflow + div-by-zero checks)
- `dit compact file.dt` / `dit expand file.dtu`
- `dit render file.dt file.dt.map` / `dit pack --map file.dt.map edited.rs`
- `dit compile file.dt` (AAPCS64 + TCO + register peephole + `O(1)` Gauss reduction)
- `make run-file FILE=file.dt` | `make watch FILE=file.dt`

## Syntax Summary
- Module: `u path.dt` | Func: `f<id> <ptypes>><ret>[@eff] <expr>` | Test: `t<id> <fn> <a0> <a1> <exp|none>`
- Types: `i` `i32`, `I` `i64`, `u` `u32`, `U` `u64`, `b` `bool`, `s` `String`, `v` `()`, `?T`, `!T`
- Effects: `@i` stdio/stdin/argv, `@f` fs read/write, `@t` clock
- Control/Data: `0..3` slots, `#<n>` int, `S` seq, `L <slot> <val>` let/assign, `W <c> <b>` while, `~ <c> <t> <e>` if/else, `c<id> <a> <b>` call, `[ <i> <v>` store, `] <i>` load (bounds-checked)
- Ops: `+? -? *? /?` checked, `+ - * /` arith, `= ! < >` cmp
- Syscalls: `P"..."` print, `p <e>` println int, `I` stdin->stdout, `a` argc, `A` print argv[1], `R"p"` cat file, `O"p" "d"` write file, `T` unix time
