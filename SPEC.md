# Dit Specification v0.13.0-alpha (AI-Native Compact Language)

Dit is an ultra-compact, AI-first systems language with dual-view bidirectional tooling, a pure ARM64 macOS native backend (55 KB compiler, zero C), a native `kqueue` file watcher (`build/dit-watch`, 17 KB), and an LLVM IR backend (`dit llvm`).

## Architecture (3 Views)

- **`*.dtu`** — ultra-compact format (`dit compact` / `dit expand`).
- **`*.dt`** — canonical ASCII source of truth (`check`, `test`, `compile`, `llvm`, `map`, `show`).
- **`*.dt.map`** — optional symbol map storing human function & parameter names (`render` / `pack --map`).

## 1. Types & Effects

- Types: `i` (`i32`), `I` (`i64`), `u` (`u32`), `U` (`u64`), `b` (`bool`), `s` (`String`), `v` (`()`), `?T` (`Option<T>`), `!T` (`Result<T, E>`).
- Effects (optional `@<eff>` after return type, omit = pure):
  - `@i` — stdio / stdin pipe / argv print (enforced for `P`, `p`, `I`, `A`).
  - `@f` — filesystem read/write (enforced for `R`, `O`).
  - `@t` — clock (enforced for `T`).
  - `@n` — networking / TCP socket (enforced for `N`).
  - `@m` — reserved mutable-state tag.

## 2. Declarations & Modules

```text
u <path.dt> [+<offset>]                       # recursive, deduplicated, namespaced import
f<id> <param_types>><ret_type>[@<eff>] <expr> # multi-digit id: 0..63
t<id> <fn_id> <arg0> <arg1> <expected|none>   # built-in assertion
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
| `L <slot> <val>` | Let / mutate local slot (`0`..`3`, restores ownership) |
| `M <slot>` | Move ownership (compile-time use-after-move check, zero runtime cost) |
| `W <cond> <body>` | `while` loop |
| `c<id> <a0> <a1>` | Call function `f<id>` (`0`..`63`, recursion + TCO) |
| `H <count>` | Bump/arena allocate `<count>` `i32` slots in 64 KB `dit_mem` |
| `[ <idx> <val>` | Bounds-checked array store (`0 <= idx < 16384`, traps exit `2`) |
| `] <idx>` | Bounds-checked array load (`0 <= idx < 16384`, traps exit `2`) |
| `:<f> <base> <val>` | Bounds-checked struct field store (`dit_mem[base + f]`) |
| `.<f> <base>` | Bounds-checked struct field load (`dit_mem[base + f]`) |
| `P"<str>"` | Print string literal (`@i`) |
| `p <expr>` | Print signed `i32` + newline (`@i`) |
| `I` | Stream `stdin -> stdout` (`@i`) |
| `a` | Return `argc` (`i32`) |
| `A` | Print `argv[1]` + newline (`@i`) |
| `R"<path>"` | Read file & print to stdout (`@f`) |
| `O"<path>" "<data>"` | Write file (`@f`) |
| `T` | Current Unix epoch seconds (`@t`) |
| `N` | TCP socket create+close probe (`@n`) |

## 4. CLI Commands

`check [--json]`, `map`, `show <id>`, `compact`, `expand`, `render`, `pack [--map out.dt.map]`, `compile`, `llvm`, `test`, `guide`, `version`, `help`.
