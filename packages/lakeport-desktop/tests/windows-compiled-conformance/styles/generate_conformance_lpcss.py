#!/usr/bin/env python3
"""
Deterministic .lpcss v1 stylesheet generator & verifier for the Windows compiled-Lean
conformance suite.

Emits valid LPCS v1 binary (magic=0x5343504C, version=1, flags=0) with:
- Real flexbox layout rules for .conformance-root, .toolbar, .btn, .field-input,
  .field-notes, .scroll-pane (fixed height + overflow-y: auto), .scroll-tall,
  and .native-host.
- Deliberate unsupported native CSS declarations on .unsupported-css-probe
  (`font-weight: 450.5` -> LP_CSS_DIAG_UNSUPPORTED_LOWERING and
  `transition-property: custom-unsupported-prop` -> LP_CSS_DIAG_NO_SHARED_CONSUMER)
  so Gate 1 verifies explicit host unsupported-CSS diagnostic emission without silent swallowing.
"""
from __future__ import annotations

import argparse
import hashlib
import struct
import sys
from pathlib import Path

LPCSS_MAGIC = 0x5343504C
LPCSS_VERSION = 1
LP_TAG_MATCH_ANY = 0xFF

RULES: list[tuple[str, list[tuple[str, str]]]] = [
    (
        "conformance-root",
        [
            ("display", "flex"),
            ("flex-direction", "column"),
            ("gap", "8px"),
            ("padding", "12px"),
            ("width", "100%"),
            ("background-color", "#f7f8fa"),
            ("color", "#14181f"),
            ("font-size", "14px"),
        ],
    ),
    (
        "status-banner",
        [
            ("font-size", "18px"),
            ("font-weight", "700"),
            ("color", "#111827"),
            ("margin-bottom", "4px"),
        ],
    ),
    (
        "unsupported-css-probe",
        [
            ("font-weight", "450.5"),
            ("transition-property", "custom-unsupported-prop"),
        ],
    ),
    (
        "toolbar",
        [
            ("display", "flex"),
            ("flex-direction", "row"),
            ("gap", "8px"),
            ("align-items", "center"),
        ],
    ),
    (
        "btn",
        [
            ("padding", "6px 12px"),
            ("background-color", "#2563eb"),
            ("color", "#ffffff"),
            ("border-radius", "4px"),
            ("min-width", "110px"),
            ("height", "32px"),
        ],
    ),
    (
        "btn-disabled",
        [
            ("background-color", "#9ca3af"),
            ("color", "#374151"),
        ],
    ),
    (
        "field-label",
        [
            ("font-size", "12px"),
            ("color", "#374151"),
        ],
    ),
    (
        "field-input",
        [
            ("width", "320px"),
            ("height", "32px"),
            ("padding", "4px 8px"),
            ("border-width", "1px"),
            ("border-color", "#cbd5e1"),
            ("background-color", "#ffffff"),
            ("color", "#0f172a"),
        ],
    ),
    (
        "field-ro",
        [
            ("background-color", "#e2e8f0"),
            ("color", "#475569"),
        ],
    ),
    (
        "field-notes",
        [
            ("width", "320px"),
            ("height", "64px"),
            ("padding", "4px 8px"),
            ("border-width", "1px"),
            ("border-color", "#cbd5e1"),
            ("background-color", "#ffffff"),
            ("color", "#0f172a"),
        ],
    ),
    (
        "scroll-pane",
        [
            ("width", "360px"),
            ("height", "120px"),
            ("overflow-y", "auto"),
            ("border-width", "1px"),
            ("border-color", "#94a3b8"),
            ("background-color", "#ffffff"),
            ("padding", "8px"),
        ],
    ),
    (
        "scroll-tall",
        [
            ("width", "320px"),
            ("height", "480px"),
            ("background-color", "#eff6ff"),
        ],
    ),
    (
        "scroll-item",
        [
            ("height", "28px"),
            ("color", "#1e293b"),
        ],
    ),
    (
        "native-host",
        [
            ("width", "240px"),
            ("height", "80px"),
            ("background-color", "#dbeafe"),
        ],
    ),
]


def encode_lpcss(rules: list[tuple[str, list[tuple[str, str]]]]) -> bytes:
    strings: list[str] = []
    index: dict[str, int] = {}

    def intern(value: str) -> int:
        if "\x00" in value:
            raise ValueError(f"embedded NUL in string: {value!r}")
        if value not in index:
            index[value] = len(strings)
            strings.append(value)
        return index[value]

    prepared: list[tuple[int, list[tuple[int, int]]]] = []
    for cls_name, decls in rules:
        cls_idx = intern(cls_name)
        decl_idxs = [(intern(prop), intern(val)) for prop, val in decls]
        prepared.append((cls_idx, decl_idxs))

    out = bytearray()
    # Header: magic(u32), version(u16), flags(u16), str_cnt(u32), rule_cnt(u32), kf_cnt(u32), reserved(u32)
    out += struct.pack("<IHHIIII", LPCSS_MAGIC, LPCSS_VERSION, 0, len(strings), len(prepared), 0, 0)
    for s in strings:
        raw = s.encode("utf-8")
        out += struct.pack("<H", len(raw))
        out += raw

    for source_order, (cls_idx, decl_idxs) in enumerate(prepared):
        # Rule metadata: layer_order(u16), source_order(u32), specificity(u32),
        # media_flags(u8), min_width(f32), max_width(f32), chain_len(u8)
        specificity = 10  # single class selector (0, 1, 0)
        out += struct.pack("<HIIBffB", 0, source_order, specificity, 0, 0.0, 0.0, 1)
        # Compound selector (flags == 0): combinator=0, tag=ANY(0xFF), pseudo=0, class_count=1, cls_idx(u32), attr_count=0
        out += struct.pack("<BBBBIB", 0, LP_TAG_MATCH_ANY, 0, 1, cls_idx, 0)
        # Declarations: decl_count(u16), then (prop_idx(u32), val_idx(u32), important(u8))
        out += struct.pack("<H", len(decl_idxs))
        for pidx, vidx in decl_idxs:
            out += struct.pack("<IIB", pidx, vidx, 0)

    return bytes(out)


def verify_lpcss(data: bytes) -> dict[str, object]:
    if len(data) < 24:
        raise ValueError("truncated LPCS header")
    magic, ver, flags, str_cnt, rule_cnt, kf_cnt, reserved = struct.unpack_from("<IHHIIII", data, 0)
    if magic != LPCSS_MAGIC or ver != LPCSS_VERSION or flags != 0 or kf_cnt != 0 or reserved != 0:
        raise ValueError(f"invalid LPCS header: magic={magic:#x} ver={ver} flags={flags}")
    off = 24
    strings: list[str] = []
    for _ in range(str_cnt):
        (slen,) = struct.unpack_from("<H", data, off)
        off += 2
        raw = data[off : off + slen]
        off += slen
        if b"\x00" in raw:
            raise ValueError("NUL byte in LPCS string")
        strings.append(raw.decode("utf-8"))
    parsed_rules = 0
    unsupported_probes: list[tuple[str, str]] = []
    for _ in range(rule_cnt):
        _layer, _src, _spec, _mflags, _minw, _maxw, chain_len = struct.unpack_from("<HIIBffB", data, off)
        off += 20
        for _ in range(chain_len):
            _comb, _tag, _pseudo, cls_cnt = struct.unpack_from("<BBBB", data, off)
            off += 4
            off += 4 * cls_cnt
            (attr_cnt,) = struct.unpack_from("<B", data, off)
            off += 1
            off += 9 * attr_cnt
        (decl_cnt,) = struct.unpack_from("<H", data, off)
        off += 2
        for _ in range(decl_cnt):
            pidx, vidx, imp = struct.unpack_from("<IIB", data, off)
            off += 9
            if imp not in (0, 1):
                raise ValueError(f"invalid important flag {imp}")
            prop = strings[pidx]
            val = strings[vidx]
            if (prop, val) in (("font-weight", "450.5"), ("transition-property", "custom-unsupported-prop")):
                unsupported_probes.append((prop, val))
        parsed_rules += 1
    if off != len(data):
        raise ValueError(f"trailing bytes in LPCS: parsed={off} total={len(data)}")
    return {
        "bytes": len(data),
        "sha256": hashlib.sha256(data).hexdigest(),
        "strings": str_cnt,
        "rules": parsed_rules,
        "unsupported_probes": unsupported_probes,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate or verify Windows conformance bundle.lpcss")
    parser.add_argument("output", type=Path, help="Output .lpcss path")
    parser.add_argument("--verify", action="store_true", help="Verify generated bytes and print summary")
    args = parser.parse_args()

    payload = encode_lpcss(RULES)
    summary = verify_lpcss(payload)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_bytes(payload)
    if args.verify:
        disk = args.output.read_bytes()
        assert disk == payload, "disk bytes diverged from generated payload"
        print(
            f"PASS lpcss: path={args.output} bytes={summary['bytes']} rules={summary['rules']} "
            f"strings={summary['strings']} probes={len(summary['unsupported_probes'])} "
            f"sha256={summary['sha256']}"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
