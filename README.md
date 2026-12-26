<div align="center">

<img src="docs/assets/dit.jpg" alt="Dit... Tolongin Dit..." width="320">

# Dit

**An ultra-compact, AI-native systems programming language — bootstrapped in pure ARM64 Assembly and self-hosted in Dit.**

[Quickstart](#quickstart) · [How It Works](#how-it-works) · [Examples](#examples) · [CLI](#cli-commands) · [For AI Agents](#for-ai-agents) · [Benchmarks](#benchmarks)

</div>

---

## What is Dit?

Most languages are designed for humans to type. **Dit** is designed so AI agents write tiny, dense code (5×–17× smaller than Rust or Go), while humans can still render and edit clean Rust-like views when needed.

- **Pure ARM64 bootstrap (zero C):** `build/dit` (**93 KB**) and the `kqueue` watcher `build/dit-watch` (**17 KB**) are written in pure macOS ARM64 assembly.
- **Self-hosted & portable:** `compiler/ditc.dt` (**15 KB**, 10 pure-Dit functions) compiles **itself** to a byte-for-byte fixed point (`stage1.ll == stage2.ll`). Its portable LLVM IR bootstrap (`compiler/ditc.ll`, **297 KB**) builds on Linux, Windows, and macOS with `clang -O3`.
- **Tiny native binaries:** Standalone programs compile to ~**17 KB** Mach-O executables with zero C runtime.
- **Safe by default:** Checked arithmetic (`+? -? *? /?`), bounds-checked arrays/Vecs, zero-cost move checking (`M`), and enforced effect tags (`@i`, `@f`, `@t`, `@n`).

## How It Works

Dit uses three lossless views of the same program:

```text
.dtu (ultra-compact)  <── compact / expand ──>  .dt (canonical source)
                                                   ├── check [--json] / map / show / test
                                                   ├── compile (native ARM64) | llvm (LLVM IR)
                                                   └── render / pack --map  <──>  Rust-like view (human)
```

- **`.dt`** — canonical ASCII source of truth.
- **`.dtu`** — ultra-compact storage/token format.
- **`.dt.map`** — optional symbol map storing real function and parameter names for human-readable views.

## Quickstart

### macOS Apple Silicon (no `clang` required)

```sh
./dit run examples/hello.dt              # check -> compile -> link -> run (auto-builds build/dit)
./dit build examples/hello.dt            # build native binary (build/hello)
./dit build --lib examples/math.dt       # build library object (.o) without _main
./dit test                               # runs all 130 end-to-end tests
./dit watch examples/app.dt              # native kqueue hot-reload watcher
```

### Linux / Windows / macOS (portable LLVM IR bootstrap)

```sh
clang -O3 -x ir compiler/ditc.ll -o ditc
printf '%s\n' 'f0 ii>i +01' | ./ditc > add.ll
clang -O3 -x ir -c add.ll -o add.o
```

### Linux ARM64 & x86_64 (no `clang`, no `libc`)

```sh
./ditc-linux < examples/loop.dt > loop.s        # ARM64 (compiler/ditc-linux-arm64.dt)
./ditc-x86_64 < examples/loop.dt > loop.s       # x86_64 (compiler/ditc-linux-x86_64.dt)
as -o loop.o loop.s && ld -o loop loop.o && ./loop
```

## Examples

### Hello World (`examples/hello.dt` — 23 bytes)

```text
f0 >v@i P"Hello, Dit!\n"
```

### While Loop (`examples/loop.dt` — 47 bytes)

```text
f0 >v@i S L0#1 S L1#0 S W<0#6 S L1+10 L0+0#1 p 1
```

Rendered for humans (`dit render examples/loop.dt examples/loop.dt.map`):

```rust
fn main() -> () /* @i */ {
    let i = 1;
    let sum = 0;
    while i < 6 { let sum = sum + i;
    let i = i + 1 };
    println(sum)
}
```

### Common One-Liners

```text
f0 >v@f R"examples/hello.dt"                      # read file to stdout
f0 >v@f S O"out.txt" "hi!\n" R"out.txt"           # write then read file
f0 >v@i I                                         # pipe stdin -> stdout
f0 >v@i S p a A                                   # print argc and argv[1]
f0 >v@it p T                                      # print Unix timestamp
f0 >v@i S [#0 #42 S [#1 #58 p +]#0 ]#1            # bounds-checked array -> 100
```

## CLI Commands

| Command | Purpose |
|---|---|
| `./dit run <file.dt>` | Check, compile, link, and execute a native binary |
| `./dit build [--lib] <file.dt> [out]` | Compile a standalone binary (or `.o` without `_main`) |
| `./dit check [--json] [file.dt]` | Validate syntax, types, effects, moves, and slot bounds |
| `./dit test [file.dt]` | Run inline `t<id>` assertions (or full suite if omitted) |
| `./dit watch <file.dt>` | Native `kqueue` hot-reload watcher |
| `./dit init \| list \| add \| lock \| verify` | Local project manifest (`dit.toml`), imports, and SHA-256 `dit.lock` |
| `./dit cross <target> <file.dt> <out>` | Cross-compile via LLVM IR + `clang --target=...` |
| `./dit ffi <mod.dt> <drv.c> <out> ...` | Link Dit `--lib` with a C driver or native libs (e.g. `-lsqlite3`) |
| `./dit mono <file.dt>` | Monomorphize generics (`A`/`B`) & minimal traits (`T`/`I`) |
| `./dit lsp` | Start minimal stdio LSP server |
| `./dit map [file.dt]` / `show <id> [file.dt]` | Inspect compact signatures or a single function `f<id>` |
| `./dit compact` / `expand` | Convert between `.dt` and `.dtu` |
| `./dit render` / `pack [--map out.dt.map]` | Convert between `.dt` and human-editable Rust-like code |
| `./dit compile [--lib] [file.dt]` | Emit native macOS ARM64 assembly (`.s`) |
| `./dit llvm [--lib] [file.dt]` | Emit portable LLVM IR (`.ll`) |
| `./dit guide` / `version` | Print AI-agent cheat sheet / version (`0.13.0-alpha`) |

## For AI Agents

- **Entry point:** Read [`skills/dit/SKILL.md`](skills/dit/SKILL.md) or run `build/dit guide`.
- **Save context:** Use `dit map` and `dit show <id>` before reading full files.
- **Verify edits:** Always run `dit check --json <file.dt>` and check `"ok":true`.
- **Effects (after return type, omit if pure):** `@i` stdio/stdin/argv, `@f` filesystem, `@t` clock, `@n` TCP/HTTP.
- **Syntax essentials:** Prefix notation. `f<id> <params>><ret>[@eff] <body>`. Slots `0`–`7`, literals `#<n>`, calls `c<id>`, `S` seq, `L` let, `W` while, `~` if/else, `M` move, `H` alloc, `[`/`]` array, `:`/`.` struct, `V`/`^`/`l` fixed Vec, `D`/`G`/`g`/`l` dynamic Vec, `E`/`e`/`d` enum, `q`/`w` byte I/O, `P`/`p`/`I`/`R`/`O`/`T`/`N`/`Z` syscalls.
- **Key files:**
  - `src/dit.s` — pure macOS ARM64 stage-0 compiler
  - `compiler/ditc.dt` — fixed-point self-hosted compiler (emits LLVM IR, enforces `@i/@f/@t`)
  - `compiler/ditc.ll` — committed portable LLVM IR bootstrap
  - `compiler/ditc-linux-arm64.dt` — pure Linux AArch64 ELF64 backend
  - `compiler/ditc-linux-x86_64.dt` — pure Linux x86_64 ELF64 backend
  - `tools/dit-watch.s` — native `kqueue` file watcher · `tools/dit-lsp.py` — minimal stdio LSP · `tools/dit-pkg.sh` — module helper
  - `std/string.dt`, `std/hashmap.dt`, `std/i64.dt`, `std/fixed.dt`, `std/result.dt`, `std/task.dt` — standard library modules
  - [SPEC.md](SPEC.md) — language spec · [ROADMAP.md](ROADMAP.md) — progress · [docs/DESIGN_V1.md](docs/DESIGN_V1.md) — v1.0 design

## Benchmarks

Measured on **Apple Silicon (macOS ARM64)**. Workloads A & B report best of 7 runs (both print `50005000`); C–E report median Peak RSS / latency on the methodology noted below each heading.

### Workload A — Recursion `sum_to(10000, 0) × 5000`

| Compiler | Source | Binary | Runtime | Rating |
|---|---:|---:|---:|---:|
| Dit native (`build/dit`) | 105 B | 16.5 KB | 6.03 ms | ★★★★★ |
| Rust (`-O`) | 137 B | 456.5 KB | 6.32 ms | ★★★★☆ |
| Go (`1.26.4`) | 172 B | 2,434.1 KB | 266.43 ms | ★★☆☆☆ |

### Workload B — Tight `while` loop `sum(1..10000) × 500`

| Compiler | Source | Binary | Runtime | Rating |
|---|---:|---:|---:|---:|
| ditc (self-hosted) + `clang -O3` | 103 B | 32.7 KB | 5.67 ms | ★★★★★ |
| Rust (`-O`) | 121 B | 456.5 KB | 6.61 ms | ★★★★☆ |
| Dit native (`build/dit`) | 103 B | 16.5 KB | 8.38 ms | ★★★★☆ |
| Go (`1.26.4`) | 131 B | 2,434.0 KB | 10.36 ms | ★★★☆☆ |

### Workload C — Dynamic `Vec(1000)` push+sum × 200 (RAII scope `k`, Peak RSS)

| Compiler | Source | Binary | Peak RSS | Runtime | Rating |
|---|---:|---:|---:|---:|---:|
| ditc + `clang -O3` | 166 B | 33.5 KB | 1,376 KB | 7.84 ms | ★★★★★ |
| Dit native (`tail-ext`) | 166 B | 16.5 KB | 1,376 KB | 7.98 ms | ★★★★★ |
| Rust (`-O`) | 187 B | 456.4 KB | 1,520 KB | 8.86 ms | ★★★★☆ |
| Go (`1.26.4`) | 197 B | 2,434.1 KB | 4,192 KB | 10.36 ms | ★★★☆☆ |

### Workload D — Dynamic `Vec(16 → 200,000 i32)` (~800 KB, > 256 KB, Peak RSS)

| Compiler | Source | Binary | Peak RSS | Runtime | Rating |
|---|---:|---:|---:|---:|---:|
| ditc + `clang -O3` | 130 B | 33.5 KB | 2,160 KB | 6.77 ms | ★★★★★ |
| Dit native (`tail-ext`) | 130 B | 16.5 KB | 2,144 KB | 8.50 ms | ★★★★★ |
| Rust (`-O`) | 169 B | 456.4 KB | 2,384 KB | 12.15 ms | ★★★★☆ |
| Go (`1.26.4`) | 175 B | 2,434.1 KB | 8,912 KB | 12.06 ms | ★★★☆☆ |

### Workload E — HTTP/1.1 JSON API (`fast_api.dt`, zero-copy `Q`, 4 pre-fork workers + Keep-Alive)

Raw TCP loopback, `TCP_NODELAY`, `-dead_strip` + `strip -x`, median of 5 runs (idle CPU), 2,000 reqs (1-conn) & 8,000 reqs (4-conn parallel):

| Server | Binary | 1-Conn Keep-Alive | p50 / p99 | 4-Conn Parallel | Total RSS | Rating |
|---|---:|---:|---:|---:|---:|---:|
| Dit `fast_api` (`Q` zero-copy) | 16.6 KB | 21,486 req/s | 0.040 / 0.156 ms | 26,439 req/s | 1,568 KB (4p) | ★★★★★ |
| Rust `std::net` (thr KA) | 501.6 KB | 21,706 req/s | 0.036 / 0.114 ms | 26,340 req/s | 1,552 KB (1p) | ★★★★★ |
| Go `net/http` (grtn KA) | 7,748.0 KB | 15,814 req/s | 0.058 / 0.192 ms | 16,865 req/s | 18,256 KB (1p) | ★★★☆☆ |

> *Note:* On `sum_to`, Dit native triggers its `O(1)` closed-form reduction (matching LLVM's Gauss-series optimization on Rust). On the raw `while` loop, `Dit native` runs all 5M iterations directly using fused register peepholes (`try_emit_fused_while_cond` + `try_emit_fused_let`, zero LLVM), beating Go in a 16.8 KB binary, while `ditc` + `clang -O3` gets full LLVM `-O3` optimization. On dynamic `Vec` workloads, `dit_mem` uses OS virtual address reservation (512 MB `PROT_NONE`, zero physical RAM overhead) with in-place `mprotect` commits and tail-extend (`ptr + cap == dit_hp`). On HTTP/1.1, `fast_api.dt` (753 B source) uses zero-copy `Q` sends directly from `__TEXT,__const` and pre-forks 4 OS workers sharing the listening socket with zero C/libc (note: Go `net/http` includes a full HTTP/1.1+HTTP/2+TLS stack).

## Status

Dit is an active **alpha (`v0.13.0-alpha`)** with **124/124 end-to-end tests passing**. It is not yet recommended for production workloads.

## License

MIT License — see [LICENSE](LICENSE).

## Disclaimer

All rights and copyrights to *Adit Sopo Jarwo* belong to MD Animation (a subsidiary of PT MD Entertainment Tbk), within its production and distribution ecosystem. This project is an independent, non-affiliated open-source software endeavor and makes no claim of ownership over the character, artwork, or trademarked intellectual property referenced above.
