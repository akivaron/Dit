# Dit Specification v0.13.0-alpha (AI-Native Compact Language)

Dit is an ultra-compact, AI-first systems language with dual-view bidirectional tooling, a pure ARM64 macOS native backend (92 KB compiler, zero C), a native `kqueue` file watcher (`build/dit-watch`, 17 KB), an LLVM IR backend (`dit llvm`), and a 612-byte self-hosted prototype (`compiler/ditc.dt`).

## 1. Types & Effects

- Types: `i` (`i32`), `I` (`i64`), `u` (`u32`), `U` (`u64`), `b` (`bool`), `s` (`String`), `v` (`()`), `?T` (`Option<T>`), `!T` (`Result<T, E>`).
- Effects (optional `@<eff>` after return type, omit = pure): `@i` (stdio/stdin/argv), `@f` (fs read/write), `@t` (clock), `@n` (TCP/HTTP), `@m` (reserved mutable state).

## 2. Declarations & Modules

```text
u <path.dt> [+<offset>]                        # recursive, deduplicated, namespaced import
f<id> <param_types>><ret_type>[@<eff>] <expr>  # multi-digit id: 0..63, arity 0..4
t<id> <fn_id> <arg0> <arg1> <expected|none>    # built-in assertion
```

## 3. Expressions & Statements (Prefix, No Parens)

| Token | Meaning |
|---|---|
| `0`..`7` | Register-allocated param/local slot (`w19`..`w26`) |
| `#<n>` | Signed 32-bit integer literal |
| `+?` `-?` `*?` `/?` | Checked arithmetic (`T, T -> ?T`) |
| `+` `-` `*` `/` | Arithmetic (`T, T -> T`) |
| `=` `!` `<` `>` | Comparison (`T, T -> b`) |
| `~ <c> <t> <e>` | Conditional branch (`if`/`else`) |
| `S <e1> <e2>` | Multi-statement sequence |
| `L <slot> <val>` | Let / mutate local slot (`0`..`7`, restores ownership) |
| `M <slot>` | Move ownership (compile-time use-after-move check, zero runtime cost) |
| `W <cond> <body>` | `while` loop |
| `c<id> <args...>` | Call function `f<id>` (`0`..`63`, 0–4 args, recursion + TCO) |
| `H <count>` | Bump/arena allocate `<count>` `i32` slots in 64 KB `dit_mem` |
| `[ <idx> <val>` / `] <idx>` | Bounds-checked array store / load (OOB exit `2`) |
| `:<f> <b> <v>` / `.<f> <b>` | Bounds-checked struct field store / load |
| `V <cap>` / `^ <v> <x>` / `l <v>` | Bounds-checked `Vec<i32>` new / push / len |
| `E <t> <p>` / `e <v>` / `d <v>` | Tagged-union `enum` construct / tag / payload |
| `P"<str>"` / `p <expr>` | Print string / println signed `i32` (`@i`) |
| `I` / `a` / `A` | Stream stdin->stdout (`@i`) / argc / print argv[1] (`@i`) |
| `R"<path>"` / `O"<path>" "<data>"` | Read & print file / write file (`@f`) |
| `T` | Unix epoch seconds (`@t`) |
| `N` / `Z <port>` | TCP socket probe / multi-request HTTP/1.1 server with `/health` routing (`@n`) |
| `D <cap>` / `G <vec> <val>` / `g <vec> <idx>` | Dynamic auto-resizing `Vec` (doubles capacity on push; bounds-checked get) |
| `q` / `w <expr>` | Read 1 byte from stdin (`-1` on EOF) / write 1 byte to stdout (`@i`) |

## 4. CLI Commands

`check [--json]`, `map`, `show <id>`, `compact`, `expand`, `render`, `pack [--map out.dt.map]`, `compile`, `llvm`, `test`, `guide`, `version`, `help`.
