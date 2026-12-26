# Dit Typed IR v1

This document specifies the exact supported subset and the JSON IR schema of
`tools/dit_ir.py`, a zero-dependency Python 3 reference frontend for the Dit
language. It parses a core subset of `.dt` source into an explicit typed IR
and emits JSON. Tests live in `tests/test_dit_ir.py`.

The frontend is a standalone reference implementation. It does not integrate
with, invoke, or modify the assembly compiler (`src/dit.s`), the self-hosted
compiler (`compiler/ditc.dt`), or any other build target. Known behavioral
differences from the single-pass checker in `src/dit.s` are listed in
[Deviations](#10-deviations-from-srcdits-checker); some are stricter, some
are simply different, and the list is not claimed to be exhaustive of every
possible input.

## 1. Source Layout

- One function declaration per line. Expressions never cross a newline.
- Full-line comments: a line whose first non-whitespace character is `#` is
  skipped. There are no trailing comments; any token after a function body
  is an error.
- Top level accepts only `f<id>` declarations and `#` comment lines.
  `u` (imports) and `t` (test assertions) are rejected with
  `unsupported_syntax`.
- Whitespace: spaces, tabs, and `\r` separate tokens inside a line;
  newlines terminate lines. CRLF files are accepted.
- Tokens are self-delimiting, so spaces between them are optional:
  `f0 ii>i +01` and `f0 ii>i+01` parse identically.

## 2. Supported Subset

### 2.1 Function Declarations

```text
f<id> <param_types>><return_type>[@<effects>] <body_expr>
```

- `<id>`: decimal, `0..63` (`invalid_function_id` otherwise).
- `<param_types>`: 0 to 4 types (`invalid_arity` above 4). Each type is an
  optional `?` or `!` wrapper followed by a base type.
- `<return_type>`: one type, same shape as a parameter type.
- Base types: `i` (i32), `I` (i64), `u` (u32), `U` (u64), `b` (bool),
  `s` (String), `v` (unit). Any other character is `invalid_type`.
- `<effects>`: optional `@` followed by one or more of `i`, `f`, `t`, `n`,
  `m`, terminated by whitespace. Duplicates are removed, order preserved.
  Any other character is `invalid_effect`. No `@` means pure.
- Duplicate `f<id>` declarations are `duplicate_function`.

### 2.2 Expressions

All expressions are prefix notation. Every node carries a source location
and an inferred type.

| Syntax | Node kind | Operands | Type rule |
|---|---|---|---|
| `#<n>` / `#-<n>` | `int` | none | `i`; signed 32-bit range checked |
| `<d>` | `slot` | none | type of slot `d`, see [Slots](#5-slots) |
| `+ <l> <r>` etc. | `binary` | 2 exprs | see [Operators](#23-operators) |
| `+? <l> <r>` etc. | `binary` (checked) | 2 exprs | result wrap becomes `?` |
| `= <l> <r>` etc. | `binary` | 2 exprs | result `b` |
| `S <e1> <e2>` | `seq` | 2 exprs | type of `e2` |
| `L <d> <e>` | `let` | slot digit + expr | `v`; assigns slot `d` |
| `W <cond> <body>` | `while` | 2 exprs | `v`; `cond` must be `b` |
| `~ <cond> <then> <else>` | `if` | 3 exprs | `cond` must be `b`; branches must match |
| `c<id> <args...>` | `call` | arity of `f<id>` | return type of `f<id>` |

### 2.3 Operators

- Arithmetic: `+ - * /`, plus checked forms `+? -? *? /?` (the `?` must be
  adjacent to the operator). Both operands must have identical types and an
  integer base (`i`, `I`, `u`, `U`). Unchecked result: the operand type.
  Checked result: same base, wrap `?`.
- Comparison: `= ! < >`. Both operands must have identical types with base
  `i`, `I`, `u`, `U`, or `b`. Result: `b` (unwrapped). A `?` suffix on a
  comparison is a `syntax_error`.
- Operand type mismatches are `type_mismatch`.

### 2.4 Calls

`c<id>` parses exactly as many arguments as the callee's declared arity
(signatures are collected before any body is checked, so forward references
and recursion work).

- Unknown `f<id>`: `unknown_function`.
- Line ends before all arguments are parsed: `arity_mismatch`
  ("expects N arguments, found K").
- Extra expressions after a body that is a single call: `arity_mismatch`
  ("expects N arguments, found M"). Extra tokens anywhere else:
  `syntax_error` ("unexpected tokens after function body").
- Each argument type must equal the corresponding parameter type, else
  `type_mismatch`.
- Effect rule: every effect declared by the callee must be declared by the
  caller, else `effect_error`. Declared effects are used, not inferred
  ones, so the rule composes transitively through signatures.
- The call node's type is the callee's declared return type, and the
  function body's type must equal the declared return type, else
  `type_mismatch` ("return type mismatch").

## 3. Type Representation

```json
{"base": "i", "wrap": null}
```

- `base`: one of `i I u U b s v`.
- `wrap`: `null`, `"?"` (Option), or `"!"` (Result).
- Two types are equal when both fields are equal. In messages, types are
  written compactly, for example `?i`.

## 4. Effects

Effect codes: `@i` (stdio/stdin/argv), `@f` (filesystem), `@t` (clock),
`@n` (network), `@m` (reserved mutable state). Effects declare what a
function may do; declaring an effect with a pure body is allowed. The only
effect checked in this subset is call containment (section 2.4), because no
supported expression performs I/O itself.

## 5. Slots

- Slots are single digits `0..7`. Digits `8` and `9` are always
  `slot_out_of_bounds`.
- A function's parameters occupy slots `0..arity-1` with their declared
  types, wraps included.
- `L <d> <e>` assigns slot `d` the type of `e` and makes slots up to `d`
  visible.
- Slot initialization is flow-sensitive:
  - Straight-line code is checked left to right; an assignment is visible
    to everything that follows it on the same path.
  - `~` checks the condition first, then checks the then and else branches
    from independent copies of the post-condition state. The else branch
    never sees assignments made only in the then branch. After the `~`, a
    slot is definitely initialized only if both branches leave it
    initialized with the same type; otherwise it is treated as not
    definitely initialized.
  - `W` checks the condition first, then checks the body from the
    post-condition state. After the loop, the slot state is the
    agreement-merge of the pre-loop state and the body-out state, so
    assignments made only in the body do not become visible after the loop
    (zero iterations are possible), and a slot whose type the body changes
    is no longer definitely initialized.
  - Loop-carried rule: because the condition and the body are each
    checked once but re-execute every iteration, either one re-typing or
    dropping a slot visible when it starts would make a later iteration
    read a different type than the check assumed. Such loops are rejected
    with `loop_carried_type_change` (the message names whether the
    condition or the body caused it). Same-type (value-only) updates are
    allowed, and slots added along the way are exempt because the
    left-to-right check already forces assign-before-read for them. This
    rule is conservative: it also rejects some loops that would be safe
    in practice, which is the intended direction for a reference checker.
- Reading a slot that is not visible on every path reaching the read is
  `slot_out_of_bounds`; reading a visible slot that is not definitely
  initialized is `uninitialized_slot`.
- This flow sensitivity is an intentional safety improvement over the
  flow-insensitive single pass in `src/dit.s`, not an attempt to mirror it;
  see [Deviations](#10-deviations-from-srcdits-checker).

## 6. IR JSON Schema

Top level (`format` is `"dit-typed-ir"`, `version` is `1`):

```json
{
  "format": "dit-typed-ir",
  "version": 1,
  "ok": true,
  "source": "examples/math.dt",
  "functions": [ "...function entries..." ],
  "errors": []
}
```

- `ok`: `true` when `errors` is empty.
- `source`: the file path, `"<stdin>"`, or a caller-provided name.
- `functions`: one entry per function whose signature and body both checked
  cleanly. Functions with errors are omitted and explained in `errors`.
- `errors`: structured errors, see [section 7](#7-errors).

Function entry:

```json
{
  "id": 1,
  "loc": {"line": 2, "column": 1, "offset": 11},
  "params": [{"slot": 0, "type": {"base": "i", "wrap": null}}],
  "return_type": {"base": "i", "wrap": null},
  "effects": ["i"],
  "body": { "...expression node..." }
}
```

Expression nodes. Every node has `kind`, `type`, and `loc`; additional
fields per kind:

| kind | Extra fields |
|---|---|
| `int` | `value` (number) |
| `slot` | `slot` (number) |
| `binary` | `op` (`+ - * / = ! < >`), `checked` (boolean), `lhs`, `rhs` |
| `seq` | `first`, `second` |
| `let` | `slot` (number), `value` |
| `while` | `cond`, `body` |
| `if` | `cond`, `then`, `else` |
| `call` | `fn` (number), `args` (array) |

`loc` is `{"line": L, "column": C, "offset": O}` with 1-based line and
column, 0-based offset, pointing at the node's first character (the
operator, keyword, digit, `#`, or `c`).

Example. Source `f0 ii>i +01` produces body:

```json
{
  "kind": "binary",
  "op": "+",
  "checked": false,
  "lhs": {"kind": "slot", "slot": 0, "type": {"base": "i", "wrap": null},
          "loc": {"line": 1, "column": 10, "offset": 9}},
  "rhs": {"kind": "slot", "slot": 1, "type": {"base": "i", "wrap": null},
          "loc": {"line": 1, "column": 11, "offset": 10}},
  "type": {"base": "i", "wrap": null},
  "loc": {"line": 1, "column": 9, "offset": 8}
}
```

## 7. Errors

Error entry:

```json
{
  "code": "type_mismatch",
  "message": "return type mismatch: expected b, got i",
  "loc": {"line": 1, "column": 9, "offset": 8},
  "fn": 0
}
```

- `code`, `message`, `loc`: always present.
- `fn`: the enclosing function id, present when the error is inside a
  function body or signature.
- `feature`: present on `unsupported_syntax`, naming the rejected feature.

Error codes:

| code | Meaning |
|---|---|
| `syntax_error` | Malformed input: bad token, missing `>`, missing digits, leftover tokens, i32 overflow, unexpected end of line/input |
| `unsupported_syntax` | Valid Dit outside the supported subset; `feature` names it |
| `invalid_type` | Unknown type code in a signature |
| `invalid_effect` | Unknown effect code after `@` |
| `invalid_function_id` | `f`/`c` id outside `0..63` |
| `invalid_arity` | Declaration with more than 4 parameters |
| `duplicate_function` | Two declarations of the same `f<id>` |
| `unknown_function` | `c<id>` with no matching declaration |
| `arity_mismatch` | Call with too few or too many arguments |
| `type_mismatch` | Operand, argument, branch, condition, or return type mismatch |
| `effect_error` | Callee effects not declared by the caller |
| `slot_out_of_bounds` | Slot digit outside `0..7`, or slot not visible on every path reaching the read |
| `uninitialized_slot` | Visible slot that is not definitely initialized on every path |
| `nesting_too_deep` | Expression nesting beyond 200 levels, or the interpreter recursion limit was hit |
| `loop_carried_type_change` | `W` condition or body re-types or drops a slot visible when it starts |

Errors are collected across functions: a failure in one function does not
stop checking of the others, but only the first error per function is
reported. A call to a function whose signature failed is reported as
`unknown_function`.

## 8. CLI

```sh
python3 tools/dit_ir.py <file.dt>     # full typed IR JSON on stdout
python3 tools/dit_ir.py --check <file.dt>  # summary: ok, function_count, errors
python3 tools/dit_ir.py -             # read source from stdin
python3 tests/test_dit_ir.py          # run the test suite
```

Exit codes: `0` when `ok` is true, `1` when any error was recorded, `2` for
usage errors and unreadable files. `--check` emits the same envelope with
`function_count` instead of `functions`.

## 9. Explicitly Unsupported Syntax

Anything not listed in section 2 is rejected with `unsupported_syntax` and
a `feature` name, never silently accepted or mis-parsed:

- Top level: `u` imports, `t` test assertions.
- Syscalls: `P` `p` `I` `q` `w` `a` `A` `R` `O` `T` `N` `Z` `B` `Y` `r` `s`
  `x` (the last five are the socket opcodes: listen, accept, recv, send,
  close).
- Memory and data: `H` `k` `K` `[` `]` `:` `.` `V` `^` `l` `D` `G` `g`
  `E` `e` `d` `M` `b` (string literal copy into `dit_mem`).

Consequently most files in `examples/` and `std/` do not parse under this
subset (they use `p`, `P`, `H`, and friends); the rejections are the
intended, explicit behavior.

## 10. Deviations from src/dit.s's Checker

Known behavioral differences from the single-pass checker in `src/dit.s`.
Every entry was verified against the source of `src/dit.s`; the list is not
claimed to be exhaustive of every possible input.

1. Unknown callees are `unknown_function` errors; the reference defaults
   their arity to 2 and types them as a wildcard.
2. Call results have exact types, so argument, return, and branch types are
   fully checked; the reference single pass uses a `*` wildcard for calls.
3. Arithmetic requires integer base types and comparison requires integer
   or bool bases; the reference only requires both operands to match, so it
   accepts arithmetic and comparison on `v` (unit) and `s` operands, for
   example `f0 vv>v +01` and `f0 vv>b =01`. This frontend rejects both with
   `type_mismatch`.
4. `W` and `~` conditions must be unwrapped `b`; the reference checks only
   the base type for `W`.
5. Leftover tokens after a function body are errors; the reference skips
   to end of line.
6. Slot initialization is flow-sensitive (section 5); the reference is a
   flow-insensitive single pass in which an `L` inside a then-branch is
   visible in the else branch and after a `W`. The reference therefore
   accepts `f0 b>i ~0 S L1#5 1 1` and `f0 b>i S W0 L1#5 1`; this frontend
   rejects both with `slot_out_of_bounds`. This is an intentional safety
   improvement. The loop-carried rule of section 5 additionally rejects
   conditions or bodies that re-type entry-visible slots, for example
   `f0 i>v W<0#3 S +0#1 L0=#1#1`, which the reference's single pass
   accepts. Reading a never-initialized slot is `uninitialized_slot`,
   and maximum arity 4 is enforced (the reference checker accepts up to 10
   parameters).
7. Wrap tracking through slots differs in both directions. This frontend
   keeps the full `{base, wrap}` type in slot types; the reference stores
   only the base byte in `cur_ptypes` (`strb w0, [x26, x3]` in its `L`
   handler) and returns wrap 0 on every slot read (`mov w1, #0` in its slot
   path). Consequently `f0 ?i>?i 0` is accepted here but rejected by the
   reference (slot read `i` against declared `?i`), while `f0 ?i>i 0` is
   rejected here with `return type mismatch` but accepted by the reference
   (slot read `i` against declared `i`). Full wrap tracking is kept because
   it is more precise.
8. Digit runs are required and bounded. The reference `parse_i32_dec`
   accepts an empty digit run as 0, so it reads `f>i #1` as function `f0`
   and `f0 >i #` as the literal 0, and it accumulates digits with 32-bit
   wraparound (no range check). This frontend requires at least one digit
   (`syntax_error`), range-checks literals to signed 32-bit, and bounds
   significant digit runs (after leading zeros) before integer conversion
   (2 digits for ids, 10 for literals) so oversized inputs produce
   structured errors instead of tracebacks.
9. Call effect containment is enforced; the reference single-pass checker
   does not check effects on calls.
10. `t` lines are rejected as `unsupported_syntax`; the reference check
    skips them silently. `u` lines are `unsupported_syntax` here; the
    reference check reports a syntax error for them unless imports were
    resolved by a separate pass.

## 11. Limitations

- Function bodies must fit on one line, matching the reference toolchain.
- No imports: multi-file programs are out of scope.
- Expression nesting is bounded at 200 levels; deeper input is rejected
  with a structured `nesting_too_deep` error (exit 1), and `RecursionError`
  is caught at the function boundary as a backstop, so adversarial input
  produces JSON errors rather than tracebacks. Digit runs in literals and
  function ids are bounded before integer conversion for the same reason.
- The no-retype/no-drop rule of section 5 applies to both the loop
  condition and the body. Each is still checked only once; the rules
  constrain final slot states, and mid-execution behavior relies on the
  left-to-right assign-before-read discipline rather than a fixed-point
  dataflow proof. The rules are conservative and reject some loops that
  would be safe in practice.
- Flow sensitivity covers slot initialization and types only; it is not a
  full soundness proof for the subset, and no such claim is made.
- The IR is an analysis product only; no code generation is performed.
