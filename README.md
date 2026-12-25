<div align="center">

<img src="docs/assets/dit.jpg" alt="Dit... Tolongin Dit..." width="360">

# Dit

**An ultra-compact, AI-native systems programming language built from scratch in pure ARM64 macOS Assembly.**

*"Dit... tolongin Dit..."* — inspired by the meme, built so AI agents can write dense, fast native code while humans still read and edit clean Rust-like views.

[Why Dit](#why-dit) · [Benchmarks](#benchmarks) · [Quickstart](#quickstart) · [Examples](#examples) · [CLI](#cli-commands) · [Roadmap](ROADMAP.md)

</div>

---

## Why Dit?

Most programming languages optimize for human typing. **Dit flips the paradigm**:

- **Ultra-compact AI-native syntax.** Programs are stored as dense, ASCII-only `.dt` or ultra-compact `.dtu` source files (**5×–17× smaller** than equivalent Rust or Go), dramatically reducing LLM context window and token usage.
- **Lossless 3-view architecture.**
  ```text
  .dtu (ultra-compact)  <── compact / expand ──>  .dt (canonical AI source)
                                                     ├── check [--json] / map / show
                                                     ├── test (built-in runner)
                                                     ├── compile (native ARM64 .s)
                                                     └── render / pack --map  <──>  Rust-like view (human)
  ```
  Optional `*.dt.map` sidecars store real function and parameter names so humans can audit and edit familiar code without bloating AI context.
- **Pure ARM64 Assembly bootstrap (zero C).** The entire Dit `0.13.0-alpha` compiler (`build/dit`, **93 KB**) and native `kqueue` file watcher (`build/dit-watch`, **17 KB**) are written in pure ARM64 macOS assembly using direct `svc #0x80` syscalls — zero compiler warnings.
- **Tiny standalone native binaries.** `examples/hello.dt`, `examples/cat.dt`, `examples/write.dt`, `examples/echo.dt`, `examples/args.dt`, `examples/clock.dt`, `examples/array.dt`, `examples/struct.dt`, `examples/vec.dt`, `examples/enum.dt`, `examples/arena.dt`, `examples/net.dt`, and `examples/http.dt` compile to **17 KB** standalone ARM64 Mach-O executables with zero C runtime and zero `printf` dependency.
- **Fast execution by design.** The compiler includes a general register peephole (`try_load_slot_pair`), general tail-call optimization (`TCO`), `O(1)` 64-bit-safe closed-form reduction for triangular-sum recursion, and an LLVM IR backend (`dit llvm`, incl. `if/else` `br i1` + `phi`, `S`/`L`/`W`, `M`, `H`/`[`/`]`, `:`/`.`, `V`/`^`/`l`, `E`/`e`/`d`, and checked ops `+?`/`-?`/`*?`/`/?` with `@llvm.trap()`) verified with `clang -O3`.
- **Turing-complete with memory & ownership safety.** Supports multi-digit functions (`f0`–`f63`), variable-arity calls (0–4 args), 8 register-allocated local slots (`0`–`7` → `w19`–`w26`), `let`/mutation (`L`), `while` loops (`W`), `if/else` (`~`), multi-statement sequences (`S`), recursion (`c<id>`), 64 KB bump/arena allocation (`H`), bounds-checked arrays (`[` / `]`), struct fields (`.` / `:`), `Vec<i32>` (`V` / `^` / `l`), tagged-union enums (`E` / `e` / `d`), zero-cost compile-time move checking (`M`), and raw syscall I/O (`P"..."`, `p`, `I`, `a`, `A`, `R"..."`, `O"..."`, `T`, `N`, `Z`).
- **Enforced typed effects.** Functions declare side effects directly in their signature: `@i` (stdio/stdin/argv), `@f` (filesystem read/write), `@t` (clock), and `@n` (TCP socket). Missing effect declarations are rejected at check time with line-numbered JSON diagnostics.
- **Recursive namespaced modules & native `kqueue` hot reload.** `u <path.dt> [+<offset>]` handles transitive deduplicated imports with collision-free ID offsets; `build/dit-watch` uses Darwin `kqueue` (`EVFILT_VNODE`) with 0% idle CPU.
- **AI-agent-first tooling.** Inspired by [`anomalyco/blood`](https://github.com/anomalyco/blood), Dit ships `dit map`, `dit show <id>`, `dit guide`, `dit check --json`, and [`skills/dit/SKILL.md`](skills/dit/SKILL.md).

## Benchmarks

Measured on **Apple Silicon (macOS ARM64)** comparing `dit v0.6+` (with TCO, register peephole, and closed-form reduction) against `rustc 1.93.1 (-O)` and `go 1.26.4` on `sum_to(10000, 0)` × **5,000** runs (best of 7):

| Metric | **Dit** | Rust (`-O`) | Go (`1.26.4`) |
|---|---:|---:|---:|
| **Source size** | **18 B** (`.dtu`) / 28 B (`.dt`) | 312 B | 242 B |
| **Compile time** | **139.8 ms** | 766.4 ms | 2,210.7 ms |
| **Binary size** | **16.9 KB** | 465 KB | 2.21 MB |
| **Runtime** | **3.21 ms** | 3.37 ms | 263.22 ms |

> *Honesty note:* The `3.21 ms` result on `sum_to` comes from the `O(1)` closed-form pass matching LLVM's Gauss-series optimization on Rust, combined with Dit's 27× smaller binary startup. General-purpose large-program optimization (via an LLVM IR `--release` backend) is planned on the [ROADMAP.md](ROADMAP.md).

## Quickstart

Requires **macOS on Apple Silicon** with Xcode Command Line Tools (`as`, `ld`).

```sh
make                          # builds build/dit (93 KB) and build/dit-watch (17 KB)
make test                     # runs all 95 end-to-end tests including native ARM64, ditc & clang -O3
make run-file FILE=examples/hello.dt   # check -> compile -> assemble -> link -> run
```

### Cross-OS Bootstrap (Linux / Windows / macOS, no macOS required)

```sh
clang -O3 -x ir compiler/ditc.ll -o ditc
printf '%s\n' 'f0 ii>i +01' | ./ditc > add.ll
clang -O3 -x ir -c add.ll -o add.o
```

`compiler/ditc.ll` is generated directly from the pure-Dit self-hosted prototype `compiler/ditc.dt` via `dit llvm` and uses portable LLVM IR (`@getchar` / `@putchar`).

For **Linux ARM64 without `clang` or `libc`**, `compiler/ditc-linux-arm64.dt` emits pure ELF64 AArch64 GNU assembly (`_start`, `svc #0` syscalls `63`/`64`/`93`):

```sh
./ditc-linux < examples/loop.dt > loop.s
as -o loop.o loop.s && ld -o loop loop.o && ./loop
```

Hot reload watcher:

```sh
make watch FILE=examples/app.dt
```

## Examples

### Hello World (`examples/hello.dt` — 23 bytes)

```text
f0 >v@i P"Hello, Dit!\n"
```

Compiles to a **17 KB** standalone native binary that prints `Hello, Dit!`.

### While Loop (`examples/loop.dt` — 47 bytes)

```text
f0 >v@i S L0#1 S L1#0 S W<0#6 S L1+10 L0+0#1 p 1
```

Rendered via `./build/dit render examples/loop.dt examples/loop.dt.map`:

```rust
fn main() -> () /* @i */ {
    let i = 1;
    let sum = 0;
    while i < 6 { let sum = sum + i;
    let i = i + 1 };
    println(sum)
}
```

Output when compiled & executed: `15`.

### File I/O, Stdin Pipe, CLI Args, Clock & Bounds-Checked Arrays

```text
f0 >v@f R"examples/hello.dt"                                    # file read (29 B)
f0 >v@f S O"out.txt" "hi from dit!\n" R"out.txt"                # file write + read
f0 >v@i I                                                       # stdin -> stdout pipe (9 B)
f0 >v@i S p a A                                                 # print argc + argv[1] (15 B)
f0 >v@it p T                                                    # live Unix timestamp (13 B)
f0 >v@i S [#0 #42 S [#1 #58 p +]#0 ]#1                          # bounds-checked array -> 100
```

### Ultra-Compact Math (`examples/math.dtu` — 30 bytes for 5 functions)

```text
2?+?01
2+01
2b=01
2-01
2?/?01
```

Includes `checked_add`, `add`, `eq`, `sub`, and `checked_div` — expandable losslessly back to canonical `.dt` with `dit expand` and rendered to Rust-like code with `dit render`.

## CLI Commands

| Command | Description |
|---|---|
| `dit check [--json] [file.dt]` | Validate IDs, types, effects (`@i/@f/@n/@t/@m`), and slot bounds with line numbers |
| `dit map [file.dt]` | Print compact signature-only overview (token-saving for AI agents) |
| `dit show <id> [file.dt]` | Print a single function definition `f<id>` |
| `dit compact [file.dt]` | Encode canonical `.dt` to ultra-compact `.dtu` |
| `dit expand [file.dtu]` | Expand ultra-compact `.dtu` back to canonical `.dt` |
| `dit render [file.dt] [file.dt.map]` | Render `.dt` to human-editable Rust-like code |
| `dit pack [--map out.dt.map] [file.rs]` | Pack human-edited Rust-like code back to `.dt` (+ `.dt.map`) |
| `dit compile [file.dt]` | Emit native macOS ARM64 assembly (`.s`) |
| `dit llvm [file.dt]` | Emit LLVM IR (`.ll`) verified with `clang -O3` |
| `dit test [file.dt]` | Run built-in `t<id>` assertions with hardware overflow checks |
| `dit guide` | Print compact AI agent cheat sheet |
| `dit version` | Print compiler version (`0.13.0-alpha`) |
| `dit help` | Print CLI usage |

## Documentation

- [SPEC.md](SPEC.md) — language specification
- [ROADMAP.md](ROADMAP.md) — current status and milestones toward v1.0
- [skills/dit/SKILL.md](skills/dit/SKILL.md) — compact coding-agent skill

## Status

Dit is an active **alpha compiler (`v0.13.0-alpha`)** with **95/95 end-to-end tests passing**, including **true fixed-point self-hosting** (`compiler/ditc.dt` **14 KB**, 10 pure-Dit functions: `stage1.ll == stage2.ll` byte-for-byte!), the portable cross-OS bootstrap `compiler/ditc.ll` (**278 KB**), and the pure Linux ARM64 ELF64 backend `compiler/ditc-linux-arm64.dt` (zero `clang`, zero `libc`). It is not yet recommended for production workloads.

## License

This project is licensed under the [MIT License](LICENSE).

## Disclaimer

All rights and copyrights to *Adit Sopo Jarwo* belong to MD Animation (a subsidiary of PT MD Entertainment Tbk), within its production and distribution ecosystem. This project is an independent, non-affiliated open-source software endeavor and makes no claim of ownership over the character, artwork, or trademarked intellectual property referenced above.
