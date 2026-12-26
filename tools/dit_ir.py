#!/usr/bin/env python3
"""Reference frontend for the Dit language core subset (typed IR v1).

Parses a documented core subset of Dit .dt source into an explicit typed IR
and emits JSON. The exact supported subset, the type and effect rules, and
the IR schema are specified in docs/TYPED_IR_V1.md. Zero dependencies,
Python 3 standard library only.

This is a standalone reference implementation. It does not integrate with,
invoke, or modify the assembly compiler (src/dit.s) or the self-hosted
compiler (compiler/ditc.dt).

Usage:
    python3 tools/dit_ir.py [--check] <file.dt | ->
"""

import bisect
import json
import sys

FORMAT = "dit-typed-ir"
VERSION = 1

BASE_TYPES = frozenset("iIuUbsv")
INTEGER_TYPES = frozenset("iIuU")
COMPARABLE_TYPES = frozenset("iIuUb")
EFFECT_CODES = frozenset("iftnm")
MAX_FN_ID = 63
MAX_ARITY = 4
MAX_SLOT = 7
I32_MIN = -(2 ** 31)
I32_MAX = 2 ** 31 - 1

# Robustness bounds. Digit runs are bounded before int() so oversized
# inputs cannot hit the interpreter's integer-string conversion limit,
# and expression nesting is bounded well below the recursion limit so
# adversarial input yields structured errors instead of tracebacks.
MAX_ID_DIGITS = 2        # significant digits; function ids are 0..63
MAX_LITERAL_DIGITS = 10  # significant digits; i32 needs at most 10
MAX_EXPR_DEPTH = 200

ERR_SYNTAX = "syntax_error"
ERR_UNSUPPORTED = "unsupported_syntax"
ERR_INVALID_TYPE = "invalid_type"
ERR_INVALID_EFFECT = "invalid_effect"
ERR_INVALID_FN_ID = "invalid_function_id"
ERR_INVALID_ARITY = "invalid_arity"
ERR_DUPLICATE_FN = "duplicate_function"
ERR_UNKNOWN_FN = "unknown_function"
ERR_ARITY = "arity_mismatch"
ERR_TYPE = "type_mismatch"
ERR_EFFECT = "effect_error"
ERR_SLOT_OOB = "slot_out_of_bounds"
ERR_SLOT_UNINIT = "uninitialized_slot"
ERR_NESTING = "nesting_too_deep"
ERR_LOOP_CARRIED = "loop_carried_type_change"

ARITH_OPS = frozenset("+-*/")
CMP_OPS = frozenset("=!<>")
DIGITS = frozenset("0123456789")

# Expression-leading characters that are valid Dit but outside this
# frontend's supported subset, mapped to a human-readable feature name.
UNSUPPORTED_EXPR = {
    "P": 'print string (P"...")',
    "p": "print integer (p <expr>)",
    "I": "stdin to stdout filter (I)",
    "q": "read byte from stdin (q)",
    "w": "write byte to stdout (w <expr>)",
    "a": "argument count (a)",
    "A": "print argv[1] (A)",
    "R": 'read file (R"<path>")',
    "O": 'write file (O"<path>" "<data>")',
    "T": "unix epoch seconds (T)",
    "N": "TCP socket probe (N)",
    "Z": "HTTP server (Z <port>)",
    "H": "arena allocation (H <count>)",
    "k": "RAII arena scope (k <expr>)",
    "K": "fused 64-bit mul-div (K <a> <b> <c>)",
    "[": "array store ([ <idx> <val>])",
    "]": "array load (] <idx>)",
    ":": "struct field store (:<f> <base> <val>)",
    ".": "struct field load (.<f> <base>)",
    "V": "fixed Vec new (V <cap>)",
    "^": "fixed Vec push (^ <vec> <val>)",
    "l": "Vec length (l <vec>)",
    "D": "dynamic Vec new (D <cap>)",
    "G": "dynamic Vec push (G <vec> <val>)",
    "g": "dynamic Vec get (g <vec> <idx>)",
    "E": "enum construct (E <tag> <payload>)",
    "e": "enum tag load (e <val>)",
    "d": "enum payload load (d <val>)",
    "M": "ownership move (M <slot>)",
    "B": "TCP listen (B <port>)",
    "Y": "TCP accept (Y <listen_fd>)",
    "r": "TCP recv (r <fd> <buf_idx> <max_len>)",
    "s": "TCP send (s <fd> <buf_idx> <len>)",
    "x": "close socket/fd (x <fd>)",
    "b": 'copy string literal into dit_mem (b <buf_idx> "<str>")',
}

USAGE = "usage: python3 tools/dit_ir.py [--check] <file.dt | ->"


def make_type(base, wrap=None):
    return {"base": base, "wrap": wrap}


def format_type(t):
    return (t["wrap"] or "") + t["base"]


def describe(ch):
    return "end of line" if ch == "" else repr(ch)


def plural(count, noun):
    return noun if count == 1 else noun + "s"


class DitError(Exception):
    """Control flow: carries one recorded error, aborts the current unit."""

    def __init__(self, error):
        super().__init__(error["message"])
        self.error = error


class FnContext:
    """Per-function body-checking state: slot types, visibility, effects."""

    def __init__(self, signature):
        self.fn_id = signature["id"]
        self.effects = signature["effects"]
        self.slot_types = {}
        for param in signature["params"]:
            self.slot_types[param["slot"]] = param["type"]
        self.visible_slots = len(signature["params"])

    def snapshot(self):
        return (dict(self.slot_types), self.visible_slots)

    def restore(self, state):
        self.slot_types = dict(state[0])
        self.visible_slots = state[1]


def merge_slot_states(a, b):
    """Agreement merge of two slot states, for ~ branches and W loops.

    A slot survives only when both states initialize it with the same
    type, and visibility is the smaller of the two. Neither outgoing
    state is guaranteed to execute (the other ~ branch, or zero loop
    iterations), so anything only one state establishes is dropped.
    """
    types_a, visible_a = a
    types_b, visible_b = b
    merged = {slot: t for slot, t in types_a.items()
              if types_b.get(slot) == t}
    return (merged, min(visible_a, visible_b))


class Parser:
    def __init__(self, text, source_name):
        self.text = text
        self.length = len(text)
        self.pos = 0
        self.source_name = source_name
        self.errors = []
        self.signatures = []
        self.fn_by_id = {}
        # Speculative parsing (leftover-token detection) must not record
        # errors or the real diagnostic would be duplicated.
        self.speculative = False
        self.depth = 0
        self.line_starts = [0]
        for index, ch in enumerate(text):
            if ch == "\n":
                self.line_starts.append(index + 1)

    def loc(self, pos):
        line_index = bisect.bisect_right(self.line_starts, pos) - 1
        return {
            "line": line_index + 1,
            "column": pos - self.line_starts[line_index] + 1,
            "offset": pos,
        }

    def eof(self):
        return self.pos >= self.length

    def peek(self):
        return self.text[self.pos] if self.pos < self.length else ""

    def at_eol(self):
        return self.pos >= self.length or self.text[self.pos] == "\n"

    def skip_hspace(self):
        while self.pos < self.length and self.text[self.pos] in " \t\r":
            self.pos += 1

    def skip_ws_all(self):
        while self.pos < self.length and self.text[self.pos] in " \t\r\n":
            self.pos += 1

    def skip_to_eol(self):
        while self.pos < self.length and self.text[self.pos] != "\n":
            self.pos += 1

    def fail(self, code, message, pos, fn_id=None, feature=None):
        error = {"code": code, "message": message, "loc": self.loc(pos)}
        if fn_id is not None:
            error["fn"] = fn_id
        if feature is not None:
            error["feature"] = feature
        if not self.speculative:
            self.errors.append(error)
        raise DitError(error)

    def parse_fn_id(self, keyword, fn_id=None):
        start = self.pos
        while self.pos < self.length and self.text[self.pos] in DIGITS:
            self.pos += 1
        if self.pos == start:
            self.fail(ERR_SYNTAX,
                      "expected decimal function id after '%s'" % keyword,
                      start, fn_id)
        # Bound significant digits before int(): the interpreter refuses
        # to convert very long digit strings, and ids never exceed 63.
        digits = self.text[start:self.pos].lstrip("0") or "0"
        if len(digits) > MAX_ID_DIGITS:
            self.fail(ERR_INVALID_FN_ID,
                      "function id too large; range is 0..%d" % MAX_FN_ID,
                      start, fn_id)
        value = int(digits)
        if value > MAX_FN_ID:
            self.fail(ERR_INVALID_FN_ID,
                      "function id %d out of range 0..%d" % (value, MAX_FN_ID),
                      start, fn_id)
        return value

    def parse_type(self, fn_id, what):
        wrap = None
        if self.peek() in ("?", "!"):
            wrap = self.peek()
            self.pos += 1
        if self.at_eol():
            self.fail(ERR_SYNTAX, "expected type code in %s" % what,
                      self.pos, fn_id)
        base = self.peek()
        if base not in BASE_TYPES:
            self.fail(ERR_INVALID_TYPE,
                      "invalid type code %s in %s" % (describe(base), what),
                      self.pos, fn_id)
        self.pos += 1
        return make_type(base, wrap)

    def parse_signature(self):
        """Pass 1: parse one function header; the body is checked later.

        Collecting all signatures before any body is what lets calls be
        checked exactly (arity, argument types, effects, return type)
        instead of the wildcard the single-pass reference checker uses.
        """
        start = self.pos
        self.pos += 1  # consume 'f'
        fn_id = self.parse_fn_id("f")
        if fn_id in self.fn_by_id:
            self.fail(ERR_DUPLICATE_FN, "duplicate function id f%d" % fn_id,
                      start, fn_id)
        self.skip_hspace()
        params = []
        while True:
            if self.at_eol():
                self.fail(ERR_SYNTAX, "expected '>' after parameter types",
                          self.pos, fn_id)
            if self.peek() == ">":
                self.pos += 1
                break
            params.append({"slot": len(params),
                           "type": self.parse_type(fn_id, "parameter types")})
            if len(params) > MAX_ARITY:
                self.fail(ERR_INVALID_ARITY,
                          "function f%d has %d parameters; maximum arity is %d"
                          % (fn_id, len(params), MAX_ARITY), start, fn_id)
        return_type = self.parse_type(fn_id, "return type")
        effects = []
        if self.peek() == "@":
            self.pos += 1
            while not self.at_eol() and self.peek() not in " \t\r":
                ch = self.peek()
                if ch not in EFFECT_CODES:
                    self.fail(ERR_INVALID_EFFECT,
                              "invalid effect code %s" % describe(ch),
                              self.pos, fn_id)
                if ch not in effects:
                    effects.append(ch)
                self.pos += 1
        self.skip_hspace()
        signature = {
            "id": fn_id,
            "loc": self.loc(start),
            "params": params,
            "return_type": return_type,
            "effects": effects,
            "body_pos": self.pos,
            "body": None,
        }
        self.signatures.append(signature)
        self.fn_by_id[fn_id] = signature

    def parse_expr(self, ctx):
        self.skip_hspace()
        if self.at_eol():
            where = "end of input" if self.eof() else "end of line"
            self.fail(ERR_SYNTAX, "unexpected %s; expected expression" % where,
                      self.pos, ctx.fn_id)
        if self.depth >= MAX_EXPR_DEPTH:
            self.fail(ERR_NESTING,
                      "expression nesting deeper than %d levels"
                      % MAX_EXPR_DEPTH, self.pos, ctx.fn_id)
        self.depth += 1
        try:
            return self._parse_expr(ctx)
        finally:
            self.depth -= 1

    def _parse_expr(self, ctx):
        start = self.pos
        ch = self.text[self.pos]
        self.pos += 1
        if ch in DIGITS:
            return self.parse_slot_ref(ctx, ch, start)
        if ch == "#":
            return self.parse_int_literal(ctx, start)
        if ch in ARITH_OPS:
            return self.parse_arith(ctx, ch, start)
        if ch in CMP_OPS:
            return self.parse_comparison(ctx, ch, start)
        if ch == "S":
            first = self.parse_expr(ctx)
            second = self.parse_expr(ctx)
            return {"kind": "seq", "first": first, "second": second,
                    "type": second["type"], "loc": self.loc(start)}
        if ch == "L":
            return self.parse_let(ctx, start)
        if ch == "W":
            return self.parse_while(ctx, start)
        if ch == "~":
            return self.parse_if(ctx, start)
        if ch == "c":
            return self.parse_call(ctx, start)
        if ch in UNSUPPORTED_EXPR:
            feature = UNSUPPORTED_EXPR[ch]
            self.fail(ERR_UNSUPPORTED, "unsupported syntax: %s" % feature,
                      start, ctx.fn_id, feature=feature)
        self.fail(ERR_SYNTAX, "unexpected character %s; expected expression"
                  % describe(ch), start, ctx.fn_id)

    def parse_slot_ref(self, ctx, ch, start):
        slot = int(ch)
        if slot > MAX_SLOT:
            self.fail(ERR_SLOT_OOB,
                      "slot %d out of bounds 0..%d" % (slot, MAX_SLOT),
                      start, ctx.fn_id)
        if slot >= ctx.visible_slots:
            self.fail(ERR_SLOT_OOB,
                      "slot %d is not visible; %d %s in scope"
                      % (slot, ctx.visible_slots,
                         plural(ctx.visible_slots, "slot")),
                      start, ctx.fn_id)
        if slot not in ctx.slot_types:
            self.fail(ERR_SLOT_UNINIT,
                      "slot %d has no type yet; assign it with L first" % slot,
                      start, ctx.fn_id)
        return {"kind": "slot", "slot": slot, "type": ctx.slot_types[slot],
                "loc": self.loc(start)}

    def parse_int_literal(self, ctx, start):
        negative = False
        if self.peek() == "-":
            negative = True
            self.pos += 1
        digits_start = self.pos
        while self.pos < self.length and self.text[self.pos] in DIGITS:
            self.pos += 1
        if self.pos == digits_start:
            self.fail(ERR_SYNTAX,
                      "expected decimal digits after '#%s'"
                      % ("-" if negative else ""), self.pos, ctx.fn_id)
        # Bound significant digits before int() for the same reason as
        # function ids; i32 literals never need more than 10.
        digits = self.text[digits_start:self.pos].lstrip("0") or "0"
        if len(digits) > MAX_LITERAL_DIGITS:
            self.fail(ERR_SYNTAX,
                      "integer literal out of i32 range [%d, %d] "
                      "(too many digits)" % (I32_MIN, I32_MAX),
                      start, ctx.fn_id)
        value = int(digits)
        if negative:
            value = -value
        if value < I32_MIN or value > I32_MAX:
            self.fail(ERR_SYNTAX,
                      "integer literal %d out of i32 range [%d, %d]"
                      % (value, I32_MIN, I32_MAX), start, ctx.fn_id)
        return {"kind": "int", "value": value, "type": make_type("i"),
                "loc": self.loc(start)}

    def parse_arith(self, ctx, op, start):
        checked = False
        if self.peek() == "?":
            checked = True
            self.pos += 1
        lhs = self.parse_expr(ctx)
        rhs = self.parse_expr(ctx)
        op_text = op + ("?" if checked else "")
        if lhs["type"] != rhs["type"]:
            self.fail(ERR_TYPE,
                      "operand type mismatch for '%s': left %s, right %s"
                      % (op_text, format_type(lhs["type"]),
                         format_type(rhs["type"])), start, ctx.fn_id)
        base = lhs["type"]["base"]
        if base not in INTEGER_TYPES:
            self.fail(ERR_TYPE,
                      "arithmetic operator '%s' requires integer operands, got %s"
                      % (op_text, format_type(lhs["type"])), start, ctx.fn_id)
        result = make_type(base, "?" if checked else lhs["type"]["wrap"])
        return {"kind": "binary", "op": op, "checked": checked, "lhs": lhs,
                "rhs": rhs, "type": result, "loc": self.loc(start)}

    def parse_comparison(self, ctx, op, start):
        if self.peek() == "?":
            self.fail(ERR_SYNTAX,
                      "checked suffix '?' is only valid on arithmetic "
                      "operators, not '%s?'" % op, self.pos, ctx.fn_id)
        lhs = self.parse_expr(ctx)
        rhs = self.parse_expr(ctx)
        if lhs["type"] != rhs["type"]:
            self.fail(ERR_TYPE,
                      "operand type mismatch for '%s': left %s, right %s"
                      % (op, format_type(lhs["type"]),
                         format_type(rhs["type"])), start, ctx.fn_id)
        if lhs["type"]["base"] not in COMPARABLE_TYPES:
            self.fail(ERR_TYPE,
                      "comparison operator '%s' requires integer or bool "
                      "operands, got %s" % (op, format_type(lhs["type"])),
                      start, ctx.fn_id)
        return {"kind": "binary", "op": op, "checked": False, "lhs": lhs,
                "rhs": rhs, "type": make_type("b"), "loc": self.loc(start)}

    def parse_let(self, ctx, start):
        if self.at_eol():
            self.fail(ERR_SYNTAX, "expected slot digit after 'L'",
                      self.pos, ctx.fn_id)
        ch = self.peek()
        if ch not in DIGITS:
            self.fail(ERR_SYNTAX, "expected slot digit after 'L', got %s"
                      % describe(ch), self.pos, ctx.fn_id)
        self.pos += 1
        slot = int(ch)
        if slot > MAX_SLOT:
            self.fail(ERR_SLOT_OOB,
                      "slot %d out of bounds 0..%d" % (slot, MAX_SLOT),
                      start, ctx.fn_id)
        value = self.parse_expr(ctx)
        # Straight-line code is checked left to right. ~ and W merge slot
        # states by agreement afterwards, so assignments made only on one
        # branch or only in a loop body do not leak (docs/TYPED_IR_V1.md
        # section 5).
        ctx.slot_types[slot] = value["type"]
        ctx.visible_slots = max(ctx.visible_slots, slot + 1)
        return {"kind": "let", "slot": slot, "value": value,
                "type": make_type("v"), "loc": self.loc(start)}

    def check_loop_carried(self, before, after, start, ctx, part):
        """Reject re-typing or dropping slots visible before a loop part.

        The condition and the body both re-execute every iteration, so each
        must preserve the types of the slots visible when it starts;
        otherwise a later iteration would read a different type than the
        single check assumed. Slots added along the way are exempt: the
        left-to-right check already forces assign-before-read for them.
        Same-type updates are value-only and allowed.
        """
        before_types, _ = before
        after_types, _ = after
        for slot, entry_type in before_types.items():
            if after_types.get(slot) != entry_type:
                seen = (format_type(after_types[slot])
                        if slot in after_types else "uninitialized")
                self.fail(ERR_LOOP_CARRIED,
                          "while %s changes slot %d from %s to %s across "
                          "iterations; loop-carried type changes are rejected"
                          % (part, slot, format_type(entry_type), seen),
                          start, ctx.fn_id)

    def parse_while(self, ctx, start):
        pre_cond = ctx.snapshot()
        cond = self.parse_expr(ctx)
        if cond["type"] != make_type("b"):
            self.fail(ERR_TYPE, "while condition must be b, got %s"
                      % format_type(cond["type"]), cond["loc"]["offset"],
                      ctx.fn_id)
        post_cond = ctx.snapshot()
        self.check_loop_carried(pre_cond, post_cond, start, ctx, "condition")
        body = self.parse_expr(ctx)
        body_state = ctx.snapshot()
        self.check_loop_carried(post_cond, body_state, start, ctx, "body")
        # Zero iterations are possible, so the state after the loop is the
        # agreement-merge of the post-condition and body-out states:
        # assignments made only in the body do not become visible after
        # the loop.
        ctx.restore(merge_slot_states(post_cond, body_state))
        return {"kind": "while", "cond": cond, "body": body,
                "type": make_type("v"), "loc": self.loc(start)}

    def parse_if(self, ctx, start):
        cond = self.parse_expr(ctx)
        if cond["type"] != make_type("b"):
            self.fail(ERR_TYPE, "if condition must be b, got %s"
                      % format_type(cond["type"]), cond["loc"]["offset"],
                      ctx.fn_id)
        incoming = ctx.snapshot()
        then = self.parse_expr(ctx)
        then_state = ctx.snapshot()
        # The else branch is checked from an independent copy of the
        # incoming state, so it never sees then-only assignments.
        ctx.restore(incoming)
        otherwise = self.parse_expr(ctx)
        else_state = ctx.snapshot()
        if then["type"] != otherwise["type"]:
            self.fail(ERR_TYPE, "branch type mismatch: then %s, else %s"
                      % (format_type(then["type"]),
                         format_type(otherwise["type"])), start, ctx.fn_id)
        # A slot is definitely initialized after the ~ only when both
        # branches leave it initialized with the same type.
        ctx.restore(merge_slot_states(then_state, else_state))
        return {"kind": "if", "cond": cond, "then": then, "else": otherwise,
                "type": then["type"], "loc": self.loc(start)}

    def parse_call(self, ctx, start):
        callee_id = self.parse_fn_id("c", ctx.fn_id)
        callee = self.fn_by_id.get(callee_id)
        if callee is None:
            self.fail(ERR_UNKNOWN_FN, "call to undefined function f%d"
                      % callee_id, start, ctx.fn_id)
        arity = len(callee["params"])
        args = []
        for index in range(arity):
            self.skip_hspace()
            if self.at_eol():
                self.fail(ERR_ARITY, "c%d expects %d %s, found %d"
                          % (callee_id, arity, plural(arity, "argument"),
                             index), self.pos, ctx.fn_id)
            arg = self.parse_expr(ctx)
            expected = callee["params"][index]["type"]
            if arg["type"] != expected:
                self.fail(ERR_TYPE, "argument %d of c%d: expected %s, got %s"
                          % (index, callee_id, format_type(expected),
                             format_type(arg["type"])),
                          arg["loc"]["offset"], ctx.fn_id)
            args.append(arg)
        missing = [e for e in callee["effects"] if e not in ctx.effects]
        if missing:
            self.fail(ERR_EFFECT,
                      "call to f%d requires %s %s not declared by f%d"
                      % (callee_id, plural(len(missing), "effect"),
                         " ".join("@" + e for e in missing), ctx.fn_id),
                      start, ctx.fn_id)
        return {"kind": "call", "fn": callee_id, "args": args,
                "type": callee["return_type"], "loc": self.loc(start)}

    def check_body_end(self, ctx, body):
        """Reject leftover tokens after the body expression.

        Extra expressions after a top-level call mean the call site passed
        more arguments than the callee declares; anything else is a plain
        syntax error. Extra tokens are parsed speculatively so a malformed
        tail reports syntax_error instead of a misleading arity error.
        """
        self.skip_hspace()
        if self.at_eol():
            return
        extra_start = self.pos
        saved_pos = self.pos
        extras = 0
        clean = True
        self.speculative = True
        try:
            while True:
                self.skip_hspace()
                if self.at_eol():
                    break
                self.parse_expr(ctx)
                extras += 1
        except DitError:
            clean = False
        finally:
            self.speculative = False
            self.pos = saved_pos
        if clean and extras > 0 and body["kind"] == "call":
            arity = len(body["args"])
            self.fail(ERR_ARITY, "c%d expects %d %s, found %d"
                      % (body["fn"], arity, plural(arity, "argument"),
                         arity + extras), extra_start, ctx.fn_id)
        self.fail(ERR_SYNTAX, "unexpected tokens after function body",
                  extra_start, ctx.fn_id)

    def check_bodies(self):
        """Pass 2: parse and type-check each function body."""
        for signature in self.signatures:
            ctx = FnContext(signature)
            self.pos = signature["body_pos"]
            self.depth = 0
            try:
                body = self.parse_expr(ctx)
                self.check_body_end(ctx, body)
                expected = signature["return_type"]
                if body["type"] != expected:
                    self.fail(ERR_TYPE,
                              "return type mismatch: expected %s, got %s"
                              % (format_type(expected),
                                 format_type(body["type"])),
                              body["loc"]["offset"], signature["id"])
                signature["body"] = body
            except DitError:
                pass
            except RecursionError:
                # Backstop behind the explicit depth bound: never let an
                # interpreter recursion failure escape as a traceback.
                self.errors.append({
                    "code": ERR_NESTING,
                    "message": "expression nesting too deep "
                               "(interpreter recursion limit hit)",
                    "loc": self.loc(self.pos),
                    "fn": signature["id"],
                })

    def run(self):
        """Pass 1 over the top level, then pass 2 over the bodies."""
        self.skip_ws_all()
        while not self.eof():
            ch = self.peek()
            try:
                if ch == "#":
                    self.skip_to_eol()
                elif ch == "f":
                    self.parse_signature()
                elif ch == "u":
                    self.fail(ERR_UNSUPPORTED,
                              "unsupported syntax: module import (u <path.dt>)",
                              self.pos, feature="import (u <path.dt>)")
                elif ch == "t":
                    self.fail(ERR_UNSUPPORTED,
                              "unsupported syntax: test assertion (t<id> ...)",
                              self.pos, feature="test assertion (t<id>)")
                else:
                    self.fail(ERR_SYNTAX,
                              "expected 'f<id>' function declaration or '#' "
                              "comment, got %s" % describe(ch), self.pos)
            except DitError:
                pass
            self.skip_to_eol()
            self.skip_ws_all()
        self.check_bodies()
        return self.signatures, self.errors


def parse_source(text, source_name="<string>"):
    """Parse Dit source text and return the typed IR as a JSON-ready dict.

    Dit errors never raise; they are collected in the "errors" list and
    "ok" is False when any error was recorded.
    """
    parser = Parser(text, source_name)
    try:
        signatures, errors = parser.run()
    except RecursionError:
        # Defensive backstop; check_bodies already converts these per
        # function. Keep the never-raise contract even if one escapes.
        signatures = parser.signatures
        errors = parser.errors + [{
            "code": ERR_NESTING,
            "message": "expression nesting too deep "
                       "(interpreter recursion limit hit)",
            "loc": parser.loc(parser.pos),
        }]
    functions = []
    for signature in signatures:
        if signature["body"] is None:
            continue
        functions.append({
            "id": signature["id"],
            "loc": signature["loc"],
            "params": signature["params"],
            "return_type": signature["return_type"],
            "effects": signature["effects"],
            "body": signature["body"],
        })
    return {
        "format": FORMAT,
        "version": VERSION,
        "ok": not errors,
        "source": source_name,
        "functions": functions,
        "errors": errors,
    }


def main(argv):
    args = list(argv[1:])
    check_only = False
    if "--check" in args:
        check_only = True
        args.remove("--check")
    if "--help" in args or "-h" in args:
        print(USAGE)
        return 0
    if len(args) != 1:
        print(USAGE, file=sys.stderr)
        return 2
    path = args[0]
    if path == "-":
        text = sys.stdin.read()
        source_name = "<stdin>"
    else:
        try:
            with open(path, "r", encoding="utf-8") as handle:
                text = handle.read()
        except OSError as exc:
            print("dit_ir: cannot read %s: %s" % (path, exc), file=sys.stderr)
            return 2
        source_name = path
    result = parse_source(text, source_name)
    if check_only:
        result = {
            "format": FORMAT,
            "version": VERSION,
            "ok": result["ok"],
            "source": result["source"],
            "function_count": len(result["functions"]),
            "errors": result["errors"],
        }
    try:
        print(json.dumps(result, indent=2))
    except RecursionError:
        # The depth bound keeps the IR shallow enough to serialize, but
        # never emit a traceback if that ever changes.
        print(json.dumps({
            "format": FORMAT,
            "version": VERSION,
            "ok": False,
            "source": result.get("source"),
            "errors": [{
                "code": ERR_NESTING,
                "message": "IR too deep to serialize",
                "loc": {"line": 1, "column": 1, "offset": 0},
            }],
        }, indent=2))
        return 1
    return 0 if result["ok"] else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
