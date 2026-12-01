#!/usr/bin/env python3
"""Deterministic wasm32 persistent-Nat lowering for Lean-emitted C files.

Exact counterpart to packages/lakeport-cli/src/LakeportCli/WasmNatLit.lean:
64-bit host `lean -c` emits Nat literals in [2^31, 2^63) as un-hoisted scalar
literals, whereas on 32-bit wasm32 those values are heap bignums. This pass
hoists them into per-TU `lean_obj_once` cells and self-audits the exact inverse
transform before writing.
"""
from __future__ import annotations

import pathlib
import re
import sys

MIN_PERSIST = 2147483648
MAX_PERSIST = 9223372036854775807
INCLUDE_ANCHOR = b"#include <lean/lean.h>"

NAT_CALL_RE = re.compile(
    rb'lean_unsigned_to_nat\(([0-9]+)u?\)|lean_cstr_to_nat\("([0-9]+)"\)'
)
ASSIGN_RE = re.compile(
    rb'^([ \t]*)([A-Za-z_][A-Za-z0-9_]*) = '
    rb'(?:lean_unsigned_to_nat\(([0-9]+)u?\)|lean_cstr_to_nat\("([0-9]+)"\));$'
)


def call_text(n: int, form: str) -> bytes:
    if form == "u":
        return f"lean_unsigned_to_nat({n}u)".encode("ascii")
    return f'lean_cstr_to_nat("{n}")'.encode("ascii")


def block_for(values: list[tuple[int, str]]) -> list[bytes]:
    out = [
        b"/* LP2 Stage 3b wasm32 persistent-Nat lowering (wasm32_natlit_persist.py, Report 132): Nat literals in",
        b"   [2^31, 2^63) are heap bignums on wasm32 but were emitted untracked by the 64-bit host compiler. */",
    ]
    for n, form in values:
        ns = str(n).encode("ascii")
        out.append(b"static lean_object* __lp2_w32_nat_" + ns + b" = NULL;")
        out.append(b"static lean_once_cell_t __lp2_w32_nat_" + ns + b"_once = LEAN_ONCE_CELL_INITIALIZER;")
        out.append(b"static lean_object* _init___lp2_w32_nat_" + ns + b"(void) {")
        out.append(b"    return " + call_text(n, form) + b";")
        out.append(b"}")
    return out


def once_line(indent: bytes, lhs: bytes, n: int) -> bytes:
    ns = str(n).encode("ascii")
    return (
        indent
        + lhs
        + b" = lean_obj_once(&__lp2_w32_nat_"
        + ns
        + b", &__lp2_w32_nat_"
        + ns
        + b"_once, _init___lp2_w32_nat_"
        + ns
        + b");"
    )


def in_range_calls(data: bytes) -> list[tuple[int, int, str]]:
    out = []
    for m in NAT_CALL_RE.finditer(data):
        if m.group(1) is not None:
            val = int(m.group(1))
            form = "u"
        else:
            val = int(m.group(2))
            form = "s"
        if MIN_PERSIST <= val <= MAX_PERSIST:
            out.append((m.start(), val, form))
    return out


def lower_bytes(before: bytes) -> tuple[bytes, int]:
    calls = in_range_calls(before)
    if not calls:
        return before, 0

    lines = before.split(b"\n")
    offsets: list[int] = []
    pos = 0
    for ln in lines:
        offsets.append(pos)
        pos += len(ln) + 1

    forms: dict[int, str] = {}
    occs: list[tuple[int, bytes, bytes]] = []
    covered: set[int] = set()
    inc_indices: list[int] = []

    for idx, ln in enumerate(lines):
        if ln == INCLUDE_ANCHOR:
            inc_indices.append(idx)
        m = ASSIGN_RE.match(ln)
        if m:
            indent, lhs, g_u, g_s = m.groups()
            if g_u is not None:
                digits = g_u
                val = int(g_u)
                form = "u"
            else:
                digits = g_s
                val = int(g_s)
                form = "s"
            if MIN_PERSIST <= val <= MAX_PERSIST:
                if digits != str(val).encode("ascii"):
                    raise ValueError(f"non-canonical Nat literal digits {digits!r}")
                prev = forms.get(val)
                if prev is not None and prev != form:
                    raise ValueError(f"inconsistent Nat literal form for {val}: {prev} vs {form}")
                forms[val] = form
                call_rel = len(indent) + len(lhs) + 3
                covered.add(offsets[idx] + call_rel)
                rew = once_line(indent, lhs, val)
                occs.append((idx, ln, rew))

    stray = [c for c in calls if c[0] not in covered]
    if stray or len(occs) != len(calls):
        raise ValueError(
            f"non-statement in-range Nat literal occurrences: {len(stray)} stray (matched {len(occs)} of {len(calls)})"
        )

    if len(inc_indices) != 1:
        raise ValueError(f"expected exactly one {INCLUDE_ANCHOR!r} line, found {len(inc_indices)}")
    inc0 = inc_indices[0]
    for idx, _, _ in occs:
        if idx <= inc0:
            raise ValueError(f"Nat literal at line {idx + 1} precedes #include <lean/lean.h>")

    values = sorted(forms.items(), key=lambda kv: kv[0])
    new_lines = list(lines)
    for idx, _, rew in occs:
        new_lines[idx] = rew
    blk = block_for(values)
    final_lines = new_lines[: inc0 + 1] + blk + new_lines[inc0 + 1 :]
    after = b"\n".join(final_lines)

    # Self-audit: exact inverse transform reproduces input and zero stray in-range calls remain.
    blk_bytes = b"\n".join(blk) + b"\n"
    if after.count(blk_bytes) != 1:
        raise ValueError("self-audit failed: helper block count != 1")
    rest = after.replace(blk_bytes, b"", 1)
    if in_range_calls(rest):
        raise ValueError("self-audit failed: in-range Nat literal remains outside helpers")
    inv_lines = rest.split(b"\n")
    for idx, orig, rew in occs:
        if inv_lines[idx] != rew:
            raise ValueError(f"self-audit failed at line {idx + 1}")
        inv_lines[idx] = orig
    if b"\n".join(inv_lines) != before:
        raise ValueError("self-audit failed: inverse transform did not reproduce input")

    return after, len(occs)


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        sys.stderr.write("usage: wasm32-natlit.py <in-dir-or-file> <out-dir-or-file>\n")
        return 2
    src = pathlib.Path(argv[1])
    dst = pathlib.Path(argv[2])
    if src.is_file():
        data = src.read_bytes()
        after, occs = lower_bytes(data)
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_bytes(after)
        return 0
    if not src.is_dir():
        sys.stderr.write(f"missing input: {src}\n")
        return 2
    files_changed = 0
    total_occs = 0
    for f in sorted(src.rglob("*.c")):
        rel = f.relative_to(src)
        out_f = dst / rel
        out_f.parent.mkdir(parents=True, exist_ok=True)
        after, occs = lower_bytes(f.read_bytes())
        out_f.write_bytes(after)
        if occs:
            files_changed += 1
            total_occs += occs
    print(f"wasm32-natlit: lowered {total_occs} occurrences across {files_changed} files")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
