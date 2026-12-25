# Dit Specification v0.12.0-alpha (AI-Native Compact Language)

Dit is an ultra-compact, AI-first systems language with dual-view bidirectional tooling and a pure ARM64 macOS native backend (52 KB compiler, zero C code).

## Architecture (3 Views)

- **`*.dtu`** — ultra-compact format (`dit compact` / `dit expand`).
- **`*.dt`** — canonical ASCII source of truth (`check`, `test`, `compile`, `map`, `show`).
- **`*.dt.map`** — optional symbol map storing human function & parameter names (`render` / `pack --map`).

## 1. Types & Effects

- Types: `i` (`i32`), `I` (`i64`), `u` (`u32`), `U` (`u64`), `b` (`bool`), `s` (`String`), `v` (`()`), `?T` (`Option<T>`), `!T` (`Result<T, E>`).
- Effects (optional `@<eff>` after return type, omit = pure):
  - `@i` — stdio / stdin pipe / argv print (enforced for `P`, `p`, `I`, `A`).
  - `@f` — filesystem read/write (enforced for `R`, `O`).
  - `@t` — clock (enforced for `T`).
  - `@n`, `@m` — reserved effect tags.

## 2. Declarations & Modules

```text
u <path.dt>                                  # splice f... lines from module
f<id> <param_types>><ret_type>[@<eff>] <expr> # id: 0..9
t<id> <fn_id> <arg0> <arg1> <expected|none>  # built-in assertion
```

## 3. Expressions & Statements (Prefix, No Parens)

| Token | Meaning |
|---|---|
| `0`..`3` | Register-allocated param/local slot (`w19`..`w22`) |
| `#<n>` | Signed 32-bit integer literal |
| `+?` `-?` `*?` `/?` | Checked arithmetic (`T, T -> ?T`) |
| `+` `-` `*` `/` | Arithmetic (`T, T -> T`) |
| `=` `!` `<` `>` | Comparison (`T, T -> b`) |
| `~ <c> <t> <e>` | Conditional branch (`if`/`else`) |
| `S <e1> <e2>` | Multi-statement sequence |
| `L <slot> <val>` | Let / mutate local slot (`0`..`3`) |
| `W <cond> <body>` | `while` loop |
| `c<id> <a0> <a1>` | Call function `f<id>` (supports recursion + TCO) |
| `[ <idx> <val>` | Bounds-checked array store (`0 <= idx < 1024`, traps exit `2`) |
| `] <idx>` | Bounds-checked array load (`0 <= idx < 1024`, traps exit `2`) |
| `P"<str>"` | Print string literal (`@i`) |
| `p <expr>` | Print signed `i32` + newline (`@i`) |
| `I` | Stream `stdin -> stdout` (`@i`) |
| `a` | Return `argc` (`i32`) |
| `A` | Print `argv[1]` + newline (`@i`) |
| `R"<path>"` | Read file & print to stdout (`@f`) |
| `O"<path>" "<data>"` | Write file (`@f`) |
| `T` | Current Unix epoch seconds (`@t`) |

## 4. CLI Commands

`check [--json]`, `map`, `show <id>`, `compact`, `expand`, `render`, `pack [--map out.dt.map]`, `compile`, `llvm`, `test`, `guide`, `version`, `help`.
