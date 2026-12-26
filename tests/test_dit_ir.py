#!/usr/bin/env python3
"""Unit tests for tools/dit_ir.py, the Dit reference frontend (typed IR v1).

Run from the repository root:

    python3 tests/test_dit_ir.py
"""

import contextlib
import io
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                "..", "tools"))

import dit_ir  # noqa: E402


def parse(text):
    return dit_ir.parse_source(text, "<test>")


def error_codes(result):
    return [error["code"] for error in result["errors"]]


def first_error(result):
    if not result["errors"]:
        raise AssertionError("expected at least one error, got none")
    return result["errors"][0]


class TestValidPrograms(unittest.TestCase):
    def test_empty_source_is_ok(self):
        result = parse("")
        self.assertTrue(result["ok"])
        self.assertEqual(result["functions"], [])
        self.assertEqual(result["errors"], [])

    def test_comment_lines_are_skipped(self):
        result = parse("# a comment\n# another\nf0 >i #1\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual(len(result["functions"]), 1)

    def test_single_function(self):
        result = parse("f0 ii>i +01\n")
        self.assertTrue(result["ok"], result["errors"])
        fn = result["functions"][0]
        self.assertEqual(fn["id"], 0)
        self.assertEqual([p["type"] for p in fn["params"]],
                         [{"base": "i", "wrap": None}] * 2)
        self.assertEqual(fn["return_type"], {"base": "i", "wrap": None})
        self.assertEqual(fn["effects"], [])
        self.assertEqual(fn["body"]["kind"], "binary")
        self.assertEqual(fn["body"]["op"], "+")
        self.assertFalse(fn["body"]["checked"])

    def test_compact_source_without_spaces(self):
        result = parse("f0 ii>i+01\n")
        self.assertTrue(result["ok"], result["errors"])

    def test_multi_digit_function_ids(self):
        result = parse("f12 >i #1\nf63 >i c12\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual([fn["id"] for fn in result["functions"]], [12, 63])

    def test_checked_arithmetic_returns_option(self):
        result = parse("f0 ii>?i +?01\n")
        self.assertTrue(result["ok"], result["errors"])
        body = result["functions"][0]["body"]
        self.assertTrue(body["checked"])
        self.assertEqual(body["type"], {"base": "i", "wrap": "?"})
        self.assertEqual(result["functions"][0]["return_type"],
                         {"base": "i", "wrap": "?"})

    def test_all_checked_operators(self):
        for op in ("+?", "-?", "*?", "/?"):
            result = parse("f0 ii>?i %s01\n" % op)
            self.assertTrue(result["ok"], (op, result["errors"]))

    def test_all_comparison_operators(self):
        for op in ("=", "!", "<", ">"):
            result = parse("f0 ii>b %s01\n" % op)
            self.assertTrue(result["ok"], (op, result["errors"]))
            self.assertEqual(result["functions"][0]["body"]["type"],
                             {"base": "b", "wrap": None})

    def test_effects_declared_and_combined(self):
        result = parse("f0 >i@it #1\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual(result["functions"][0]["effects"], ["i", "t"])

    def test_all_effect_codes_accepted(self):
        result = parse("f0 >i@iftnm #1\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual(result["functions"][0]["effects"],
                         ["i", "f", "t", "n", "m"])

    def test_wrapped_param_and_return_types(self):
        result = parse("f0 ?i!b>?i 0\n")
        self.assertTrue(result["ok"], result["errors"])
        fn = result["functions"][0]
        self.assertEqual(fn["params"][0]["type"], {"base": "i", "wrap": "?"})
        self.assertEqual(fn["params"][1]["type"], {"base": "b", "wrap": "!"})
        self.assertEqual(fn["return_type"], {"base": "i", "wrap": "?"})

    def test_let_then_slot_read(self):
        result = parse("f0 >i S L0#5 0\n")
        self.assertTrue(result["ok"], result["errors"])
        body = result["functions"][0]["body"]
        self.assertEqual(body["kind"], "seq")
        self.assertEqual(body["first"]["kind"], "let")
        self.assertEqual(body["second"]["kind"], "slot")
        self.assertEqual(body["type"], {"base": "i", "wrap": None})

    def test_let_reassign_changes_slot_type(self):
        # Slot 0 starts as b; after L0#5 it is i, so +0#1 type-checks.
        result = parse("f0 b>i S L0#5 +0#1\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual(result["functions"][0]["body"]["second"]["type"],
                         {"base": "i", "wrap": None})

    def test_while_loop(self):
        result = parse("f0 >v S L0#0 W<0#3 L0+0#1\n")
        self.assertTrue(result["ok"], result["errors"])
        body = result["functions"][0]["body"]
        loop = body["second"]
        self.assertEqual(loop["kind"], "while")
        self.assertEqual(loop["cond"]["type"], {"base": "b", "wrap": None})
        self.assertEqual(loop["type"], {"base": "v", "wrap": None})

    def test_if_else(self):
        result = parse("f0 ii>i ~<01 1 0\n")
        self.assertTrue(result["ok"], result["errors"])
        body = result["functions"][0]["body"]
        self.assertEqual(body["kind"], "if")
        self.assertEqual(body["type"], {"base": "i", "wrap": None})

    def test_seq_type_is_second_expression(self):
        result = parse("f0 >b S #1 =#1#1\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual(result["functions"][0]["body"]["type"],
                         {"base": "b", "wrap": None})

    def test_recursion(self):
        result = parse("f2 ii>i ~<0#1 1 c2 -0#1 +10\n")
        self.assertTrue(result["ok"], result["errors"])
        call = result["functions"][0]["body"]["else"]
        self.assertEqual(call["kind"], "call")
        self.assertEqual(call["fn"], 2)
        self.assertEqual(len(call["args"]), 2)

    def test_mutual_recursion(self):
        src = "f0 i>i ~>0#0 #1 c1 -0#1\nf1 i>i ~>0#0 #0 c0 -0#1\n"
        result = parse(src)
        self.assertTrue(result["ok"], result["errors"])

    def test_call_result_type_checked_against_return(self):
        result = parse("f1 >b =#1#1\nf0 >b c1\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual(result["functions"][1]["body"]["type"],
                         {"base": "b", "wrap": None})

    def test_result_is_json_serializable(self):
        result = parse("f0 ii>i +01\n")
        json.dumps(result)


class TestNestedExpressions(unittest.TestCase):
    def test_nested_arithmetic(self):
        result = parse("f1 ii>i +*00*11\n")
        self.assertTrue(result["ok"], result["errors"])
        body = result["functions"][0]["body"]
        self.assertEqual(body["op"], "+")
        self.assertEqual(body["lhs"]["op"], "*")
        self.assertEqual(body["rhs"]["op"], "*")

    def test_deeply_nested_mixed_operators(self):
        result = parse("f0 >i + + #1 #2 * #3 - #4 #5\n")
        self.assertTrue(result["ok"], result["errors"])

    def test_nested_if_inside_arithmetic(self):
        result = parse("f0 bi>i + ~0 #1 #2 #3\n")
        self.assertTrue(result["ok"], result["errors"])
        body = result["functions"][0]["body"]
        self.assertEqual(body["lhs"]["kind"], "if")

    def test_nested_call_arguments(self):
        src = "f0 ii>i +01\nf1 ii>i *01\nf2 >i c0 c1 #1 #2 c1 #3 #4\n"
        result = parse(src)
        self.assertTrue(result["ok"], result["errors"])
        call = result["functions"][2]["body"]
        self.assertEqual(call["kind"], "call")
        self.assertEqual([a["kind"] for a in call["args"]],
                         ["call", "call"])

    def test_while_inside_seq_inside_if(self):
        src = "f0 b>v ~0 S L1#0 W<1#2 L1+1#1 L2#9\n"
        result = parse(src)
        self.assertTrue(result["ok"], result["errors"])
        body = result["functions"][0]["body"]
        self.assertEqual(body["kind"], "if")
        self.assertEqual(body["then"]["kind"], "seq")
        self.assertEqual(body["then"]["second"]["kind"], "while")

    def test_factorial_style_recursion(self):
        src = "f0 i>i ~<0#2 0 +0 c0 -0#1\n"
        result = parse(src)
        self.assertTrue(result["ok"], result["errors"])


class TestArities(unittest.TestCase):
    def test_arity_0(self):
        result = parse("f0 >i #42\nf1 >i c0\n")
        self.assertTrue(result["ok"], result["errors"])
        call = result["functions"][1]["body"]
        self.assertEqual(call["kind"], "call")
        self.assertEqual(call["args"], [])

    def test_arity_1(self):
        result = parse("f0 i>i 0\nf1 >i c0 #9\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual(len(result["functions"][1]["body"]["args"]), 1)

    def test_arity_2(self):
        result = parse("f0 ii>i +01\nf1 >i c0 #1 #2\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual(len(result["functions"][1]["body"]["args"]), 2)

    def test_arity_3(self):
        result = parse("f0 iii>i +01\nf1 >i c0 #1 #2 #3\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual(len(result["functions"][1]["body"]["args"]), 3)

    def test_arity_4(self):
        result = parse("f0 iiii>i +01\nf1 >i c0 #1 #2 #3 #4\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual(len(result["functions"][1]["body"]["args"]), 4)

    def test_arity_5_declaration_rejected(self):
        result = parse("f0 iiiii>i 0\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["invalid_arity"])

    def test_call_too_few_arguments(self):
        result = parse("f1 ii>i +01\nf0 >i c1 #1\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "arity_mismatch")
        self.assertIn("expects 2 arguments, found 1", error["message"])
        self.assertEqual(error["fn"], 0)

    def test_call_too_many_arguments(self):
        result = parse("f1 i>i 0\nf0 >i c1 #1 #2\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "arity_mismatch")
        self.assertIn("expects 1 argument, found 2", error["message"])

    def test_call_zero_arity_with_extra_argument(self):
        result = parse("f1 >i #1\nf0 >i c1 #2\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "arity_mismatch")
        self.assertIn("expects 0 arguments, found 1", error["message"])


class TestUnknownFunctions(unittest.TestCase):
    def test_call_to_undefined_function(self):
        result = parse("f0 >i c9\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "unknown_function")
        self.assertIn("f9", error["message"])

    def test_unknown_function_among_valid_ones(self):
        result = parse("f0 >i #1\nf1 >i c7\nf2 >i #2\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["unknown_function"])
        self.assertEqual([fn["id"] for fn in result["functions"]], [0, 2])

    def test_call_to_function_with_broken_signature(self):
        result = parse("f1 xx>i 0\nf0 >i c1 #1\n")
        self.assertFalse(result["ok"])
        self.assertIn("unknown_function", error_codes(result))


class TestTypeErrors(unittest.TestCase):
    def test_operand_type_mismatch(self):
        result = parse("f0 ib>i +01\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "type_mismatch")
        self.assertIn("operand type mismatch", error["message"])

    def test_return_type_mismatch(self):
        result = parse("f0 ii>b +01\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "type_mismatch")
        self.assertIn("return type mismatch: expected b, got i",
                      error["message"])

    def test_argument_type_mismatch(self):
        result = parse("f1 i>i 0\nf0 >i c1 <#1#2\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "type_mismatch")
        self.assertIn("argument 0 of c1: expected i, got b", error["message"])

    def test_branch_type_mismatch(self):
        result = parse("f0 bb>i ~0 0 #1\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "type_mismatch")
        self.assertIn("branch type mismatch: then b, else i", error["message"])

    def test_while_condition_must_be_bool(self):
        result = parse("f0 i>v W0 #1\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "type_mismatch")
        self.assertIn("while condition must be b, got i", error["message"])

    def test_if_condition_must_be_bool(self):
        result = parse("f0 i>i ~0 #1 #2\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "type_mismatch")
        self.assertIn("if condition must be b, got i", error["message"])

    def test_arithmetic_requires_integer_operands(self):
        result = parse("f0 bb>b +01\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "type_mismatch")
        self.assertIn("requires integer operands", error["message"])

    def test_comparison_rejects_unit_operands(self):
        result = parse("f0 vv>b =01\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["type_mismatch"])

    def test_checked_result_does_not_match_plain_return(self):
        result = parse("f0 ii>i +?01\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "type_mismatch")
        self.assertIn("expected i, got ?i", error["message"])

    def test_checked_comparison_is_syntax_error(self):
        result = parse("f0 ii>b =?01\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "syntax_error")
        self.assertIn("only valid on arithmetic operators", error["message"])

    def test_wrapped_operand_mismatch(self):
        result = parse("f0 ?ii>i +01\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["type_mismatch"])


class TestEffectErrors(unittest.TestCase):
    def test_missing_effect_on_call(self):
        result = parse("f1 >i@i #1\nf0 >i c1\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "effect_error")
        self.assertIn("requires effect @i not declared by f0",
                      error["message"])

    def test_declared_effect_allows_call(self):
        result = parse("f1 >i@i #1\nf0 >i@i c1\n")
        self.assertTrue(result["ok"], result["errors"])

    def test_multiple_missing_effects_listed(self):
        result = parse("f1 >i@it #1\nf0 >i c1\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "effect_error")
        self.assertIn("@i @t", error["message"])

    def test_partial_effect_coverage_still_errors(self):
        result = parse("f1 >i@it #1\nf0 >i@i c1\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "effect_error")
        self.assertIn("@t", error["message"])
        self.assertNotIn("@i ", error["message"])

    def test_invalid_effect_code(self):
        result = parse("f0 >i@x #1\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "invalid_effect")

    def test_effects_use_declared_signatures_transitively(self):
        # Containment uses declared effects, so it composes through
        # signatures: f1 declares @i and calls f2 (ok); pure f0 calls f1,
        # which declares @i, so f0 must declare @i too.
        result = parse("f2 >i@i #1\nf1 >i@i c2\nf0 >i c1\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["effect_error"])
        self.assertEqual(first_error(result)["fn"], 0)


class TestUnsupportedSyntax(unittest.TestCase):
    def assert_unsupported(self, source, feature_part):
        result = parse(source)
        self.assertFalse(result["ok"], source)
        error = first_error(result)
        self.assertEqual(error["code"], "unsupported_syntax", source)
        self.assertIn(feature_part, error["feature"])
        self.assertIn("loc", error)

    def test_import(self):
        self.assert_unsupported("u examples/math.dt\n", "import")

    def test_test_assertion(self):
        self.assert_unsupported("t0 0 10 32 42\n", "test assertion")

    def test_print_string(self):
        self.assert_unsupported('f0 >v@i P"hi"\n', "print string")

    def test_print_integer(self):
        self.assert_unsupported("f0 >v@i p #1\n", "print integer")

    def test_stdin_filter(self):
        self.assert_unsupported("f0 >v@i I\n", "stdin")

    def test_move(self):
        self.assert_unsupported("f0 i>i M0\n", "move")

    def test_arena_alloc(self):
        self.assert_unsupported("f0 >i H#4\n", "arena allocation")

    def test_array_store(self):
        result = parse("f0 >v [#0 #1\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "unsupported_syntax")
        self.assertEqual(error["feature"], "array store ([ <idx> <val>])")

    def test_array_load(self):
        self.assert_unsupported("f0 >i ]#0\n", "array load")

    def test_struct_field(self):
        self.assert_unsupported("f0 >i .0 0\n", "struct field load")

    def test_vec_ops(self):
        self.assert_unsupported("f0 >i V#3\n", "fixed Vec new")
        self.assert_unsupported("f0 i>i l 0\n", "Vec length")
        self.assert_unsupported("f0 >i D#3\n", "dynamic Vec new")

    def test_enum_ops(self):
        self.assert_unsupported("f0 >i E#1 #42\n", "enum construct")
        self.assert_unsupported("f0 i>i e 0\n", "enum tag load")

    def test_clock_and_net(self):
        self.assert_unsupported("f0 >i@t T\n", "unix epoch")
        self.assert_unsupported("f0 >i@n N\n", "TCP")

    def test_byte_io(self):
        self.assert_unsupported("f0 >i@i q\n", "read byte")
        self.assert_unsupported("f0 >v@i w #1\n", "write byte")

    def test_unsupported_inside_nested_expression(self):
        result = parse("f0 >i + #1 p #2\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "unsupported_syntax")
        self.assertEqual(error["fn"], 0)

    def test_socket_and_string_opcodes_reported_unsupported(self):
        # Opcodes assigned in src/dit.s but outside this subset must be
        # reported as unsupported_syntax with a feature name, not as
        # generic malformed input.
        cases = [
            ("f0 >i@n B#8080\n", "TCP listen (B <port>)"),
            ("f0 >i@n Y#3\n", "TCP accept (Y <listen_fd>)"),
            ("f0 >i@n r#3 #0 #8\n", "TCP recv (r <fd> <buf_idx> <max_len>)"),
            ("f0 >i@n s#3 #0 #8\n", "TCP send (s <fd> <buf_idx> <len>)"),
            ("f0 >i@n x#3\n", "close socket/fd (x <fd>)"),
            ('f0 >i b0 "hi"\n', 'copy string literal into dit_mem (b <buf_idx> "<str>")'),
        ]
        for source, feature in cases:
            result = parse(source)
            self.assertFalse(result["ok"], source)
            error = first_error(result)
            self.assertEqual(error["code"], "unsupported_syntax", source)
            self.assertEqual(error["feature"], feature, source)


class TestSourceLocations(unittest.TestCase):
    def test_function_loc_lines(self):
        src = "# comment\nf0 >i #1\n\nf1 >i #2\n"
        result = parse(src)
        self.assertTrue(result["ok"], result["errors"])
        f0, f1 = result["functions"]
        self.assertEqual(f0["loc"], {"line": 2, "column": 1, "offset": 10})
        self.assertEqual(f1["loc"]["line"], 4)
        self.assertEqual(f1["loc"]["column"], 1)
        self.assertEqual(f1["loc"]["offset"], src.index("f1"))

    def test_node_loc_columns(self):
        src = "f0 ii>i +01\n"
        result = parse(src)
        body = result["functions"][0]["body"]
        op = src.index("+")
        self.assertEqual(body["loc"]["column"], op + 1)
        self.assertEqual(body["lhs"]["loc"]["column"], op + 2)
        self.assertEqual(body["rhs"]["loc"]["column"], op + 3)
        self.assertEqual(body["loc"]["line"], 1)
        self.assertEqual(body["lhs"]["loc"]["offset"], op + 1)

    def test_int_literal_loc_points_at_hash(self):
        src = "f0 >i #42\n"
        result = parse(src)
        body = result["functions"][0]["body"]
        self.assertEqual(body["loc"]["offset"], src.index("#"))
        self.assertEqual(body["loc"]["column"], 7)

    def test_error_loc_line_and_column(self):
        src = "f0 >i #1\nf1 ii>b +01\n"
        result = parse(src)
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["loc"]["line"], 2)
        self.assertEqual(error["fn"], 1)
        self.assertEqual(error["loc"]["offset"], src.index("+"))

    def test_error_loc_for_unsupported_at_top_level(self):
        src = "f0 >i #1\nu examples/math.dt\n"
        result = parse(src)
        error = first_error(result)
        self.assertEqual(error["loc"]["line"], 2)
        self.assertEqual(error["loc"]["column"], 1)
        self.assertNotIn("fn", error)

    def test_offsets_are_zero_based_and_columns_one_based(self):
        src = "f0 >i #1\n"
        result = parse(src)
        fn = result["functions"][0]
        self.assertEqual(fn["loc"]["offset"], 0)
        self.assertEqual(fn["loc"]["column"], 1)
        self.assertEqual(fn["body"]["loc"]["offset"], 6)
        self.assertEqual(fn["body"]["loc"]["column"], 7)


class TestStructuredErrors(unittest.TestCase):
    def test_error_schema(self):
        result = parse("f0 ii>b +01\n")
        error = first_error(result)
        self.assertEqual(set(error), {"code", "message", "loc", "fn"})
        self.assertEqual(set(error["loc"]), {"line", "column", "offset"})

    def test_ok_false_and_functions_excluded_on_error(self):
        result = parse("f0 >i #1\nf1 >b #2 #3\n")
        self.assertFalse(result["ok"])
        self.assertEqual([fn["id"] for fn in result["functions"]], [0])
        self.assertEqual(len(result["errors"]), 1)

    def test_multiple_errors_across_functions(self):
        result = parse("f0 >i #1 #2\nf1 >b #3 #4\n")
        self.assertFalse(result["ok"])
        self.assertEqual(len(result["errors"]), 2)
        self.assertEqual(result["functions"], [])

    def test_top_level_schema(self):
        result = parse("f0 >i #1\n")
        self.assertEqual(set(result), {"format", "version", "ok", "source",
                                       "functions", "errors"})
        self.assertEqual(result["format"], "dit-typed-ir")
        self.assertEqual(result["version"], 1)

    def test_malformed_inputs_never_raise(self):
        nasty = ["f", "f0", "f0 >", ">", "#", "c", "~~", "f0 >i", "f0 >i #",
                 "f0 >i #-", "f0 >i +", "f0 >i c", "f0 >i c1", "u", "t",
                 "f0 >i @", "f0 >i #99999999999999999999", "f64 >i #1",
                 "f0 >i 9", "f0 >i L", "f0 >i Lx #1", "\x00\x01\x02",
                 "f0 >i #1\r\nf1 >i #2\r\n"]
        for text in nasty:
            result = parse(text)
            self.assertIn("ok", result)
            json.dumps(result)

    def test_crlf_line_endings_accepted(self):
        result = parse("f0 >i #1\r\nf1 >i c0\r\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual(result["functions"][1]["loc"]["line"], 2)

    def test_crlf_with_effects(self):
        result = parse("f0 >i@i #1\r\nf1 >i@i c0\r\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual(result["functions"][0]["effects"], ["i"])
        self.assertEqual(result["functions"][1]["effects"], ["i"])
        self.assertEqual(result["functions"][1]["loc"]["line"], 2)
        self.assertEqual(result["functions"][1]["body"]["kind"], "call")


class TestLiterals(unittest.TestCase):
    def test_positive_literal(self):
        result = parse("f0 >i #42\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual(result["functions"][0]["body"]["value"], 42)

    def test_negative_literal(self):
        result = parse("f0 >i #-7\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual(result["functions"][0]["body"]["value"], -7)

    def test_i32_bounds_accepted(self):
        self.assertTrue(parse("f0 >i #2147483647\n")["ok"])
        self.assertTrue(parse("f0 >i #-2147483648\n")["ok"])

    def test_i32_overflow_rejected(self):
        for text in ("f0 >i #2147483648\n", "f0 >i #-2147483649\n"):
            result = parse(text)
            self.assertFalse(result["ok"])
            error = first_error(result)
            self.assertEqual(error["code"], "syntax_error")
            self.assertIn("out of i32 range", error["message"])

    def test_missing_digits_rejected(self):
        for text in ("f0 >i #\n", "f0 >i #-\n"):
            result = parse(text)
            self.assertFalse(result["ok"])
            self.assertEqual(error_codes(result), ["syntax_error"])

    def test_literal_type_is_i(self):
        result = parse("f0 >i #1\n")
        self.assertEqual(result["functions"][0]["body"]["type"],
                         {"base": "i", "wrap": None})


class TestSlots(unittest.TestCase):
    def test_slot_read_out_of_range_digit(self):
        result = parse("f0 >i 8\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["slot_out_of_bounds"])

    def test_slot_read_not_visible(self):
        result = parse("f0 >i 0\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "slot_out_of_bounds")
        self.assertIn("not visible", error["message"])

    def test_slot_read_beyond_params(self):
        result = parse("f0 i>i 1\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["slot_out_of_bounds"])

    def test_uninitialized_slot_after_let_gap(self):
        result = parse("f0 >i S L2#1 0\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "uninitialized_slot")

    def test_let_slot_out_of_bounds(self):
        result = parse("f0 >v L8#1\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["slot_out_of_bounds"])

    def test_let_slot_non_digit(self):
        result = parse("f0 >v Lx#1\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["syntax_error"])

    def test_param_slots_typed_from_signature(self):
        result = parse("f0 ib>b 1\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual(result["functions"][0]["body"]["type"],
                         {"base": "b", "wrap": None})

    def test_slot_type_from_wrapped_param(self):
        result = parse("f0 ?i>?i 0\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual(result["functions"][0]["body"]["type"],
                         {"base": "i", "wrap": "?"})


class TestSignatureErrors(unittest.TestCase):
    def test_duplicate_function_id(self):
        result = parse("f0 >i #1\nf0 >i #2\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "duplicate_function")
        self.assertEqual([fn["id"] for fn in result["functions"]], [0])

    def test_function_id_out_of_range(self):
        result = parse("f64 >i #1\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["invalid_function_id"])

    def test_call_id_out_of_range(self):
        result = parse("f0 >i c64\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["invalid_function_id"])

    def test_invalid_param_type(self):
        result = parse("f0 ix>i 0\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["invalid_type"])

    def test_invalid_return_type(self):
        result = parse("f0 i>x 0\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["invalid_type"])

    def test_missing_return_type(self):
        result = parse("f0 i>\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["syntax_error"])

    def test_missing_arrow(self):
        # A space inside the parameter list is an invalid type code, matching
        # the reference checker in src/dit.s.
        result = parse("f0 ii #1\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["invalid_type"])

    def test_missing_body(self):
        result = parse("f0 >i\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["syntax_error"])

    def test_unexpected_top_level_character(self):
        result = parse("hello\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "syntax_error")
        self.assertNotIn("fn", error)

    def test_leftover_tokens_after_body(self):
        result = parse("f0 >i #1 #2\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "syntax_error")
        self.assertIn("unexpected tokens after function body",
                      error["message"])


class TestAdversarialInputs(unittest.TestCase):
    """Crash vectors must yield structured errors, never tracebacks."""

    def test_deep_nesting_rejected_without_crash(self):
        expr = "#1"
        for _ in range(500):
            expr = "+ " + expr + " #1"
        result = parse("f0 >i " + expr + "\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["nesting_too_deep"])
        self.assertEqual(first_error(result)["fn"], 0)

    def test_deep_seq_nesting_rejected_without_crash(self):
        expr = "#1"
        for _ in range(500):
            expr = "S #1 " + expr
        result = parse("f0 >i " + expr + "\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["nesting_too_deep"])

    def test_nesting_at_bound_still_parses(self):
        expr = "#1"
        for _ in range(dit_ir.MAX_EXPR_DEPTH - 10):
            expr = "+ " + expr + " #1"
        result = parse("f0 >i " + expr + "\n")
        self.assertTrue(result["ok"], result["errors"])
        json.dumps(result)

    def test_huge_literal_rejected_without_crash(self):
        result = parse("f0 >i #" + "9" * 5000 + "\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "syntax_error")
        self.assertIn("too many digits", error["message"])

    def test_huge_negative_literal_rejected_without_crash(self):
        result = parse("f0 >i #-" + "9" * 5000 + "\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["syntax_error"])

    def test_huge_function_id_rejected_without_crash(self):
        result = parse("f" + "9" * 5000 + " >i #1\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["invalid_function_id"])

    def test_huge_call_id_rejected_without_crash(self):
        result = parse("f0 >i c" + "9" * 5000 + "\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["invalid_function_id"])

    def test_leading_zeros_still_accepted(self):
        result = parse("f0 >i #00000000042\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual(result["functions"][0]["body"]["value"], 42)
        result = parse("f007 >i #1\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual(result["functions"][0]["id"], 7)


class TestSlotFlowSensitivity(unittest.TestCase):
    """Slot initialization is flow-sensitive: ~ branches are independent
    and W body assignments do not survive the loop."""

    def test_else_does_not_see_then_only_assignment(self):
        result = parse("f0 b>i ~0 S L1#5 1 1\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "slot_out_of_bounds")
        self.assertIn("not visible", error["message"])

    def test_loop_body_assignment_not_visible_after_loop(self):
        result = parse("f0 b>i S W0 L1#5 1\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "slot_out_of_bounds")
        self.assertIn("not visible", error["message"])

    def test_branch_merge_same_type_initializes_slot(self):
        result = parse("f0 b>i S ~0 L1#5 L1#6 1\n")
        self.assertTrue(result["ok"], result["errors"])
        body = result["functions"][0]["body"]
        self.assertEqual(body["kind"], "seq")
        self.assertEqual(body["second"]["kind"], "slot")
        self.assertEqual(body["second"]["type"], {"base": "i", "wrap": None})

    def test_branch_merge_incompatible_types_drop_slot(self):
        result = parse("f0 b>i S ~0 L1#5 L1=#1#1 1\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["uninitialized_slot"])

    def test_slot_initialized_before_if_survives(self):
        result = parse("f0 b>i S L1#5 ~0 1 1\n")
        self.assertTrue(result["ok"], result["errors"])

    def test_branch_may_reassign_and_read_own_slot(self):
        result = parse("f0 bi>i ~0 1 S L1#5 1\n")
        self.assertTrue(result["ok"], result["errors"])

    def test_loop_preserves_preinitialized_slot(self):
        result = parse("f0 i>i S L0#0 S W<0#3 L0+0#1 0\n")
        self.assertTrue(result["ok"], result["errors"])
        body = result["functions"][0]["body"]
        self.assertEqual(body["second"]["second"]["kind"], "slot")

    def test_loop_type_change_rejected_at_loop(self):
        # Previously this surfaced later as uninitialized_slot at the
        # after-loop read; the loop-carried rule now rejects the body.
        result = parse("f0 i>i S L0#0 S W<0#3 L0=#1#1 0\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["loop_carried_type_change"])

    def test_loop_carried_type_change_rejected(self):
        # The body reads slot 0 as i, then re-types it to b; a later
        # iteration would read b where the single body check assumed i.
        result = parse("f0 i>v W<0#3 S +0#1 L0=#1#1\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "loop_carried_type_change")
        self.assertIn("slot 0 from i to b", error["message"])
        self.assertEqual(error["fn"], 0)

    def test_loop_carried_type_drop_rejected(self):
        # The inner ~ leaves slot 0 with incompatible branch types, so the
        # body no longer definitely initializes an entry-visible slot.
        result = parse("f0 ib>v W<0#3 ~1 L0=#1#1 L0#5\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "loop_carried_type_change")
        self.assertIn("from i to uninitialized", error["message"])

    def test_same_type_accumulator_loop_passes(self):
        result = parse("f0 i>i S W<0#3 L0+0#1 0\n")
        self.assertTrue(result["ok"], result["errors"])

    def test_body_local_assign_then_read_passes(self):
        result = parse("f0 b>v W0 S L1#5 +1#1\n")
        self.assertTrue(result["ok"], result["errors"])

    def test_body_local_read_before_assign_still_rejected(self):
        result = parse("f0 b>v W0 S +1#1 L1#5\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["slot_out_of_bounds"])

    def test_inner_if_same_type_assignments_inside_loop_pass(self):
        result = parse("f0 ib>v W<0#3 ~1 L0#5 L0#5\n")
        self.assertTrue(result["ok"], result["errors"])

    def test_condition_type_change_rejected(self):
        # The condition reads slot 0 as i, then re-types it to b; a later
        # iteration would read b where the single condition check
        # assumed i.
        result = parse("f0 i>v W S =0#3 S L0=#1#1 =00 #1\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "loop_carried_type_change")
        self.assertIn("while condition changes slot 0 from i to b",
                      error["message"])
        self.assertEqual(error["fn"], 0)

    def test_condition_type_drop_rejected(self):
        # The condition's inner ~ leaves slot 0 with incompatible branch
        # types, so the condition no longer definitely initializes an
        # entry-visible slot.
        result = parse("f0 ib>v W S ~1 L0=#1#1 L0#5 =11 #1\n")
        self.assertFalse(result["ok"])
        error = first_error(result)
        self.assertEqual(error["code"], "loop_carried_type_change")
        self.assertIn("while condition changes slot 0 from i to uninitialized",
                      error["message"])

    def test_same_type_condition_control_passes(self):
        # The condition updates slot 0's value but keeps its type (i).
        result = parse("f0 i>v W S L0+0#1 =0#3 #1\n")
        self.assertTrue(result["ok"], result["errors"])
        body = result["functions"][0]["body"]
        self.assertEqual(body["kind"], "while")
        self.assertEqual(body["cond"]["kind"], "seq")

    def test_nested_if_outer_else_does_not_see_inner_assignments(self):
        # The inner ~ initializes slot 2 on both of its paths, but that
        # happens only inside the outer then-branch, so the outer else
        # branch cannot read slot 2.
        result = parse("f0 bb>i ~0 S ~1 L2#5 L2#6 2 2\n")
        self.assertFalse(result["ok"])
        self.assertEqual(error_codes(result), ["slot_out_of_bounds"])

    def test_nested_if_both_outer_branches_initialize_slot(self):
        result = parse("f0 bb>i ~0 S ~1 L2#5 L2#6 2 S ~1 L2#7 L2#8 2\n")
        self.assertTrue(result["ok"], result["errors"])
        self.assertEqual(result["functions"][0]["body"]["type"],
                         {"base": "i", "wrap": None})


class TestCli(unittest.TestCase):
    def run_cli(self, argv, stdin_text=None):
        stdout = io.StringIO()
        stderr = io.StringIO()
        stdin_backup = sys.stdin
        if stdin_text is not None:
            sys.stdin = io.StringIO(stdin_text)
        try:
            with contextlib.redirect_stdout(stdout), \
                    contextlib.redirect_stderr(stderr):
                code = dit_ir.main(argv)
        finally:
            sys.stdin = stdin_backup
        return code, stdout.getvalue(), stderr.getvalue()

    def test_ir_mode_exit_zero_and_schema(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "ok.dt")
            with open(path, "w", encoding="utf-8") as handle:
                handle.write("f0 ii>i +01\n")
            code, out, _ = self.run_cli(["dit_ir.py", path])
            self.assertEqual(code, 0)
            result = json.loads(out)
            self.assertTrue(result["ok"])
            self.assertEqual(result["source"], path)
            self.assertEqual(len(result["functions"]), 1)
            self.assertIn("body", result["functions"][0])

    def test_check_mode_emits_count_without_bodies(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "ok.dt")
            with open(path, "w", encoding="utf-8") as handle:
                handle.write("f0 ii>i +01\nf1 >i c0 #1 #2\n")
            code, out, _ = self.run_cli(["dit_ir.py", "--check", path])
            self.assertEqual(code, 0)
            result = json.loads(out)
            self.assertTrue(result["ok"])
            self.assertEqual(result["function_count"], 2)
            self.assertNotIn("functions", result)

    def test_error_exit_one(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "bad.dt")
            with open(path, "w", encoding="utf-8") as handle:
                handle.write("f0 ii>b +01\n")
            code, out, _ = self.run_cli(["dit_ir.py", path])
            self.assertEqual(code, 1)
            result = json.loads(out)
            self.assertFalse(result["ok"])
            self.assertEqual(result["errors"][0]["code"], "type_mismatch")

    def test_check_mode_with_errors(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "mixed.dt")
            with open(path, "w", encoding="utf-8") as handle:
                handle.write("f0 >i #1\nf1 ii>b +01\n")
            code, out, _ = self.run_cli(["dit_ir.py", "--check", path])
            self.assertEqual(code, 1)
            result = json.loads(out)
            self.assertFalse(result["ok"])
            self.assertEqual(result["function_count"], 1)
            self.assertEqual([e["code"] for e in result["errors"]],
                             ["type_mismatch"])
            self.assertNotIn("functions", result)

    def test_deep_nesting_cli_exit_one_no_traceback(self):
        expr = "#1"
        for _ in range(500):
            expr = "+ " + expr + " #1"
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "deep.dt")
            with open(path, "w", encoding="utf-8") as handle:
                handle.write("f0 >i " + expr + "\n")
            code, out, err = self.run_cli(["dit_ir.py", path])
            self.assertEqual(code, 1)
            self.assertEqual(err, "")
            result = json.loads(out)
            self.assertFalse(result["ok"])
            self.assertEqual(result["errors"][0]["code"], "nesting_too_deep")

    def test_stdin_mode(self):
        code, out, _ = self.run_cli(["dit_ir.py", "-"], "f0 >i #1\n")
        self.assertEqual(code, 0)
        result = json.loads(out)
        self.assertEqual(result["source"], "<stdin>")
        self.assertTrue(result["ok"])

    def test_missing_file_exit_two(self):
        code, _, err = self.run_cli(["dit_ir.py", "/nonexistent/file.dt"])
        self.assertEqual(code, 2)
        self.assertIn("cannot read", err)

    def test_usage_error_exit_two(self):
        code, _, err = self.run_cli(["dit_ir.py"])
        self.assertEqual(code, 2)
        self.assertIn("usage:", err)

    def test_help_exit_zero(self):
        code, out, _ = self.run_cli(["dit_ir.py", "--help"])
        self.assertEqual(code, 0)
        self.assertIn("usage:", out)


if __name__ == "__main__":
    unittest.main()
