---
name: dit
description: Write, check, test, compact, expand, render, pack, and compile ultra-compact AI-native Dit (.dt / .dtu) programs.
---

# Dit v0.6

Ultra-compact ASCII-only language for AI agents with optional `*.dt.map` human symbol maps and a pure ARM64 macOS backend.

## Workflow
- Survey signatures cheaply: `dit map file.dt`
- Inspect one function: `dit show 2 file.dt`
- Type/effect/slot check (JSON for agents): `dit check --json file.dt`
- Compress / decompress ultra form: `dit compact file.dt` / `dit expand file.dtu`
- Run built-in tests: `dit test file.dt`
- Emit native ARM64 assembly: `dit compile file.dt`
- Human audit/edit round-trip: `dit render file.dt file.dt.map` -> edit -> `dit pack --map file.dt.map edited.rs > file.dt`
- Cheat sheet: `dit guide`

## Syntax (v0.6)
- **Canonical (`.dt`):** `f<id> <ptypes>><ret>[@<eff>] <expr>`
- **Ultra (`.dtu`):** implicit line ID, default `i32` arity (`2`=`ii>i`, `2?`=`ii>?i`, `2!`=`ii>!i`, `2b`=`ii>b`), no spaces between fixed-arity tokens (space only after `#<n>` before a digit/`-`).
- **Types:** `i` `i32`, `I` `i64`, `u` `u32`, `U` `u64`, `b` `bool`, `s` `String`, `v` `()`, `?T` `Option<T>`, `!T` `Result<T, E>`
- **Effects (omit = pure):** `@i` stdio, `@f` fs, `@n` net, `@t` clock, `@m` state
- **Prefix expr:** `0`..`9` slot, `#<n>` int lit, `+? -? *? /?` checked ops, `+ - * /` arith, `= ! < >` cmp, `~ <c> <t> <e>` if/else, `c<id> <a0> <a1>` call
- **Test:** `t<id> <fn> <a0> <a1> <exp|none>`
- **Symbol map:** `<id>=<fn_name>:<param0>,<param1>,...`

## Example
Canonical (`math.dt`):
```text
f0 ii>?i +?01
f1 ii>i +01
f2 ii>b =01
```
Ultra (`math.dtu`):
```text
2?+?01
2+01
2b=01
```
