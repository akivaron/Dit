#!/usr/bin/env python3
"""Unit tests for tools/dit_doctor.py.

Zero-dependency (stdlib unittest only) and host-independent: every tool
probe is injected as a fake, and repository layouts are built in temp
dirs, so these tests pass on hosts that lack clang/as/ld/xcrun or a
built build/dit. Run with:

    python3 tests/test_dit_doctor.py
"""

import contextlib
import io
import json
import os
import sys
import tempfile
import unittest
from unittest import mock

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(REPO_ROOT, "tools"))

import dit_doctor  # noqa: E402


def fake_which(mapping):
    """Return a shutil.which replacement backed by {name: path or None}."""
    return lambda name: mapping.get(name)


def fake_run(responses):
    """Return a _run_command replacement.

    `responses` maps a predicate key to a result dict. Exact tuple keys
    match the whole argv first. String keys then match ONLY argv[0]
    (backslashes normalized), by exact equality, basename equality, or a
    "/"-suffixed path ending — so short keys like "as"/"ld" can never
    accidentally match unrelated entries such as "/usr/bin/clang" or
    ".../build/dit" (the substring matching this replaces let "ld" match
    the "ld" inside "build").
    """
    def run(argv, timeout=15):
        for key, value in responses.items():
            if isinstance(key, tuple) and tuple(argv) == key:
                return value
        target = str(argv[0]).replace("\\", "/") if argv else ""
        base = target.rsplit("/", 1)[-1]
        str_keys = sorted(
            (k for k in responses if isinstance(k, str)), key=len, reverse=True,
        )
        for key in str_keys:
            if target == key or base == key or target.endswith("/" + key):
                return responses[key]
        return None
    return run


def rc0(stdout="", stderr=""):
    return {"rc": 0, "stdout": stdout, "stderr": stderr}


def rc1(stderr=""):
    return {"rc": 1, "stdout": "", "stderr": stderr}


ALL_TOOLS = {
    "python3": "/usr/bin/python3",
    "clang": "/usr/bin/clang",
    "as": "/usr/bin/as",
    "ld": "/usr/bin/ld",
    "xcrun": "/usr/bin/xcrun",
}

VERSION_OUTPUTS = {
    "python3": rc0(stdout="Python 3.14.6\n"),
    "clang": rc0(stdout="Apple clang version 21.0.0 (clang-2100.1.1.101)\nTarget: arm64-apple-darwin\n"),
    "as": rc0(stdout="Apple clang version 21.0.0 (clang-2100.1.1.101)\n"),
    "ld": rc0(stdout="@(#)PROGRAM:ld PROJECT:ld-1267\nBUILD 16:38:58 Jun  8 2026\n"),
    "xcrun": rc0(stdout="xcrun version 72.\n"),
    "sw_vers": rc0(stdout="26.6.2\n"),
}

MAC_HOST = {"platform": "macos", "system": "Darwin", "arch": "arm64", "os_version": "26.6.2"}
LINUX_HOST = {"platform": "linux", "system": "Linux", "arch": "x86_64", "os_version": "Ubuntu 24.04"}


def mac_run(extra=None):
    """Fake runner: every tool reports a version; build/dit runs."""
    responses = dict(VERSION_OUTPUTS)
    responses["build/dit"] = rc0(stdout="dit 0.13.0-alpha (arm64-apple-darwin)\n")
    if extra:
        responses.update(extra)
    return fake_run(responses)


class PlatformKeyTests(unittest.TestCase):
    def test_known_systems(self):
        self.assertEqual(dit_doctor.platform_key("Darwin"), "macos")
        self.assertEqual(dit_doctor.platform_key("Linux"), "linux")
        self.assertEqual(dit_doctor.platform_key("Windows"), "windows")

    def test_unknown_system_is_other(self):
        self.assertEqual(dit_doctor.platform_key("FreeBSD"), "other")


class DetectHostTests(unittest.TestCase):
    def test_macos_version_from_sw_vers(self):
        host = dit_doctor.detect_host(
            run=fake_run({"sw_vers": rc0(stdout="26.6.2\n")}),
            system="Darwin", machine="arm64",
        )
        self.assertEqual(host["platform"], "macos")
        self.assertEqual(host["arch"], "arm64")
        self.assertEqual(host["os_version"], "26.6.2")

    def test_macos_sw_vers_failure_falls_back(self):
        host = dit_doctor.detect_host(
            run=fake_run({}), system="Darwin", machine="arm64",
        )
        self.assertEqual(host["platform"], "macos")
        self.assertTrue(host["os_version"])  # platform.release() fallback

    def test_linux_host(self):
        host = dit_doctor.detect_host(run=fake_run({}), system="Linux", machine="x86_64")
        self.assertEqual(host["platform"], "linux")
        self.assertEqual(host["arch"], "x86_64")

    def test_run_raising_is_contained(self):
        def boom(argv, timeout=15):
            raise OSError("no such file")
        # detect_host must not propagate probe errors
        host = dit_doctor.detect_host(run=boom, system="Darwin", machine="arm64")
        self.assertEqual(host["platform"], "macos")


class CheckToolTests(unittest.TestCase):
    def spec(self, name):
        return next(s for s in dit_doctor.TOOL_SPECS if s["name"] == name)

    def test_found_with_version_regex(self):
        result = dit_doctor.check_tool(
            self.spec("python3"), "macos",
            which=fake_which(ALL_TOOLS),
            run=fake_run({"python3": VERSION_OUTPUTS["python3"]}),
        )
        self.assertTrue(result["found"])
        self.assertTrue(result["required"])
        self.assertEqual(result["path"], "/usr/bin/python3")
        self.assertEqual(result["version"], "3.14.6")

    def test_ld_version_probe_fallback(self):
        # macOS ld rejects --version (rc=1) but answers -v; the second probe must win.
        run = fake_run({
            ("/usr/bin/ld", "--version"): rc1(stderr="ld: unknown options: --version\n"),
            ("/usr/bin/ld", "-v"): VERSION_OUTPUTS["ld"],
        })
        result = dit_doctor.check_tool(
            self.spec("ld"), "macos", which=fake_which(ALL_TOOLS), run=run,
        )
        self.assertTrue(result["found"])
        self.assertEqual(result["version"], "ld-1267")

    def test_xcrun_version_trailing_dot_stripped(self):
        result = dit_doctor.check_tool(
            self.spec("xcrun"), "macos",
            which=fake_which(ALL_TOOLS),
            run=fake_run({"xcrun": VERSION_OUTPUTS["xcrun"]}),
        )
        self.assertEqual(result["version"], "72")

    def test_missing_tool(self):
        result = dit_doctor.check_tool(
            self.spec("clang"), "macos",
            which=fake_which({"clang": None}), run=fake_run({}),
        )
        self.assertFalse(result["found"])
        self.assertTrue(result["required"])
        self.assertIsNone(result["version"])

    def test_not_applicable_on_platform(self):
        result = dit_doctor.check_tool(
            self.spec("xcrun"), "linux",
            which=fake_which(ALL_TOOLS), run=fake_run({}),
        )
        self.assertFalse(result["applicable"])
        self.assertFalse(result["required"])
        self.assertFalse(result["found"])

    def test_optional_on_linux(self):
        # as/ld are used by the Linux ELF flow but are not required there.
        result = dit_doctor.check_tool(
            self.spec("as"), "linux",
            which=fake_which({"as": None}), run=fake_run({}),
        )
        self.assertTrue(result["applicable"])
        self.assertFalse(result["required"])
        self.assertFalse(result["found"])

    def test_version_probe_crash_keeps_tool_found(self):
        result = dit_doctor.check_tool(
            self.spec("clang"), "macos",
            which=fake_which(ALL_TOOLS), run=fake_run({}),
        )
        self.assertTrue(result["found"])
        self.assertIsNone(result["version"])

    def test_version_probe_nonzero_rc(self):
        result = dit_doctor.check_tool(
            self.spec("clang"), "macos",
            which=fake_which(ALL_TOOLS),
            run=fake_run({"clang": rc1(stderr="boom")}),
        )
        self.assertTrue(result["found"])
        self.assertIsNone(result["version"])

    def test_version_regex_no_match_returns_none_not_banner(self):
        # A configured version_re that does not match must NOT fall back to
        # presenting an arbitrary banner as the parsed version.
        result = dit_doctor.check_tool(
            self.spec("python3"), "macos",
            which=fake_which(ALL_TOOLS),
            run=fake_run({"python3": rc0(stdout="Completely Unexpected Banner 9.9\n")}),
        )
        self.assertTrue(result["found"])
        self.assertIsNone(result["version"])
        # The raw first line is kept, clearly labeled as raw.
        self.assertEqual(result["version_raw"], "Completely Unexpected Banner 9.9")

    def test_extract_version_semantics(self):
        self.assertIsNone(dit_doctor._extract_version("any banner", r"Python\s+(\S+)"))
        self.assertIsNone(dit_doctor._extract_version("", r"Python\s+(\S+)"))
        self.assertIsNone(dit_doctor._extract_version("   ", None))
        # Only with no configured pattern is the first line returned raw.
        self.assertEqual(
            dit_doctor._extract_version("line one\nline two\n", None), "line one",
        )
        self.assertEqual(
            dit_doctor._extract_version("Python 3.12.4\n", r"Python\s+(\S+)"), "3.12.4",
        )

    def test_python_candidate_fallback_to_python(self):
        # Windows-style naming: python3 not on PATH, python is.
        mapping = dict(ALL_TOOLS)
        mapping["python3"] = None
        mapping["python"] = "C:\\Python312\\python.exe"
        result = dit_doctor.check_tool(
            self.spec("python3"), "windows",
            which=fake_which(mapping),
            run=fake_run({"python.exe": rc0(stdout="Python 3.12.4\n")}),
        )
        self.assertTrue(result["found"])
        self.assertEqual(result["resolved_name"], "python")
        self.assertEqual(result["path"], "C:\\Python312\\python.exe")
        self.assertEqual(result["version"], "3.12.4")

    def test_python_candidates_all_missing(self):
        mapping = dict(ALL_TOOLS)
        mapping["python3"] = None
        mapping["python"] = None
        result = dit_doctor.check_tool(
            self.spec("python3"), "windows",
            which=fake_which(mapping), run=fake_run({}),
        )
        self.assertFalse(result["found"])
        self.assertIsNone(result["resolved_name"])
        self.assertIsNone(result["path"])

    def test_resolved_name_records_primary_candidate(self):
        result = dit_doctor.check_tool(
            self.spec("python3"), "macos",
            which=fake_which(ALL_TOOLS),
            run=fake_run({"python3": VERSION_OUTPUTS["python3"]}),
        )
        self.assertEqual(result["resolved_name"], "python3")


class FakeRunMatchingTests(unittest.TestCase):
    """The test double itself must not match short keys against unrelated argv."""

    def test_short_keys_reject_unrelated_argv0(self):
        run = fake_run({"as": rc0(stdout="AS"), "ld": rc0(stdout="LD")})
        self.assertIsNone(run(["/usr/bin/clang", "--version"]))
        self.assertIsNone(run(["/tmp/x/build/dit", "version"]))  # "ld" inside "build"
        self.assertIsNone(run(["/usr/bin/ld64", "-v"]))  # basename is ld64, not ld
        self.assertEqual(run(["/usr/bin/as", "--version"]), rc0(stdout="AS"))
        self.assertEqual(run(["/usr/bin/ld", "-v"]), rc0(stdout="LD"))

    def test_path_suffix_and_basename_matching(self):
        run = fake_run({"build/dit": rc0(stdout="DIT"), "sw_vers": rc0(stdout="SW")})
        self.assertEqual(run(["/tmp/x/build/dit", "version"]), rc0(stdout="DIT"))
        self.assertEqual(run(["sw_vers", "-productVersion"]), rc0(stdout="SW"))
        self.assertIsNone(run(["/usr/bin/other", "version"]))

    def test_windows_backslash_paths_normalized(self):
        run = fake_run({"python.exe": rc0(stdout="PY")})
        self.assertEqual(run(["C:\\Python312\\python.exe", "--version"]), rc0(stdout="PY"))


class CheckBinaryTests(unittest.TestCase):
    def test_missing_binary(self):
        with tempfile.TemporaryDirectory() as tmp:
            result = dit_doctor.check_binary(os.path.join(tmp, "build", "dit"), run=fake_run({}))
        self.assertFalse(result["exists"])
        self.assertFalse(result["runs"])

    def test_non_executable_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "dit")
            with open(path, "w") as f:
                f.write("not executable\n")
            result = dit_doctor.check_binary(path, run=fake_run({}))
        self.assertTrue(result["exists"])
        self.assertFalse(result["executable"])
        self.assertFalse(result["runs"])

    def test_binary_that_fails(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "dit")
            with open(path, "w") as f:
                f.write("x")
            os.chmod(path, 0o755)
            result = dit_doctor.check_binary(path, run=fake_run({"dit": rc1()}))
        self.assertTrue(result["exists"])
        self.assertTrue(result["executable"])
        self.assertFalse(result["runs"])

    def test_binary_version_parsing(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "dit")
            with open(path, "w") as f:
                f.write("x")
            os.chmod(path, 0o755)
            run = fake_run({"dit": rc0(stdout="dit 0.13.0-alpha (arm64-apple-darwin)\n")})
            result = dit_doctor.check_binary(path, run=run)
        self.assertTrue(result["runs"])
        self.assertEqual(result["version"], "0.13.0-alpha")
        self.assertEqual(result["target"], "arm64-apple-darwin")

    def test_expect_run_false_skips_execution(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "dit-watch")
            with open(path, "w") as f:
                f.write("x")
            result = dit_doctor.check_binary(path, run=fake_run({}), expect_run=False)
        self.assertTrue(result["exists"])
        self.assertIsNone(result["runs"])

    @unittest.skipUnless(os.name == "posix", "requires a POSIX shell")
    def test_real_fake_dit_script_end_to_end(self):
        # A real subprocess probe against a fake build/dit in a temp dir:
        # no mocking of the process layer, still no host-tool dependency.
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "dit")
            with open(path, "w") as f:
                f.write("#!/bin/sh\necho 'dit 9.9.9 (test-target)'\n")
            os.chmod(path, 0o755)
            result = dit_doctor.check_binary(path)
        self.assertTrue(result["runs"])
        self.assertEqual(result["version"], "9.9.9")
        self.assertEqual(result["target"], "test-target")

    @unittest.skipUnless(os.name == "posix", "requires a POSIX shell")
    def test_real_subprocess_nonzero_exit(self):
        # Real subprocess that exits nonzero: runs must be False, no raise.
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "dit")
            with open(path, "w") as f:
                f.write("#!/bin/sh\nexit 3\n")
            os.chmod(path, 0o755)
            result = dit_doctor.check_binary(path)
        self.assertTrue(result["exists"])
        self.assertTrue(result["executable"])
        self.assertFalse(result["runs"])

    @unittest.skipUnless(os.name == "posix", "requires a POSIX shell")
    def test_real_subprocess_timeout(self):
        # Real subprocess that hangs past the probe timeout: contained as data.
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "dit")
            with open(path, "w") as f:
                f.write("#!/bin/sh\nsleep 5\n")
            os.chmod(path, 0o755)
            run = lambda argv: dit_doctor._run_command(argv, timeout=1)
            result = dit_doctor.check_binary(path, run=run)
        self.assertFalse(result["runs"])

    def test_run_command_missing_binary_returns_none(self):
        self.assertIsNone(dit_doctor._run_command(["/nonexistent-dit-binary-xyz"]))


class VerificationStepsTests(unittest.TestCase):
    def make_tools(self, host=MAC_HOST, missing=()):
        tools = []
        for spec in dit_doctor.TOOL_SPECS:
            applicable = host["platform"] in spec["applicable_on"]
            tools.append({
                "name": spec["name"],
                "applicable": applicable,
                "required": applicable and host["platform"] in spec["required_on"],
                "found": applicable and spec["name"] not in missing,
            })
        return tools

    def make_build(self, dit_runs=True, dit_exists=True):
        return {
            "dit": {"exists": dit_exists, "executable": dit_exists, "runs": dit_runs,
                    "version": "0.13.0-alpha" if dit_runs else None, "target": None},
            "dit_watch": {"exists": False, "executable": False, "runs": None},
        }

    def steps_by_id(self, host, tools, build, repo_root):
        steps = dit_doctor.verification_steps(host, tools, build, repo_root)
        return {s["id"]: s for s in steps}

    def test_all_available_on_tooled_macos(self):
        with tempfile.TemporaryDirectory() as tmp:
            os.makedirs(os.path.join(tmp, "compiler"))
            os.makedirs(os.path.join(tmp, "tests"))
            open(os.path.join(tmp, "compiler", "ditc.ll"), "w").close()
            open(os.path.join(tmp, "tests", "test_dit_doctor.py"), "w").close()
            steps = self.steps_by_id(MAC_HOST, self.make_tools(), self.make_build(), tmp)
        for step_id in ("native-build", "full-tests", "dit-smoke", "llvm-bootstrap", "doctor-tests"):
            self.assertTrue(steps[step_id]["available"], step_id)

    def test_linux_host_limits_native_steps(self):
        with tempfile.TemporaryDirectory() as tmp:
            os.makedirs(os.path.join(tmp, "compiler"))
            open(os.path.join(tmp, "compiler", "ditc.ll"), "w").close()
            steps = self.steps_by_id(
                LINUX_HOST, self.make_tools(LINUX_HOST), self.make_build(), tmp,
            )
        self.assertFalse(steps["native-build"]["available"])
        self.assertIn("macOS", steps["native-build"]["reason"])
        self.assertFalse(steps["full-tests"]["available"])
        self.assertTrue(steps["llvm-bootstrap"]["available"])
        self.assertTrue(steps["dit-smoke"]["available"])

    def test_linux_reason_omits_nonrequired_tools(self):
        # Regression: on Linux, xcrun is not applicable and as/ld are not
        # required, so their absence must NOT yield "required tool missing"
        # reasons — only genuine host-required tools (clang) may be cited.
        with tempfile.TemporaryDirectory() as tmp:
            tools = self.make_tools(LINUX_HOST, missing=("as", "ld", "xcrun", "clang"))
            steps = self.steps_by_id(LINUX_HOST, tools, self.make_build(), tmp)
        native_reason = steps["native-build"]["reason"]
        self.assertNotIn("required tool missing", native_reason)
        self.assertIn("macOS", native_reason)
        self.assertNotIn("xcrun", native_reason)
        # clang IS required on Linux, so the steps that need it may cite it.
        self.assertIn("clang", steps["llvm-bootstrap"]["reason"])
        self.assertIn("clang", steps["full-tests"]["reason"])

    def test_intel_macos_cannot_build_native(self):
        host = dict(MAC_HOST, arch="x86_64")
        with tempfile.TemporaryDirectory() as tmp:
            steps = self.steps_by_id(host, self.make_tools(), self.make_build(), tmp)
        self.assertFalse(steps["native-build"]["available"])
        self.assertIn("ARM64", steps["native-build"]["reason"])

    def test_missing_clang_blocks_tests_but_not_native_build(self):
        with tempfile.TemporaryDirectory() as tmp:
            steps = self.steps_by_id(
                MAC_HOST, self.make_tools(missing=("clang",)), self.make_build(), tmp,
            )
        self.assertTrue(steps["native-build"]["available"])
        self.assertFalse(steps["full-tests"]["available"])
        self.assertIn("clang", steps["full-tests"]["reason"])
        self.assertFalse(steps["llvm-bootstrap"]["available"])

    def test_missing_xcrun_blocks_native_build(self):
        with tempfile.TemporaryDirectory() as tmp:
            steps = self.steps_by_id(
                MAC_HOST, self.make_tools(missing=("xcrun",)), self.make_build(), tmp,
            )
        self.assertFalse(steps["native-build"]["available"])
        self.assertIn("xcrun", steps["native-build"]["reason"])

    def test_dit_smoke_unavailable_when_not_built(self):
        with tempfile.TemporaryDirectory() as tmp:
            steps = self.steps_by_id(
                MAC_HOST, self.make_tools(), self.make_build(dit_runs=False, dit_exists=False), tmp,
            )
        self.assertFalse(steps["dit-smoke"]["available"])
        self.assertIn("not built", steps["dit-smoke"]["reason"])

    def test_dit_smoke_unavailable_when_broken(self):
        with tempfile.TemporaryDirectory() as tmp:
            steps = self.steps_by_id(
                MAC_HOST, self.make_tools(), self.make_build(dit_runs=False, dit_exists=True), tmp,
            )
        self.assertFalse(steps["dit-smoke"]["available"])
        self.assertIn("does not run", steps["dit-smoke"]["reason"])

    def test_llvm_bootstrap_needs_ditc_ll(self):
        with tempfile.TemporaryDirectory() as tmp:  # empty repo: no compiler/ditc.ll
            steps = self.steps_by_id(MAC_HOST, self.make_tools(), self.make_build(), tmp)
        self.assertFalse(steps["llvm-bootstrap"]["available"])
        self.assertIn("ditc.ll", steps["llvm-bootstrap"]["reason"])

    def test_doctor_tests_needs_test_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            steps = self.steps_by_id(MAC_HOST, self.make_tools(), self.make_build(), tmp)
        self.assertFalse(steps["doctor-tests"]["available"])


class BuildReportTests(unittest.TestCase):
    def report(self, tmp, which_map=None, run=None, host=MAC_HOST, dit_path=None):
        return dit_doctor.build_report(
            repo_root=tmp,
            which=fake_which(which_map if which_map is not None else ALL_TOOLS),
            run=run or mac_run(),
            host=host,
            dit_path=dit_path or os.path.join(tmp, "build", "dit"),
        )

    def make_repo(self, tmp, with_dit=True, dit_script="#!/bin/sh\necho 'dit 0.13.0-alpha (arm64-apple-darwin)'\n"):
        os.makedirs(os.path.join(tmp, "build"), exist_ok=True)
        os.makedirs(os.path.join(tmp, "compiler"), exist_ok=True)
        os.makedirs(os.path.join(tmp, "tests"), exist_ok=True)
        open(os.path.join(tmp, "compiler", "ditc.ll"), "w").close()
        open(os.path.join(tmp, "tests", "test_dit_doctor.py"), "w").close()
        if with_dit:
            path = os.path.join(tmp, "build", "dit")
            with open(path, "w") as f:
                f.write(dit_script)
            os.chmod(path, 0o755)

    def test_all_present_ok(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.make_repo(tmp)
            report = self.report(tmp)
        self.assertTrue(report["ok"])
        self.assertEqual(report["missing_required"], [])
        self.assertFalse(report["dit_broken"])
        self.assertTrue(all(s["available"] for s in report["verification"]))

    def test_missing_required_tool_fails(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.make_repo(tmp)
            mapping = dict(ALL_TOOLS)
            mapping["xcrun"] = None
            report = self.report(tmp, which_map=mapping)
        self.assertFalse(report["ok"])
        self.assertEqual(report["missing_required"], ["xcrun"])

    def test_missing_optional_tool_still_ok_on_linux(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.make_repo(tmp)
            mapping = dict(ALL_TOOLS)
            mapping["as"] = None
            mapping["ld"] = None
            mapping["xcrun"] = None
            report = self.report(tmp, which_map=mapping, host=LINUX_HOST)
        self.assertTrue(report["ok"])
        self.assertEqual(report["missing_required"], [])

    def test_absent_build_dit_is_not_a_failure(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.make_repo(tmp, with_dit=False)
            report = self.report(tmp)
        self.assertTrue(report["ok"])
        smoke = next(s for s in report["verification"] if s["id"] == "dit-smoke")
        self.assertFalse(smoke["available"])

    def test_broken_build_dit_fails(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.make_repo(tmp)
            run = mac_run(extra={"build/dit": rc1(stderr="segfault")})
            report = self.report(tmp, run=run)
        self.assertFalse(report["ok"])
        self.assertTrue(report["dit_broken"])

    def test_report_is_json_serializable(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.make_repo(tmp)
            report = self.report(tmp)
        parsed = json.loads(json.dumps(report))
        self.assertEqual(parsed["tool"], "dit-doctor")
        self.assertIn("host", parsed)
        self.assertIn("tools", parsed)
        self.assertIn("verification", parsed)

    def test_dit_env_var_overrides_binary_path(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.make_repo(tmp, with_dit=False)
            custom = os.path.join(tmp, "custom-dit")
            with open(custom, "w") as f:
                f.write("x")
            os.chmod(custom, 0o755)
            with mock.patch.dict(os.environ, {"DIT": custom}):
                report = dit_doctor.build_report(
                    repo_root=tmp, which=fake_which(ALL_TOOLS), run=mac_run(), host=MAC_HOST,
                )
        self.assertEqual(report["build"]["dit"]["path"], custom)


class FormatTextTests(unittest.TestCase):
    def make_report(self, tmp, ok=True):
        return {
            "tool": "dit-doctor",
            "version": "0.1.0",
            "repo_root": tmp,
            "host": MAC_HOST,
            "tools": [
                {"name": "python3", "purpose": "", "applicable": True, "required": True,
                 "found": True, "path": "/usr/bin/python3", "version": "3.14.6"},
                {"name": "xcrun", "purpose": "", "applicable": True, "required": True,
                 "found": ok, "path": "/usr/bin/xcrun" if ok else None,
                 "version": "72" if ok else None},
            ],
            "build": {
                "dit": {"path": os.path.join(tmp, "build", "dit"), "exists": ok,
                        "executable": ok, "runs": ok, "version": "0.13.0-alpha",
                        "target": "arm64-apple-darwin"},
                "dit_watch": {"path": os.path.join(tmp, "build", "dit-watch"),
                              "exists": False, "executable": False, "runs": None},
            },
            "verification": [
                {"id": "native-build", "name": "n", "command": "make",
                 "available": ok, "reason": "ok" if ok else "required tool missing: xcrun"},
            ],
            "missing_required": [] if ok else ["xcrun"],
            "dit_broken": False,
            "ok": ok,
        }

    def test_text_contains_sections(self):
        with tempfile.TemporaryDirectory() as tmp:
            text = dit_doctor.format_text(self.make_report(tmp))
        for section in ("Host", "Tools", "Build artifacts", "Verification steps", "Result: OK"):
            self.assertIn(section, text)
        self.assertIn("macOS 26.6.2 (Darwin)", text)
        self.assertIn("arm64", text)

    def test_text_marks_missing_tool(self):
        with tempfile.TemporaryDirectory() as tmp:
            text = dit_doctor.format_text(self.make_report(tmp, ok=False))
        self.assertIn("MISSING", text)
        self.assertIn("Result: FAIL", text)
        self.assertIn("xcrun", text)


class CliTests(unittest.TestCase):
    def run_cli(self, argv, report):
        stdout = io.StringIO()
        with mock.patch.object(dit_doctor, "build_report", return_value=report):
            with contextlib.redirect_stdout(stdout):
                code = dit_doctor.main(argv)
        return code, stdout.getvalue()

    def base_report(self, ok=True):
        return {
            "tool": "dit-doctor", "version": "0.1.0", "repo_root": "/tmp/x",
            "host": MAC_HOST, "tools": [], "build": {
                "dit": {"path": "/tmp/x/build/dit", "exists": ok, "executable": ok,
                        "runs": ok, "version": "0.13.0-alpha", "target": "arm64-apple-darwin"},
                "dit_watch": {"path": "/tmp/x/build/dit-watch", "exists": False,
                              "executable": False, "runs": None},
            },
            "verification": [], "missing_required": [] if ok else ["clang"],
            "dit_broken": False, "ok": ok,
        }

    def test_exit_zero_when_ok(self):
        code, out = self.run_cli([], self.base_report(ok=True))
        self.assertEqual(code, 0)
        self.assertIn("Result: OK", out)

    def test_exit_one_when_missing_required(self):
        code, out = self.run_cli([], self.base_report(ok=False))
        self.assertEqual(code, 1)
        self.assertIn("Result: FAIL", out)

    def test_json_output(self):
        code, out = self.run_cli(["--json"], self.base_report(ok=True))
        self.assertEqual(code, 0)
        parsed = json.loads(out)
        self.assertEqual(parsed["tool"], "dit-doctor")
        self.assertTrue(parsed["ok"])

    def test_json_output_exit_one(self):
        code, out = self.run_cli(["--json"], self.base_report(ok=False))
        self.assertEqual(code, 1)
        self.assertFalse(json.loads(out)["ok"])

    def test_help_exits_zero(self):
        with contextlib.redirect_stdout(io.StringIO()):
            with self.assertRaises(SystemExit) as ctx:
                dit_doctor.main(["--help"])
        self.assertEqual(ctx.exception.code, 0)

    def test_unknown_argument_exits_two(self):
        with contextlib.redirect_stderr(io.StringIO()):
            with self.assertRaises(SystemExit) as ctx:
                dit_doctor.main(["--bogus"])
        self.assertEqual(ctx.exception.code, 2)

    def test_main_wiring_with_mocked_probes(self):
        # End-to-end through main() with only the probe layer mocked:
        # no host tool is required for this test to pass.
        with tempfile.TemporaryDirectory() as tmp:
            stdout = io.StringIO()
            with mock.patch.object(dit_doctor.shutil, "which", return_value=None):
                with mock.patch.object(dit_doctor, "_run_command", return_value=None):
                    with contextlib.redirect_stdout(stdout):
                        code = dit_doctor.main(["--repo", tmp, "--json"])
            report = json.loads(stdout.getvalue())
        # Every tool required on the *current* host platform must be reported
        # missing (python3 and clang everywhere; as/ld/xcrun on macOS).
        expected = {
            s["name"] for s in dit_doctor.TOOL_SPECS
            if dit_doctor.platform_key() in s["required_on"]
        }
        self.assertEqual(code, 1)
        self.assertEqual(set(report["missing_required"]), expected)
        self.assertIn("host", report)


if __name__ == "__main__":
    unittest.main(verbosity=2)
