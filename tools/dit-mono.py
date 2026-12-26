#!/usr/bin/env python3
"""dit-mono.py — Compile-time monomorphization & minimal trait pass for Dit.

Implements docs/V1_CORE_SPECS.md §3 as a zero-dependency preprocessor that
lowers generic functions (type params A/B), call-site instantiations
(c<id><t1,t2>), and minimal trait impl declarations (T/I) into canonical
monomorphic Dit (f64..f191) accepted by dit check, dit compile, dit llvm,
and compiler/ditc.dt.

Dead generic templates emit 0 bytes. Duplicate instantiations reuse the
same mangled function ID.
"""
import re
import sys

TYPE_PARAMS = set("AB")
FN_DEF_RE = re.compile(r"^f(\d+)\s+([A-Za-z]+)>([A-Za-z]+)(@[A-Za-z]+)?\s+(.+)$")
TRAIT_RE = re.compile(r"^T(\d+)\s+f(\d+)\s+([A-Za-z]+)>([A-Za-z]+)(@[A-Za-z]+)?$")
IMPL_RE = re.compile(r"^I(\d+)\s+([A-Za-z])\s+f(\d+)$")
INST_RE = re.compile(r"\bc(\d+)<([A-Za-z](?:,[A-Za-z])*)>")
TCALL_RE = re.compile(r"\bT(\d+)<([A-Za-z])>")


def substitute_type(ch: str, mapping: dict[str, str]) -> str:
    return mapping.get(ch, ch)


def monomorphize(source: str) -> str:
    concrete_lines: list[str] = []
    generic_defs: dict[int, tuple[str, str, str, str]] = {}
    traits: dict[int, tuple[int, str, str, str]] = {}
    impls: dict[tuple[int, str], int] = {}

    for raw in source.splitlines():
        line = raw.strip()
        if not line or line.startswith(";"):
            continue
        m = TRAIT_RE.match(line)
        if m:
            tid, fid, ptypes, rtype, eff = int(m.group(1)), int(m.group(2)), m.group(3), m.group(4), m.group(5) or ""
            traits[tid] = (fid, ptypes, rtype, eff)
            continue
        m = IMPL_RE.match(line)
        if m:
            tid, ty, impl_fid = int(m.group(1)), m.group(2), int(m.group(3))
            if tid not in traits:
                raise ValueError(f"unknown trait T{tid} in impl I{tid} {ty} f{impl_fid}")
            impls[(tid, ty)] = impl_fid
            continue
        m = FN_DEF_RE.match(line)
        if m:
            fid, ptypes, rtype, eff, body = int(m.group(1)), m.group(2), m.group(3), m.group(4) or "", m.group(5)
            if any(c in TYPE_PARAMS for c in ptypes + rtype):
                generic_defs[fid] = (ptypes, rtype, eff, body)
                continue
        concrete_lines.append(line)

    used_ids: set[int] = set()
    for raw in concrete_lines:
        m = re.match(r"^f(\d+)\b", raw)
        if m:
            used_ids.add(int(m.group(1)))

    mono_tab: dict[tuple[int, tuple[str, ...]], int] = {}
    next_id = 32
    synth_lines: list[str] = []

    def get_or_instantiate(base_id: int, targs: tuple[str, ...]) -> int:
        nonlocal next_id
        key = (base_id, targs)
        if key in mono_tab:
            return mono_tab[key]
        if base_id not in generic_defs:
            raise ValueError(f"generic function f{base_id} not defined")
        ptypes, rtype, eff, body = generic_defs[base_id]
        tparams: list[str] = []
        for ch in ptypes + rtype:
            if ch in TYPE_PARAMS and ch not in tparams:
                tparams.append(ch)
        if len(targs) != len(tparams):
            raise ValueError(f"f{base_id} expects {len(tparams)} type arg(s), got {len(targs)}")
        mapping = dict(zip(tparams, targs))
        c_ptypes = "".join(substitute_type(c, mapping) for c in ptypes)
        c_rtype = "".join(substitute_type(c, mapping) for c in rtype)
        while next_id in used_ids:
            next_id += 1
        if next_id >= 64:
            raise ValueError("monomorphization table full (max id f63 for current src/dit.s)")
        mid = next_id
        used_ids.add(mid)
        next_id += 1
        mono_tab[key] = mid
        c_body = rewrite_line(body)
        synth_lines.append(f"f{mid} {c_ptypes}>{c_rtype}{eff} {c_body}")
        return mid

    def rewrite_line(line: str) -> str:
        def repl_trait(m: re.Match[str]) -> str:
            tid, ty = int(m.group(1)), m.group(2)
            if (tid, ty) not in impls:
                raise ValueError(f"missing impl for trait T{tid} type {ty}")
            return f"c{impls[(tid, ty)]}"

        def repl_inst(m: re.Match[str]) -> str:
            base_id = int(m.group(1))
            targs = tuple(m.group(2).split(","))
            mid = get_or_instantiate(base_id, targs)
            return f"c{mid}"

        line = TCALL_RE.sub(repl_trait, line)
        line = INST_RE.sub(repl_inst, line)
        return line

    out_concrete = [rewrite_line(line) for line in concrete_lines]
    return "\n".join(synth_lines + out_concrete) + "\n"


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        sys.stderr.write("usage: dit-mono.py <file.dt>\n")
        return 2
    with open(argv[1], "r", encoding="utf-8") as f:
        src = f.read()
    try:
        sys.stdout.write(monomorphize(src))
    except ValueError as e:
        sys.stderr.write(f"dit-mono error: {e}\n")
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
