#!/usr/bin/env python3
"""
Fail-closed provenance, cache integrity, and axiom-audit verifier for the
Windows compiled-Lean native host conformance suite.

Enforces:
  1. Local closure receipt integrity (dynamic module inventory from receipt.json,
     not a hardcoded module count): verifies schema, root (`LakeportWeb.Entry2.Root`),
     every repo source SHA-256, every `.olean` artifact SHA-256, tools/upstream
     digests, emitted C receipt digests, and local `lakeport.h`/`lakeport_runtime.c`.
  2. Remote Windows COFF runtime cache integrity (never trusts manifest.json alone
     and never treats the shared `!<arch>\\n` ar container magic/hash as proof of
     object target or compiler execution): verifies actual on-disk bytes/SHA-256
     of `libComponentEntry2Closure.a`, standard `ar` container magic, exact member
     name set, actual per-member COFF / COFF-bigobj AMD64 (`0x8664`) object headers
     bound to both the archive SHA-256 and the inspector binary SHA-256 (rejecting
     ELF, Wasm, LLVM bitcode, Mach-O, import/anonymous headers, non-AMD64 COFF,
     mixed, or corrupt members), `libStd.a`, `inputs.sha256`, live toolchain
     binary/include/archive hashes, `public_header_sha256` / `runtime_source_sha256`,
     and exact `cache_key` recomputation.
  3. Strict `#print axioms` allowlist audit (`propext`, `Classical.choice`, `Quot.sound`
     only) covering every theorem declared in `WindowsConformanceProofAudit.lean`.
  4. Disk-backed scratch guard refusing `/dev/shm`.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import struct
import sys
from pathlib import Path
from typing import Any

ALLOWED_AXIOMS = frozenset({"propext", "Classical.choice", "Quot.sound"})
ALLOWED_EXCLUDED_STEMS = frozenset({"ComponentEntry2Root"})
AR_CONTAINER_MAGIC = b"!<arch>\n"
AR_CONTAINER_MAGIC_HEX = "213c617263683e0a"
COFF_MACHINE_AMD64 = 0x8664
# Microsoft PE/COFF ANON_OBJECT_HEADER_BIGOBJ ClassID {D1BAA1C7-BAEE-4BA9-AF20-FAF66AA4DCB8} (mixed-endian GUID bytes)
COFF_BIGOBJ_CLASS_ID = bytes.fromhex("c7a1bad1eebaa94baf20faf66aa4dcb8")
ALLOWED_COFF_FORMATS = frozenset({"COFF", "COFF_BIGOBJ"})
HEX64_RE = re.compile(r"^[0-9a-f]{64}$")
LEAN_CFLAGS_TEMPLATE = (
    "--target=x86_64-w64-windows-gnu -O3 -DNDEBUG -w -nostdinc --sysroot=@TC@ "
    "-isystem @TC@/include/clang -I @TC@/include -pthread -fstack-clash-protection "
    "-ffp-contract=off -mno-incremental-linker-compatible -fdata-sections -ffunction-sections"
)
REQUIRED_THEOREMS = (
    "WindowsConformance.inc_adds_delta",
    "WindowsConformance.disabled_noop_preserves_state",
    "WindowsConformance.submit_enter_increments",
    "WindowsConformance.readonly_edit_preserves_state",
    "WindowsConformance.text_edit_preserves_secret_and_readonly",
    "WindowsConformance.secret_edit_isolates_plaintext_fields",
    "WindowsConformance.banner_independent_of_secret",
    "WindowsConformance.toggle_native_view_involutive",
    "WindowsConformance.decodeState_encodeState",
    "WindowsConformance.decodeState_rejects_empty",
    "WindowsConformance.decodeState_rejects_bad_magic",
)
EXPECTED_TOOLCHAIN_LIBS = (
    "LIBC__",
    "LIBC__ABI",
    "LIBGMP",
    "LIBINIT",
    "LIBLEANRT",
    "LIBPTHREAD",
    "LIBSTD",
    "LIBUNWIND",
    "LIBUV",
)
COFF_MACHINE_NAMES = {
    0x0000: "UNKNOWN",
    0x014C: "I386",
    0x01C0: "ARM",
    0x01C4: "ARMNT",
    0x8664: "AMD64",
    0xAA64: "ARM64",
}


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def inspect_coff_member_bytes(name: str, data: bytes) -> dict[str, Any]:
    """Inspect an individual archive member's actual binary header (COFF/bigobj vs non-COFF).

    Note: passing header inspection verifies the object container/machine header in the
    archive; by itself it does NOT prove compiler execution provenance (which additionally
    requires matched inputs, toolchain hashes, and rebuild receipts).
    """
    nbytes = len(data)
    head4 = data[:4]
    magic_hex = data[:8].hex()

    if head4 == b"\x7fELF":
        return {"name": name, "format": "ELF", "machine": "NON_COFF", "machine_hex": None, "bytes": nbytes, "magic_hex": magic_hex}
    if head4 == b"\x00asm":
        return {"name": name, "format": "WASM", "machine": "NON_COFF", "machine_hex": None, "bytes": nbytes, "magic_hex": magic_hex}
    if head4 in (b"BC\xc0\xde", b"\xde\xc0\x17\x0b"):
        return {"name": name, "format": "LLVM_BITCODE", "machine": "NON_COFF", "machine_hex": None, "bytes": nbytes, "magic_hex": magic_hex}
    if head4 in (b"\xfe\xed\xfa\xce", b"\xce\xfa\xed\xfe", b"\xfe\xed\xfa\xcf", b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe"):
        return {"name": name, "format": "MACH_O", "machine": "NON_COFF", "machine_hex": None, "bytes": nbytes, "magic_hex": magic_hex}

    if nbytes < 20:
        return {"name": name, "format": "CORRUPT_TRUNCATED", "machine": "UNKNOWN", "machine_hex": None, "bytes": nbytes, "magic_hex": magic_hex}

    sig1, sig2 = struct.unpack_from("<HH", data, 0)
    if sig1 == 0x0000 and sig2 == 0xFFFF:
        version, machine = struct.unpack_from("<HH", data, 4)
        machine_name = COFF_MACHINE_NAMES.get(machine, f"0x{machine:04x}")
        machine_hex = f"0x{machine:04x}"
        if version == 0:
            return {"name": name, "format": "COFF_IMPORT", "machine": machine_name, "machine_hex": machine_hex, "bytes": nbytes, "magic_hex": magic_hex}
        if nbytes < 56:
            return {"name": name, "format": "CORRUPT_BIGOBJ_TRUNCATED", "machine": machine_name, "machine_hex": machine_hex, "bytes": nbytes, "magic_hex": magic_hex}
        class_id = data[12:28]
        if version >= 2 and class_id == COFF_BIGOBJ_CLASS_ID:
            ptr_to_symtab, num_symbols = struct.unpack_from("<II", data, 40)
            num_sections = struct.unpack_from("<I", data, 48)[0]
            if 56 + num_sections * 40 > nbytes:
                return {"name": name, "format": "CORRUPT_BIGOBJ_SECTIONS", "machine": machine_name, "machine_hex": machine_hex, "bytes": nbytes, "magic_hex": magic_hex}
            if ptr_to_symtab != 0 and ptr_to_symtab + num_symbols * 20 > nbytes:
                return {"name": name, "format": "CORRUPT_BIGOBJ_SYMTAB", "machine": machine_name, "machine_hex": machine_hex, "bytes": nbytes, "magic_hex": magic_hex}
            return {"name": name, "format": "COFF_BIGOBJ", "machine": machine_name, "machine_hex": machine_hex, "bytes": nbytes, "magic_hex": magic_hex}
        return {"name": name, "format": f"COFF_ANON_V{version}", "machine": machine_name, "machine_hex": machine_hex, "bytes": nbytes, "magic_hex": magic_hex}

    machine, num_sections, _ts, ptr_to_symtab, num_symbols, size_of_opt, _chars = struct.unpack_from("<HHIIIHH", data, 0)
    machine_name = COFF_MACHINE_NAMES.get(machine, f"0x{machine:04x}")
    machine_hex = f"0x{machine:04x}"
    if machine not in COFF_MACHINE_NAMES or machine == 0x0000:
        return {"name": name, "format": "UNKNOWN_OR_UNSUPPORTED", "machine": machine_name, "machine_hex": machine_hex, "bytes": nbytes, "magic_hex": magic_hex}
    if size_of_opt != 0:
        return {"name": name, "format": "COFF_NON_OBJECT_OPTIONAL_HDR", "machine": machine_name, "machine_hex": machine_hex, "bytes": nbytes, "magic_hex": magic_hex}
    if 20 + num_sections * 40 > nbytes:
        return {"name": name, "format": "CORRUPT_COFF_SECTIONS", "machine": machine_name, "machine_hex": machine_hex, "bytes": nbytes, "magic_hex": magic_hex}
    if ptr_to_symtab != 0 and ptr_to_symtab + num_symbols * 18 > nbytes:
        return {"name": name, "format": "CORRUPT_COFF_SYMTAB", "machine": machine_name, "machine_hex": machine_hex, "bytes": nbytes, "magic_hex": magic_hex}
    return {"name": name, "format": "COFF", "machine": machine_name, "machine_hex": machine_hex, "bytes": nbytes, "magic_hex": magic_hex}


def inspect_coff_archive(archive_path: Path) -> dict[str, Any]:
    """Parse an ar archive directly and inspect every object member's binary format/machine."""
    raw = archive_path.read_bytes()
    archive_sha = sha256_bytes(raw)
    if not raw.startswith(AR_CONTAINER_MAGIC):
        raise ValueError(
            f"CORRUPT_AR_CONTAINER_MAGIC: got={raw[:8].hex()!r} expected={AR_CONTAINER_MAGIC_HEX!r} (!<arch>\\n)"
        )

    pos = 8
    long_names = b""
    members: list[dict[str, Any]] = []
    while pos < len(raw):
        if pos + 60 > len(raw):
            raise ValueError(f"CORRUPT_AR_HEADER: truncated member header at offset {pos}")
        hdr = raw[pos : pos + 60]
        if hdr[58:60] != b"`\n":
            raise ValueError(f"CORRUPT_AR_HEADER: invalid trailer at offset {pos}")
        raw_name = hdr[:16].decode("ascii", errors="strict")
        size_str = hdr[48:58].decode("ascii", errors="strict").strip()
        if not size_str.isdigit():
            raise ValueError(f"CORRUPT_AR_HEADER: invalid member size {size_str!r} at offset {pos}")
        size = int(size_str)
        start = pos + 60
        end = start + size
        if end > len(raw):
            raise ValueError(f"CORRUPT_AR_MEMBER: truncated member payload at offset {pos}")
        payload = raw[start:end]
        pos = end + (size & 1)

        stripped = raw_name.strip()
        if stripped in ("/", "/SYM64/", "__.SYMDEF", "__.SYMDEF SORTED"):
            continue
        if stripped == "//":
            long_names = payload
            continue
        if stripped.startswith("/") and stripped[1:].isdigit():
            off = int(stripped[1:])
            if off >= len(long_names):
                raise ValueError(f"CORRUPT_AR_LONGNAME: offset {off} out of range")
            tail = long_names[off:]
            slash_idx = tail.find(b"/")
            nl_idx = tail.find(b"\n")
            if slash_idx >= 0 and (nl_idx < 0 or slash_idx < nl_idx):
                name = tail[:slash_idx].decode("utf-8", errors="strict")
            elif nl_idx >= 0:
                name = tail[:nl_idx].rstrip(b"/\r").decode("utf-8", errors="strict")
            else:
                name = tail.rstrip(b"/\r\n\x00").decode("utf-8", errors="strict")
        elif stripped.startswith("#1/") and stripped[3:].isdigit():
            nlen = int(stripped[3:])
            if nlen > len(payload):
                raise ValueError(f"CORRUPT_AR_BSD_NAME: length {nlen} exceeds member payload")
            name = payload[:nlen].rstrip(b"\x00").decode("utf-8", errors="strict")
            payload = payload[nlen:]
        else:
            name = stripped.rstrip("/")

        entry = inspect_coff_member_bytes(name, payload)
        entry["sha256"] = sha256_bytes(payload)
        members.append(entry)

    if pos != len(raw):
        raise ValueError(f"CORRUPT_AR_TRAILING_BYTES: parsed {pos} of {len(raw)} bytes")

    self_path = Path(__file__).resolve()
    return {
        "schema": "lakeport.archive-member-inspection/1",
        "archive_path": str(archive_path),
        "archive_bytes": len(raw),
        "archive_sha256": archive_sha,
        "ar_magic_hex": raw[:8].hex(),
        "inspector_binary": str(self_path),
        "inspector_sha256": sha256_file(self_path),
        "members": members,
    }


def parse_llvm_readobj_report(
    output_text: str,
    *,
    archive_sha256: str,
    inspector_binary: str,
    inspector_sha256: str,
) -> dict[str, Any]:
    """Parse `llvm-readobj --file-headers <archive>` output into a bound member_inspection report."""
    members: list[dict[str, Any]] = []
    cur_name: str | None = None
    cur_format: str | None = None
    cur_arch: str | None = None
    cur_machine: str | None = None
    cur_machine_hex: str | None = None

    def flush() -> None:
        nonlocal cur_name, cur_format, cur_arch, cur_machine, cur_machine_hex
        if cur_name is None:
            return
        fmt_u = (cur_format or "").upper()
        if fmt_u.startswith("COFF-BIGOBJ"):
            norm_fmt = "COFF_BIGOBJ"
        elif fmt_u.startswith("COFF"):
            norm_fmt = "COFF"
        elif fmt_u.startswith("ELF"):
            norm_fmt = "ELF"
        elif fmt_u.startswith("WASM"):
            norm_fmt = "WASM"
        elif fmt_u.startswith("MACH-O"):
            norm_fmt = "MACH_O"
        else:
            norm_fmt = fmt_u or "UNKNOWN"

        mach_u = (cur_machine or "").upper()
        if "AMD64" in mach_u or "X86_64" in mach_u or "X86-64" in mach_u or cur_machine_hex == "0x8664":
            norm_mach = "AMD64"
            norm_hex = cur_machine_hex or "0x8664"
        elif cur_arch and cur_arch.lower() == "x86_64" and norm_fmt in ALLOWED_COFF_FORMATS:
            norm_mach = "AMD64"
            norm_hex = cur_machine_hex or "0x8664"
        else:
            norm_mach = cur_machine or cur_arch or "UNKNOWN"
            norm_hex = cur_machine_hex
        members.append(
            {
                "name": cur_name,
                "format": norm_fmt,
                "machine": norm_mach,
                "machine_hex": norm_hex,
            }
        )
        cur_name = cur_format = cur_arch = cur_machine = cur_machine_hex = None

    for raw_line in output_text.replace("\r\n", "\n").splitlines():
        line = raw_line.strip()
        if line.startswith("File:"):
            flush()
            val = line.split(":", 1)[1].strip()
            # Format: path/archive.a(Member.o)
            m = re.search(r"\(([^()]+)\)$", val)
            cur_name = m.group(1) if m else Path(val).name
        elif line.startswith("Format:"):
            cur_format = line.split(":", 1)[1].strip()
        elif line.startswith("Arch:"):
            cur_arch = line.split(":", 1)[1].strip()
        elif line.startswith("Machine:"):
            mval = line.split(":", 1)[1].strip()
            mh = re.search(r"\((0x[0-9A-Fa-f]+)\)", mval)
            cur_machine_hex = mh.group(1).lower() if mh else None
            cur_machine = re.sub(r"\s*\(0x[0-9A-Fa-f]+\)", "", mval).strip()
        elif "bitcode" in line.lower() and cur_name is not None and cur_format is None:
            cur_format = "LLVM_BITCODE"
    flush()
    return {
        "schema": "lakeport.archive-member-inspection/1",
        "archive_sha256": archive_sha256,
        "inspector_binary": inspector_binary,
        "inspector_sha256": inspector_sha256,
        "members": members,
    }


def parse_dumpbin_headers_report(
    output_text: str,
    *,
    archive_sha256: str,
    inspector_binary: str,
    inspector_sha256: str,
) -> dict[str, Any]:
    """Parse `dumpbin /headers <archive>` output into a bound member_inspection report."""
    members: list[dict[str, Any]] = []
    cur_name: str | None = None
    cur_format: str | None = None
    cur_anon_is_bigobj = False
    cur_machine: str | None = None
    cur_machine_hex: str | None = None

    def flush() -> None:
        nonlocal cur_name, cur_format, cur_anon_is_bigobj, cur_machine, cur_machine_hex
        if cur_name is None:
            return
        fmt = cur_format or "UNKNOWN"
        if fmt == "COFF_ANON_PENDING":
            fmt = "COFF_BIGOBJ" if cur_anon_is_bigobj else "COFF_ANON_UNSUPPORTED"
        members.append(
            {
                "name": cur_name,
                "format": fmt,
                "machine": cur_machine or "UNKNOWN",
                "machine_hex": cur_machine_hex,
            }
        )
        cur_name = cur_format = cur_machine = cur_machine_hex = None
        cur_anon_is_bigobj = False

    for raw_line in output_text.replace("\r\n", "\n").splitlines():
        line = raw_line.strip()
        m_member = re.match(r"^Archive member name at [0-9A-Fa-f]+:\s+(.+?)\s*$", line)
        if m_member:
            flush()
            raw_m = m_member.group(1).strip()
            parts = raw_m.split()
            cand = parts[-1] if parts else raw_m
            cur_name = cand.rstrip("/")
            continue
        if cur_name is None:
            continue
        if line == "File Type: COFF OBJECT":
            cur_format = "COFF"
        elif line == "File Type: ANONYMOUS OBJECT":
            cur_format = "COFF_ANON_PENDING"
        elif "d1baa1c7-baee-4ba9-af20-faf66aa4dcb8" in line.lower():
            cur_anon_is_bigobj = True
        elif "machine (x64)" in line.lower() and line.lower().startswith("8664"):
            cur_machine = "AMD64"
            cur_machine_hex = "0x8664"
        else:
            mm = re.match(r"^([0-9A-Fa-f]{4})\s+machine\s+\(([^)]+)\)", line)
            if mm:
                code = int(mm.group(1), 16)
                cur_machine_hex = f"0x{code:04x}"
                cur_machine = COFF_MACHINE_NAMES.get(code, mm.group(2).upper())
    flush()
    return {
        "schema": "lakeport.archive-member-inspection/1",
        "archive_sha256": archive_sha256,
        "inspector_binary": inspector_binary,
        "inspector_sha256": inspector_sha256,
        "members": members,
    }


def verify_archive_member_inspection(
    inspection: dict[str, Any],
    *,
    expected_archive_sha256: str,
    expected_members: list[str],
) -> dict[str, Any]:
    """Verify actual member object format/machine report bound to archive + inspector SHA-256."""
    if not isinstance(inspection, dict):
        raise ValueError("MISSING_MEMBER_INSPECTION: actual archive member object-format inspection report absent")
    if inspection.get("schema") != "lakeport.archive-member-inspection/1":
        raise ValueError(f"INVALID_MEMBER_INSPECTION_SCHEMA: {inspection.get('schema')!r}")
    if inspection.get("archive_sha256") != expected_archive_sha256:
        raise ValueError(
            f"MEMBER_INSPECTION_ARCHIVE_MISMATCH: report={inspection.get('archive_sha256')} "
            f"archive={expected_archive_sha256}"
        )
    inspector_bin = inspection.get("inspector_binary")
    inspector_sha = inspection.get("inspector_sha256")
    if not isinstance(inspector_bin, str) or not inspector_bin.strip():
        raise ValueError("MISSING_INSPECTOR_BINARY: member inspection must record inspector binary path")
    if not isinstance(inspector_sha, str) or not HEX64_RE.match(inspector_sha):
        raise ValueError(f"INVALID_INSPECTOR_SHA256: {inspector_sha!r}")

    members = inspection.get("members")
    if not isinstance(members, list) or not members:
        raise ValueError("EMPTY_MEMBER_INSPECTION: no inspected archive members reported")

    seen: dict[str, dict[str, Any]] = {}
    format_counts: dict[str, int] = {}
    bad_members: list[str] = []
    for entry in members:
        if not isinstance(entry, dict):
            raise ValueError(f"INVALID_MEMBER_INSPECTION_ENTRY: {entry!r}")
        name = entry.get("name")
        if not isinstance(name, str) or not name:
            raise ValueError(f"INVALID_MEMBER_NAME: {entry!r}")
        if name in seen:
            raise ValueError(f"DUPLICATE_INSPECTED_MEMBER: {name}")
        seen[name] = entry
        fmt = entry.get("format")
        mach = entry.get("machine")
        mach_hex = entry.get("machine_hex")
        if fmt not in ALLOWED_COFF_FORMATS or mach != "AMD64" or mach_hex != "0x8664":
            bad_members.append(f"{name}(format={fmt},machine={mach},machine_hex={mach_hex})")
        else:
            format_counts[fmt] = format_counts.get(fmt, 0) + 1

    if bad_members:
        preview = ", ".join(bad_members[:5])
        raise ValueError(
            f"NON_COFF_OR_WRONG_ARCH_MEMBER: {len(bad_members)} member(s) rejected "
            f"(expected COFF/COFF_BIGOBJ AMD64 0x8664): {preview}"
        )

    expected_set = set(expected_members)
    actual_set = set(seen.keys())
    if actual_set != expected_set:
        missing = sorted(expected_set - actual_set)[:5]
        extra = sorted(actual_set - expected_set)[:5]
        raise ValueError(
            f"INSPECTED_MEMBER_SET_MISMATCH: inspected={len(actual_set)} expected={len(expected_set)} "
            f"missing={missing} extra={extra}"
        )

    return {
        "inspector_binary": inspector_bin,
        "inspector_sha256": inspector_sha,
        "archive_sha256": expected_archive_sha256,
        "inspected_count": len(seen),
        "format_counts": format_counts,
    }


def reject_dev_shm(path: Path, label: str = "path") -> Path:
    resolved = Path(os.path.realpath(str(path)))
    if resolved == Path("/dev/shm") or str(resolved).startswith("/dev/shm/"):
        raise ValueError(f"refusing /dev/shm for {label}: {resolved}")
    return resolved


def verify_local_closure(
    receipt_path: Path,
    repo_root: Path,
    closure_dir: Path,
    *,
    require_emitted_c_on_disk: bool = False,
    verify_tools: bool = True,
    verify_upstream_oleans: bool = True,
) -> dict[str, Any]:
    reject_dev_shm(closure_dir, "closure_dir")
    if not receipt_path.is_file():
        raise ValueError(f"missing closure receipt: {receipt_path}")

    lp_h = repo_root / "packages/lakeport-web/host/lakeport.h"
    lp_c = repo_root / "packages/lakeport-web/host/lakeport_runtime.c"
    if not lp_h.is_file() or not lp_c.is_file():
        raise ValueError("missing packages/lakeport-web/host/lakeport.h or lakeport_runtime.c")
    lp_h_sha = sha256_file(lp_h)
    lp_c_sha = sha256_file(lp_c)

    raw_receipt = receipt_path.read_bytes()
    data = json.loads(raw_receipt.decode("utf-8"))
    if data.get("schema") != "lakeport.current-runtime-closure/1":
        raise ValueError(f"unexpected closure receipt schema: {data.get('schema')!r}")

    roots = data.get("roots")
    if not isinstance(roots, list) or "LakeportWeb.Entry2.Root" not in roots:
        raise ValueError(f"closure receipt missing required root LakeportWeb.Entry2.Root: {roots!r}")

    modules = data.get("modules")
    if not isinstance(modules, list) or len(modules) == 0:
        raise ValueError("closure receipt contains no modules")

    seen_modules: set[str] = set()
    c_entries: dict[str, str] = {}
    olean_checked = 0
    emitted_c_on_disk = 0
    missing_sources: list[str] = []
    mismatched_sources: list[str] = []

    for mod in modules:
        mod_name = mod.get("module")
        if not isinstance(mod_name, str) or not mod_name:
            raise ValueError(f"invalid module entry: {mod!r}")
        if mod_name in seen_modules:
            raise ValueError(f"duplicate module in closure receipt: {mod_name}")
        if mod_name == "LakeportAppRoot" or mod_name == "App" or mod_name.startswith("App."):
            raise ValueError(f"application module leaked into framework closure: {mod_name}")
        seen_modules.add(mod_name)

        src_str = mod.get("source", "")
        marker = "/packages/"
        idx = src_str.find(marker)
        if idx < 0:
            raise ValueError(f"unexpected module source path: {src_str}")
        rel = src_str[idx + 1 :]
        local_src = repo_root / rel
        if not local_src.is_file():
            missing_sources.append(rel)
            continue
        actual_src_sha = sha256_file(local_src)
        if actual_src_sha != mod.get("source_sha256"):
            mismatched_sources.append(rel)

        artifacts = mod.get("artifacts", {})
        if not isinstance(artifacts, dict):
            raise ValueError(f"missing artifacts map for module {mod_name}")

        expected_olean_rel = Path(*mod_name.split(".")).with_suffix(".olean")
        expected_olean_path = closure_dir / "lib" / expected_olean_rel
        olean_sha = None
        c_sha = None
        c_artifact_path: Path | None = None
        for art_path_str, art_sha in artifacts.items():
            p = Path(art_path_str)
            if p.suffix == ".olean":
                olean_sha = art_sha
                if not expected_olean_path.is_file():
                    raise ValueError(f"missing local olean for {mod_name}: {expected_olean_path}")
                if sha256_file(expected_olean_path) != art_sha:
                    raise ValueError(f"olean hash drift for {mod_name}: {expected_olean_path}")
                olean_checked += 1
            elif p.name == f"{mod_name}.c" and "/c/" in art_path_str:
                c_sha = art_sha
                c_artifact_path = closure_dir / "c" / f"{mod_name}.c"

        if not olean_sha:
            raise ValueError(f"module {mod_name} has no receipted .olean artifact")
        if not c_sha:
            raise ValueError(f"module {mod_name} has no receipted emitted C artifact")
        c_entries[f"{mod_name}.c"] = c_sha

        if c_artifact_path is not None and c_artifact_path.is_file():
            if sha256_file(c_artifact_path) != c_sha:
                raise ValueError(f"emitted C hash drift on disk: {c_artifact_path}")
            emitted_c_on_disk += 1

    if "LakeportWeb.Entry2.Root" not in seen_modules:
        raise ValueError("LakeportWeb.Entry2.Root missing from closure receipt modules")
    if missing_sources or mismatched_sources:
        raise ValueError(
            f"closure source drift: missing={len(missing_sources)} mismatched={len(mismatched_sources)}"
        )
    if olean_checked != len(modules):
        raise ValueError(f"incomplete olean closure: {olean_checked}/{len(modules)}")
    if require_emitted_c_on_disk and emitted_c_on_disk != len(modules):
        raise ValueError(
            f"emitted C incomplete on disk: {emitted_c_on_disk}/{len(modules)} "
            f"(olean-only closure cannot regenerate Windows COFF archive)"
        )

    lean_tool_path = ""
    lean_tool_sha = ""
    tools_checked = 0
    if verify_tools:
        tools_map = data.get("tools_sha256", {})
        if not isinstance(tools_map, dict) or not tools_map:
            raise ValueError("closure receipt missing tools_sha256")
        for tpath_str, tsha in tools_map.items():
            tp = Path(tpath_str)
            if tpath_str.endswith("/bin/lean"):
                lean_tool_path = tpath_str
                lean_tool_sha = tsha
            if not tp.is_file():
                raise ValueError(f"missing receipted closure tool/header: {tp}")
            if sha256_file(tp) != tsha:
                raise ValueError(f"receipted closure tool/header drift: {tp}")
            tools_checked += 1
        if not lean_tool_path:
            raise ValueError("closure receipt tools_sha256 missing executed lean binary entry")

    upstream_checked = 0
    if verify_upstream_oleans:
        up_map = data.get("upstream_olean_sha256", {})
        if not isinstance(up_map, dict) or not up_map:
            raise ValueError("closure receipt missing upstream_olean_sha256")
        for upath_str, usha in up_map.items():
            up = Path(upath_str)
            if not up.is_file():
                raise ValueError(f"missing receipted upstream olean: {up}")
            if sha256_file(up) != usha:
                raise ValueError(f"receipted upstream olean drift: {up}")
            upstream_checked += 1

    return {
        "schema": "lakeport.windows-conformance-local-provenance/1",
        "receipt_path": str(receipt_path),
        "receipt_sha256": sha256_bytes(raw_receipt),
        "roots": roots,
        "module_count": len(modules),
        "olean_checked": olean_checked,
        "emitted_c_on_disk": emitted_c_on_disk,
        "emitted_c_complete": emitted_c_on_disk == len(modules),
        "tools_checked": tools_checked,
        "upstream_oleans_checked": upstream_checked,
        "lean_tool_path": lean_tool_path,
        "lean_tool_sha256": lean_tool_sha,
        "lp_h_sha256": lp_h_sha,
        "lp_c_sha256": lp_c_sha,
        "c_entries": dict(sorted(c_entries.items())),
    }


def compute_expected_cache_key(
    inputs_digest: str,
    excluded_sorted: list[str],
    tc_probe: dict[str, Any],
) -> str:
    identity_lines = [
        f"CLANG_SHA={tc_probe['clang_sha256']}",
        f"CLANG_TARGET={tc_probe['clang_target']}",
        f"CLANG_VERSION={tc_probe['clang_version']}",
        f"INCLUDE_DIGEST={tc_probe['toolchain_include_digest']}",
        f"LEAN_VERSION={tc_probe['lean_version']}",
        f"LLVM_AR_SHA={tc_probe['llvm_ar_sha256']}",
        f"TCW={tc_probe['toolchain_path']}",
    ]
    tc_libs = tc_probe.get("toolchain_archive_sha256", {})
    for key in sorted(tc_libs.keys()):
        identity_lines.append(f"SHA_{key}={tc_libs[key]}")
    identity_lines.sort()

    # Matches build_windows_runtime.sh: echo "excluded=$(tr '\n' ',' <<<"${EXCLUDES_SORTED}")"
    excluded_wire = ",".join(excluded_sorted) + ","
    payload_lines = [
        "schema=lakeport.windows-runtime-cache/1",
        f"inputs_digest={inputs_digest}",
        f"excluded={excluded_wire}",
        f"cflags={LEAN_CFLAGS_TEMPLATE}",
        *identity_lines,
    ]
    payload = ("\n".join(payload_lines) + "\n").encode("utf-8")
    return sha256_bytes(payload)


def verify_remote_cache(
    local_prov: dict[str, Any],
    remote_probe: dict[str, Any],
) -> dict[str, Any]:
    manifest = remote_probe.get("manifest")
    if not isinstance(manifest, dict):
        raise ValueError("MISSING: remote windows-runtime-cache manifest.json absent or invalid JSON")
    if manifest.get("schema") != "lakeport.windows-runtime-cache/1":
        raise ValueError(f"INVALID_SCHEMA: {manifest.get('schema')!r}")

    # 1. Verify runtime header & C source pins against HEAD
    if manifest.get("public_header_sha256") != local_prov["lp_h_sha256"]:
        raise ValueError(
            f"STALE_PUBLIC_HEADER: cache={manifest.get('public_header_sha256')} "
            f"head={local_prov['lp_h_sha256']}"
        )
    if manifest.get("runtime_source_sha256") != local_prov["lp_c_sha256"]:
        raise ValueError(
            f"STALE_RUNTIME_SOURCE: cache={manifest.get('runtime_source_sha256')} "
            f"head={local_prov['lp_c_sha256']}"
        )

    # 2. Verify Windows COFF target (never ELF or Wasm)
    if manifest.get("clang_target") != "x86_64-w64-windows-gnu":
        raise ValueError(f"NON_COFF_TARGET: manifest clang_target={manifest.get('clang_target')!r}")

    # 3. Verify excluded stems cannot drop framework modules
    excluded = manifest.get("excluded_stems", [])
    if not isinstance(excluded, list) or not all(isinstance(x, str) for x in excluded):
        raise ValueError(f"INVALID_EXCLUDED_STEMS: {excluded!r}")
    disallowed = set(excluded) - ALLOWED_EXCLUDED_STEMS
    if disallowed:
        raise ValueError(f"DISALLOWED_EXCLUDED_STEMS: {sorted(disallowed)}")
    excluded_sorted = sorted(set(excluded))

    # 4. Derive expected inputs.sha256 dynamically from local closure receipt
    c_entries: dict[str, str] = local_prov["c_entries"]
    expected_lines: list[str] = []
    expected_members: list[str] = []
    for fname in sorted(c_entries.keys()):
        stem = fname[:-2] if fname.endswith(".c") else fname
        if stem in excluded_sorted:
            continue
        expected_lines.append(f"{c_entries[fname]}  {fname}")
        expected_members.append(f"{stem}.o")
    expected_inputs_text = ("\n".join(expected_lines) + "\n") if expected_lines else ""
    expected_inputs_digest = sha256_bytes(expected_inputs_text.encode("utf-8"))
    expected_count = len(expected_lines)

    if manifest.get("inputs_count") != expected_count:
        raise ValueError(
            f"STALE_MODULE_COUNT: cache={manifest.get('inputs_count')} expected={expected_count}"
        )
    if manifest.get("inputs_digest") != expected_inputs_digest:
        raise ValueError(
            f"STALE_INPUTS_DIGEST: cache={manifest.get('inputs_digest')} expected={expected_inputs_digest}"
        )
    if manifest.get("inputs_list_sha256") != expected_inputs_digest:
        raise ValueError(
            f"STALE_INPUTS_LIST_SHA: cache={manifest.get('inputs_list_sha256')} expected={expected_inputs_digest}"
        )

    # 5. Verify actual on-disk remote inputs.sha256 content
    actual_inputs_text = remote_probe.get("inputs_sha256_text")
    if not isinstance(actual_inputs_text, str) or not actual_inputs_text:
        raise ValueError("MISSING_INPUTS_LIST: remote inputs.sha256 missing or empty")
    normalized_remote_inputs = actual_inputs_text.replace("\r\n", "\n")
    actual_inputs_sha = sha256_bytes(normalized_remote_inputs.encode("utf-8"))
    if actual_inputs_sha != expected_inputs_digest or normalized_remote_inputs != expected_inputs_text:
        raise ValueError(
            f"CORRUPT_OR_STALE_INPUTS_FILE: actual_sha={actual_inputs_sha} expected={expected_inputs_digest}"
        )

    # 6. Verify actual on-disk libComponentEntry2Closure.a bytes, standard ar container magic,
    #    sha256, member listing, and actual per-member COFF/bigobj AMD64 object headers.
    #    Note: `!<arch>\n` is shared across ELF/Wasm/COFF ar containers and never proves
    #    object target or compiler execution by itself.
    arch = remote_probe.get("closure_archive")
    if not isinstance(arch, dict) or not arch.get("exists"):
        raise ValueError("MISSING_CLOSURE_ARCHIVE: remote libComponentEntry2Closure.a absent")
    if arch.get("ar_magic_hex") != AR_CONTAINER_MAGIC_HEX:
        raise ValueError(f"CORRUPT_AR_CONTAINER_MAGIC: got={arch.get('ar_magic_hex')!r} expected=!<arch>\\n")
    if arch.get("bytes") != manifest.get("closure_archive_bytes"):
        raise ValueError(
            f"ARCHIVE_SIZE_MISMATCH: disk={arch.get('bytes')} manifest={manifest.get('closure_archive_bytes')}"
        )
    if arch.get("sha256") != manifest.get("closure_archive_sha256"):
        raise ValueError(
            f"CORRUPT_CLOSURE_ARCHIVE: disk_sha={arch.get('sha256')} manifest={manifest.get('closure_archive_sha256')}"
        )
    actual_members = arch.get("members")
    if not isinstance(actual_members, list):
        raise ValueError("MISSING_ARCHIVE_MEMBERS: llvm-ar member listing unavailable")
    if len(actual_members) != expected_count or sorted(actual_members) != sorted(expected_members):
        raise ValueError(
            f"ARCHIVE_MEMBER_MISMATCH: disk_count={len(actual_members)} expected={expected_count}"
        )
    if manifest.get("closure_archive_members") != expected_count:
        raise ValueError(
            f"MANIFEST_MEMBER_COUNT_MISMATCH: manifest={manifest.get('closure_archive_members')} expected={expected_count}"
        )
    member_insp_summary = verify_archive_member_inspection(
        arch.get("member_inspection"),
        expected_archive_sha256=arch["sha256"],
        expected_members=expected_members,
    )

    # 7. Verify actual on-disk libStd.a and live remote toolchain identity
    libstd = remote_probe.get("libstd")
    if not isinstance(libstd, dict) or not libstd.get("exists"):
        raise ValueError("MISSING_LIBSTD: remote cached libStd.a absent")
    if libstd.get("bytes") != manifest.get("libstd_bytes"):
        raise ValueError(
            f"LIBSTD_SIZE_MISMATCH: disk={libstd.get('bytes')} manifest={manifest.get('libstd_bytes')}"
        )
    if libstd.get("sha256") != manifest.get("libstd_sha256"):
        raise ValueError(
            f"CORRUPT_LIBSTD: disk_sha={libstd.get('sha256')} manifest={manifest.get('libstd_sha256')}"
        )

    tc = remote_probe.get("toolchain")
    if not isinstance(tc, dict):
        raise ValueError("MISSING_TOOLCHAIN_PROBE: live remote toolchain identity absent")
    for field in (
        "toolchain_path",
        "lean_version",
        "clang_version",
        "clang_target",
        "clang_sha256",
        "llvm_ar_sha256",
        "toolchain_include_digest",
    ):
        if tc.get(field) != manifest.get(field):
            raise ValueError(
                f"TOOLCHAIN_DRIFT_{field.upper()}: live={tc.get(field)!r} manifest={manifest.get(field)!r}"
            )

    live_libs = tc.get("toolchain_archive_sha256", {})
    man_libs = manifest.get("toolchain_archive_sha256", {})
    if not isinstance(live_libs, dict) or not isinstance(man_libs, dict):
        raise ValueError("MISSING_TOOLCHAIN_ARCHIVES")
    for lib_key in EXPECTED_TOOLCHAIN_LIBS:
        if lib_key not in live_libs or live_libs[lib_key] in ("", "missing"):
            raise ValueError(f"MISSING_TOOLCHAIN_ARCHIVE: {lib_key}")
        if live_libs[lib_key] != man_libs.get(lib_key):
            raise ValueError(
                f"TOOLCHAIN_ARCHIVE_DRIFT_{lib_key}: live={live_libs[lib_key]} manifest={man_libs.get(lib_key)}"
            )
    if live_libs["LIBSTD"] != libstd["sha256"]:
        raise ValueError(
            f"LIBSTD_TOOLCHAIN_DRIFT: cache={libstd['sha256']} toolchain={live_libs['LIBSTD']}"
        )

    expected_flags = LEAN_CFLAGS_TEMPLATE.replace("@TC@", tc["toolchain_path"]).split()
    if manifest.get("compile_flags") != expected_flags:
        raise ValueError(
            f"COMPILE_FLAGS_MISMATCH: manifest={manifest.get('compile_flags')!r} expected={expected_flags!r}"
        )
    if manifest.get("leanc_equivalence") != "identical":
        raise ValueError(
            f"LEANC_EQUIVALENCE_NOT_IDENTICAL: manifest={manifest.get('leanc_equivalence')!r}"
        )

    # 8. Recompute cache_key from live inputs + live toolchain identity
    recomputed_key = compute_expected_cache_key(expected_inputs_digest, excluded_sorted, tc)
    if manifest.get("cache_key") != recomputed_key:
        raise ValueError(
            f"CACHE_KEY_MISMATCH: manifest={manifest.get('cache_key')} recomputed={recomputed_key}"
        )

    return {
        "status": "CURRENT",
        "modules": expected_count,
        "cache_key": recomputed_key,
        "inputs_digest": expected_inputs_digest,
        "closure_archive_sha256": arch["sha256"],
        "closure_archive_bytes": arch["bytes"],
        "member_inspection": member_insp_summary,
        "libstd_sha256": libstd["sha256"],
        "clang_target": tc["clang_target"],
        "lean_version": tc["lean_version"],
    }


def verify_axiom_audit(audit_text: str, required_theorems: tuple[str, ...] = REQUIRED_THEOREMS) -> dict[str, Any]:
    lines = [line.strip() for line in audit_text.replace("\r\n", "\n").splitlines() if line.strip()]
    found: dict[str, list[str]] = {}
    re_deps = re.compile(r"^'([^']+)'\s+depends on axioms:\s*\[([^\]]*)\]$")
    re_none = re.compile(r"^'([^']+)'\s+does not depend on any axioms$")

    for line in lines:
        if "error:" in line or "warning:" in line or "sorryAx" in line or "ofReduceBool" in line or "trustCompiler" in line:
            raise ValueError(f"forbidden error/warning/axiom in audit output: {line}")
        m_none = re_none.match(line)
        if m_none:
            found[m_none.group(1)] = []
            continue
        m_deps = re_deps.match(line)
        if m_deps:
            thm = m_deps.group(1)
            raw_ax = m_deps.group(2).strip()
            axioms = [a.strip() for a in raw_ax.split(",") if a.strip()] if raw_ax else []
            disallowed = [a for a in axioms if a not in ALLOWED_AXIOMS]
            if disallowed:
                raise ValueError(f"theorem {thm} uses disallowed axiom(s): {disallowed}")
            found[thm] = axioms
            continue
        raise ValueError(f"unrecognized line in axiom audit output: {line}")

    missing = [thm for thm in required_theorems if thm not in found]
    if missing:
        raise ValueError(f"missing required theorem(s) in axiom audit: {missing}")

    return {
        "status": "CLEAN",
        "theorems_verified": len(required_theorems),
        "axioms_by_theorem": found,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Windows compiled-Lean conformance provenance verifier")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_loc = sub.add_parser("verify-local-closure")
    p_loc.add_argument("--receipt", type=Path, required=True)
    p_loc.add_argument("--repo-root", type=Path, required=True)
    p_loc.add_argument("--closure-dir", type=Path, required=True)
    p_loc.add_argument("--require-emitted-c", action="store_true")
    p_loc.add_argument("--skip-tools", action="store_true")
    p_loc.add_argument("--skip-upstream-oleans", action="store_true")
    p_loc.add_argument("--out-json", type=Path)

    p_rem = sub.add_parser("verify-remote-cache")
    p_rem.add_argument("--local-prov", type=Path, required=True)
    p_rem.add_argument("--remote-probe", type=Path, required=True)

    p_insp = sub.add_parser("inspect-coff-archive")
    p_insp.add_argument("--archive", type=Path, required=True)
    p_insp.add_argument("--out-json", type=Path)

    p_ax = sub.add_parser("verify-axiom-audit")
    p_ax.add_argument("--audit-file", type=Path, required=True)

    p_shm = sub.add_parser("check-scratch-dir")
    p_shm.add_argument("--path", type=Path, required=True)

    args = parser.parse_args()
    try:
        if args.cmd == "verify-local-closure":
            res = verify_local_closure(
                args.receipt,
                args.repo_root,
                args.closure_dir,
                require_emitted_c_on_disk=args.require_emitted_c,
                verify_tools=not args.skip_tools,
                verify_upstream_oleans=not args.skip_upstream_oleans,
            )
            if args.out_json:
                reject_dev_shm(args.out_json, "out_json")
                args.out_json.parent.mkdir(parents=True, exist_ok=True)
                args.out_json.write_text(json.dumps(res, indent=2, sort_keys=True) + "\n", encoding="utf-8")
            print(
                f"PASS closure-receipt: modules={res['module_count']} olean_checked={res['olean_checked']} "
                f"emitted_c_on_disk={res['emitted_c_on_disk']} tools_checked={res['tools_checked']} "
                f"upstream_oleans_checked={res['upstream_oleans_checked']} "
                f"receipt_sha256={res['receipt_sha256']}"
            )
            return 0
        if args.cmd == "verify-remote-cache":
            local_prov = json.loads(args.local_prov.read_text(encoding="utf-8"))
            remote_probe = json.loads(args.remote_probe.read_text(encoding="utf-8"))
            res = verify_remote_cache(local_prov, remote_probe)
            insp = res["member_inspection"]
            print(
                f"CURRENT modules={res['modules']} cache_key={res['cache_key']} "
                f"archive_sha256={res['closure_archive_sha256']} bytes={res['closure_archive_bytes']} "
                f"formats={insp['format_counts']} inspector={Path(insp['inspector_binary']).name} "
                f"inspector_sha256={insp['inspector_sha256'][:16]} target={res['clang_target']}"
            )
            return 0
        if args.cmd == "inspect-coff-archive":
            res = inspect_coff_archive(args.archive)
            if args.out_json:
                reject_dev_shm(args.out_json, "out_json")
                args.out_json.parent.mkdir(parents=True, exist_ok=True)
                args.out_json.write_text(json.dumps(res, indent=2, sort_keys=True) + "\n", encoding="utf-8")
            fmts: dict[str, int] = {}
            for m in res["members"]:
                key = f"{m['format']}:{m['machine']}"
                fmts[key] = fmts.get(key, 0) + 1
            print(
                f"INSPECTED archive_sha256={res['archive_sha256']} bytes={res['archive_bytes']} "
                f"members={len(res['members'])} formats={fmts} "
                f"inspector_sha256={res['inspector_sha256']}"
            )
            return 0
        if args.cmd == "verify-axiom-audit":
            text = args.audit_file.read_text(encoding="utf-8")
            res = verify_axiom_audit(text)
            print(f"PASS axiom-audit: theorems={res['theorems_verified']} allowed_axioms={sorted(ALLOWED_AXIOMS)}")
            return 0
        if args.cmd == "check-scratch-dir":
            resolved = reject_dev_shm(args.path, "scratch")
            print(f"PASS scratch-dir: {resolved}")
            return 0
    except (ValueError, KeyError, OSError, json.JSONDecodeError) as exc:
        print(f"FAIL {args.cmd}: {exc}", file=sys.stderr)
        return 1
    return 2


if __name__ == "__main__":
    sys.exit(main())
