#!/usr/bin/env python3
"""dit doctor — zero-dependency host prerequisite checker for the Dit repo.

Reports OS/architecture, presence and versions of required tools
(python3, clang, as, ld, xcrun where applicable), whether build/dit
exists and runs, and which verification steps are available on the
current host.

Usage:
    python3 tools/dit_doctor.py            # human-readable report
    python3 tools/dit_doctor.py --json     # machine-readable report
    python3 tools/dit_doctor.py --repo DIR # check another checkout

Exit status:
    0  all required prerequisites for this host are present
    1  a required tool is missing, or build/dit exists but does not run
    2  usage error (argparse)

Only the Python 3 standard library is used. All probe failures are
reported as data; this program never raises on a missing tool.
"""

import argparse
import json
import os
import platform
import re
import shutil
import subprocess
import sys

DOCTOR_VERSION = "0.1.0"
REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

_PLATFORM_KEYS = {
    "Darwin": "macos",
    "Linux": "linux",
    "Windows": "windows",
}

_PLATFORM_DISPLAY = {
    "macos": "macOS",
    "linux": "Linux",
    "windows": "Windows",
    "other": "Unknown",
}

# Required-tool specifications. `required_on` lists the platform keys where
# a missing tool fails the doctor; `applicable_on` lists where the tool is
# meaningful at all (elsewhere it is reported as n/a). Version probes are
# tried in order; the first probe exiting 0 with output wins, because some
# tools (e.g. macOS ld) reject --version but accept -v.
TOOL_SPECS = [
    {
        "name": "python3",
        # Windows often exposes python.exe without python3.exe; try both.
        "candidates": ["python3", "python"],
        "applicable_on": ("macos", "linux", "windows", "other"),
        "required_on": ("macos", "linux", "windows", "other"),
        "purpose": "runs tools/dit_doctor.py, tools/dit-lsp.py and tests/test_dit_doctor.py",
        "version_probes": [["--version"]],
        "version_re": r"Python\s+(\S+)",
    },
    {
        "name": "clang",
        "applicable_on": ("macos", "linux", "windows", "other"),
        "required_on": ("macos", "linux", "windows", "other"),
        "purpose": "compiles compiler/ditc.ll and `dit llvm` output (portable bootstrap; required by make test)",
        "version_probes": [["--version"]],
        "version_re": r"clang version (\S+)",
    },
    {
        "name": "as",
        "applicable_on": ("macos", "linux"),
        "required_on": ("macos",),
        "purpose": "assembles src/dit.s and tools/dit-watch.s (macOS native build via make)",
        "version_probes": [["--version"], ["-v"]],
        "version_re": r"clang version (\S+)",
    },
    {
        "name": "ld",
        "applicable_on": ("macos", "linux"),
        "required_on": ("macos",),
        "purpose": "links build/dit and build/dit-watch (macOS native build via make)",
        "version_probes": [["--version"], ["-v"]],
        "version_re": r"PROJECT:(\S+)",
    },
    {
        "name": "xcrun",
        "applicable_on": ("macos",),
        "required_on": ("macos",),
        "purpose": "locates the macOS SDK (Makefile: xcrun -sdk macosx --show-sdk-path)",
        "version_probes": [["--version"]],
        "version_re": r"xcrun version (\d+(?:\.\d+)*)",
    },
]

DIT_VERSION_RE = re.compile(r"dit\s+(\S+)\s+\(([^)]+)\)")


def platform_key(system=None):
    """Map platform.system() to a coarse platform key."""
    return _PLATFORM_KEYS.get(system or platform.system(), "other")


def _safe_run(run, argv):
    """Call an injected runner; any raised error becomes a None result.

    The built-in _run_command already never raises; this wrapper keeps the
    same guarantee for substituted runners (e.g. test fakes).
    """
    try:
        return run(argv)
    except Exception:
        return None


def _run_command(argv, timeout=15):
    """Run argv, returning {rc, stdout, stderr}; None on any OS-level failure.

    Never raises: a missing binary, timeout, or decode error all yield None
    so callers can report the failure as data.
    """
    try:
        proc = subprocess.run(
            argv,
            capture_output=True,
            text=True,
            timeout=timeout,
        )
    except (OSError, subprocess.SubprocessError, ValueError):
        return None
    return {
        "rc": proc.returncode,
        "stdout": proc.stdout or "",
        "stderr": proc.stderr or "",
    }


def detect_host(run=None, system=None, machine=None):
    """Return host identity: OS, architecture, and best-effort OS version."""
    run = run or _run_command
    system = system or platform.system()
    machine = machine or platform.machine()
    key = platform_key(system)
    os_version = None
    if key == "macos":
        res = _safe_run(run, ["sw_vers", "-productVersion"])
        if res and res["rc"] == 0 and res["stdout"].strip():
            os_version = res["stdout"].strip().splitlines()[0]
    elif key == "linux":
        try:
            with open("/etc/os-release", "r", encoding="utf-8") as f:
                for line in f:
                    if line.startswith("PRETTY_NAME="):
                        os_version = line.split("=", 1)[1].strip().strip('"')
                        break
        except OSError:
            os_version = None
    if not os_version:
        os_version = platform.release() or None
    return {
        "platform": key,
        "system": system,
        "arch": machine or "unknown",
        "os_version": os_version,
    }


def _extract_version(text, pattern):
    """Extract a version string from probe output; None if nothing matches.

    When a pattern is configured, a non-matching banner yields None: an
    arbitrary banner is never presented as a parsed version. Only when no
    pattern is configured is the first line returned as a raw value.
    """
    if not text or not text.strip():
        return None
    if pattern:
        match = re.search(pattern, text)
        return match.group(1) if match else None
    return text.strip().splitlines()[0]


def check_tool(spec, host_platform, which=None, run=None):
    """Probe one tool; returns a result dict (never raises)."""
    which = which or shutil.which
    run = run or _run_command
    applicable = host_platform in spec["applicable_on"]
    required = host_platform in spec["required_on"]
    result = {
        "name": spec["name"],
        "purpose": spec["purpose"],
        "applicable": applicable,
        "required": required and applicable,
        "found": False,
        "path": None,
        "resolved_name": None,
        "version": None,
        "version_raw": None,
    }
    if not applicable:
        return result
    path = None
    for candidate in spec.get("candidates") or [spec["name"]]:
        path = which(candidate)
        if path:
            result["resolved_name"] = candidate
            break
    if not path:
        return result
    result["found"] = True
    result["path"] = path
    for probe in spec["version_probes"]:
        res = _safe_run(run, [path] + probe)
        if res and res["rc"] == 0:
            text = (res["stdout"] or "") + (res["stderr"] or "")
            version = _extract_version(text, spec["version_re"])
            if version:
                result["version"] = version
                break
            if text.strip() and result["version_raw"] is None:
                # Clearly labeled raw output; NOT a parsed version.
                result["version_raw"] = text.strip().splitlines()[0]
    return result


def check_binary(path, run=None, version_argv=("version",), expect_run=True):
    """Check a build artifact: existence, executability, and (optionally) that it runs."""
    run = run or _run_command
    result = {
        "path": path,
        "exists": os.path.isfile(path),
        "executable": os.access(path, os.X_OK),
        "runs": None,
        "version": None,
        "target": None,
    }
    if not expect_run:
        return result
    if not result["exists"] or not result["executable"]:
        result["runs"] = False
        return result
    res = _safe_run(run, [path] + list(version_argv))
    if not res or res["rc"] != 0:
        result["runs"] = False
        return result
    result["runs"] = True
    out = (res["stdout"] or "").strip()
    if out:
        match = DIT_VERSION_RE.search(out)
        if match:
            result["version"] = match.group(1)
            result["target"] = match.group(2)
        else:
            result["version"] = out.splitlines()[0]
    return result


def verification_steps(host, tools, build, repo_root):
    """Decide which verification steps this host can run right now.

    Pure logic over the host/tools/build dicts plus two file-existence
    probes under repo_root, so it is fully unit-testable with temp dirs.
    """
    tools_by_name = {t["name"]: t for t in tools}

    def missing_required(name):
        """True only when the tool is applicable AND required on this host but absent.

        A tool that is not applicable (e.g. xcrun on Linux) or not required
        (e.g. as/ld on Linux) must never produce a "required tool missing"
        reason.
        """
        tool = tools_by_name.get(name)
        return bool(tool and tool["applicable"] and tool["required"] and not tool["found"])

    steps = []

    native_reasons = []
    if host["platform"] != "macos":
        native_reasons.append("src/dit.s targets macOS ARM64 Mach-O only")
    elif host["arch"] != "arm64":
        native_reasons.append("src/dit.s targets ARM64 only (host arch: %s)" % host["arch"])
    for name in ("as", "ld", "xcrun"):
        if missing_required(name):
            native_reasons.append("required tool missing: %s" % name)
    native_ok = not native_reasons
    steps.append({
        "id": "native-build",
        "name": "Native macOS ARM64 build (build/dit + build/dit-watch)",
        "command": "make",
        "available": native_ok,
        "reason": "ok" if native_ok else "; ".join(native_reasons),
    })

    test_reasons = []
    if not native_ok:
        test_reasons.append("native build unavailable (%s)" % steps[0]["reason"])
    if missing_required("clang"):
        test_reasons.append("required tool missing: clang (LLVM IR tests)")
    tests_ok = not test_reasons
    steps.append({
        "id": "full-tests",
        "name": "End-to-end test suite (tests/run_tests.sh)",
        "command": "make test",
        "available": tests_ok,
        "reason": "ok" if tests_ok else "; ".join(test_reasons),
    })

    dit = build.get("dit", {})
    smoke_ok = bool(dit.get("runs"))
    if smoke_ok:
        smoke_reason = "ok"
    elif dit.get("exists"):
        smoke_reason = "build/dit exists but does not run (rebuild with make)"
    else:
        smoke_reason = "build/dit not built yet (run make)"
    steps.append({
        "id": "dit-smoke",
        "name": "dit binary smoke check (version + check)",
        "command": "build/dit version",
        "available": smoke_ok,
        "reason": smoke_reason,
    })

    llvm_reasons = []
    if missing_required("clang"):
        llvm_reasons.append("required tool missing: clang")
    if not os.path.isfile(os.path.join(repo_root, "compiler", "ditc.ll")):
        llvm_reasons.append("compiler/ditc.ll not found")
    llvm_ok = not llvm_reasons
    steps.append({
        "id": "llvm-bootstrap",
        "name": "Portable LLVM IR bootstrap (cross-platform)",
        "command": "clang -O3 -x ir compiler/ditc.ll -o ditc",
        "available": llvm_ok,
        "reason": "ok" if llvm_ok else "; ".join(llvm_reasons),
    })

    doctor_reasons = []
    if missing_required("python3"):
        doctor_reasons.append("required tool missing: python3")
    if not os.path.isfile(os.path.join(repo_root, "tests", "test_dit_doctor.py")):
        doctor_reasons.append("tests/test_dit_doctor.py not found")
    doctor_ok = not doctor_reasons
    steps.append({
        "id": "doctor-tests",
        "name": "dit doctor self-tests",
        "command": "python3 tests/test_dit_doctor.py",
        "available": doctor_ok,
        "reason": "ok" if doctor_ok else "; ".join(doctor_reasons),
    })

    return steps


def build_report(repo_root=REPO_ROOT, which=None, run=None, host=None, dit_path=None):
    """Collect the full doctor report as a plain dict (JSON-serializable)."""
    which = which or shutil.which
    run = run or _run_command
    host = host or detect_host(run=run)
    repo_root = os.path.abspath(repo_root)

    tools = [check_tool(spec, host["platform"], which=which, run=run) for spec in TOOL_SPECS]

    if dit_path is None:
        dit_path = os.environ.get("DIT") or os.path.join(repo_root, "build", "dit")
    build = {
        "dit": check_binary(dit_path, run=run),
        "dit_watch": check_binary(
            os.path.join(repo_root, "build", "dit-watch"),
            run=run,
            expect_run=False,
        ),
    }

    steps = verification_steps(host, tools, build, repo_root)

    missing_required = [
        t["name"] for t in tools if t["applicable"] and t["required"] and not t["found"]
    ]
    dit_broken = bool(build["dit"]["exists"]) and not build["dit"]["runs"]
    ok = not missing_required and not dit_broken

    return {
        "tool": "dit-doctor",
        "version": DOCTOR_VERSION,
        "repo_root": repo_root,
        "host": host,
        "tools": tools,
        "build": build,
        "verification": steps,
        "missing_required": missing_required,
        "dit_broken": dit_broken,
        "ok": ok,
    }


def _status_word(tool):
    if not tool["applicable"]:
        return "n/a"
    return "OK" if tool["found"] else ("MISSING" if tool["required"] else "missing")


def format_text(report):
    """Render the report as structured human-readable text."""
    host = report["host"]
    lines = []
    lines.append("dit doctor %s" % report["version"])
    lines.append("Repo: %s" % report["repo_root"])
    lines.append("")
    lines.append("Host")
    lines.append("  OS:           %s %s (%s)" % (
        _PLATFORM_DISPLAY.get(host["platform"], host["platform"]),
        host["os_version"] or "?", host["system"]))
    lines.append("  Architecture: %s" % host["arch"])
    lines.append("")
    lines.append("Tools")
    rows = []
    for tool in report["tools"]:
        req = "required" if tool["required"] else (
            "optional" if tool["applicable"] else "not applicable")
        version = tool["version"] or ("-" if tool["found"] else "")
        rows.append((tool["name"], _status_word(tool), tool["path"] or "-",
                     version, "(%s)" % req))
    width = max(len(r[0]) for r in rows) if rows else 0
    for name, status, path, version, req in rows:
        lines.append("  %-*s %-7s %-28s %-22s %s" % (width, name, status, path, version, req))
    lines.append("")
    lines.append("Build artifacts")
    dit = report["build"]["dit"]
    if dit["runs"]:
        dit_status = "OK      runs: dit %s (%s)" % (dit["version"] or "?", dit["target"] or "?")
    elif dit["exists"]:
        dit_status = "BROKEN  exists but does not run (rebuild with make)"
    else:
        dit_status = "absent  not built yet (run make)"
    lines.append("  build/dit        %s" % dit_status)
    watch = report["build"]["dit_watch"]
    watch_status = "present (not executed)" if watch["exists"] else "absent"
    lines.append("  build/dit-watch  %s" % watch_status)
    lines.append("")
    lines.append("Verification steps")
    for step in report["verification"]:
        mark = "yes" if step["available"] else "no "
        line = "  [%s] %-15s %s" % (mark, step["id"], step["command"])
        if not step["available"]:
            line += "  # %s" % step["reason"]
        lines.append(line)
    lines.append("")
    if report["ok"]:
        lines.append("Result: OK — all required prerequisites for this host are present.")
        if not dit["exists"]:
            lines.append("Next step: run make to build build/dit, then make test.")
    else:
        problems = []
        if report["missing_required"]:
            problems.append("missing required tools: %s" % ", ".join(report["missing_required"]))
        if report["dit_broken"]:
            problems.append("build/dit exists but does not run")
        lines.append("Result: FAIL — %s." % "; ".join(problems))
    return "\n".join(lines)


def main(argv=None):
    parser = argparse.ArgumentParser(
        prog="dit_doctor.py",
        description="Zero-dependency host prerequisite checker for the Dit repo.",
    )
    parser.add_argument("--json", action="store_true",
                        help="emit the report as JSON on stdout")
    parser.add_argument("--repo", default=REPO_ROOT,
                        help="repository root to check (default: parent of tools/)")
    args = parser.parse_args(argv)

    report = build_report(repo_root=args.repo)
    if args.json:
        print(json.dumps(report, indent=2))
    else:
        print(format_text(report))
    return 0 if report["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
