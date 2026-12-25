# Dit Specification v0.6 (AI-Native Compact Language)

Dit is an ultra-compact, AI-first systems language with dual-view bidirectional tooling and a pure ARM64 macOS native backend.

## Architecture (3 Views)

- **`*.dtu`** — ultra-compact format for maximum context/token savings (default `i32` arity shorthand, implicit function IDs, stripped spaces).
- **`*.dt`** — canonical ASCII source of truth used by `check`, `test`, `compile`, `map`, and `show`.
- **`*.dt.map`** — optional symbol map storing human function & parameter names for lossless `render` ↔ `pack`.

## 1. Types

| Code | Human (Rust-like) |
|---|---|
| `i` | `i32` |
| `I` | `i64` |
| `u` | `u32` |
| `U` | `u64` |
| `b` | `bool` |
| `s` | `String` |
| `v` | `()` |
| `?T` | `Option<T>` |
| `!T` | `Result<T, E>` |

## 2. Typed Effects

Optional 1-character effect tags placed immediately after the return type using `@`:

`@i` (stdio), `@f` (fs), `@n` (network), `@t` (clock), `@m` (mutable state). Omitting `@` marks a **pure** function.

## 3. Function Declaration

**Canonical (`.dt`):**
```text
f<id> <param_types>><ret_type>[@<effects>] <expr>
```

**Ultra-compact (`.dtu`):**
Line index `0, 1, 2, ...` is the implicit function ID. For all-`i32` parameters:
- `<arity><expr>` → `(<arity> x i32) -> i32`
- `<arity>?<expr>` → `(<arity> x i32) -> Option<i32>`
- `<arity>!<expr>` → `(<arity> x i32) -> Result<i32, E>`
- `<arity>b<expr>` → `(<arity> x i32) -> bool`

Spaces between fixed-arity prefix tokens are stripped (except after `#<digits>` when followed by a digit or `-`).

Non-`i32` or effect-annotated signatures remain explicit (lossless fallback).

## 4. Prefix Expressions (no parentheses)

| Compact | Meaning | Human (Rust-like) |
|---|---|---|
| `0`..`9` | Parameter slot | `a`, `b`, ... |
| `#<n>` | Signed 32-bit integer literal | `42`, `-5` |
| `+?` `-?` `*?` `/?` | Checked arithmetic (`T, T -> ?T`) | `e1.checked_add(e2)`, ... |
| `+` `-` `*` `/` | Arithmetic (`T, T -> T`) | `e1 + e2`, ... |
| `=` `!` `<` `>` | Comparison (`T, T -> b`) | `e1 == e2`, ... |
| `~ <cond> <then> <else>` | Conditional branch (`b, T, T -> T`) | `if cond { then } else { else }` |
| `c<id> <a0> <a1>` | Call function `f<id>` (recursion supported) | `name(a0, a1)` |

## 5. Built-in Tests

```text
t<id> <fn_id> <arg0> <arg1> <expected|none>
```

## 6. Sidecar Symbol Map (`*.dt.map`)

```text
<id>=<fn_name>:<param0>,<param1>,...
```

## 7. CLI Commands

| Command | Purpose |
|---|---|
| `dit check [--json] [file.dt]` | Static checker for IDs, types, effects, and slot bounds |
| `dit map [file.dt]` | Print compact signature map without bodies |
| `dit show <id> [file.dt]` | Print a single function definition `f<id>` |
| `dit compact [file.dt]` | Encode canonical `.dt` to ultra-compact `.dtu` |
| `dit expand [file.dtu]` | Expand ultra-compact `.dtu` back to canonical `.dt` |
| `dit render [file.dt] [file.dt.map]` | Render `.dt` to human-editable Rust-like code |
| `dit pack [--map out.dt.map] [file.rs]` | Pack human-edited Rust-like code back to `.dt` (+ `.dt.map`) |
| `dit compile [file.dt]` | Emit native macOS ARM64 assembly (`.s`) |
| `dit test [file.dt]` | Run built-in `t<id>` tests directly in ARM64 |
| `dit guide` | Print compact AI agent cheat sheet |
| `dit version` | Print version |
| `dit help` | Print usage |
