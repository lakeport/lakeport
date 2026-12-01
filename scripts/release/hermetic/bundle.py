#!/usr/bin/env python3
"""Deterministic Lakeport runtime bundle (v3) and self-contained CLI archive builder & verifier.

Invoked with `python3 -I` by `scripts/release/hermetic/stages/70-bundle.sh`,
`scripts/release/hermetic/stages/80-audit.sh`, and `scripts/release/package-cli.sh`.
"""

from __future__ import annotations

import argparse
import gzip
import hashlib
import io
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import zipfile

WASM_V1_MAGIC = b"\x00asm\x01\x00\x00\x00"
ELF_MAGIC = b"\x7fELF"
MACHO_MAGICS = frozenset({
    b"\xfe\xed\xfa\xce", b"\xce\xfa\xed\xfe",
    b"\xfe\xed\xfa\xcf", b"\xcf\xfa\xed\xfe",
    b"\xca\xfe\xba\xbe",
})
AR_SPECIAL_MEMBERS = frozenset({
    "/", "/SYM64/", "__.SYMDEF", "__.SYMDEF SORTED", "__.SYMDEF_64", "__.SYMDEF_64 SORTED",
})

V3_EXTRA_CAPABILITIES = [
    "android-runtime-v2",
    "host-sources-v1",
    "em-cache-record-v1",
]

V3_DARWIN_EXTRA_CAPABILITIES = [
    "apple-runtime-v1",
]

V3_WIN32_EXTRA_CAPABILITIES = [
    "windows-desktop-v1",
]

DEFAULT_APPLE_TARGETS = [
    "macos-x86_64",
    "macos-arm64",
    "ios-sim-x86_64",
    "ios-sim-arm64",
    "ios-arm64",
]

DEFAULT_WINDOWS_TARGETS = [
    "x64",
]

V3_EXTRA_SDK_DIRS = [
    "packages/lakeport-android/java",
    "packages/lakeport-android/c",
    "packages/lakeport-ios/Sources",
    "packages/lakeport-ios/AppShell",
    "packages/lakeport-desktop/linux",
    "packages/lakeport-desktop/macos",
    "packages/lakeport-desktop/windows",
]

V3_EXTRA_SDK_FILES = [
    "packages/lakeport-ios/Package.swift",
]

V3_DEFAULT_OPTIONAL_SDK_DIRS = [
    "docs/api",
    "docs/cookbook",
    "site/content/docs",
]

V3_DEFAULT_SDK_TRACKED_EXCLUDES = [
    "docs/cookbook/fixtures/**",
    "**/test/**",
    "**/tests/**",
    "**/Tests/**",
    "**/fixtures/**",
    "**/Fixtures/**",
]

V3_DEFAULT_SDK_EXCLUDED_SEGMENTS = [
    "test",
    "tests",
    "Tests",
    "fixtures",
    "Fixtures",
]

REQUIRED_ANDROID_ABI_FILES = (
    "libInit_android.a",
    "libleanrt_android.a",
    "libuv.a",
    "libStd_android.a",
    "include/lean/lean.h",
    "include/githash.h",
    "receipt.json",
)


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            chunk = f.read(1 << 20)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def is_valid_hex64(s: str) -> bool:
    return bool(re.fullmatch(r"[0-9a-f]{64}", s)) and s != "0" * 64


def validate_version(version: str) -> None:
    if version == "latest" or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._+-]{0,127}", version) or ".." in version:
        raise SystemExit(f"bundle.py: invalid concrete release version '{version}'")


def dedup_preserve(items: list[str]) -> list[str]:
    seen = set()
    out = []
    for x in items:
        if x not in seen:
            seen.add(x)
            out.append(x)
    return out


def compile_sdk_exclude_pattern(pattern: str) -> re.Pattern[str]:
    """Compile a repo-relative POSIX glob or directory prefix exclusion into a regex."""
    pat = pattern.strip()
    while pat.startswith("./"):
        pat = pat[2:]
    pat = pat.lstrip("/")
    if not pat:
        return re.compile(r"a^")
    if pat.endswith("/"):
        pat = pat.rstrip("/") + "/**"
    if not any(ch in pat for ch in "*?["):
        return re.compile(r"^" + re.escape(pat) + r"(?:/.*)?$")

    parts: list[str] = ["^"]
    i = 0
    n = len(pat)
    while i < n:
        if pat.startswith("**/", i):
            parts.append("(?:.*/)?")
            i += 3
        elif pat[i:] == "/**":
            parts.append("(?:/.*)?")
            i += 3
        elif pat.startswith("/**", i):
            parts.append("(?:/.*)?")
            i += 3
        elif pat.startswith("**", i):
            parts.append(".*")
            i += 2
        elif pat[i] == "*":
            parts.append("[^/]*")
            i += 1
        elif pat[i] == "?":
            parts.append("[^/]")
            i += 1
        elif pat[i] == "[":
            j = i + 1
            if j < n and pat[j] in ("!", "^"):
                j += 1
            if j < n and pat[j] == "]":
                j += 1
            while j < n and pat[j] != "]":
                j += 1
            if j >= n:
                parts.append(re.escape("["))
                i += 1
            else:
                cls = pat[i + 1:j]
                if cls.startswith("!"):
                    cls = "^" + cls[1:]
                parts.append("[" + cls + "]")
                i = j + 1
        else:
            parts.append(re.escape(pat[i]))
            i += 1
    parts.append("$")
    return re.compile("".join(parts))


def compile_sdk_excludes(patterns: list[str]) -> list[re.Pattern[str]]:
    return [compile_sdk_exclude_pattern(p) for p in patterns if p and p.strip()]


def matches_sdk_exclude(
    rel_posix: str,
    compiled: list[re.Pattern[str]],
    excluded_segments: frozenset[str] = frozenset(),
) -> bool:
    norm = rel_posix.lstrip("./")
    if excluded_segments and any(seg in excluded_segments for seg in norm.split("/")):
        return True
    return any(rx.match(norm) is not None for rx in compiled)


def effective_v3_contract(base_contract: dict, target: str) -> dict:
    """Apply WS1 Interface 3 v3 overlay cleanly over runtime-bundle-contract.json.

    Fields already declared in runtime-bundle-contract.json (such as
    v3_bundle_schema, v3_capabilities, supported_android_abis,
    sdk_optional_tracked_dirs, sdk_tracked_excludes, and sdk_excluded_segments)
    are honored directly rather than overridden.
    """
    c = json.loads(json.dumps(base_contract))
    v3_schema = base_contract.get("v3_bundle_schema", "lakeport.runtime-bundle/3")
    c["bundle_schema"] = v3_schema
    c["supported_schemas"] = dedup_preserve(
        [v3_schema, "lakeport.runtime-bundle/2"] + list(c.get("supported_schemas", []))
    )
    allowed_dirs = list(c.get("allowed_top_level_dirs", []))
    allowed_dirs.extend(["android", "sdk-cache"])
    if target.startswith("darwin-"):
        allowed_dirs.append("apple")
    if target.startswith("win32-"):
        allowed_dirs.append("windows")
    c["allowed_top_level_dirs"] = dedup_preserve(allowed_dirs)
    v3_caps = list(base_contract.get("v3_capabilities") or V3_EXTRA_CAPABILITIES)
    if target.startswith("darwin-"):
        v3_caps = v3_caps + list(base_contract.get("v3_darwin_capabilities") or V3_DARWIN_EXTRA_CAPABILITIES)
    if target.startswith("win32-"):
        v3_caps = v3_caps + list(base_contract.get("v3_win32_capabilities") or V3_WIN32_EXTRA_CAPABILITIES)
    c["capabilities"] = dedup_preserve(list(c.get("capabilities", [])) + v3_caps)
    c["supported_android_abis"] = dedup_preserve(
        list(base_contract.get("supported_android_abis") or ["arm64-v8a", "x86_64"])
    )
    c["supported_apple_targets"] = dedup_preserve(
        list(base_contract.get("supported_apple_targets") or DEFAULT_APPLE_TARGETS)
    )
    c["supported_windows_targets"] = dedup_preserve(
        list(base_contract.get("supported_windows_targets") or DEFAULT_WINDOWS_TARGETS)
    )
    c["sdk_tracked_dirs"] = dedup_preserve(list(c.get("sdk_tracked_dirs", [])) + V3_EXTRA_SDK_DIRS)
    c["sdk_tracked_files"] = dedup_preserve(list(c.get("sdk_tracked_files", [])) + V3_EXTRA_SDK_FILES)
    if "sdk_optional_tracked_dirs" in base_contract:
        c["sdk_optional_tracked_dirs"] = dedup_preserve(list(base_contract.get("sdk_optional_tracked_dirs") or []))
    else:
        c["sdk_optional_tracked_dirs"] = list(V3_DEFAULT_OPTIONAL_SDK_DIRS)
    if "sdk_tracked_excludes" in base_contract:
        c["sdk_tracked_excludes"] = dedup_preserve(list(base_contract.get("sdk_tracked_excludes") or []))
    else:
        c["sdk_tracked_excludes"] = list(V3_DEFAULT_SDK_TRACKED_EXCLUDES)
    if "sdk_excluded_segments" in base_contract:
        c["sdk_excluded_segments"] = dedup_preserve(list(base_contract.get("sdk_excluded_segments") or []))
    else:
        c["sdk_excluded_segments"] = list(V3_DEFAULT_SDK_EXCLUDED_SEGMENTS)
    req_files = list(c.get("required_files", []))
    if "em-cache/lakeport-em-cache.json" not in req_files:
        req_files.append("em-cache/lakeport-em-cache.json")
    c["required_files"] = req_files
    return c


def classify_non_wasm_member(payload: bytes) -> str:
    if len(payload) < 8:
        return f"CORRUPT_TRUNCATED({len(payload)}B)"
    head4 = payload[:4]
    if head4 == ELF_MAGIC:
        return "ELF"
    if head4 in (b"BC\xc0\xde", b"\xde\xc0\x17\x0b"):
        return "LLVM_BITCODE"
    if head4 in (b"\xfe\xed\xfa\xce", b"\xce\xfa\xed\xfe", b"\xfe\xed\xfa\xcf", b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe"):
        return "MACH_O"
    if head4 == b"\x00asm":
        return f"WASM_BAD_VERSION({payload[:8].hex()})"
    if len(payload) >= 20:
        sig1 = int.from_bytes(payload[0:2], "little")
        sig2 = int.from_bytes(payload[2:4], "little")
        if sig1 == 0x0000 and sig2 == 0xFFFF:
            return "COFF_ANON_OR_BIGOBJ"
        if sig1 in (0x014C, 0x01C0, 0x01C4, 0x8664, 0xAA64):
            return f"COFF(machine=0x{sig1:04x})"
    return f"UNKNOWN({payload[:8].hex()})"


def parse_ar_members(rel_arch: str, ap: pathlib.Path):
    """Parse an ar archive and yield (member_name, payload_bytes), failing closed on corruption."""
    raw = ap.read_bytes()
    if len(raw) < 8 or raw[:8] != b"!<arch>\n":
        raise SystemExit(f"contract violation: '{rel_arch}' does not start with valid ar magic ('!<arch>\\n')")
    pos = 8
    long_names = b""
    members = []
    while pos < len(raw):
        if pos + 60 > len(raw):
            raise SystemExit(f"contract violation: '{rel_arch}' has truncated ar member header at offset {pos}")
        hdr = raw[pos:pos + 60]
        if hdr[58:60] != b"`\n":
            raise SystemExit(f"contract violation: '{rel_arch}' has invalid ar member header trailer at offset {pos}")
        try:
            raw_name = hdr[:16].decode("ascii")
            size_str = hdr[48:58].decode("ascii").strip()
        except UnicodeDecodeError:
            raise SystemExit(f"contract violation: '{rel_arch}' has non-ASCII ar member header at offset {pos}")
        if not size_str.isdigit():
            raise SystemExit(f"contract violation: '{rel_arch}' has invalid ar member size '{size_str}' at offset {pos}")
        size = int(size_str)
        start = pos + 60
        end = start + size
        if end > len(raw):
            raise SystemExit(
                f"contract violation: '{rel_arch}' has truncated ar member payload at offset {pos} "
                f"(need {end}, have {len(raw)})"
            )
        payload = raw[start:end]
        pad = size & 1
        if end + pad > len(raw):
            raise SystemExit(f"contract violation: '{rel_arch}' missing ar member alignment padding byte at offset {end}")
        pos = end + pad

        stripped = raw_name.strip()
        if stripped in AR_SPECIAL_MEMBERS:
            continue
        if stripped == "//":
            long_names = payload
            continue
        if stripped.startswith("/") and stripped[1:].isdigit():
            off = int(stripped[1:])
            if off >= len(long_names):
                raise SystemExit(f"contract violation: '{rel_arch}' has out-of-range GNU longname offset {off}")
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
                raise SystemExit(f"contract violation: '{rel_arch}' has invalid BSD extended name length {nlen}")
            name = payload[:nlen].rstrip(b"\x00").decode("utf-8", errors="strict")
            payload = payload[nlen:]
        else:
            name = stripped.rstrip("/")
        if name in AR_SPECIAL_MEMBERS:
            continue
        members.append((name, payload))

    if pos != len(raw):
        raise SystemExit(f"contract violation: '{rel_arch}' has trailing bytes ({pos} != {len(raw)})")
    if not members:
        raise SystemExit(f"contract violation: '{rel_arch}' contains zero object members")
    return members


def inspect_wasm_ar_archive(rel_arch: str, ap: pathlib.Path) -> list[str]:
    members = parse_ar_members(rel_arch, ap)
    names = []
    for name, payload in members:
        if len(payload) < 8 or payload[:8] != WASM_V1_MAGIC:
            fmt = classify_non_wasm_member(payload)
            raise SystemExit(
                f"contract violation: '{rel_arch}' member '{name}' is not a WebAssembly v1 object (detected {fmt})"
            )
        names.append(name)
    return names


def inspect_elf_ar_archive(rel_arch: str, ap: pathlib.Path) -> list[str]:
    members = parse_ar_members(rel_arch, ap)
    names = []
    for name, payload in members:
        if len(payload) < 4 or payload[:4] != ELF_MAGIC:
            fmt = classify_non_wasm_member(payload)
            raise SystemExit(
                f"contract violation: Android archive '{rel_arch}' member '{name}' is not an ELF object (detected {fmt})"
            )
        names.append(name)
    return names


def inspect_macho_ar_archive(rel_arch: str, ap: pathlib.Path) -> list[str]:
    members = parse_ar_members(rel_arch, ap)
    names = []
    for name, payload in members:
        if len(payload) < 4 or payload[:4] not in MACHO_MAGICS:
            fmt = classify_non_wasm_member(payload)
            raise SystemExit(
                f"contract violation: Apple archive '{rel_arch}' member '{name}' is not a Mach-O object (detected {fmt})"
            )
        names.append(name)
    return names


def inspect_coff_ar_archive(rel_arch: str, ap: pathlib.Path) -> list[str]:
    members = parse_ar_members(rel_arch, ap)
    names = []
    for name, payload in members:
        ok = False
        if len(payload) >= 20:
            sig1 = int.from_bytes(payload[0:2], "little")
            sig2 = int.from_bytes(payload[2:4], "little")
            if sig1 in (0x8664, 0x014C, 0xAA64) or (sig1 == 0x0000 and sig2 == 0xFFFF):
                ok = True
        if not ok:
            fmt = classify_non_wasm_member(payload)
            raise SystemExit(
                f"contract violation: Windows archive '{rel_arch}' member '{name}' is not a COFF object (detected {fmt})"
            )
        names.append(name)
    return names


def create_deterministic_targz(src_dir: pathlib.Path, out_path: pathlib.Path, source_date_epoch: int, subdirs=None) -> None:
    """Write a byte-for-byte deterministic .tar.gz with sorted paths, owner 0:0, and fixed mtime."""
    out_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_out = out_path.with_suffix(out_path.suffix + ".tmp")

    entries = []
    if subdirs is None:
        roots = [src_dir]
    else:
        roots = [src_dir / s for s in subdirs if (src_dir / s).exists()]

    for root in roots:
        if root.is_symlink():
            raise SystemExit(f"bundle.py: refusing symlink in archive root: {root}")
        if root != src_dir:
            rel_root = root.relative_to(src_dir).as_posix()
            entries.append((rel_root, root, root.is_dir()))
        if root.is_dir():
            for r, dirnames, filenames in os.walk(root, followlinks=False):
                dirnames.sort()
                filenames.sort()
                rp = pathlib.Path(r)
                for d in dirnames:
                    dp = rp / d
                    if dp.is_symlink():
                        raise SystemExit(f"bundle.py: refusing symlink dir in archive: {dp}")
                    entries.append((dp.relative_to(src_dir).as_posix(), dp, True))
                for f in filenames:
                    fp = rp / f
                    if fp.is_symlink():
                        raise SystemExit(f"bundle.py: refusing symlink file in archive: {fp}")
                    if not fp.is_file():
                        raise SystemExit(f"bundle.py: refusing non-regular file in archive: {fp}")
                    entries.append((fp.relative_to(src_dir).as_posix(), fp, False))

    entries.sort(key=lambda item: item[0].encode("utf-8"))

    with tmp_out.open("wb") as raw_f:
        with gzip.GzipFile(filename="", mode="wb", fileobj=raw_f, mtime=source_date_epoch, compresslevel=6) as gz:
            with tarfile.open(fileobj=gz, mode="w", format=tarfile.GNU_FORMAT) as tf:
                for rel, path, is_dir in entries:
                    ti = tarfile.TarInfo(name=rel)
                    ti.uid = 0
                    ti.gid = 0
                    ti.uname = ""
                    ti.gname = ""
                    ti.mtime = source_date_epoch
                    if is_dir:
                        ti.type = tarfile.DIRTYPE
                        ti.mode = 0o755
                        ti.size = 0
                        tf.addfile(ti)
                    else:
                        st = path.stat()
                        ti.type = tarfile.REGTYPE
                        ti.mode = 0o755 if (st.st_mode & 0o111) else 0o644
                        ti.size = st.st_size
                        with path.open("rb") as f:
                            tf.addfile(ti, fileobj=f)

    os.replace(tmp_out, out_path)


def create_deterministic_zip(src_dir: pathlib.Path, out_path: pathlib.Path, source_date_epoch: int, subdirs=None) -> None:
    """Write a deterministic .zip archive for win32-x64."""
    import time
    dt = time.gmtime(source_date_epoch)
    zip_time = (max(1980, dt.tm_year), dt.tm_mon, dt.tm_mday, dt.tm_hour, dt.tm_min, dt.tm_sec)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_out = out_path.with_suffix(out_path.suffix + ".tmp")

    files = []
    roots = [src_dir] if subdirs is None else [src_dir / s for s in subdirs if (src_dir / s).exists()]
    for root in roots:
        for r, dirnames, filenames in os.walk(root, followlinks=False):
            dirnames.sort()
            filenames.sort()
            rp = pathlib.Path(r)
            for f in filenames:
                fp = rp / f
                if fp.is_symlink() or not fp.is_file():
                    raise SystemExit(f"bundle.py: refusing non-regular file in zip: {fp}")
                files.append((fp.relative_to(src_dir).as_posix(), fp))
    files.sort(key=lambda item: item[0].encode("utf-8"))

    with zipfile.ZipFile(tmp_out, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        for rel, fp in files:
            zi = zipfile.ZipInfo(filename=rel, date_time=zip_time)
            zi.compress_type = zipfile.ZIP_DEFLATED
            mode = 0o755 if (fp.stat().st_mode & 0o111) else 0o644
            zi.external_attr = (mode & 0xFFFF) << 16
            zf.writestr(zi, fp.read_bytes())

    os.replace(tmp_out, out_path)


def validate_em_cache_record(em_cache_dir: pathlib.Path, manifest_files: dict[str, str] | None = None) -> dict:
    rec_path = em_cache_dir / "lakeport-em-cache.json"
    if not rec_path.is_file():
        raise SystemExit(f"contract violation: missing em-cache record '{rec_path}'")
    rec = json.loads(rec_path.read_text(encoding="utf-8"))
    if rec.get("schema") != "lakeport.em-cache/1":
        raise SystemExit(f"contract violation: unexpected em-cache record schema: {rec.get('schema')}")
    for req_field in ("emscripten_version", "emsdk_releases_hash", "clang_sha256", "llvm_major_minor"):
        val = rec.get(req_field)
        if not isinstance(val, str) or not val:
            raise SystemExit(f"contract violation: em-cache record missing string field '{req_field}'")
    if not is_valid_hex64(rec["clang_sha256"].lower()):
        raise SystemExit(f"contract violation: em-cache record invalid clang_sha256 '{rec['clang_sha256']}'")
    variants = rec.get("variants")
    if not isinstance(variants, list) or not variants or not all(isinstance(v, str) and v for v in variants):
        raise SystemExit("contract violation: em-cache record 'variants' must be a non-empty list of strings")
    archives = rec.get("archives")
    if not isinstance(archives, dict) or not archives:
        raise SystemExit("contract violation: em-cache record 'archives' must be a non-empty map")
    if (em_cache_dir / "sanity.txt").exists():
        raise SystemExit("contract violation: em-cache/sanity.txt must not ship in runtime bundle v3")
    if (em_cache_dir / "sysroot/lib/wasm32-emscripten/lto").exists():
        raise SystemExit("contract violation: em-cache/sysroot/lib/wasm32-emscripten/lto must not ship")
    for rel, want_sha in sorted(archives.items()):
        if "/lto/" in rel or rel.endswith("/lto"):
            raise SystemExit(f"contract violation: em-cache record must not declare LTO archive '{rel}'")
        if not isinstance(want_sha, str) or not is_valid_hex64(want_sha.lower()):
            raise SystemExit(f"contract violation: em-cache record invalid sha256 for '{rel}'")
        fp = em_cache_dir / rel
        if not fp.is_file():
            raise SystemExit(f"contract violation: em-cache record references missing archive 'em-cache/{rel}'")
        got_sha = manifest_files.get(f"em-cache/{rel}") if manifest_files is not None else sha256_file(fp)
        if got_sha != want_sha.lower():
            raise SystemExit(f"contract violation: em-cache archive SHA mismatch for 'em-cache/{rel}': got {got_sha}, want {want_sha}")
    return rec


def validate_android_abi_dir(abi: str, abi_dir: pathlib.Path, manifest_files: dict[str, str] | None = None) -> dict:
    rec_path = abi_dir / "receipt.json"
    if not rec_path.is_file():
        raise SystemExit(f"contract violation: missing android/{abi}/receipt.json")
    rec = json.loads(rec_path.read_text(encoding="utf-8"))
    if rec.get("schema") != "lakeport.android-runtime/2":
        raise SystemExit(f"contract violation: android/{abi}/receipt.json has unexpected schema '{rec.get('schema')}' (expected 'lakeport.android-runtime/2')")
    if rec.get("abi") and rec.get("abi") != abi:
        raise SystemExit(f"contract violation: android/{abi}/receipt.json abi mismatch ({rec.get('abi')})")
    hashes_map = rec.get("files") or rec.get("hashes") or {}
    if not isinstance(hashes_map, dict) or not hashes_map:
        raise SystemExit(f"contract violation: android/{abi}/receipt.json missing non-empty relative 'files'/'hashes' map")
    for rel, want_sha in sorted(hashes_map.items()):
        if rel.startswith("/") or ".." in pathlib.PurePosixPath(rel).parts:
            raise SystemExit(f"contract violation: android/{abi}/receipt.json contains non-relative path '{rel}'")
        if not isinstance(want_sha, str) or not is_valid_hex64(want_sha.lower()):
            raise SystemExit(f"contract violation: android/{abi}/receipt.json invalid sha256 for '{rel}'")
        fp = abi_dir / rel
        if not fp.is_file():
            raise SystemExit(f"contract violation: android/{abi}/{rel} declared in receipt is missing")
        got = manifest_files.get(f"android/{abi}/{rel}") if manifest_files is not None else sha256_file(fp)
        if got != want_sha.lower():
            raise SystemExit(f"contract violation: android/{abi}/{rel} sha256 mismatch: got {got}, want {want_sha}")

    for req_rel in REQUIRED_ANDROID_ABI_FILES:
        fp = abi_dir / req_rel
        if not fp.is_file():
            raise SystemExit(f"contract violation: missing required android file 'android/{abi}/{req_rel}'")
        if req_rel.endswith(".a"):
            inspect_elf_ar_archive(f"android/{abi}/{req_rel}", fp)

    fw_a = abi_dir / "libLakeportFramework_android.a"
    if fw_a.is_file():
        inspect_elf_ar_archive(f"android/{abi}/libLakeportFramework_android.a", fw_a)
    return rec


def validate_apple_slice_dir(slice_name: str, slice_dir: pathlib.Path, manifest_files: dict[str, str] | None = None) -> dict:
    rec_path = slice_dir / "receipt.json"
    if not rec_path.is_file():
        raise SystemExit(f"contract violation: missing apple/{slice_name}/receipt.json")
    rec = json.loads(rec_path.read_text(encoding="utf-8"))
    if rec.get("schema") != "lakeport.apple-runtime/1":
        raise SystemExit(
            f"contract violation: apple/{slice_name}/receipt.json has unexpected schema '{rec.get('schema')}' "
            f"(expected 'lakeport.apple-runtime/1')"
        )
    if rec.get("slice") and rec.get("slice") != slice_name:
        raise SystemExit(f"contract violation: apple/{slice_name}/receipt.json slice mismatch ({rec.get('slice')})")
    hashes_map = rec.get("files") or rec.get("hashes") or {}
    if not isinstance(hashes_map, dict) or not hashes_map:
        raise SystemExit(f"contract violation: apple/{slice_name}/receipt.json missing non-empty relative 'files' map")
    for rel, want_sha in sorted(hashes_map.items()):
        if rel.startswith("/") or ".." in pathlib.PurePosixPath(rel).parts:
            raise SystemExit(f"contract violation: apple/{slice_name}/receipt.json contains non-relative path '{rel}'")
        if not isinstance(want_sha, str) or not is_valid_hex64(want_sha.lower()):
            raise SystemExit(f"contract violation: apple/{slice_name}/receipt.json invalid sha256 for '{rel}'")
        fp = slice_dir / rel
        if not fp.is_file():
            raise SystemExit(f"contract violation: apple/{slice_name}/{rel} declared in receipt is missing")
        got = manifest_files.get(f"apple/{slice_name}/{rel}") if manifest_files is not None else sha256_file(fp)
        if got != want_sha.lower():
            raise SystemExit(f"contract violation: apple/{slice_name}/{rel} sha256 mismatch: got {got}, want {want_sha}")

    sfx = "macos" if slice_name.startswith("macos-") else "ios"
    required_files = (
        f"libInit_{sfx}.a",
        f"libleanrt_{sfx}.a",
        "libuv.a",
        f"libStd_{sfx}.a",
        "include/lean/lean.h",
        "include/githash.h",
        "receipt.json",
    )
    for req_rel in required_files:
        fp = slice_dir / req_rel
        if not fp.is_file():
            raise SystemExit(f"contract violation: missing required apple file 'apple/{slice_name}/{req_rel}'")
        if req_rel.endswith(".a"):
            inspect_macho_ar_archive(f"apple/{slice_name}/{req_rel}", fp)

    fw_a = slice_dir / f"libLakeportFramework_{sfx}.a"
    if not fw_a.is_file():
        raise SystemExit(f"contract violation: missing required apple framework archive 'apple/{slice_name}/{fw_a.name}'")
    inspect_macho_ar_archive(f"apple/{slice_name}/{fw_a.name}", fw_a)
    fw_rec_path = slice_dir / f"{fw_a.name}.receipt.json"
    if fw_rec_path.is_file():
        fw_rec = json.loads(fw_rec_path.read_text(encoding="utf-8"))
        if fw_rec.get("schema") != "lakeport.apple-framework/1":
            raise SystemExit(f"contract violation: apple/{slice_name}/{fw_rec_path.name} unexpected schema '{fw_rec.get('schema')}'")
        want_fw_sha = str(fw_rec.get("archive_sha256") or "").lower()
        got_fw_sha = manifest_files.get(f"apple/{slice_name}/{fw_a.name}") if manifest_files is not None else sha256_file(fw_a)
        if got_fw_sha != want_fw_sha:
            raise SystemExit(f"contract violation: apple/{slice_name}/{fw_a.name} sha256 mismatch vs receipt")
    return rec


def validate_windows_slice_dir(win_arch: str, slice_dir: pathlib.Path, manifest_files: dict[str, str] | None = None) -> dict:
    rec_path = slice_dir / "receipt.json"
    if not rec_path.is_file():
        raise SystemExit(f"contract violation: missing windows/{win_arch}/receipt.json")
    rec = json.loads(rec_path.read_text(encoding="utf-8"))
    if rec.get("schema") != "lakeport.windows-closure/1":
        raise SystemExit(
            f"contract violation: windows/{win_arch}/receipt.json has unexpected schema '{rec.get('schema')}' "
            f"(expected 'lakeport.windows-closure/1')"
        )
    if rec.get("arch") and rec.get("arch") != win_arch:
        raise SystemExit(f"contract violation: windows/{win_arch}/receipt.json arch mismatch ({rec.get('arch')})")
    arch_a = slice_dir / "libComponentEntry2Closure.a"
    if not arch_a.is_file():
        raise SystemExit(f"contract violation: missing windows/{win_arch}/libComponentEntry2Closure.a")
    want_sha = str(rec.get("archive_sha256") or "").lower()
    if not is_valid_hex64(want_sha):
        raise SystemExit(f"contract violation: windows/{win_arch}/receipt.json has invalid archive_sha256")
    got_sha = manifest_files.get(f"windows/{win_arch}/libComponentEntry2Closure.a") if manifest_files is not None else sha256_file(arch_a)
    if got_sha != want_sha:
        raise SystemExit(f"contract violation: windows/{win_arch}/libComponentEntry2Closure.a sha256 mismatch: got {got_sha}, want {want_sha}")
    want_closure_rec_sha = str(rec.get("closure_receipt_sha256") or "").lower()
    if want_closure_rec_sha:
        if not is_valid_hex64(want_closure_rec_sha):
            raise SystemExit(f"contract violation: windows/{win_arch}/receipt.json has invalid closure_receipt_sha256")
        if manifest_files is not None and "closure/historical-receipt.json" in manifest_files:
            if manifest_files["closure/historical-receipt.json"] != want_closure_rec_sha:
                raise SystemExit(
                    f"contract violation: windows/{win_arch}/receipt.json closure_receipt_sha256 does not match closure/historical-receipt.json"
                )
    inspect_coff_ar_archive(f"windows/{win_arch}/libComponentEntry2Closure.a", arch_a)
    return rec


def stage_runtime_bundle(
    *,
    rt_stage: pathlib.Path,
    version: str,
    target: str,
    contract: dict,
    sdk_source_dir: pathlib.Path,
    closure_release_dir: pathlib.Path,
    closure_archive_src: pathlib.Path,
    olean_base_src: pathlib.Path,
    std_archive_src: pathlib.Path,
    webrt_dir: pathlib.Path,
    em_cache_src: pathlib.Path,
    android_runtime_dir: pathlib.Path | None,
    android_framework_dir: pathlib.Path | None,
    apple_runtime_dir: pathlib.Path | None,
    apple_framework_dir: pathlib.Path | None,
    windows_closure_dir: pathlib.Path | None = None,
    enforce_webrt_pins: bool,
    sdk_cache_dir: pathlib.Path | None = None,
) -> dict:
    if target not in contract["supported_targets"]:
        raise SystemExit(f"bundle.py: target '{target}' not in contract supported_targets")
    validate_version(version)

    if rt_stage.exists():
        shutil.rmtree(rt_stage)
    rt_stage.mkdir(parents=True, exist_ok=True)

    manifest_files: dict[str, str] = {}

    def copy_regular_tracked(src: pathlib.Path, rel_dst: str) -> str:
        if src.is_symlink():
            raise SystemExit(f"refusing symlink in runtime bundle source: {src}")
        if not src.is_file():
            raise SystemExit(f"missing regular runtime artifact: {src}")
        if rel_dst in manifest_files:
            raise SystemExit(f"duplicate staged runtime bundle path: {rel_dst}")
        dst = rt_stage / rel_dst
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src, dst)
        os.chmod(dst, 0o644)
        digest = sha256_file(dst)
        manifest_files[rel_dst] = digest
        return digest

    def write_bytes_tracked(data: bytes, rel_dst: str) -> str:
        if rel_dst in manifest_files:
            raise SystemExit(f"duplicate staged runtime bundle path: {rel_dst}")
        dst = rt_stage / rel_dst
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_bytes(data)
        os.chmod(dst, 0o644)
        digest = sha256_bytes(data)
        manifest_files[rel_dst] = digest
        return digest

    # 1. Core archives, closure historical receipt & closure/lib
    if olean_base_src.resolve() != (closure_release_dir / "lib").resolve():
        raise SystemExit(
            f"oleanBaseSource ({olean_base_src}) must resolve to closureReleaseDir/lib ({closure_release_dir / 'lib'})"
        )

    closure_arch_sha = copy_regular_tracked(closure_archive_src, "closure/archives/libComponentEntry2Closure.a")
    copy_regular_tracked(std_archive_src, "archives/libStd.a")

    hist_receipt_src = closure_release_dir / "receipt.json"
    hist_receipt_sha = copy_regular_tracked(hist_receipt_src, "closure/historical-receipt.json")
    hist_receipt = json.loads(hist_receipt_src.read_text(encoding="utf-8"))
    if hist_receipt.get("schema") != "lakeport.current-runtime-closure/1":
        raise SystemExit(f"unexpected historical closure receipt schema: {hist_receipt.get('schema')}")

    closure_lib_files: dict[str, str] = {}
    for root_dir, dirnames, filenames in os.walk(olean_base_src, followlinks=False):
        dirnames.sort()
        filenames.sort()
        root_p = pathlib.Path(root_dir)
        for dname in dirnames:
            dp = root_p / dname
            if dp.is_symlink():
                raise SystemExit(f"refusing symlink directory in closure/lib: {dp}")
        for fname in filenames:
            fp = root_p / fname
            rel = fp.relative_to(olean_base_src).as_posix()
            closure_lib_files[rel] = copy_regular_tracked(fp, f"closure/lib/{rel}")

    # 2. Webrt archives, cflags/cxxflags, and headers
    for rel in ("build/init/libInit.a", "build/init/cflags.txt", "build/leanrt/libleanrt.a", "build/libuv/libuv.a"):
        copy_regular_tracked(webrt_dir / rel, f"webrt/{rel}")
    cxxflags = webrt_dir / "build/leanrt/cxxflags.txt"
    if cxxflags.is_file() and not cxxflags.is_symlink():
        copy_regular_tracked(cxxflags, "webrt/build/leanrt/cxxflags.txt")

    webrt_inc = webrt_dir / "build/include"
    if not webrt_inc.is_dir():
        raise SystemExit(f"missing webrt headers directory: {webrt_inc}")
    for root_dir, dirnames, filenames in os.walk(webrt_inc, followlinks=False):
        dirnames.sort()
        filenames.sort()
        root_p = pathlib.Path(root_dir)
        for dname in dirnames:
            if (root_p / dname).is_symlink():
                raise SystemExit(f"refusing symlink in webrt headers: {root_p / dname}")
        for fname in filenames:
            fp = root_p / fname
            rel = fp.relative_to(webrt_dir).as_posix()
            copy_regular_tracked(fp, f"webrt/{rel}")

    # 3. Prebuilt Emscripten sysroot cache (exclude *.lock and sanity.txt; keep symbol_lists/ and lakeport-em-cache.json)
    if not em_cache_src.is_dir():
        raise SystemExit(f"missing em-cache directory: {em_cache_src}")
    for root_dir, dirnames, filenames in os.walk(em_cache_src, followlinks=False):
        dirnames.sort()
        filenames.sort()
        root_p = pathlib.Path(root_dir)
        for dname in dirnames:
            if (root_p / dname).is_symlink():
                raise SystemExit(f"refusing symlink in em-cache: {root_p / dname}")
        for fname in filenames:
            if fname.endswith(".lock") or fname == "sanity.txt":
                continue
            fp = root_p / fname
            rel = fp.relative_to(em_cache_src).as_posix()
            copy_regular_tracked(fp, f"em-cache/{rel}")

    # 3b. Optional prebuilt SDK olean/C cache (stage 65; schema lakeport-lean-cache/6 entries + manifest)
    if sdk_cache_dir is not None and sdk_cache_dir.is_dir():
        for root_dir, dirnames, filenames in os.walk(sdk_cache_dir, followlinks=False):
            dirnames.sort()
            filenames.sort()
            root_p = pathlib.Path(root_dir)
            for dname in dirnames:
                if (root_p / dname).is_symlink():
                    raise SystemExit(f"refusing symlink in sdk-cache: {root_p / dname}")
            for fname in filenames:
                fp = root_p / fname
                rel = fp.relative_to(sdk_cache_dir).as_posix()
                copy_regular_tracked(fp, f"sdk-cache/{rel}")

    em_cache_rec = None
    if (rt_stage / "em-cache/lakeport-em-cache.json").is_file():
        em_cache_rec = validate_em_cache_record(rt_stage / "em-cache", manifest_files)

    # 4. Android runtime (stage 30) + Android framework closure (stage 50)
    android_abis: list[str] = []
    if android_runtime_dir is not None and android_runtime_dir.is_dir():
        for abi_entry in sorted(android_runtime_dir.iterdir()):
            if not abi_entry.is_dir() or abi_entry.is_symlink():
                continue
            abi = abi_entry.name
            if abi not in ("arm64-v8a", "x86_64"):
                continue
            for root_dir, dirnames, filenames in os.walk(abi_entry, followlinks=False):
                dirnames.sort()
                filenames.sort()
                root_p = pathlib.Path(root_dir)
                for dname in dirnames:
                    if (root_p / dname).is_symlink():
                        raise SystemExit(f"refusing symlink in android/{abi}: {root_p / dname}")
                for fname in filenames:
                    fp = root_p / fname
                    rel = fp.relative_to(abi_entry).as_posix()
                    copy_regular_tracked(fp, f"android/{abi}/{rel}")
            if android_framework_dir is not None:
                fw_abi_dir = android_framework_dir / abi
                if fw_abi_dir.is_dir():
                    for fname in sorted(p.name for p in fw_abi_dir.iterdir() if p.is_file()):
                        fp = fw_abi_dir / fname
                        rel_dst = f"android/{abi}/{fname}"
                        if rel_dst not in manifest_files:
                            copy_regular_tracked(fp, rel_dst)
            validate_android_abi_dir(abi, rt_stage / "android" / abi, manifest_files)
            android_abis.append(abi)

    # 4b. Apple runtime (stage 35) + Apple framework closure (stage 50) for darwin-* bundles
    apple_targets: list[str] = []
    supported_apple = list(contract.get("supported_apple_targets") or DEFAULT_APPLE_TARGETS)
    if apple_runtime_dir is not None and apple_runtime_dir.is_dir():
        for slice_entry in sorted(apple_runtime_dir.iterdir()):
            if not slice_entry.is_dir() or slice_entry.is_symlink():
                continue
            sl = slice_entry.name
            if sl not in supported_apple:
                continue
            for root_dir, dirnames, filenames in os.walk(slice_entry, followlinks=False):
                dirnames.sort()
                filenames.sort()
                root_p = pathlib.Path(root_dir)
                for dname in dirnames:
                    if (root_p / dname).is_symlink():
                        raise SystemExit(f"refusing symlink in apple/{sl}: {root_p / dname}")
                for fname in filenames:
                    fp = root_p / fname
                    rel = fp.relative_to(slice_entry).as_posix()
                    copy_regular_tracked(fp, f"apple/{sl}/{rel}")
            if apple_framework_dir is not None:
                fw_sl_dir = apple_framework_dir / sl
                if fw_sl_dir.is_dir():
                    for fname in sorted(p.name for p in fw_sl_dir.iterdir() if p.is_file()):
                        fp = fw_sl_dir / fname
                        rel_dst = f"apple/{sl}/{fname}"
                        if rel_dst not in manifest_files:
                            copy_regular_tracked(fp, rel_dst)
            validate_apple_slice_dir(sl, rt_stage / "apple" / sl, manifest_files)
            apple_targets.append(sl)
    if target.startswith("darwin-"):
        missing_apple = sorted(set(supported_apple) - set(apple_targets))
        if missing_apple:
            raise SystemExit(
                f"contract violation: darwin-* v3 runtime bundle missing Apple slice(s): {missing_apple}"
            )

    # 4c. Windows COFF framework closure (stage 50) for win32-* bundles
    windows_targets: list[str] = []
    supported_windows = list(contract.get("supported_windows_targets") or DEFAULT_WINDOWS_TARGETS)
    if windows_closure_dir is not None and windows_closure_dir.is_dir():
        for arch_entry in sorted(windows_closure_dir.iterdir()):
            if not arch_entry.is_dir() or arch_entry.is_symlink():
                continue
            warch = arch_entry.name
            if warch not in supported_windows:
                continue
            for root_dir, dirnames, filenames in os.walk(arch_entry, followlinks=False):
                dirnames.sort()
                filenames.sort()
                root_p = pathlib.Path(root_dir)
                for dname in dirnames:
                    if (root_p / dname).is_symlink():
                        raise SystemExit(f"refusing symlink in windows/{warch}: {root_p / dname}")
                for fname in filenames:
                    fp = root_p / fname
                    rel = fp.relative_to(arch_entry).as_posix()
                    copy_regular_tracked(fp, f"windows/{warch}/{rel}")
            validate_windows_slice_dir(warch, rt_stage / "windows" / warch, manifest_files)
            windows_targets.append(warch)
    if target.startswith("win32-"):
        missing_win = sorted(set(supported_windows) - set(windows_targets))
        if missing_win:
            raise SystemExit(
                f"contract violation: win32-* v3 runtime bundle missing Windows closure slice(s): {missing_win}"
            )

    # 5. Explicit git ls-files SDK, docs, host, mobile, desktop (honoring sdk_tracked_excludes
    # and sdk_excluded_segments), web-runtime & template snapshot
    sdk_optional_dirs = list(contract.get("sdk_optional_tracked_dirs") or [])
    sdk_excludes = compile_sdk_excludes(list(contract.get("sdk_tracked_excludes") or []))
    sdk_excluded_segments = frozenset(contract.get("sdk_excluded_segments") or [])

    git_commit = subprocess.check_output(
        ["git", "-C", str(sdk_source_dir), "rev-parse", "HEAD"], text=True
    ).strip()
    status_targets = [
        *contract["sdk_tracked_dirs"],
        *sdk_optional_dirs,
        *contract["sdk_tracked_files"],
    ]
    sdk_status_raw = subprocess.check_output(
        ["git", "-C", str(sdk_source_dir), "status", "--porcelain", "-z", "--", *status_targets]
    )
    dirty_entries = []
    for entry in sdk_status_raw.split(b"\x00"):
        if not entry or len(entry) < 4:
            continue
        rel_dirty = entry[3:].decode("utf-8", errors="replace")
        if not matches_sdk_exclude(rel_dirty, sdk_excludes, sdk_excluded_segments):
            dirty_entries.append(rel_dirty)
    sdk_git_dirty = bool(dirty_entries)

    tracked_paths: list[str] = []
    for rel_dir in contract["sdk_tracked_dirs"]:
        raw = subprocess.check_output(
            ["git", "-C", str(sdk_source_dir), "ls-files", "-z", "--", rel_dir]
        )
        items = [x.decode("utf-8") for x in raw.split(b"\x00") if x]
        items = [p for p in items if not matches_sdk_exclude(p, sdk_excludes, sdk_excluded_segments)]
        if not items:
            raise SystemExit(f"git ls-files returned no tracked files for '{rel_dir}' in {sdk_source_dir}")
        tracked_paths.extend(items)

    for rel_dir in sdk_optional_dirs:
        raw = subprocess.check_output(
            ["git", "-C", str(sdk_source_dir), "ls-files", "-z", "--", rel_dir]
        )
        items = [x.decode("utf-8") for x in raw.split(b"\x00") if x]
        items = [p for p in items if not matches_sdk_exclude(p, sdk_excludes, sdk_excluded_segments)]
        tracked_paths.extend(items)

    for rel_file in contract["sdk_tracked_files"]:
        raw = subprocess.check_output(
            ["git", "-C", str(sdk_source_dir), "ls-files", "-z", "--", rel_file]
        )
        items = [x.decode("utf-8") for x in raw.split(b"\x00") if x]
        if items != [rel_file]:
            raise SystemExit(f"git ls-files missing required tracked file '{rel_file}' in {sdk_source_dir}")
        if matches_sdk_exclude(rel_file, sdk_excludes, sdk_excluded_segments):
            raise SystemExit(f"required tracked file '{rel_file}' matched sdk_tracked_excludes/sdk_excluded_segments")
        tracked_paths.extend(items)

    for rel in sorted(set(tracked_paths)):
        src_p = sdk_source_dir / rel
        if src_p.is_symlink():
            raise SystemExit(f"refusing git-tracked symlink in SDK snapshot: {src_p}")
        if not src_p.is_file():
            raise SystemExit(f"missing git-tracked SDK file: {src_p}")
        copy_regular_tracked(src_p, f"sdk/{rel}")

    marker_payload = json.dumps({
        "schema": "lakeport.managed-sdk-marker/1",
        "bundle_schema": contract["bundle_schema"],
        "contract_schema": contract["contract_schema"],
        "version": version,
        "target": target,
        "sdk_git_commit": git_commit,
        "sdk_git_dirty": sdk_git_dirty,
    }, indent=2).encode("utf-8") + b"\n"
    write_bytes_tracked(marker_payload, "sdk/packages/lakeport-cli/src/.lakeport-sdk-marker")

    # 6. Verify closure historical receipt coherence & emit closure/relocation-manifest.json
    archives_map = hist_receipt.get("archives") or {}
    hist_arch_matches = [
        (k.replace("\\", "/"), v) for k, v in archives_map.items()
        if k.replace("\\", "/").endswith("/archives/libComponentEntry2Closure.a")
    ]
    if len(hist_arch_matches) != 1:
        raise SystemExit(
            f"historical closure receipt must bind exactly one libComponentEntry2Closure.a (found {len(hist_arch_matches)})"
        )
    hist_arch_key, hist_arch_val = hist_arch_matches[0]
    if str(hist_arch_val).lower() != closure_arch_sha:
        raise SystemExit(f"closure archive SHA mismatch: receipt={hist_arch_val}, staged={closure_arch_sha}")

    hist_prefix = hist_arch_key[:-len("/archives/libComponentEntry2Closure.a")]
    hist_lib_pfx = hist_prefix + "/lib/"
    hist_native_pfx = hist_prefix + "/native/obj/plain/"

    roots = list(hist_receipt.get("roots") or [])
    if not roots:
        raise SystemExit("historical closure receipt roots list is empty")
    roots_set = set(roots)
    for req_root in contract["required_closure_roots"]:
        if req_root not in roots_set:
            raise SystemExit(f"historical closure receipt missing required root '{req_root}'")

    modules_rows = hist_receipt.get("modules")
    if not isinstance(modules_rows, list) or not modules_rows:
        raise SystemExit("historical closure receipt modules array is missing or empty")

    req_sdk_pkgs = set(contract["required_sdk_packages"])
    expected_lib_rels = set()
    module_names = set()
    matched_sdk_modules = 0

    for row in modules_rows:
        mod_name = row.get("module")
        if not isinstance(mod_name, str) or not mod_name:
            raise SystemExit("historical closure receipt contains module row with missing/empty 'module'")
        if mod_name in module_names:
            raise SystemExit(f"historical closure receipt contains duplicate module '{mod_name}'")
        module_names.add(mod_name)
        rec_src = row.get("source")
        rec_sha = str(row.get("source_sha256") or "").lower()
        if not isinstance(rec_src, str) or not rec_src:
            raise SystemExit(f"closure module '{mod_name}' missing 'source'")
        if not is_valid_hex64(rec_sha):
            raise SystemExit(f"closure module '{mod_name}' has invalid source_sha256 '{rec_sha}'")
        imps = row.get("imports")
        if not isinstance(imps, list) or not all(isinstance(x, str) for x in imps):
            raise SystemExit(f"closure module '{mod_name}' missing string-array 'imports'")
        rec_src_norm = rec_src.replace("\\", "/")
        if "/packages/" in rec_src_norm:
            pkg_rel = "packages/" + rec_src_norm.split("/packages/")[-1]
            parts = pkg_rel.split("/")
            if len(parts) >= 3 and parts[1] in req_sdk_pkgs:
                sdk_key = "sdk/" + pkg_rel
                if sdk_key not in manifest_files:
                    raise SystemExit(
                        f"SDK snapshot ({sdk_source_dir}) missing '{sdk_key}' required by closure module '{mod_name}'"
                    )
                if manifest_files[sdk_key] != rec_sha:
                    raise SystemExit(
                        f"SDK source SHA drift for '{sdk_key}' ({mod_name}): snapshot={manifest_files[sdk_key]} vs closure={rec_sha}"
                    )
                matched_sdk_modules += 1
        own_olean = mod_name.replace(".", "/") + ".olean"
        saw_own = False
        for ak_raw, av in (row.get("artifacts") or {}).items():
            ak = ak_raw.replace("\\", "/")
            if ak.startswith(hist_lib_pfx):
                lib_rel = ak[len(hist_lib_pfx):]
                if lib_rel not in closure_lib_files:
                    raise SystemExit(f"closure/lib missing '{lib_rel}' declared by module '{mod_name}'")
                if closure_lib_files[lib_rel] != str(av).lower():
                    raise SystemExit(f"closure/lib SHA mismatch for '{lib_rel}'")
                expected_lib_rels.add(lib_rel)
                if lib_rel == own_olean:
                    saw_own = True
            elif ak.startswith(hist_native_pfx) and target.startswith("linux-"):
                # Linux desktop links host-native closure objects (DesktopPackager
                # buildValidatedLinuxClosureArchive); ship exactly the receipt-bound .o files.
                obj_rel = ak[len(hist_native_pfx):]
                if "/" in obj_rel or not obj_rel.endswith(".o"):
                    raise SystemExit(f"closure module '{mod_name}' has unsafe native object path '{obj_rel}'")
                got = copy_regular_tracked(closure_release_dir / "native/obj/plain" / obj_rel,
                                           f"closure/native/obj/plain/{obj_rel}")
                if got != str(av).lower():
                    raise SystemExit(f"closure native object SHA mismatch for '{obj_rel}'")
        if not saw_own:
            raise SystemExit(f"closure module '{mod_name}' missing its own .olean '{own_olean}' in historical receipt")

    for r in roots:
        if r not in module_names:
            raise SystemExit(f"historical closure receipt root '{r}' is not present in modules")

    stray_libs = set(closure_lib_files.keys()) - expected_lib_rels
    if stray_libs:
        raise SystemExit(f"closure/lib contains unattested stray files: {sorted(stray_libs)[:5]}")
    if matched_sdk_modules == 0:
        raise SystemExit("closure receipt did not match any bundled SDK modules")

    # 7. Validate Wasm v1 archive member headers on core Wasm archives + all em-cache .a archives
    core_wasm_archives = [
        "archives/libStd.a",
        "closure/archives/libComponentEntry2Closure.a",
        "webrt/build/init/libInit.a",
        "webrt/build/leanrt/libleanrt.a",
        "webrt/build/libuv/libuv.a",
    ]
    # Also inspect every em-cache .a archive present (and contract-required Wasm archives)
    em_wasm_archives = sorted(k for k in manifest_files if k.startswith("em-cache/sysroot/lib/") and k.endswith(".a"))
    required_wasm_archives = sorted(set(core_wasm_archives) | set(em_wasm_archives))
    # For v2 bundles or if em-cache record wasn't provided, also require contract's required_archive_files
    if em_cache_rec is None:
        required_wasm_archives = sorted(
            set(required_wasm_archives)
            | set(contract["required_archive_files"])
            | {f for f in contract["required_files"] if f.endswith(".a")}
        )
    else:
        # In v3 with stage-60 em-cache record, verify the real -fwasm-exceptions core archives
        # (libc.a, libc_optz.a, libc++-except.a, libc++abi-except.a, libcompiler_rt-wasm-sjlj.a or libcompiler_rt.a)
        for must_em in (
            "em-cache/sysroot/lib/wasm32-emscripten/libc.a",
            "em-cache/sysroot/lib/wasm32-emscripten/libc++-except.a",
            "em-cache/sysroot/lib/wasm32-emscripten/libc++abi-except.a",
        ):
            if must_em not in manifest_files:
                raise SystemExit(f"contract violation: missing required em-cache archive '{must_em}'")
        if (
            "em-cache/sysroot/lib/wasm32-emscripten/libcompiler_rt-wasm-sjlj.a" not in manifest_files
            and "em-cache/sysroot/lib/wasm32-emscripten/libcompiler_rt.a" not in manifest_files
        ):
            raise SystemExit(
                "contract violation: missing required em-cache compiler_rt archive "
                "(expected libcompiler_rt-wasm-sjlj.a or libcompiler_rt.a)"
            )

    wasm_archive_member_counts: dict[str, int] = {}
    for req_arch in required_wasm_archives:
        if req_arch not in manifest_files:
            raise SystemExit(f"contract violation: missing required archive '{req_arch}'")
        members = inspect_wasm_ar_archive(req_arch, rt_stage / req_arch)
        wasm_archive_member_counts[req_arch] = len(members)
        if req_arch == "closure/archives/libComponentEntry2Closure.a":
            member_set = set(members)
            if len(members) != len(member_set):
                raise SystemExit(f"contract violation: '{req_arch}' contains duplicate Wasm object member names")
            expected_objs = {f"{m}.o" for m in module_names}
            unexpected_objs = sorted(member_set - expected_objs)
            if unexpected_objs:
                raise SystemExit(
                    f"contract violation: '{req_arch}' contains unexpected Wasm object members: {unexpected_objs[:5]}"
                )
            missing_objs = sorted(expected_objs - member_set)
            if missing_objs:
                raise SystemExit(
                    f"contract violation: '{req_arch}' missing Wasm object member(s) for closure receipt modules: {missing_objs[:5]}"
                )

    reloc_manifest = {
        "schema": "lakeport.closure-relocation/1",
        "historical_receipt_rel": "closure/historical-receipt.json",
        "historical_receipt_sha256": hist_receipt_sha,
        "historical_closure_prefix": hist_prefix,
        "closure_archive_rel": "closure/archives/libComponentEntry2Closure.a",
        "closure_archive_sha256": closure_arch_sha,
        "lib_dir_rel": "closure/lib",
        "sdk_root_rel": "sdk",
        "sdk_git_commit": git_commit,
        "sdk_git_dirty": sdk_git_dirty,
        "module_count": len(modules_rows),
        "lib_file_count": len(closure_lib_files),
        "verified_sdk_module_count": matched_sdk_modules,
        "wasm_v1_archive_member_counts": wasm_archive_member_counts,
    }
    write_bytes_tracked(
        json.dumps(reloc_manifest, indent=2).encode("utf-8") + b"\n",
        "closure/relocation-manifest.json",
    )

    allowed_dirs = set(contract["allowed_top_level_dirs"])
    for rel_path in manifest_files:
        if rel_path == "closure/receipt.json":
            raise SystemExit("contract violation: closure/receipt.json must not be prebaked into runtime tarball")
        top = rel_path.split("/", 1)[0]
        if top not in allowed_dirs:
            raise SystemExit(f"contract violation: staged path '{rel_path}' outside allowed_top_level_dirs")

    # Verify required files plus the schema-specific sysroot set from the contract
    # (v3 = the -fwasm-exceptions archives real stage-60 builds produce).
    em_required = contract.get("v3_required_em_cache_files", [])
    for req_file in list(contract["required_files"]) + list(em_required):
        if req_file == "manifest.json":
            continue
        if req_file not in manifest_files:
            raise SystemExit(f"contract violation: missing required file '{req_file}'")

    if enforce_webrt_pins:
        for pin_rel, pin_sha in contract.get("required_webrt_pins", {}).items():
            got = manifest_files.get(pin_rel)
            if got != pin_sha.lower():
                raise SystemExit(f"contract violation: webrt pin mismatch for '{pin_rel}': got {got}, expected {pin_sha}")

    for req_pfx in contract["required_non_empty_prefixes"]:
        if not any(k.startswith(req_pfx) for k in manifest_files):
            raise SystemExit(f"contract violation: no files under required prefix '{req_pfx}'")

    manifest = {
        "schema": contract["bundle_schema"],
        "contract_schema": contract["contract_schema"],
        "version": version,
        "target": target,
        "sdk_git_commit": git_commit,
        "sdk_git_dirty": sdk_git_dirty,
        "pins": contract["pins"],
        "capabilities": contract["capabilities"],
        "android_abis": sorted(android_abis),
        "apple_targets": sorted(apple_targets),
        "windows_targets": sorted(windows_targets),
        "files": dict(sorted(manifest_files.items())),
    }
    (rt_stage / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    os.chmod(rt_stage / "manifest.json", 0o644)

    total_wasm_objs = sum(wasm_archive_member_counts.values())
    print(
        f"Staged {contract['bundle_schema']} bundle: {len(manifest_files)} files, "
        f"{len(modules_rows)} closure modules, {len(closure_lib_files)} closure/lib artifacts, "
        f"{matched_sdk_modules} verified SDK closure modules, "
        f"{total_wasm_objs} Wasm v1 archive members across {len(wasm_archive_member_counts)} archives, "
        f"android_abis={sorted(android_abis)}, apple_targets={sorted(apple_targets)}, windows_targets={sorted(windows_targets)} "
        f"(commit {git_commit[:12]}{'-dirty' if sdk_git_dirty else ''})",
        flush=True,
    )
    return {
        "sdk_git_commit": git_commit,
        "sdk_git_dirty": sdk_git_dirty,
        "file_count": len(manifest_files),
        "android_abis": sorted(android_abis),
        "apple_targets": sorted(apple_targets),
        "windows_targets": sorted(windows_targets),
        "module_count": len(modules_rows),
        "wasm_archive_count": len(wasm_archive_member_counts),
        "total_wasm_objs": total_wasm_objs,
    }


def verify_runtime_tarball(tar_path: pathlib.Path, contract: dict, enforce_webrt_pins: bool = False) -> dict:
    """Independently verify a runtime bundle tarball against v2/v3 contract invariants."""
    if not tar_path.is_file():
        raise SystemExit(f"verify: tarball not found: {tar_path}")

    with tarfile.open(tar_path, "r:gz") as tf:
        members = tf.getmembers()
        if not members:
            raise SystemExit(f"verify: empty tarball: {tar_path}")
        seen = set()
        for m in members:
            name = m.name.lstrip("./") if m.name not in (".", "./") else ""
            if not name:
                continue
            if name.startswith("/") or ".." in pathlib.PurePosixPath(name).parts or "\\" in name:
                raise SystemExit(f"verify: unsafe tar member path '{m.name}'")
            if not (m.isfile() or m.isdir()):
                raise SystemExit(f"verify: unsafe tar member type (non-regular/non-dir) '{m.name}'")
            if m.mode & 0o7000:
                raise SystemExit(f"verify: unsafe special mode bits on '{m.name}': {oct(m.mode)}")
            if name in seen:
                raise SystemExit(f"verify: duplicate tar member '{name}'")
            seen.add(name)

        with tempfile.TemporaryDirectory(prefix="lp-verify-rt-", dir=os.environ.get("TMPDIR")) as td:
            extract_dir = pathlib.Path(td)
            for m in members:
                if m.name in (".", "./"):
                    continue
                if m.isdir():
                    (extract_dir / m.name).mkdir(parents=True, exist_ok=True)
                elif m.isfile():
                    dst = extract_dir / m.name
                    dst.parent.mkdir(parents=True, exist_ok=True)
                    with tf.extractfile(m) as src_f, dst.open("wb") as dst_f:
                        shutil.copyfileobj(src_f, dst_f)

            manifest_path = extract_dir / "manifest.json"
            if not manifest_path.is_file():
                raise SystemExit("verify: missing manifest.json in runtime bundle")
            manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
            schema = manifest.get("schema")
            if schema not in ("lakeport.runtime-bundle/3", "lakeport.runtime-bundle/2"):
                raise SystemExit(f"verify: unsupported bundle schema '{schema}'")
            eff_contract = effective_v3_contract(contract, manifest.get("target", "linux-x64")) if schema.endswith("/3") else contract

            if manifest.get("contract_schema") != eff_contract["contract_schema"]:
                raise SystemExit(f"verify: contract_schema mismatch: {manifest.get('contract_schema')}")
            validate_version(str(manifest.get("version", "")))
            if manifest.get("target") not in eff_contract["supported_targets"]:
                raise SystemExit(f"verify: unsupported target '{manifest.get('target')}'")

            for req_cap in eff_contract["capabilities"]:
                if req_cap not in (manifest.get("capabilities") or []):
                    raise SystemExit(f"verify: missing required capability '{req_cap}'")

            declared = manifest.get("files") or {}
            if not isinstance(declared, dict) or not declared:
                raise SystemExit("verify: manifest.json 'files' is empty or invalid")

            # Disk inventory bijection
            disk_files = {}
            for r, dirnames, filenames in os.walk(extract_dir, followlinks=False):
                rp = pathlib.Path(r)
                for d in dirnames:
                    if (rp / d).is_symlink():
                        raise SystemExit(f"verify: symlink dir extracted: {rp / d}")
                for f in filenames:
                    fp = rp / f
                    if fp.is_symlink():
                        raise SystemExit(f"verify: symlink file extracted: {fp}")
                    rel = fp.relative_to(extract_dir).as_posix()
                    if rel == "manifest.json":
                        continue
                    disk_files[rel] = sha256_file(fp)

            if set(declared.keys()) != set(disk_files.keys()):
                missing = sorted(set(declared.keys()) - set(disk_files.keys()))[:5]
                extra = sorted(set(disk_files.keys()) - set(declared.keys()))[:5]
                raise SystemExit(f"verify: manifest/disk bijection failed (missing={missing}, extra={extra})")

            allowed_dirs = set(eff_contract["allowed_top_level_dirs"])
            verify_sdk_excludes = (
                compile_sdk_excludes(list(eff_contract.get("sdk_tracked_excludes") or []))
                if schema == "lakeport.runtime-bundle/3" else []
            )
            verify_sdk_excluded_segments = (
                frozenset(eff_contract.get("sdk_excluded_segments") or [])
                if schema == "lakeport.runtime-bundle/3" else frozenset()
            )
            for rel, want_sha in declared.items():
                if rel == "closure/receipt.json":
                    raise SystemExit("verify: closure/receipt.json must not be prebaked")
                top = rel.split("/", 1)[0]
                if top not in allowed_dirs:
                    raise SystemExit(f"verify: disallowed top-level dir for '{rel}'")
                if (verify_sdk_excludes or verify_sdk_excluded_segments) and rel.startswith("sdk/"):
                    sdk_rel = rel[len("sdk/"):]
                    if matches_sdk_exclude(sdk_rel, verify_sdk_excludes, verify_sdk_excluded_segments):
                        raise SystemExit(f"verify: excluded SDK path shipped in bundle: '{rel}'")
                if disk_files[rel] != want_sha.lower():
                    raise SystemExit(f"verify: SHA mismatch for '{rel}'")

            # Inspect Wasm archives
            wasm_checked = 0
            for rel in sorted(disk_files):
                if rel.endswith(".a") and not rel.startswith(("android/", "apple/", "windows/", "sdk-cache/")):
                    inspect_wasm_ar_archive(rel, extract_dir / rel)
                    wasm_checked += 1

            # Verify closure relocation manifest + historical receipt coherence
            reloc = json.loads((extract_dir / "closure/relocation-manifest.json").read_text(encoding="utf-8"))
            if reloc.get("schema") != "lakeport.closure-relocation/1":
                raise SystemExit(f"verify: bad relocation manifest schema: {reloc.get('schema')}")
            if reloc.get("closure_archive_sha256") != disk_files.get("closure/archives/libComponentEntry2Closure.a"):
                raise SystemExit("verify: relocation manifest closure_archive_sha256 mismatch")
            if reloc.get("historical_receipt_sha256") != disk_files.get("closure/historical-receipt.json"):
                raise SystemExit("verify: relocation manifest historical_receipt_sha256 mismatch")

            if schema == "lakeport.runtime-bundle/3":
                validate_em_cache_record(extract_dir / "em-cache", disk_files)
                for abi in manifest.get("android_abis") or []:
                    validate_android_abi_dir(abi, extract_dir / "android" / abi, disk_files)
                apple_slices = manifest.get("apple_targets") or []
                if str(manifest.get("target", "")).startswith("darwin-"):
                    if not apple_slices:
                        raise SystemExit("verify: darwin-* v3 bundle missing non-empty 'apple_targets'")
                for sl in apple_slices:
                    validate_apple_slice_dir(sl, extract_dir / "apple" / sl, disk_files)
                win_slices = manifest.get("windows_targets") or []
                if str(manifest.get("target", "")).startswith("win32-"):
                    if not win_slices:
                        raise SystemExit("verify: win32-* v3 bundle missing non-empty 'windows_targets'")
                for warch in win_slices:
                    validate_windows_slice_dir(warch, extract_dir / "windows" / warch, disk_files)

            if enforce_webrt_pins:
                for pin_rel, pin_sha in eff_contract.get("required_webrt_pins", {}).items():
                    if disk_files.get(pin_rel) != pin_sha.lower():
                        raise SystemExit(f"verify: webrt pin mismatch for '{pin_rel}'")

            return {
                "kind": "runtime-bundle",
                "path": str(tar_path),
                "schema": schema,
                "version": manifest["version"],
                "target": manifest["target"],
                "file_count": len(disk_files),
                "wasm_archives_checked": wasm_checked,
                "android_abis": manifest.get("android_abis", []),
                "apple_targets": manifest.get("apple_targets", []),
                "windows_targets": manifest.get("windows_targets", []),
            }


def verify_cli_tarball(tar_path: pathlib.Path, contract: dict, enforce_webrt_pins: bool = False) -> dict:
    """Verify a self-contained CLI archive including its embedded runtime bundle & checksums."""
    if not tar_path.is_file():
        raise SystemExit(f"verify: CLI archive not found: {tar_path}")

    with tarfile.open(tar_path, "r:gz") as tf:
        members = tf.getmembers()
        if not members:
            raise SystemExit(f"verify: empty CLI tarball: {tar_path}")
        for m in members:
            name = m.name.lstrip("./") if m.name not in (".", "./") else ""
            if not name:
                continue
            if name.startswith("/") or ".." in pathlib.PurePosixPath(name).parts:
                raise SystemExit(f"verify: unsafe CLI tar member path '{m.name}'")
            if not (m.isfile() or m.isdir()):
                raise SystemExit(f"verify: unsafe CLI tar member type '{m.name}'")

        with tempfile.TemporaryDirectory(prefix="lp-verify-cli-", dir=os.environ.get("TMPDIR")) as td:
            extract_dir = pathlib.Path(td)
            for m in members:
                if m.name in (".", "./"):
                    continue
                if m.isdir():
                    (extract_dir / m.name).mkdir(parents=True, exist_ok=True)
                elif m.isfile():
                    dst = extract_dir / m.name
                    dst.parent.mkdir(parents=True, exist_ok=True)
                    with tf.extractfile(m) as src_f, dst.open("wb") as dst_f:
                        shutil.copyfileobj(src_f, dst_f)

            if not (extract_dir / "bin/lakeport").is_file():
                raise SystemExit("verify: CLI archive missing bin/lakeport")
            if not (extract_dir / "bin/lakeport-init").is_file():
                raise SystemExit("verify: CLI archive missing bin/lakeport-init")
            if not (extract_dir / "share/lakeport/release-manifest.json").is_file():
                raise SystemExit("verify: CLI archive missing share/lakeport/release-manifest.json")

            rt_dir = extract_dir / "share/lakeport/runtime"
            sums_path = rt_dir / "SHA256SUMS.txt"
            if not sums_path.is_file():
                raise SystemExit("verify: CLI archive missing share/lakeport/runtime/SHA256SUMS.txt")
            sums_lines = [l.strip() for l in sums_path.read_text(encoding="utf-8").splitlines() if l.strip()]
            if len(sums_lines) != 1:
                raise SystemExit(f"verify: expected 1 line in embedded runtime SHA256SUMS.txt, got {len(sums_lines)}")
            want_sha, rt_name = sums_lines[0].split(None, 1)
            rt_tar = rt_dir / rt_name
            if not rt_tar.is_file():
                raise SystemExit(f"verify: embedded runtime tarball missing: {rt_name}")
            got_sha = sha256_file(rt_tar)
            if got_sha != want_sha.lower():
                raise SystemExit(f"verify: embedded runtime tarball SHA mismatch: got {got_sha}, want {want_sha}")

            rt_res = verify_runtime_tarball(rt_tar, contract, enforce_webrt_pins=enforce_webrt_pins)
            return {
                "kind": "cli-archive",
                "path": str(tar_path),
                "has_input_lock": (extract_dir / "share/lakeport/release-inputs.lock.json").is_file(),
                "embedded_runtime": rt_res,
            }


def verify_cli_zip(zip_path: pathlib.Path, contract: dict, enforce_webrt_pins: bool = False) -> dict:
    """Verify a self-contained Windows CLI .zip archive including its embedded runtime bundle & checksums."""
    if not zip_path.is_file():
        raise SystemExit(f"verify: CLI zip archive not found: {zip_path}")

    with zipfile.ZipFile(zip_path, "r") as zf:
        infos = zf.infolist()
        if not infos:
            raise SystemExit(f"verify: empty CLI zip: {zip_path}")
        for zi in infos:
            name = zi.filename.replace("\\", "/").lstrip("./")
            if not name:
                continue
            if name.startswith("/") or ".." in pathlib.PurePosixPath(name).parts:
                raise SystemExit(f"verify: unsafe CLI zip member path '{zi.filename}'")
            unix_type = (zi.external_attr >> 16) & 0o170000
            if unix_type not in (0, 0o100000, 0o040000):
                raise SystemExit(f"verify: unsafe CLI zip member type '{zi.filename}'")

        with tempfile.TemporaryDirectory(prefix="lp-verify-cli-zip-", dir=os.environ.get("TMPDIR")) as td:
            extract_dir = pathlib.Path(td)
            for zi in infos:
                name = zi.filename.replace("\\", "/").lstrip("./")
                if not name or name.endswith("/"):
                    continue
                dst = extract_dir / name
                dst.parent.mkdir(parents=True, exist_ok=True)
                with zf.open(zi, "r") as src_f, dst.open("wb") as dst_f:
                    shutil.copyfileobj(src_f, dst_f)

            if not (extract_dir / "bin/lakeport.exe").is_file():
                raise SystemExit("verify: CLI zip missing bin/lakeport.exe")
            if not (extract_dir / "bin/lakeport-init.exe").is_file():
                raise SystemExit("verify: CLI zip missing bin/lakeport-init.exe")
            if not (extract_dir / "share/lakeport/release-manifest.json").is_file():
                raise SystemExit("verify: CLI zip missing share/lakeport/release-manifest.json")

            rt_dir = extract_dir / "share/lakeport/runtime"
            sums_path = rt_dir / "SHA256SUMS.txt"
            if not sums_path.is_file():
                raise SystemExit("verify: CLI zip missing share/lakeport/runtime/SHA256SUMS.txt")
            sums_lines = [l.strip() for l in sums_path.read_text(encoding="utf-8").splitlines() if l.strip()]
            if len(sums_lines) != 1:
                raise SystemExit(f"verify: expected 1 line in embedded runtime SHA256SUMS.txt, got {len(sums_lines)}")
            want_sha, rt_name = sums_lines[0].split(None, 1)
            rt_tar = rt_dir / rt_name
            if not rt_tar.is_file():
                raise SystemExit(f"verify: embedded runtime tarball missing: {rt_name}")
            got_sha = sha256_file(rt_tar)
            if got_sha != want_sha.lower():
                raise SystemExit(f"verify: embedded runtime tarball SHA mismatch: got {got_sha}, want {want_sha}")

            rt_res = verify_runtime_tarball(rt_tar, contract, enforce_webrt_pins=enforce_webrt_pins)
            return {
                "kind": "cli-archive",
                "path": str(zip_path),
                "has_input_lock": (extract_dir / "share/lakeport/release-inputs.lock.json").is_file(),
                "embedded_runtime": rt_res,
            }


def cmd_verify(args) -> None:
    contract_path = pathlib.Path(args.contract).resolve()
    contract = json.loads(contract_path.read_text(encoding="utf-8"))
    target_path = pathlib.Path(args.verify).resolve()
    if not target_path.is_file():
        raise SystemExit(f"verify: file not found: {target_path}")
    if target_path.suffix.lower() == ".zip":
        res = verify_cli_zip(target_path, contract, enforce_webrt_pins=args.enforce_webrt_pins)
    else:
        # Auto-detect runtime bundle vs CLI archive by top-level entries
        with tarfile.open(target_path, "r:gz") as tf:
            names = {m.name.lstrip("./") for m in tf.getmembers()}
        if "manifest.json" in names:
            res = verify_runtime_tarball(target_path, contract, enforce_webrt_pins=args.enforce_webrt_pins)
        elif "bin/lakeport" in names or "bin/lakeport.exe" in names:
            res = verify_cli_tarball(target_path, contract, enforce_webrt_pins=args.enforce_webrt_pins)
        else:
            raise SystemExit(f"verify: unrecognized archive layout in {target_path}")
    print(json.dumps({"status": "verified", **res}, indent=2))


def cmd_build(args) -> None:
    source_date_epoch = int(args.source_date_epoch or os.environ.get("SOURCE_DATE_EPOCH", "1767225600"))
    contract_path = pathlib.Path(args.contract).resolve()
    base_contract = json.loads(contract_path.read_text(encoding="utf-8"))
    contract = effective_v3_contract(base_contract, args.target)
    sdk_source_dir = pathlib.Path(args.sdk_source_dir).resolve()
    out_dir = pathlib.Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    stage_dir = pathlib.Path(args.stage_dir).resolve()
    stage_dir.mkdir(parents=True, exist_ok=True)

    validate_version(args.version)
    if args.target not in contract["supported_targets"]:
        raise SystemExit(f"bundle.py: unsupported target '{args.target}'")

    # Resolve runtime inputs (either explicit stage paths or --developer-config)
    hermetic = not bool(args.developer_config) and not bool(args.non_hermetic)
    non_hermetic_reason = args.non_hermetic_reason or ""
    if args.developer_config:
        cfg_path = pathlib.Path(args.developer_config).resolve()
        if not cfg_path.is_file():
            raise SystemExit(f"bundle.py: developer config not found: {cfg_path}")
        cfg = json.loads(cfg_path.read_text(encoding="utf-8"))
        for req_key in ("closureArchive", "closureReleaseDir", "stdArchive", "webrtDir", "oleanBaseSource", "emCacheSource"):
            if not cfg.get(req_key):
                raise SystemExit(f"bundle.py: developer config missing required key '{req_key}': {cfg_path}")
        closure_archive = pathlib.Path(cfg["closureArchive"])
        closure_release_dir = pathlib.Path(cfg["closureReleaseDir"])
        olean_base = pathlib.Path(cfg["oleanBaseSource"])
        std_archive = pathlib.Path(cfg["stdArchive"])
        webrt_dir = pathlib.Path(cfg["webrtDir"])
        em_cache_dir = pathlib.Path(cfg["emCacheSource"])
        android_runtime_dir = pathlib.Path(args.android_runtime_dir) if args.android_runtime_dir else None
        android_framework_dir = pathlib.Path(args.android_framework_dir) if args.android_framework_dir else None
        apple_runtime_dir = pathlib.Path(args.apple_runtime_dir) if args.apple_runtime_dir else None
        apple_framework_dir = pathlib.Path(args.apple_framework_dir) if args.apple_framework_dir else None
        windows_closure_dir = pathlib.Path(args.windows_closure_dir) if args.windows_closure_dir else None
        non_hermetic_reason = non_hermetic_reason or f"built via --developer-config ({cfg_path})"
    else:
        closure_release_dir = pathlib.Path(args.closure_dir).resolve()
        closure_archive = closure_release_dir / "archives/libComponentEntry2Closure.a"
        olean_base = closure_release_dir / "lib"
        std_archive = pathlib.Path(args.std_archive).resolve()
        webrt_dir = pathlib.Path(args.webrt_dir).resolve()
        em_cache_dir = pathlib.Path(args.em_cache_dir).resolve()
        android_runtime_dir = pathlib.Path(args.android_runtime_dir).resolve() if args.android_runtime_dir else None
        android_framework_dir = pathlib.Path(args.android_framework_dir).resolve() if args.android_framework_dir else None
        apple_runtime_dir = pathlib.Path(args.apple_runtime_dir).resolve() if args.apple_runtime_dir else None
        apple_framework_dir = pathlib.Path(args.apple_framework_dir).resolve() if args.apple_framework_dir else None
        windows_closure_dir = pathlib.Path(args.windows_closure_dir).resolve() if args.windows_closure_dir else None

    # 1. Stage & deterministically archive runtime bundle v3
    rt_stage = stage_dir / "runtime-stage"
    rt_info = stage_runtime_bundle(
        rt_stage=rt_stage,
        version=args.version,
        target=args.target,
        contract=contract,
        sdk_source_dir=sdk_source_dir,
        closure_release_dir=closure_release_dir,
        closure_archive_src=closure_archive,
        olean_base_src=olean_base,
        std_archive_src=std_archive,
        webrt_dir=webrt_dir,
        em_cache_src=em_cache_dir,
        android_runtime_dir=android_runtime_dir,
        android_framework_dir=android_framework_dir,
        apple_runtime_dir=apple_runtime_dir,
        apple_framework_dir=apple_framework_dir,
        windows_closure_dir=windows_closure_dir,
        enforce_webrt_pins=args.enforce_webrt_pins,
        sdk_cache_dir=pathlib.Path(args.sdk_cache_dir).resolve() if args.sdk_cache_dir else None,
    )

    rt_archive_name = f"lakeport-runtime-{args.version}-{args.target}.tar.gz"
    rt_archive_path = out_dir / rt_archive_name
    create_deterministic_targz(rt_stage, rt_archive_path, source_date_epoch)
    rt_archive_sha = sha256_file(rt_archive_path)
    rt_archive_bytes = rt_archive_path.stat().st_size

    # Collect repo git commit + dirty flag, input lock hash, and stage receipt hashes
    git_commit = subprocess.check_output(
        ["git", "-C", str(sdk_source_dir), "rev-parse", "HEAD"], text=True
    ).strip()
    git_dirty = bool(
        subprocess.check_output(["git", "-C", str(sdk_source_dir), "status", "--porcelain"], text=True).strip()
    )

    input_lock_path = pathlib.Path(args.input_lock).resolve() if args.input_lock else (sdk_source_dir / "packages/lakeport-cli/release-inputs.lock.json")
    input_lock_sha = sha256_file(input_lock_path) if input_lock_path.is_file() else None

    stage_receipts_sha = {}
    if args.work_dir:
        stages_root = pathlib.Path(args.work_dir).resolve() / "stages"
        if stages_root.is_dir():
            for st_dir in sorted(stages_root.iterdir()):
                rp = st_dir / "receipt.json"
                if rp.is_file() and st_dir.name not in ("70-bundle", "80-audit"):
                    stage_receipts_sha[st_dir.name] = sha256_file(rp)

    # Embedded release-manifest.json (inside CLI archive: describes runtime bundle & provenance, no self-hash cycle)
    embedded_manifest = {
        "schema": "lakeport.release-manifest/1",
        "version": args.version,
        "target": args.target,
        "hermetic": hermetic,
        "build_mode": "hermetic" if hermetic else "non-hermetic",
        "git_commit": git_commit,
        "git_dirty": git_dirty,
        "input_lock_sha256": input_lock_sha,
        "stage_receipts_sha256": stage_receipts_sha,
        "pins": contract["pins"],
        "runtime_bundle_schema": contract["bundle_schema"],
        "runtime_bundle_contract_schema": contract["contract_schema"],
        "android_abis": rt_info["android_abis"],
        "apple_targets": rt_info["apple_targets"],
        "windows_targets": rt_info["windows_targets"],
        "artifacts": {
            rt_archive_name: {"sha256": rt_archive_sha, "bytes": rt_archive_bytes},
        },
    }
    if not hermetic and non_hermetic_reason:
        embedded_manifest["non_hermetic_reason"] = non_hermetic_reason

    artifacts = {
        rt_archive_name: {"sha256": rt_archive_sha, "bytes": rt_archive_bytes},
    }

    # 2. Build self-contained CLI archive (unless --runtime-only)
    cli_archive_name = ""
    cli_latest_name = ""
    if not args.runtime_only:
        cli_bin_dir = pathlib.Path(args.cli_bin_dir).resolve()
        cli_lib_dir = pathlib.Path(args.cli_lib_dir).resolve() if args.cli_lib_dir else None
        cli_stage = stage_dir / "cli-stage"
        if cli_stage.exists():
            shutil.rmtree(cli_stage)
        (cli_stage / "bin").mkdir(parents=True, exist_ok=True)
        (cli_stage / "lib").mkdir(parents=True, exist_ok=True)
        (cli_stage / "share/lakeport/runtime").mkdir(parents=True, exist_ok=True)

        exe_ext = ".exe" if args.target.startswith("win32-") else ""
        for exe in (f"lakeport{exe_ext}", f"lakeport-init{exe_ext}"):
            src_exe = cli_bin_dir / exe
            if src_exe.is_symlink() or not src_exe.is_file():
                raise SystemExit(f"bundle.py: missing CLI executable: {src_exe}")
            dst_exe = cli_stage / "bin" / exe
            shutil.copyfile(src_exe, dst_exe)
            os.chmod(dst_exe, 0o755)

        if args.target.startswith("darwin-"):
            zstd_src = cli_bin_dir / "zstd"
            if zstd_src.is_file() and not zstd_src.is_symlink():
                dst_zstd = cli_stage / "bin" / "zstd"
                shutil.copyfile(zstd_src, dst_zstd)
                os.chmod(dst_zstd, 0o755)

        if cli_lib_dir is not None and cli_lib_dir.is_dir():
            for lib_f in sorted(cli_lib_dir.iterdir()):
                if lib_f.is_symlink():
                    raise SystemExit(f"bundle.py: refusing symlink in CLI lib/: {lib_f}")
                if lib_f.is_file():
                    dst_lib = cli_stage / "lib" / lib_f.name
                    shutil.copyfile(lib_f, dst_lib)
                    os.chmod(dst_lib, 0o644)

        # Embed runtime tarball + sibling SHA256SUMS.txt + input lock + release-manifest.json
        shutil.copyfile(rt_archive_path, cli_stage / "share/lakeport/runtime" / rt_archive_name)
        os.chmod(cli_stage / "share/lakeport/runtime" / rt_archive_name, 0o644)
        (cli_stage / "share/lakeport/runtime/SHA256SUMS.txt").write_text(
            f"{rt_archive_sha}  {rt_archive_name}\n", encoding="utf-8"
        )
        os.chmod(cli_stage / "share/lakeport/runtime/SHA256SUMS.txt", 0o644)

        if input_lock_path.is_file():
            shutil.copyfile(input_lock_path, cli_stage / "share/lakeport/release-inputs.lock.json")
            os.chmod(cli_stage / "share/lakeport/release-inputs.lock.json", 0o644)
        elif hermetic:
            raise SystemExit(
                f"bundle.py: hermetic build requires input lock file (not found: {input_lock_path})"
            )

        (cli_stage / "share/lakeport/release-manifest.json").write_text(
            json.dumps(embedded_manifest, indent=2) + "\n", encoding="utf-8"
        )
        os.chmod(cli_stage / "share/lakeport/release-manifest.json", 0o644)

        if args.target.startswith("win32-"):
            cli_archive_name = f"lakeport-{args.version}-{args.target}.zip"
            cli_latest_name = f"lakeport-{args.target}.zip"
            create_deterministic_zip(cli_stage, out_dir / cli_archive_name, source_date_epoch, subdirs=("bin", "lib", "share"))
        else:
            cli_archive_name = f"lakeport-{args.version}-{args.target}.tar.gz"
            cli_latest_name = f"lakeport-{args.target}.tar.gz"
            create_deterministic_targz(cli_stage, out_dir / cli_archive_name, source_date_epoch, subdirs=("bin", "lib", "share"))

        cli_sha = sha256_file(out_dir / cli_archive_name)
        cli_bytes = (out_dir / cli_archive_name).stat().st_size
        artifacts[cli_archive_name] = {"sha256": cli_sha, "bytes": cli_bytes}

        if args.emit_latest_alias:
            shutil.copyfile(out_dir / cli_archive_name, out_dir / cli_latest_name)
            artifacts[cli_latest_name] = {"sha256": cli_sha, "bytes": cli_bytes}

    # 3. Emit top-level SHA256SUMS.txt and release-manifest.json
    sums_lines = [f"{artifacts[name]['sha256']}  {name}" for name in sorted(artifacts)]
    (out_dir / "SHA256SUMS.txt").write_text("\n".join(sums_lines) + "\n", encoding="utf-8")

    top_manifest = dict(embedded_manifest)
    top_manifest["artifacts"] = dict(sorted(artifacts.items()))
    (out_dir / "release-manifest.json").write_text(json.dumps(top_manifest, indent=2) + "\n", encoding="utf-8")

    print(
        f"Bundled {args.version} ({args.target}, hermetic={hermetic}): "
        + ", ".join(f"{k}={v['bytes']}B ({v['sha256'][:12]})" for k, v in sorted(artifacts.items())),
        flush=True,
    )


def main() -> None:
    p = argparse.ArgumentParser(description="Lakeport runtime bundle v3 & CLI archive builder/verifier")
    p.add_argument("--verify", help="Verify an existing runtime or CLI .tar.gz archive")
    p.add_argument("--contract", required=True, help="Path to runtime-bundle-contract.json")
    p.add_argument("--enforce-webrt-pins", action="store_true", help="Enforce v2 required_webrt_pins SHA-256 values")

    p.add_argument("--version", help="Release version string")
    p.add_argument("--target", help="Target triple (linux-x64, ...)")
    p.add_argument("--out-dir", help="Output directory for archives, SHA256SUMS.txt, release-manifest.json")
    p.add_argument("--stage-dir", help="Scratch staging directory (disk-backed)")
    p.add_argument("--sdk-source-dir", help="Git repo root for git ls-files SDK snapshot")
    p.add_argument("--work-dir", help="Pipeline WORK dir (for collecting stage receipt hashes)")
    p.add_argument("--input-lock", help="Path to release-inputs.lock.json")

    p.add_argument("--cli-bin-dir", help="Directory containing bin/lakeport and bin/lakeport-init")
    p.add_argument("--cli-lib-dir", help="Optional directory containing bundled CLI shared libraries")
    p.add_argument("--closure-dir", help="Stage 50 closure output directory")
    p.add_argument("--std-archive", help="Path to Wasm libStd.a")
    p.add_argument("--webrt-dir", help="Stage 20 webrt directory (containing build/)")
    p.add_argument("--em-cache-dir", help="Stage 60 em-cache directory")
    p.add_argument("--sdk-cache-dir", help="Stage 65 sdk-cache directory (contains olean-c-cache-v1/)")
    p.add_argument("--android-runtime-dir", help="Stage 30 android/ directory (containing <abi>/)")
    p.add_argument("--android-framework-dir", help="Stage 50 android/ directory (containing <abi>/libLakeportFramework_android.a)")
    p.add_argument("--apple-runtime-dir", help="Stage 35 apple/ directory (containing <slice>/)")
    p.add_argument("--apple-framework-dir", help="Stage 50 apple/ directory (containing <slice>/libLakeportFramework_<sfx>.a)")
    p.add_argument("--windows-closure-dir", help="Stage 50 windows/ directory (containing x64/{libComponentEntry2Closure.a,receipt.json})")

    p.add_argument("--developer-config", help="Opt-in developer .lakeport/toolchain.json (labels output non-hermetic)")
    p.add_argument("--non-hermetic", action="store_true", help="Explicitly label output non-hermetic")
    p.add_argument("--non-hermetic-reason", help="Reason recorded when non-hermetic")
    p.add_argument("--runtime-only", action="store_true", help="Build runtime bundle tarball only (no CLI archive)")
    p.add_argument("--emit-latest-alias", action="store_true", help="Also write lakeport-<target>.tar.gz alias")
    p.add_argument("--source-date-epoch", type=int, help="Deterministic archive timestamp (default: SOURCE_DATE_EPOCH or 1767225600)")

    args = p.parse_args()
    if args.verify:
        cmd_verify(args)
        return
    for req in ("version", "target", "out_dir", "stage_dir", "sdk_source_dir"):
        if not getattr(args, req):
            p.error(f"--{req.replace('_', '-')} is required unless --verify is used")
    cmd_build(args)


if __name__ == "__main__":
    main()
