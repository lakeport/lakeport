#!/usr/bin/env python3
"""Durable end-to-end tests for `lakeport setup` managed-runtime bootstrap & packaging.

Covers:
  1. Repro 1: canonical default route (lakeport/lakeport, /releases/latest/download/SHA256SUMS.txt),
     versioned asset hint, and zero disk mutation on --dry-run / --check.
  2. Legacy /releases/download normalization, explicit raw & v-prefixed versions, tag-injection &
     unsafe scheme rejection.
  3. Repro 2: checksum-valid incomplete / wrong-schema tarball rejected with exit 1 and byte-for-byte
     preservation of existing managed prefix + operator toolchain.json.
  4. Negative validation matrix: missing/wrong/zero checksums, legacy v1 schema rejection, target/pin
     mismatches, missing required files, bad ar magic, corrupt internal SHA, stray files, tar attacks
     (symlink, hardlink, FIFO, traversal, absolute path, setuid, duplicate member, out-of-layout,
     pre-baked closure/receipt.json), malformed/ambiguous/unversioned SHA256SUMS, and /dev/shm refusal.
  5. Productive runtime-bundle v2 packaging via `scripts/release/package-cli.sh --runtime-only`,
     controlled loopback HTTP 302 + legacy override install, operator config & fresh tool-path
     persistence, cache integrity verification, lock contention, crash-journal recovery, and
     isolated fresh-project `init` -> `check` -> `build web` with zero ambient repo/cache env vars.
"""

from __future__ import annotations

import argparse
import fcntl
import functools
import hashlib
import http.server
import io
import json
import os
import pathlib
import shutil
import socketserver
import stat
import subprocess
import sys
import tarfile
import tempfile
import threading
import time


REPO_ROOT = pathlib.Path(__file__).resolve().parents[3]
CONTRACT_PATH = REPO_ROOT / "packages/lakeport-cli/src/LakeportCli/runtime-bundle-contract.json"
PACKAGE_SCRIPT = REPO_ROOT / "scripts/release/package-cli.sh"
DEFAULT_CLI_BIN = REPO_ROOT / "packages/lakeport-cli/bin/lakeport"
DEFAULT_OVERLAY_CFG = pathlib.Path("/home/ubuntu/.cache/lakeport/tasks/cli-acceptance-audit-20261122/toolchain.json")
DEFAULT_SDK_SOURCE = pathlib.Path("/home/ubuntu/.t3/worktrees/lakeport/t3-aad236e4")
NETWORK_GUARD_BIN: pathlib.Path | None = None


def install_local_network_guard(work: pathlib.Path) -> pathlib.Path:
    """Guard the harness's curl/git calls; this is not an OS network sandbox."""
    tools = work / "network-tools"
    tools.mkdir()
    script = '''#!/usr/bin/python3
import json, os, pathlib, sys, urllib.parse
tool = pathlib.Path(sys.argv[0]).name
args = sys.argv[1:]
if tool == 'curl':
    urls = [a for a in args if '://' in a]
    denied = not urls or any(
        not (urllib.parse.urlsplit(u).scheme == 'file' or
             (urllib.parse.urlsplit(u).scheme == 'http' and
              urllib.parse.urlsplit(u).hostname == '127.0.0.1')) for u in urls)
    denied = denied or any(a in ('-K', '--config', '--next') for a in args)
else:
    denied = any(a in ('clone', 'fetch', 'pull', 'push', 'ls-remote') for a in args)
if denied:
    with (pathlib.Path(__file__).parent / 'refusals.jsonl').open('a') as f:
        f.write(json.dumps({'tool': tool, 'args': args}) + '\\n')
    sys.stderr.write('SETUP_TEST_EXTERNAL_NETWORK_REFUSED\\n')
    sys.exit(97)
os.execv('/usr/bin/' + tool, [tool, *args])
'''
    for name in ("curl", "git"):
        tool = tools / name
        tool.write_text(script)
        tool.chmod(0o755)
    return tools


def retire_routing_fixture(home: pathlib.Path, evidence: pathlib.Path) -> None:
    """Keep installed metadata before retiring a redundant local bundle copy."""
    home = disk_backed_destination(home)
    evidence = disk_backed_destination(evidence)
    if home.parent != evidence.parent or home == evidence:
        raise ValueError("routing fixture and new evidence must be distinct siblings")
    evidence.mkdir()
    tc = home / "toolchains"
    for rel in ("toolchain.json", "runtime/manifest.json", "runtime/closure/receipt.json",
                "runtime/closure/historical-receipt.json", "runtime/closure/relocation-manifest.json"):
        src = tc / rel
        dst = evidence / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)
    (evidence / "runtime-link.txt").write_text(os.readlink(tc / "runtime") + "\n")
    shutil.rmtree(home)


def disk_backed_destination(path: pathlib.Path) -> pathlib.Path:
    raw = path.absolute()
    if raw.is_symlink():
        raise ValueError(f"refusing symlink destination: {raw}")
    resolved = raw.resolve()
    if resolved == pathlib.Path("/dev/shm") or pathlib.Path("/dev/shm") in resolved.parents:
        raise ValueError(f"refusing shared-memory destination: {raw}")
    return resolved

def new_summary_destination(path: pathlib.Path | None) -> pathlib.Path | None:
    if path is None:
        return None
    resolved = disk_backed_destination(path)
    if resolved.exists():
        raise ValueError(f"refusing existing summary evidence: {resolved}")
    return resolved

def prepare_work_directory(requested: pathlib.Path | None,
                           default_base: pathlib.Path | None = None) -> tuple[pathlib.Path, bool]:
    if requested is not None:
        work = disk_backed_destination(requested)
        if work.exists():
            raise ValueError(f"refusing existing work directory: {work}")
        work.mkdir(parents=True, exist_ok=False)
        return work, False
    base = disk_backed_destination(default_base or pathlib.Path.home() / ".cache/lakeport/tasks")
    base.mkdir(parents=True, exist_ok=True)
    return pathlib.Path(tempfile.mkdtemp(prefix="setup-managed-runtime-test-", dir=str(base))), True


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            chunk = f.read(65536)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def verify_prepared_release(release_dir: pathlib.Path, expected_sha: str) -> tuple[pathlib.Path, dict]:
    """Bind an installation phase to a previously recorded local package."""
    release_dir = disk_backed_destination(release_dir)
    if len(expected_sha) != 64 or any(c not in "0123456789abcdef" for c in expected_sha):
        raise ValueError("expected runtime SHA-256 must be 64 lowercase hex characters")
    archive = disk_backed_destination(release_dir / "lakeport-runtime-0.0.0-starter.1-linux-x64.tar.gz")
    actual_sha = sha256_file(archive)
    if actual_sha != expected_sha:
        raise ValueError("prepared runtime archive differs from the recorded SHA-256")
    manifest = json.loads((release_dir / "release-manifest.json").read_text())
    entry = manifest["artifacts"][archive.name]
    if (manifest["schema"] != "lakeport.release-manifest/1" or
            manifest["version"] != "0.0.0-starter.1" or manifest["target"] != "linux-x64" or
            entry["sha256"] != expected_sha or entry["bytes"] != archive.stat().st_size or
            manifest["runtime_bundle_schema"] != "lakeport.runtime-bundle/2" or
            manifest["runtime_bundle_contract_schema"] != "lakeport.runtime-bundle-contract/1"):
        raise ValueError("prepared release metadata does not bind the runtime archive")
    sums = (release_dir / "SHA256SUMS.txt").read_text().splitlines()
    if sums.count(f"{expected_sha}  {archive.name}") != 1:
        raise ValueError("prepared checksums must contain exactly one recorded runtime entry")
    return archive, {"archive_sha256": actual_sha,
                     "release_manifest_sha256": sha256_file(release_dir / "release-manifest.json"),
                     "checksums_sha256": sha256_file(release_dir / "SHA256SUMS.txt")}


def clean_env(extra: dict[str, str] | None = None, *, preserve_host_locks: bool = False) -> dict[str, str]:
    env = {
        "PATH": (str(NETWORK_GUARD_BIN) + ":" if NETWORK_GUARD_BIN else "") + "/usr/local/bin:/usr/bin:/bin",
        "LC_ALL": "C",
        "LANG": "C",
    }
    if preserve_host_locks:
        env["XDG_CACHE_HOME"] = "/home/ubuntu/.cache"
    if extra:
        env.update(extra)
    return env


def run_cli(cli_bin: pathlib.Path, args: list[str], env: dict[str, str], cwd: pathlib.Path | None = None) -> subprocess.CompletedProcess:
    return subprocess.run(
        [str(cli_bin), *args],
        env=env,
        cwd=str(cwd) if cwd else None,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        check=False,
    )


def parse_json_stdout(proc: subprocess.CompletedProcess, ctx: str) -> dict:
    try:
        return json.loads(proc.stdout)
    except Exception as exc:
        raise AssertionError(
            f"{ctx}: expected JSON stdout, got rc={proc.returncode}\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}"
        ) from exc


def get_step(report: dict, step_id: str) -> dict:
    for s in report.get("steps", []):
        if s.get("id") == step_id:
            return s
    raise AssertionError(f"missing step '{step_id}' in {json.dumps(report, indent=2)}")


def make_tar_gz(dst: pathlib.Path, entries: list[tuple[str, bytes | str, int, int]]) -> str:
    """Create a .tar.gz with explicit entries: (name, payload_or_linkname, tar_type, mode)."""
    dst.parent.mkdir(parents=True, exist_ok=True)
    with tarfile.open(dst, "w:gz") as tf:
        for name, payload, ttype, mode in entries:
            ti = tarfile.TarInfo(name=name)
            ti.type = ttype
            ti.mode = mode
            ti.uid = 0
            ti.gid = 0
            ti.mtime = 1767225600
            if ttype == tarfile.REGTYPE:
                raw = payload if isinstance(payload, bytes) else payload.encode("utf-8")
                ti.size = len(raw)
                tf.addfile(ti, io.BytesIO(raw))
            elif ttype in (tarfile.SYMTYPE, tarfile.LNKTYPE):
                ti.linkname = payload if isinstance(payload, str) else payload.decode("utf-8")
                tf.addfile(ti)
            else:
                tf.addfile(ti)
    return sha256_file(dst)


def make_ar_archive(members: list[tuple[str, bytes]]) -> bytes:
    """Build a standard GNU/SysV ar archive with exact 60-byte headers."""
    out = bytearray(b"!<arch>\n")
    for name, payload in members:
        nm = name if name.endswith("/") else f"{name}/"
        if len(nm) > 16:
            raise ValueError(f"test helper expects short ar member name <=16 chars: {nm}")
        hdr = (
            f"{nm:<16}"
            f"{'0':<12}"
            f"{'0':<6}"
            f"{'0':<6}"
            f"{'100644':<8}"
            f"{len(payload):<10}"
            f"`\n"
        ).encode("ascii")
        assert len(hdr) == 60
        out.extend(hdr)
        out.extend(payload)
        if len(payload) % 2 == 1:
            out.append(0x0A)
    return bytes(out)


def make_valid_wasm_ar(member_name: str = "LakeportStyle.o") -> bytes:
    return make_ar_archive([(member_name, b"\x00asm\x01\x00\x00\x00")])


def seed_existing_prefix(lp_home: pathlib.Path) -> tuple[pathlib.Path, pathlib.Path, bytes, bytes, bytes]:
    tc_dir = lp_home / "toolchains"
    rt_dir = tc_dir / "runtime"
    rt_dir.mkdir(parents=True, exist_ok=True)
    old_manifest = b'{"schema":"sentinel-old/1"}\n'
    old_gen = b"do-not-delete-old-generation\n"
    old_cfg = json.dumps({
        "operatorCustomKey": "keep-this-value",
        "leanTcDir": "/opt/operator-lean",
        "sha256": {
            "/operator/custom.a": "a" * 64,
        },
    }, indent=2).encode("utf-8") + b"\n"
    (rt_dir / "manifest.json").write_bytes(old_manifest)
    (rt_dir / "old-generation.txt").write_bytes(old_gen)
    (tc_dir / "toolchain.json").write_bytes(old_cfg)
    return rt_dir, tc_dir / "toolchain.json", old_manifest, old_gen, old_cfg


def assert_existing_prefix_untouched(
    lp_home: pathlib.Path,
    old_manifest: bytes,
    old_gen: bytes,
    old_cfg: bytes,
    ctx: str,
) -> None:
    tc_dir = lp_home / "toolchains"
    rt_dir = tc_dir / "runtime"
    assert (rt_dir / "manifest.json").read_bytes() == old_manifest, f"{ctx}: old manifest mutated"
    assert (rt_dir / "old-generation.txt").read_bytes() == old_gen, f"{ctx}: old sentinel mutated"
    assert (tc_dir / "toolchain.json").read_bytes() == old_cfg, f"{ctx}: toolchain.json mutated"
    staging_leftovers = [p.name for p in tc_dir.iterdir() if p.name.startswith(".staging-runtime-")]
    assert not staging_leftovers, f"{ctx}: leftover staging dirs: {staging_leftovers}"


def make_minimal_v2_files(contract: dict, *, target: str = "linux-x64", lean_pin: str = "4.35.0",
                          emsdk_pin: str = "3.1.44", bad_ar_magic: bool = False,
                          omit_file: str | None = None, corrupt_disk_file: str | None = None,
                          add_stray_file: str | None = None) -> list[tuple[str, bytes, int, int]]:
    """Build a synthetic v2 tar member set for targeted negative tests."""
    files_bytes: dict[str, bytes] = {}
    ar_bytes = b"NOT_AN_ARCHIVE_HEADER_0000" if bad_ar_magic else make_valid_wasm_ar()
    archive_set = set(contract["required_archive_files"])
    for req in contract["required_files"]:
        if req == "manifest.json":
            continue
        if req in archive_set or req.endswith(".a"):
            files_bytes[req] = ar_bytes
        else:
            files_bytes[req] = f"content for {req}\n".encode("utf-8")
    # Ensure non-empty required prefixes have at least one file
    files_bytes["closure/lib/LakeportStyle.olean"] = b"fake-olean"
    files_bytes["webrt/build/include/lean/lean.h"] = b"/* lean.h */\n"
    files_bytes["em-cache/sysroot/include/stdio.h"] = b"/* stdio.h */\n"

    manifest_files = {k: sha256_bytes(v) for k, v in sorted(files_bytes.items())}
    # Satisfy required_webrt_pins in manifest if testing something downstream (unless bad_ar_magic)
    if omit_file and omit_file in files_bytes:
        del files_bytes[omit_file]
        del manifest_files[omit_file]

    manifest = {
        "schema": contract["bundle_schema"],
        "contract_schema": contract["contract_schema"],
        "version": "0.0.0-test.1",
        "target": target,
        "pins": {
            "lean": lean_pin,
            "leanToolchain": f"leanprover/lean4:v{lean_pin}",
            "emsdk": emsdk_pin,
            "tailwind": contract["pins"]["tailwind"],
        },
        "capabilities": contract["capabilities"],
        "files": manifest_files,
    }
    entries: list[tuple[str, bytes, int, int]] = [
        ("manifest.json", (json.dumps(manifest, indent=2) + "\n").encode("utf-8"), tarfile.REGTYPE, 0o644)
    ]
    for k, v in sorted(files_bytes.items()):
        payload = b"CORRUPTED-ON-DISK" if k == corrupt_disk_file else v
        entries.append((k, payload, tarfile.REGTYPE, 0o644))
    if add_stray_file:
        entries.append((add_stray_file, b"stray-unlisted-bytes", tarfile.REGTYPE, 0o644))
    return entries


class Release302Handler(http.server.BaseHTTPRequestHandler):
    release_dir: pathlib.Path
    version_tag: str
    request_log: list[tuple[str, int]]

    def log_message(self, format: str, *args) -> None:
        return

    def do_GET(self) -> None:
        latest_pfx = "/lakeport/lakeport/releases/latest/download/"
        tag_pfx = f"/lakeport/lakeport/releases/download/{self.version_tag}/"
        if self.path.startswith(latest_pfx):
            asset = self.path[len(latest_pfx):]
            location = tag_pfx + asset
            self.request_log.append((self.path, 302))
            self.send_response(302)
            self.send_header("Location", location)
            self.end_headers()
            return
        if self.path.startswith(tag_pfx):
            asset = self.path[len(tag_pfx):]
            target_file = self.release_dir / asset
            if target_file.is_file():
                data = target_file.read_bytes()
                self.request_log.append((self.path, 200))
                self.send_response(200)
                self.send_header("Content-Type", "application/octet-stream")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
                return
        self.request_log.append((self.path, 404))
        self.send_response(404)
        self.end_headers()


class ThreadingHTTPServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True


def start_release_302_server(release_dir: pathlib.Path, version_tag: str) -> tuple[ThreadingHTTPServer, int, list[tuple[str, int]]]:
    req_log: list[tuple[str, int]] = []

    class Handler(Release302Handler):
        pass

    Handler.release_dir = release_dir
    Handler.version_tag = version_tag
    Handler.request_log = req_log
    srv = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    port = srv.server_address[1]
    t = threading.Thread(target=srv.serve_forever, daemon=True)
    t.start()
    return srv, port, req_log


def test_repro1_and_url_routing(cli_bin: pathlib.Path, work: pathlib.Path) -> None:
    print("[TEST 1] Repro 1 (--dry-run canonical URL, zero mutation) & URL/version routing...")
    lp_home = work / "repro1-home"
    env = clean_env({
        "HOME": str(work / "empty-home"),
        "XDG_CACHE_HOME": str(work / "xdg"),
        "LAKEPORT_HOME": str(lp_home),
    })
    proc = run_cli(cli_bin, ["setup", "--web", "--dry-run", "--force", "--json"], env)
    assert proc.returncode == 0, f"repro1 dry-run failed: {proc.stdout}\n{proc.stderr}"
    rep = parse_json_stdout(proc, "repro1")
    rt = get_step(rep, "setup.runtime")
    assert rt["outcome"] == "would_install", rt
    assert "https://github.com/lakeport/lakeport/releases/latest/download/SHA256SUMS.txt" in rt["detail"], rt
    assert "lakeport-runtime-<version>-linux-x64.tar.gz" in rt["detail"], rt
    assert "lakeport-dev" not in rt["detail"], rt
    assert "releases/download/latest" not in rt["detail"], rt
    assert not lp_home.exists(), "dry-run must not create LAKEPORT_HOME on disk!"

    # Legacy override normalization
    env_legacy = dict(env)
    env_legacy["LAKEPORT_RELEASE_BASE_URL"] = "https://github.com/lakeport/lakeport/releases/download"
    p_leg = run_cli(cli_bin, ["setup", "--web", "--dry-run", "--force", "--json"], env_legacy)
    assert p_leg.returncode == 0
    rt_leg = get_step(parse_json_stdout(p_leg, "legacy-url"), "setup.runtime")
    assert "https://github.com/lakeport/lakeport/releases/latest/download/SHA256SUMS.txt" in rt_leg["detail"], rt_leg
    assert "normalized legacy release base URL" in rt_leg["detail"], rt_leg

    # Explicit raw and v-prefixed versions
    for ver in ("0.0.0-starter.1", "v0.0.0-starter.1"):
        env_v = dict(env)
        env_v["LAKEPORT_RELEASE_VERSION"] = ver
        pv = run_cli(cli_bin, ["setup", "--web", "--dry-run", "--force", "--json"], env_v)
        assert pv.returncode == 0
        rt_v = get_step(parse_json_stdout(pv, f"ver-{ver}"), "setup.runtime")
        assert "https://github.com/lakeport/lakeport/releases/download/v0.0.0-starter.1/SHA256SUMS.txt" in rt_v["detail"], rt_v
        assert "lakeport-runtime-0.0.0-starter.1-linux-x64.tar.gz" in rt_v["detail"], rt_v

    # Tag injection & unsafe schemes must fail closed with zero mutation
    for bad_ver in ("../evil", "v1/evil", "v1?x=1", "v1#frag", "v1%2f"):
        env_bad = dict(env)
        env_bad["LAKEPORT_RELEASE_VERSION"] = bad_ver
        pb = run_cli(cli_bin, ["setup", "--web", "--dry-run", "--force", "--json"], env_bad)
        assert pb.returncode == 1, f"bad version {bad_ver} should fail"
        assert get_step(parse_json_stdout(pb, f"bad-ver-{bad_ver}"), "setup.runtime")["outcome"] == "failed"

    for bad_url in ("ftp://evil.example/releases", "http://", "https://", "http:///only-path", "https:///only-path"):
        env_bad_url = dict(env)
        env_bad_url["LAKEPORT_RELEASE_BASE_URL"] = bad_url
        pf = run_cli(cli_bin, ["setup", "--web", "--dry-run", "--force", "--json"], env_bad_url)
        assert pf.returncode == 1, f"unsafe/hostless URL {bad_url!r} must fail: {pf.stdout}"
        assert get_step(parse_json_stdout(pf, f"bad-url-{bad_url}"), "setup.runtime")["outcome"] == "failed"
    assert not lp_home.exists(), "failed dry-runs must not create LAKEPORT_HOME!"
    print("  PASS")


def test_repro2_and_negative_matrix(cli_bin: pathlib.Path, work: pathlib.Path, contract: dict) -> None:
    print("[TEST 2] Repro 2 & full negative admission/security matrix...")
    fixtures = work / "neg-fixtures"
    fixtures.mkdir(parents=True, exist_ok=True)
    lp_home = work / "neg-home"
    _, _, old_manifest, old_gen, old_cfg = seed_existing_prefix(lp_home)

    base_env = clean_env({
        "HOME": str(work / "empty-home"),
        "XDG_CACHE_HOME": str(work / "xdg"),
        "LAKEPORT_HOME": str(lp_home),
    })

    def expect_reject(label: str, extra_env: dict[str, str], expected_substr: str = "") -> None:
        env = dict(base_env)
        env.update(extra_env)
        proc = run_cli(cli_bin, ["setup", "--web", "--offline", "--json"], env)
        assert proc.returncode == 1, f"{label}: expected rc=1, got {proc.returncode}\n{proc.stdout}\n{proc.stderr}"
        rep = parse_json_stdout(proc, label)
        rt = get_step(rep, "setup.runtime")
        assert rt["outcome"] == "failed", f"{label}: expected failed, got {rt}"
        if expected_substr:
            assert expected_substr.lower() in rt["detail"].lower(), f"{label}: expected '{expected_substr}' in '{rt['detail']}'"
        assert_existing_prefix_untouched(lp_home, old_manifest, old_gen, old_cfg, label)

    # 2a. Exact Repro 2: checksum-valid tar with wrong-schema manifest.json + new-only.txt
    repro2_tar = fixtures / "repro2-incomplete.tar.gz"
    repro2_sha = make_tar_gz(repro2_tar, [
        ("manifest.json", b'{"schema":"wrong/1"}\n', tarfile.REGTYPE, 0o644),
        ("new-only.txt", b"incomplete-new-file\n", tarfile.REGTYPE, 0o644),
    ])
    expect_reject("repro2-incomplete", {
        "LAKEPORT_RUNTIME_TARBALL": str(repro2_tar),
        "LAKEPORT_RUNTIME_SHA256": repro2_sha,
    })

    # 2b. Missing checksum for LAKEPORT_RUNTIME_TARBALL (no sibling SHA256SUMS.txt)
    expect_reject("missing-checksum", {
        "LAKEPORT_RUNTIME_TARBALL": str(repro2_tar),
    }, "missing checksum")

    # 2c. Wrong checksum & all-zero placeholder checksum
    expect_reject("wrong-checksum", {
        "LAKEPORT_RUNTIME_TARBALL": str(repro2_tar),
        "LAKEPORT_RUNTIME_SHA256": "b" * 64,
    }, "mismatch")
    expect_reject("zero-checksum", {
        "LAKEPORT_RUNTIME_TARBALL": str(repro2_tar),
        "LAKEPORT_RUNTIME_SHA256": "0" * 64,
    }, "invalid or placeholder")

    # 2d. Legacy v1 schema bundle explicitly diagnosed
    v1_tar = fixtures / "legacy-v1.tar.gz"
    v1_sha = make_tar_gz(v1_tar, [
        ("manifest.json", json.dumps({"schema": "lakeport.runtime-bundle/1", "version": "0.0.0-starter.1", "target": "linux-x64"}).encode(), tarfile.REGTYPE, 0o644),
        ("archives/libStd.a", b"!<arch>\nfake", tarfile.REGTYPE, 0o644),
    ])
    expect_reject("legacy-v1", {
        "LAKEPORT_RUNTIME_TARBALL": str(v1_tar),
        "LAKEPORT_RUNTIME_SHA256": v1_sha,
    }, "legacy runtime bundle schema")

    # 2e. Wrong target, wrong Lean pin, wrong EMSDK pin, missing required file, corrupt internal file, stray file
    for label, kwargs, substr in [
        ("wrong-target", {"target": "darwin-arm64"}, "target mismatch"),
        ("wrong-lean-pin", {"lean_pin": "4.34.0"}, "lean pin mismatch"),
        ("wrong-emsdk-pin", {"emsdk_pin": "3.1.40"}, "emsdk pin mismatch"),
        ("missing-libStd", {"omit_file": "archives/libStd.a"}, "missing required file"),
        ("corrupt-internal-sha", {"corrupt_disk_file": "archives/libStd.a"}, "sha-256 mismatch"),
        ("stray-undeclared-file", {"add_stray_file": "archives/stray.txt"}, "undeclared stray file"),
    ]:
        tpath = fixtures / f"{label}.tar.gz"
        tsha = make_tar_gz(tpath, make_minimal_v2_files(contract, **kwargs))
        expect_reject(label, {
            "LAKEPORT_RUNTIME_TARBALL": str(tpath),
            "LAKEPORT_RUNTIME_SHA256": tsha,
        }, substr)

    # 2f. Tar security attacks (all with valid outer SHA-256)
    tar_attacks = [
        ("tar-symlink", [("manifest.json", b"{}", tarfile.REGTYPE, 0o644), ("archives/evil", "/etc/passwd", tarfile.SYMTYPE, 0o777)], "unsafe tar entry type"),
        ("tar-hardlink", [("manifest.json", b"{}", tarfile.REGTYPE, 0o644), ("archives/hard", "manifest.json", tarfile.LNKTYPE, 0o644)], "unsafe tar entry type"),
        ("tar-fifo", [("manifest.json", b"{}", tarfile.REGTYPE, 0o644), ("archives/pipe", b"", tarfile.FIFOTYPE, 0o644)], "unsafe tar entry type"),
        ("tar-setuid", [("manifest.json", b"{}", tarfile.REGTYPE, 0o644), ("archives/suid", b"x", tarfile.REGTYPE, 0o4755)], "unsafe tar permission"),
        ("tar-traversal", [("manifest.json", b"{}", tarfile.REGTYPE, 0o644), ("../escape.txt", b"x", tarfile.REGTYPE, 0o644)], "path-traversing"),
        ("tar-absolute", [("manifest.json", b"{}", tarfile.REGTYPE, 0o644), ("/tmp/evil.txt", b"x", tarfile.REGTYPE, 0o644)], "absolute"),
        ("tar-duplicate", [("manifest.json", b"{}", tarfile.REGTYPE, 0o644), ("manifest.json", b"{}", tarfile.REGTYPE, 0o644)], "duplicate"),
        ("tar-prebaked-receipt", [("manifest.json", b"{}", tarfile.REGTYPE, 0o644), ("closure/receipt.json", b"{}", tarfile.REGTYPE, 0o644)], "outside allowed"),
    ]
    for label, members, substr in tar_attacks:
        tpath = fixtures / f"{label}.tar.gz"
        tsha = make_tar_gz(tpath, members)
        expect_reject(label, {
            "LAKEPORT_RUNTIME_TARBALL": str(tpath),
            "LAKEPORT_RUNTIME_SHA256": tsha,
        }, substr)

    # 2g. Malformed / unversioned / ambiguous SHA256SUMS.txt over file://
    for label, sums_body, substr in [
        ("sums-unversioned", f"{'a'*64}  lakeport-runtime-linux-x64.tar.gz\n", "does not list a versioned runtime bundle"),
        ("sums-ambiguous", f"{'a'*64}  lakeport-runtime-0.0.0-starter.1-linux-x64.tar.gz\n{'b'*64}  lakeport-runtime-0.0.0-starter.2-linux-x64.tar.gz\n", "ambiguous"),
        ("sums-duplicate", f"{'a'*64}  lakeport-runtime-0.0.0-starter.1-linux-x64.tar.gz\n{'b'*64}  lakeport-runtime-0.0.0-starter.1-linux-x64.tar.gz\n", "duplicate"),
        ("sums-malformed", "this-is-not-a-sha256sums-line\n", "malformed"),
    ]:
        mdir = fixtures / label
        mdir.mkdir(parents=True, exist_ok=True)
        (mdir / "SHA256SUMS.txt").write_text(sums_body, encoding="utf-8")
        expect_reject(label, {
            "LAKEPORT_RELEASE_BASE_URL": f"file://{mdir}",
        }, substr)

    # 2h. /dev/shm refusal
    shm_env = dict(base_env)
    shm_env["LAKEPORT_HOME"] = "/dev/shm/lakeport-must-not-exist"
    shm_env["LAKEPORT_RUNTIME_TARBALL"] = str(repro2_tar)
    shm_env["LAKEPORT_RUNTIME_SHA256"] = repro2_sha
    pshm = run_cli(cli_bin, ["setup", "--web", "--offline", "--json"], shm_env)
    assert pshm.returncode == 1
    assert "/dev/shm" in get_step(parse_json_stdout(pshm, "dev-shm"), "setup.runtime")["detail"]
    assert not pathlib.Path("/dev/shm/lakeport-must-not-exist").exists()

    print("  PASS (all 22 negative cases rejected; existing prefix & config preserved byte-for-byte)")


def test_productive_package_302_locks_and_build(
    cli_bin: pathlib.Path,
    work: pathlib.Path,
    overlay_cfg: pathlib.Path,
    sdk_source: pathlib.Path,
    run_full_build: bool,
    isolated_initializer_policy: str = "default",
) -> dict:
    print("[TEST 3] Productive v2 runtime packaging via package-cli.sh --runtime-only...")
    out_dir = work / "release-out"
    pkg_env = os.environ.copy()
    pkg_env["PATH"] = clean_env()["PATH"]
    pkg_env["LAKEPORT_TOOLCHAIN_CONFIG"] = str(overlay_cfg)
    pkg_proc = subprocess.run(
        [
            "bash", str(PACKAGE_SCRIPT),
            "--runtime-only",
            "--target", "linux-x64",
            "--version", "0.0.0-starter.1",
            "--sdk-source-dir", str(sdk_source),
            "--out-dir", str(out_dir),
        ],
        env=pkg_env,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        check=False,
    )
    assert pkg_proc.returncode == 0, f"package-cli.sh failed:\n{pkg_proc.stdout}\n{pkg_proc.stderr}"
    rt_tar = out_dir / "lakeport-runtime-0.0.0-starter.1-linux-x64.tar.gz"
    sums_file = out_dir / "SHA256SUMS.txt"
    rel_manifest_file = out_dir / "release-manifest.json"
    assert rt_tar.is_file() and sums_file.is_file() and rel_manifest_file.is_file()
    rt_tar_sha = sha256_file(rt_tar)
    assert f"{rt_tar_sha}  {rt_tar.name}" in sums_file.read_text(encoding="utf-8")
    rel_manifest = json.loads(rel_manifest_file.read_text(encoding="utf-8"))
    assert rel_manifest["runtime_bundle_schema"] == "lakeport.runtime-bundle/2"
    assert rel_manifest["runtime_bundle_contract_schema"] == "lakeport.runtime-bundle-contract/1"
    print(f"  Packaged {rt_tar.name} ({rt_tar.stat().st_size} bytes, sha256={rt_tar_sha[:16]}...)")

    # Verify non-ar and non-Wasm ar archive rejection against SHA-256-consistent mutations of the productive bundle
    bad_ar_stage = work / "bad-ar-stage"
    bad_ar_stage.mkdir(parents=True, exist_ok=True)
    with tarfile.open(rt_tar, "r:gz") as tf_in:
        tf_in.extractall(bad_ar_stage)
    bad_ar_home = work / "bad-ar-home"
    _, _, s_m, s_o, s_c = seed_existing_prefix(bad_ar_home)
    archive_mutations = [
        ("bad-ar-magic", "archives/libStd.a", b"NOT_A_VALID_AR_ARCHIVE_HEADER\n"),
        ("truncated-9byte-ar", "archives/libStd.a", b"!<arch>\nX"),
        ("empty-symtab-ar", "archives/libStd.a", make_ar_archive([("/", b"\x00\x00\x00\x00")])),
        ("elf-in-ar", "archives/libStd.a", make_ar_archive([("evil.o", b"\x7fELF\x02\x01\x01\x00" + b"\x00" * 16)])),
        ("coff-in-ar", "archives/libStd.a", make_ar_archive([("evil.obj", b"\x64\x86" + b"\x00" * 18)])),
        ("bitcode-in-ar", "archives/libStd.a", make_ar_archive([("evil.bc", b"BC\xc0\xde" + b"\x00" * 16)])),
        ("mixed-wasm-elf-ar", "archives/libStd.a", make_ar_archive([
            ("good.o", b"\x00asm\x01\x00\x00\x00"),
            ("bad.o", b"\x7fELF\x02\x01\x01\x00" + b"\x00" * 16),
        ])),
        ("elf-emcache-libc", "em-cache/sysroot/lib/wasm32-emscripten/libc.a",
         make_ar_archive([("evil.o", b"\x7fELF\x02\x01\x01\x00" + b"\x00" * 16)])),
    ]
    bad_m_path = bad_ar_stage / "manifest.json"
    orig_manifest_bytes = bad_m_path.read_bytes()
    for mut_label, rel_target, mut_bytes in archive_mutations:
        target_p = bad_ar_stage / rel_target
        orig_target_bytes = target_p.read_bytes()
        try:
            target_p.write_bytes(mut_bytes)
            bad_m = json.loads(orig_manifest_bytes.decode("utf-8"))
            bad_m["files"][rel_target] = sha256_file(target_p)
            bad_m_path.write_text(json.dumps(bad_m, indent=2) + "\n", encoding="utf-8")
            mut_tar = work / f"{mut_label}.tar.gz"
            top_entries = sorted(p.name for p in bad_ar_stage.iterdir())
            tar_res = subprocess.run(
                ["tar", "-czf", str(mut_tar), "-C", str(bad_ar_stage), *top_entries],
                env={**os.environ, "GZIP": "-1"},
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                check=False,
            )
            assert tar_res.returncode == 0, f"tar failed for {mut_label}: {tar_res.stderr}"
            mut_sha = sha256_file(mut_tar)
            p_mut = run_cli(cli_bin, ["setup", "--web", "--offline", "--json"], clean_env({
                "HOME": str(work / "empty-home"),
                "XDG_CACHE_HOME": str(work / "xdg-isolated"),
                "LAKEPORT_HOME": str(bad_ar_home),
                "LAKEPORT_RUNTIME_TARBALL": str(mut_tar),
                "LAKEPORT_RUNTIME_SHA256": mut_sha,
            }))
            assert p_mut.returncode == 1, f"{mut_label} must fail: {p_mut.stdout}"
            assert (bad_ar_home / "toolchains/runtime/manifest.json").read_bytes() == s_m
            assert (bad_ar_home / "toolchains/runtime/old-generation.txt").read_bytes() == s_o
            assert (bad_ar_home / "toolchains/toolchain.json").read_bytes() == s_c
        finally:
            target_p.write_bytes(orig_target_bytes)
            bad_m_path.write_bytes(orig_manifest_bytes)
            if mut_tar.exists():
                mut_tar.unlink()
    # Coherently rehash every affected attestation so these cases reach the bijection gate.
    from runtime_bundle_mutations import KINDS, mutate_closure_bijection
    mutated_paths = ["closure/archives/libComponentEntry2Closure.a", "closure/historical-receipt.json",
                     "closure/relocation-manifest.json", "manifest.json"]
    originals = {rel: (bad_ar_stage / rel).read_bytes() for rel in mutated_paths}
    for kind in KINDS:
        mut_tar = work / f"bijection-{kind}.tar.gz"
        try:
            mutated = mutate_closure_bijection(originals, kind)
            for rel in mutated_paths:
                (bad_ar_stage / rel).write_bytes(mutated[rel])
            top_entries = sorted(p.name for p in bad_ar_stage.iterdir())
            tar_res = subprocess.run(
                ["tar", "-czf", str(mut_tar), "-C", str(bad_ar_stage), *top_entries],
                env={**os.environ, "GZIP": "-1"}, capture_output=True, text=True, timeout=120)
            assert tar_res.returncode == 0, f"tar failed for {kind}: {tar_res.stderr}"
            proc = run_cli(cli_bin, ["setup", "--web", "--offline", "--json"], clean_env({
                "HOME": str(work / "empty-home"), "XDG_CACHE_HOME": str(work / "xdg-isolated"),
                "LAKEPORT_HOME": str(bad_ar_home), "LAKEPORT_RUNTIME_TARBALL": str(mut_tar),
                "LAKEPORT_RUNTIME_SHA256": sha256_file(mut_tar),
            }))
            assert proc.returncode == 1, f"{kind}: expected failed setup: {proc.stdout}"
            report = parse_json_stdout(proc, kind)
            step = get_step(report, "setup.runtime")
            assert step["outcome"] == "failed" and "exact object/module bijection" in step["detail"], step
            assert_existing_prefix_untouched(bad_ar_home, s_m, s_o, s_c, kind)
        finally:
            for rel, payload in originals.items():
                (bad_ar_stage / rel).write_bytes(payload)
            mut_tar.unlink(missing_ok=True)
    print("  Verified all 3 checksum-coherent closure bijection refusals with prefix/config preservation")
    shutil.rmtree(bad_ar_stage)
    print(f"  Verified {len(archive_mutations)} non-ar/non-Wasm archive rejections with byte-for-byte prefix/config preservation")

    return test_runtime_installs_locks_and_build(
        cli_bin, work, overlay_cfg, run_full_build, isolated_initializer_policy,
        release_dir=out_dir, expected_runtime_sha256=rt_tar_sha)


def test_runtime_installs_locks_and_build(
    cli_bin: pathlib.Path, work: pathlib.Path, overlay_cfg: pathlib.Path,
    run_full_build: bool, isolated_initializer_policy: str,
    *, release_dir: pathlib.Path, expected_runtime_sha256: str,
) -> dict:
    rt_tar, release_binding = verify_prepared_release(release_dir, expected_runtime_sha256)
    out_dir = rt_tar.parent
    rt_tar_sha = release_binding["archive_sha256"]

    overlay = json.loads(overlay_cfg.read_text(encoding="utf-8"))
    lean_tc = overlay["leanTcDir"]
    emsdk_dir = overlay["emsdkDir"]

    # Create a tiny local mock tailwind script so loopback HTTP 302 test makes ZERO external network calls
    # AND tests freshly installed tailwindBin persistence in the same setup invocation!
    mock_tw = work / "mock-tailwindcss"
    mock_tw.write_text("#!/bin/sh\necho 'tailwindcss v4.3.5'\n", encoding="utf-8")
    mock_tw.chmod(0o755)
    mock_tw_sha = sha256_file(mock_tw)

    print("[TEST 4] Controlled loopback HTTP 302 + explicit version + legacy override + config preservation...")
    srv, port, req_log = start_release_302_server(out_dir, "v0.0.0-starter.1")
    try:
        empty_home = work / "empty-home"
        empty_home.mkdir(parents=True, exist_ok=True)
        lp_home = work / "http302-home"
        _, _, _, _, _ = seed_existing_prefix(lp_home)
        http_env = clean_env({
            "HOME": str(empty_home),
            "XDG_CACHE_HOME": str(work / "xdg-isolated"),
            "LAKEPORT_HOME": str(lp_home),
            "LAKEPORT_LEAN_TC": lean_tc,
            "LAKEPORT_EMSDK_DIR": emsdk_dir,
            "LAKEPORT_TAILWIND_URL": f"file://{mock_tw}",
            "LAKEPORT_TAILWIND_SHA256": mock_tw_sha,
            "LAKEPORT_RELEASE_BASE_URL": f"http://127.0.0.1:{port}/lakeport/lakeport/releases",
        })
        p302 = run_cli(cli_bin, ["setup", "--web", "--json"], http_env)
        assert p302.returncode == 0, f"HTTP 302 setup failed:\n{p302.stdout}\n{p302.stderr}"
        rep302 = parse_json_stdout(p302, "http302")
        assert get_step(rep302, "setup.runtime")["outcome"] == "installed", rep302
        assert get_step(rep302, "setup.tailwind")["outcome"] == "installed", rep302
        assert rep302["ready"] is True, rep302

        # Verify actual 302 redirect path sequence on loopback server
        assert ("/lakeport/lakeport/releases/latest/download/SHA256SUMS.txt", 302) in req_log, req_log
        assert ("/lakeport/lakeport/releases/download/v0.0.0-starter.1/SHA256SUMS.txt", 200) in req_log, req_log
        assert (f"/lakeport/lakeport/releases/latest/download/{rt_tar.name}", 302) in req_log, req_log
        assert (f"/lakeport/lakeport/releases/download/v0.0.0-starter.1/{rt_tar.name}", 200) in req_log, req_log

        # Verify atomic symlink layout, preserved operator fields, persisted fresh tailwindBin, and derived receipt
        tc_dir = lp_home / "toolchains"
        rt_link = tc_dir / "runtime"
        repo_link = tc_dir / "repo"
        assert rt_link.is_symlink(), "toolchains/runtime must be a symlink to runtime-generations/<gen>"
        assert os.readlink(rt_link).startswith("runtime-generations/"), os.readlink(rt_link)
        assert repo_link.is_symlink() and os.readlink(repo_link) == "runtime/sdk"

        cfg = json.loads((tc_dir / "toolchain.json").read_text(encoding="utf-8"))
        assert cfg["operatorCustomKey"] == "keep-this-value", cfg
        assert cfg["sha256"]["/operator/custom.a"] == "a" * 64, cfg["sha256"]
        assert cfg["leanTcDir"] == lean_tc, cfg
        assert cfg["emsdkDir"] == emsdk_dir, cfg
        assert cfg["tailwindBin"] == str(tc_dir / "tailwind-4.3.5/tailwindcss"), cfg
        assert cfg["closureReleaseDir"] == str(rt_link / "closure"), cfg
        assert cfg["emCacheSource"] == str(rt_link / "em-cache"), cfg
        assert cfg["runtimeBundleSchema"] == "lakeport.runtime-bundle/2", cfg

        hist_receipt = rt_link / "closure/historical-receipt.json"
        derived_receipt = rt_link / "closure/receipt.json"
        expected_hist_sha = sha256_file(pathlib.Path(overlay["closureReleaseDir"]) / "receipt.json")
        assert sha256_file(hist_receipt) == expected_hist_sha
        derived_data = json.loads(derived_receipt.read_text(encoding="utf-8"))
        assert derived_data["relocation_provenance"]["schema"] == "lakeport.closure-relocation-provenance/1"
        assert derived_data["relocation_provenance"]["historical_receipt_sha256"] == sha256_file(hist_receipt)
        # Verify archive key and every module .olean key against installed managed files.
        closure_dir = pathlib.Path(cfg["closureReleaseDir"])
        closure_arch = pathlib.Path(cfg["closureArchive"])
        assert derived_data["archives"].get(str(closure_arch)) == sha256_file(closure_arch)
        for mod_row in derived_data["modules"]:
            rel_olean = mod_row["module"].replace(".", "/") + ".olean"
            olean_key = str(closure_dir / "lib" / rel_olean)
            olean_path = closure_dir / "lib" / rel_olean
            assert mod_row["artifacts"].get(olean_key) == sha256_file(olean_path), f"relocated olean mismatch for {mod_row['module']}"

        # Verify explicit version (raw and v-prefixed) hits direct /releases/download/v<ver>/ with HTTP 200
        for index, exp_ver in enumerate(("0.0.0-starter.1", "v0.0.0-starter.1")):
            req_log.clear()
            http_ver = dict(http_env)
            version_home = work / f"version-home-{index}"
            seed_existing_prefix(version_home)
            http_ver["LAKEPORT_HOME"] = str(version_home)
            http_ver["LAKEPORT_RELEASE_VERSION"] = exp_ver
            # A fresh prefix requires a real runtime install without forcing a
            # reinstall of the explicitly supplied Lean and Emscripten tools.
            p_ver = run_cli(cli_bin, ["setup", "--web", "--json"], http_ver)
            assert p_ver.returncode == 0, f"explicit version {exp_ver} setup failed:\n{p_ver.stdout}\n{p_ver.stderr}"
            assert ("/lakeport/lakeport/releases/download/v0.0.0-starter.1/SHA256SUMS.txt", 200) in req_log, req_log
            assert (f"/lakeport/lakeport/releases/download/v0.0.0-starter.1/{rt_tar.name}", 200) in req_log, req_log
            assert get_step(parse_json_stdout(p_ver, "explicit-version"), "setup.runtime")["outcome"] == "installed"
            (work / f"version-{index}-report.json").write_text(p_ver.stdout)
            retire_routing_fixture(version_home, work / f"version-{index}-installed-metadata")

        # Verify legacy /releases/download override works end-to-end over loopback HTTP 302 too
        req_log.clear()
        http_legacy = dict(http_env)
        legacy_home = work / "legacy-route-home"
        seed_existing_prefix(legacy_home)
        http_legacy["LAKEPORT_HOME"] = str(legacy_home)
        http_legacy["LAKEPORT_RELEASE_BASE_URL"] = f"http://127.0.0.1:{port}/lakeport/lakeport/releases/download"
        p_leg = run_cli(cli_bin, ["setup", "--web", "--json"], http_legacy)
        assert p_leg.returncode == 0, f"legacy 302 setup failed:\n{p_leg.stdout}\n{p_leg.stderr}"
        assert ("/lakeport/lakeport/releases/latest/download/SHA256SUMS.txt", 302) in req_log, req_log
        assert get_step(parse_json_stdout(p_leg, "legacy-route"), "setup.runtime")["outcome"] == "installed"
        (work / "legacy-route-report.json").write_text(p_leg.stdout)
        retire_routing_fixture(legacy_home, work / "legacy-route-installed-metadata")

        # Verify --check returns cached + ready on intact installation
        p_chk = run_cli(cli_bin, ["setup", "--web", "--check", "--json"], http_env)
        assert p_chk.returncode == 0
        rep_chk = parse_json_stdout(p_chk, "check-intact")
        assert get_step(rep_chk, "setup.runtime")["outcome"] == "cached", rep_chk
        assert rep_chk["ready"] is True

        # Verify isolated doctor --target web & init (ZERO ambient repo/toolchain env vars)
        iso_chk_dir = work / "iso-doctor-init"
        iso_chk_dir.mkdir(parents=True, exist_ok=True)
        iso_chk_bin = iso_chk_dir / "lakeport"
        shutil.copy2(cli_bin, iso_chk_bin)
        iso_chk_bin.chmod(0o755)
        iso_chk_env = clean_env({
            "HOME": str(empty_home),
            "XDG_CACHE_HOME": str(work / "xdg-isolated"),
            "LAKEPORT_HOME": str(lp_home),
        })
        p_doc = run_cli(iso_chk_bin, ["doctor", "--target", "web", "--json"], iso_chk_env, cwd=iso_chk_dir)
        assert p_doc.returncode == 0, f"isolated doctor --target web failed:\n{p_doc.stdout}\n{p_doc.stderr}"
        doc_json = parse_json_stdout(p_doc, "isolated-doctor")
        assert doc_json["ok"] is True and doc_json["pinsVerified"] is True, doc_json
        assert doc_json["paths"]["toolchainConfig"] == str(tc_dir / "toolchain.json"), doc_json["paths"]
        p_ini = run_cli(iso_chk_bin, ["init", str(iso_chk_dir / "app"), "--template", "blank", "--no-tailwind", "--yes"], iso_chk_env, cwd=iso_chk_dir)
        assert p_ini.returncode == 0, f"isolated init failed:\n{p_ini.stdout}\n{p_ini.stderr}"
        assert (iso_chk_dir / "app/src/App.lp").is_file()

        # Verify lock contention: prefix install lock (.setup-runtime.lock)
        print("[TEST 5] Non-blocking lock contention & crash-journal recovery...")
        prefix_lock = tc_dir / ".setup-runtime.lock"
        with prefix_lock.open("w") as lf:
            fcntl.flock(lf.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
            p_locked = run_cli(cli_bin, ["setup", "--web", "--offline", "--force", "--json"], {
                **http_env,
                "LAKEPORT_RELEASE_BASE_URL": f"file://{out_dir}",
            })
            fcntl.flock(lf.fileno(), fcntl.LOCK_UN)
        assert p_locked.returncode == 1
        assert "busy" in get_step(parse_json_stdout(p_locked, "prefix-lock"), "setup.runtime")["detail"].lower()

        # Verify lock contention: compile lock (isolated XDG_CACHE_HOME pure-compile.lock)
        iso_compile_lock = work / "xdg-isolated/lakeport/locks/pure-compile.lock"
        iso_compile_lock.parent.mkdir(parents=True, exist_ok=True)
        with iso_compile_lock.open("w") as cf:
            fcntl.flock(cf.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
            p_cl = run_cli(cli_bin, ["setup", "--web", "--offline", "--force", "--json"], {
                **http_env,
                "LAKEPORT_RELEASE_BASE_URL": f"file://{out_dir}",
            })
            fcntl.flock(cf.fileno(), fcntl.LOCK_UN)
        assert p_cl.returncode == 1
        assert "busy" in get_step(parse_json_stdout(p_cl, "compile-lock"), "setup.runtime")["detail"].lower()

        # Verify crash-journal recovery cleans up dangling uncommitted generation while preserving active
        dangling_gen = tc_dir / "runtime-generations/dangling-uncommitted-gen"
        dangling_gen.mkdir(parents=True, exist_ok=True)
        (dangling_gen / "partial.txt").write_text("uncommitted", encoding="utf-8")
        cur_target = os.readlink(rt_link)
        (tc_dir / ".runtime-tx-journal.json").write_text(json.dumps({
            "schema": "lakeport.runtime-tx-journal/1",
            "phase": "staged",
            "new_generation_dir": str(dangling_gen),
            "prev_runtime_kind": "symlink",
            "prev_runtime_target": cur_target,
            "prev_runtime_backup": "",
            "prev_repo_target": "runtime/sdk",
            "prev_config_backup": "",
        }), encoding="utf-8")
        p_rec = run_cli(cli_bin, ["setup", "--web", "--offline", "--force", "--json"], {
            **http_env,
            "LAKEPORT_RELEASE_BASE_URL": f"file://{out_dir}",
        })
        # --force applies to all toolchains. Offline mode deliberately reports
        # unavailable core reinstalls, while the local runtime must still install.
        assert p_rec.returncode == 0, f"local runtime recovery/install failed:\n{p_rec.stdout}\n{p_rec.stderr}"
        rec_report = parse_json_stdout(p_rec, "forced-offline-recovery")
        assert rec_report["ready"] is False and rec_report["summary"]["failed"] == 0, rec_report
        assert get_step(rec_report, "setup.lean")["outcome"] == "needs_artifact", rec_report
        assert get_step(rec_report, "setup.emsdk")["outcome"] == "needs_artifact", rec_report
        assert get_step(rec_report, "setup.runtime")["outcome"] == "installed", rec_report
        (work / "forced-offline-recovery-report.json").write_text(p_rec.stdout)
        assert not dangling_gen.exists(), "uncommitted dangling generation should be cleaned up on recovery"
        assert not (tc_dir / ".runtime-tx-journal.json").exists(), "journal should be removed after commit"

        # Verify compile-lock-before-recovery ordering: if compile lock is held, journal is NOT touched!
        hold_gen = tc_dir / "runtime-generations/hold-lock-gen"
        hold_gen.mkdir(parents=True, exist_ok=True)
        (hold_gen / "keep.txt").write_text("must-stay-while-locked", encoding="utf-8")
        journal_p = tc_dir / ".runtime-tx-journal.json"
        journal_p.write_text(json.dumps({
            "schema": "lakeport.runtime-tx-journal/2",
            "phase": "staged",
            "new_generation_name": "hold-lock-gen",
            "prev_runtime_kind": "symlink",
            "prev_runtime_target": os.readlink(rt_link),
            "prev_runtime_backup_name": "",
            "prev_repo_kind": "symlink",
            "prev_repo_target": "runtime/sdk",
            "prev_config_existed": True,
            "prev_config_backup_name": "",
        }), encoding="utf-8")
        # Also verify --check fails closed while an active journal exists
        p_jchk = run_cli(cli_bin, ["setup", "--web", "--check", "--json"], http_env)
        assert p_jchk.returncode == 1, "active transaction journal must fail --check"
        with iso_compile_lock.open("w") as cf:
            fcntl.flock(cf.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
            p_lock_rec = run_cli(cli_bin, ["setup", "--web", "--offline", "--force", "--json"], {
                **http_env,
                "LAKEPORT_RELEASE_BASE_URL": f"file://{out_dir}",
            })
            fcntl.flock(cf.fileno(), fcntl.LOCK_UN)
        assert p_lock_rec.returncode == 1
        assert journal_p.is_file(), "compile-lock contention must NOT delete journal"
        assert hold_gen.is_dir(), "compile-lock contention must NOT mutate generations"
        journal_p.unlink()
        shutil.rmtree(hold_gen)

        # Verify malformed journal fails closed and is PRESERVED (never silently deleted)
        journal_p.write_text("{not-valid-json", encoding="utf-8")
        p_badj = run_cli(cli_bin, ["setup", "--web", "--offline", "--force", "--json"], {
            **http_env,
            "LAKEPORT_RELEASE_BASE_URL": f"file://{out_dir}",
        })
        assert p_badj.returncode == 1, "malformed journal must fail closed"
        assert journal_p.is_file(), "malformed journal must be preserved for inspection"

        # Verify path-escaped journal cannot delete outside tc_dir and is preserved
        outside_victim = work / "outside-victim-dir"
        outside_victim.mkdir(parents=True, exist_ok=True)
        (outside_victim / "precious.txt").write_text("do-not-delete", encoding="utf-8")
        journal_p.write_text(json.dumps({
            "schema": "lakeport.runtime-tx-journal/1",
            "phase": "staged",
            "new_generation_dir": str(outside_victim),
            "prev_runtime_kind": "symlink",
            "prev_runtime_target": os.readlink(rt_link),
            "prev_runtime_backup": "",
            "prev_repo_target": "runtime/sdk",
            "prev_config_backup": "",
        }), encoding="utf-8")
        p_escj = run_cli(cli_bin, ["setup", "--web", "--offline", "--force", "--json"], {
            **http_env,
            "LAKEPORT_RELEASE_BASE_URL": f"file://{out_dir}",
        })
        assert p_escj.returncode == 1, "path-escaped journal must fail closed"
        assert (outside_victim / "precious.txt").is_file(), "escaped journal must NEVER delete outside tc_dir"
        assert journal_p.is_file(), "escaped journal must be preserved"
        journal_p.unlink()

        # Verify symmetric prior-absent recovery (fresh install interrupted at repo_swapped)
        absent_home = work / "absent-recovery-home"
        absent_tc = absent_home / "toolchains"
        absent_gen = absent_tc / "runtime-generations/gen-interrupted"
        (absent_gen / "sdk").mkdir(parents=True, exist_ok=True)
        os.symlink("runtime-generations/gen-interrupted", absent_tc / "runtime")
        os.symlink("runtime/sdk", absent_tc / "repo")
        (absent_tc / "toolchain.json").write_text('{"stale":"must-be-removed"}\n', encoding="utf-8")
        (absent_tc / ".runtime-tx-journal.json").write_text(json.dumps({
            "schema": "lakeport.runtime-tx-journal/2",
            "phase": "repo_swapped",
            "new_generation_name": "gen-interrupted",
            "prev_runtime_kind": "none",
            "prev_runtime_target": "",
            "prev_runtime_backup_name": "",
            "prev_repo_kind": "none",
            "prev_repo_target": "",
            "prev_config_existed": False,
            "prev_config_backup_name": "",
        }), encoding="utf-8")
        # Run with a failing tarball so we observe ONLY recovery restoring the clean absent state
        bad_tar = work / "absent-rec-fail.tar.gz"
        bad_sha = make_tar_gz(bad_tar, [("manifest.json", b"{}", tarfile.REGTYPE, 0o644)])
        p_abs = run_cli(cli_bin, ["setup", "--web", "--offline", "--json"], clean_env({
            "HOME": str(empty_home),
            "XDG_CACHE_HOME": str(work / "xdg-isolated"),
            "LAKEPORT_HOME": str(absent_home),
            "LAKEPORT_RUNTIME_TARBALL": str(bad_tar),
            "LAKEPORT_RUNTIME_SHA256": bad_sha,
        }))
        assert p_abs.returncode == 1
        assert not (absent_tc / "runtime").exists() and not (absent_tc / "runtime").is_symlink()
        assert not (absent_tc / "repo").exists() and not (absent_tc / "repo").is_symlink()
        assert not (absent_tc / "toolchain.json").exists()
        assert not absent_gen.exists()
        assert not (absent_tc / ".runtime-tx-journal.json").exists()

        # Verify corruption detection: tampering with an installed file OR derived closure/receipt.json invalidates --check!
        marker = (rt_link / "sdk/packages/lakeport-cli/src/.lakeport-sdk-marker").resolve()
        orig_marker = marker.read_bytes()
        marker.write_bytes(orig_marker + b"TAMPERED")
        p_tamp = run_cli(cli_bin, ["setup", "--web", "--check", "--json"], http_env)
        assert p_tamp.returncode == 1, "tampered runtime must fail --check"
        rt_tamp = get_step(parse_json_stdout(p_tamp, "tampered-check"), "setup.runtime")
        assert rt_tamp["outcome"] == "would_install", rt_tamp
        assert "failed validation" in rt_tamp["detail"], rt_tamp
        marker.write_bytes(orig_marker)

        orig_derived = derived_receipt.read_bytes()
        derived_receipt.write_text('{"schema":"corrupted"}\n', encoding="utf-8")
        p_rtamp = run_cli(cli_bin, ["setup", "--web", "--check", "--json"], http_env)
        assert p_rtamp.returncode == 1, "tampered closure/receipt.json must fail --check"
        derived_receipt.write_bytes(orig_derived)

        # Verify --check does NOT silently fall back to an ambient checkout .lakeport/toolchain.json when LAKEPORT_HOME is empty
        amb_cwd = work / "ambient-checkout"
        (amb_cwd / ".lakeport").mkdir(parents=True, exist_ok=True)
        shutil.copy2(overlay_cfg, amb_cwd / ".lakeport/toolchain.json")
        p_amb = run_cli(cli_bin, ["setup", "--web", "--check", "--json"], clean_env({
            "HOME": str(empty_home),
            "XDG_CACHE_HOME": str(work / "xdg-isolated"),
            "LAKEPORT_HOME": str(work / "empty-managed-home"),
        }), cwd=amb_cwd)
        assert p_amb.returncode == 1, f"ambient checkout fallback must NOT satisfy managed --check: {p_amb.stdout}"
        assert get_step(parse_json_stdout(p_amb, "ambient-fallback"), "setup.runtime")["outcome"] == "would_install"
    finally:
        srv.shutdown()
        srv.server_close()

    print("  PASS")

    summary = {
        "runtime_tarball": str(rt_tar),
        "runtime_tarball_sha256": rt_tar_sha,
        "runtime_tarball_bytes": rt_tar.stat().st_size,
        "http302_verified": True,
        "locks_and_recovery_verified": True,
        "forced_offline_runtime_installed_core_needs_artifact": True,
        "prepared_release_binding": release_binding,
    }

    if isolated_initializer_policy not in ("default", "reference"):
        raise ValueError("unknown initializer policy")
    summary["isolated_initializer_policy"] = isolated_initializer_policy if run_full_build else "unrun"
    summary["initializer_semantic_admission"] = "not_established"

    if run_full_build:
        print("[TEST 6] Isolated fresh-project init -> check -> build web (ZERO ambient repo/cache vars)...")
        iso_root = work / "isolated-acceptance"
        iso_bin_dir = iso_root / "bin"
        iso_bin_dir.mkdir(parents=True, exist_ok=True)
        iso_cli = iso_bin_dir / "lakeport"
        shutil.copy2(cli_bin, iso_cli)
        iso_cli.chmod(0o755)
        iso_home = iso_root / "lakeport-home"
        iso_task = iso_root / "task-dir"
        iso_user_home = iso_root / "user-home"
        iso_user_home.mkdir(parents=True, exist_ok=True)

        # Install productive runtime offline from file:// release dir with pinned Lean & EMSDK
        setup_env = clean_env({
            "HOME": str(iso_user_home),
            "LAKEPORT_HOME": str(iso_home),
            "LAKEPORT_LEAN_TC": lean_tc,
            "LAKEPORT_EMSDK_DIR": emsdk_dir,
            "LAKEPORT_RELEASE_BASE_URL": f"file://{out_dir}",
        }, preserve_host_locks=True)
        p_inst = run_cli(iso_cli, ["setup", "--web", "--offline", "--json"], setup_env, cwd=iso_root)
        assert p_inst.returncode == 0, f"isolated file:// setup failed:\n{p_inst.stdout}\n{p_inst.stderr}"
        assert get_step(parse_json_stdout(p_inst, "isolated-setup"), "setup.runtime")["outcome"] == "installed"

        # Now STRIP ALL ambient toolchain/repo/cache env vars! Keep ONLY LAKEPORT_HOME + LAKEPORT_TASK_DIR
        # (and XDG_CACHE_HOME=/home/ubuntu/.cache solely so Toolchain.locks uses the host coordination locks).
        isolated_build_env = clean_env({
            "HOME": str(iso_user_home),
            "LAKEPORT_HOME": str(iso_home),
            "LAKEPORT_TASK_DIR": str(iso_task),
            "EMCC_CORES": "1",
            "LEAN_NUM_THREADS": "1",
        }, preserve_host_locks=True)

        if isolated_initializer_policy == "reference":
            isolated_build_env["LAKEPORT_NO_INIT_TREESHAKE"] = "1"

        app_dir = iso_root / "fresh-app"
        p_init = run_cli(iso_cli, ["init", str(app_dir), "--template", "blank", "--no-tailwind", "--yes"], isolated_build_env, cwd=iso_root)
        assert p_init.returncode == 0, f"lakeport init failed:\n{p_init.stdout}\n{p_init.stderr}"

        p_check = run_cli(iso_cli, ["check", str(app_dir)], isolated_build_env, cwd=app_dir)
        assert p_check.returncode == 0, f"isolated lakeport check failed:\n{p_check.stdout}\n{p_check.stderr}"

        p_build = run_cli(iso_cli, ["build", "web", str(app_dir)], isolated_build_env, cwd=app_dir)
        assert p_build.returncode == 0, f"isolated lakeport build web failed:\n{p_build.stdout}\n{p_build.stderr}"

        dist_web = app_dir / "dist/web"
        assert (dist_web / "index.html").is_file(), f"missing dist/web/index.html in {list(dist_web.rglob('*'))}"
        wasm_files = list(dist_web.rglob("*.wasm"))
        mjs_files = list(dist_web.rglob("*.mjs"))
        assert wasm_files, f"missing emitted .wasm in {dist_web}"
        assert any(p.name == "boot.mjs" for p in mjs_files), f"missing boot.mjs in {dist_web}"
        summary["isolated_check_exit"] = p_check.returncode
        summary["isolated_build_web_exit"] = p_build.returncode
        summary["emitted_wasm"] = [str(p.relative_to(dist_web)) for p in wasm_files]
        summary["emitted_wasm_bytes"] = {str(p.relative_to(dist_web)): p.stat().st_size for p in wasm_files}
        print(f"  PASS (emitted {summary['emitted_wasm_bytes']})")

    return summary


def main() -> int:
    global NETWORK_GUARD_BIN
    ap = argparse.ArgumentParser()
    ap.add_argument("--cli-bin", type=pathlib.Path, default=DEFAULT_CLI_BIN)
    ap.add_argument("--work-dir", type=pathlib.Path, default=None)
    ap.add_argument("--overlay-config", type=pathlib.Path, default=DEFAULT_OVERLAY_CFG)
    ap.add_argument("--sdk-source-dir", type=pathlib.Path, default=DEFAULT_SDK_SOURCE)
    ap.add_argument("--skip-full-build", action="store_true")
    ap.add_argument("--initializer-policy", choices=("default", "reference"), default="default",
                    help="reference isolates Setup acceptance from unapproved initializer pruning; not optimizer acceptance")
    ap.add_argument("--summary-out", type=pathlib.Path, default=None)
    ap.add_argument("--phase", choices=("all", "install-build"), default="all")
    ap.add_argument("--release-dir", type=pathlib.Path)
    ap.add_argument("--expected-runtime-sha256")
    args = ap.parse_args()

    cli_bin = args.cli_bin.resolve()
    assert cli_bin.is_file(), f"CLI binary not found: {cli_bin}"
    contract = json.loads(CONTRACT_PATH.read_text(encoding="utf-8"))
    if args.phase == "install-build":
        if args.release_dir is None or args.expected_runtime_sha256 is None:
            ap.error("install-build requires --release-dir and --expected-runtime-sha256")
        verify_prepared_release(args.release_dir, args.expected_runtime_sha256)
    elif args.release_dir is not None or args.expected_runtime_sha256 is not None:
        ap.error("release reuse arguments are only valid for --phase install-build")

    summary_out = new_summary_destination(args.summary_out)
    work, created_tmp = prepare_work_directory(args.work_dir)
    previous_network_guard = NETWORK_GUARD_BIN
    NETWORK_GUARD_BIN = install_local_network_guard(work)

    try:
        if args.phase == "all":
            test_repro1_and_url_routing(cli_bin, work)
            test_repro2_and_negative_matrix(cli_bin, work, contract)
            summary = test_productive_package_302_locks_and_build(
                cli_bin, work, args.overlay_config, args.sdk_source_dir, run_full_build=not args.skip_full_build,
                isolated_initializer_policy=args.initializer_policy)
        else:
            summary = test_runtime_installs_locks_and_build(
                cli_bin, work, args.overlay_config, not args.skip_full_build, args.initializer_policy,
                release_dir=args.release_dir, expected_runtime_sha256=args.expected_runtime_sha256)
        summary["phase"] = args.phase
        summary["packaging_and_negative_matrix_executed"] = args.phase == "all"
        summary["cli_bin"] = str(cli_bin)
        summary["cli_bin_sha256"] = sha256_file(cli_bin)
        summary["contract_sha256"] = sha256_file(CONTRACT_PATH)
        refusals = NETWORK_GUARD_BIN / "refusals.jsonl"
        assert not refusals.exists(), f"unexpected external network attempt: {refusals}"
        summary["curl_git_external_network_refusals"] = 0
        if summary_out:
            summary_out.parent.mkdir(parents=True, exist_ok=True)
            with summary_out.open("x", encoding="utf-8") as stream:
                stream.write(json.dumps(summary, indent=2) + "\n")
        assert sha256_file(pathlib.Path(summary["runtime_tarball"])) == summary["runtime_tarball_sha256"]
        print("ALL SETUP MANAGED-RUNTIME TESTS PASSED" if args.phase == "all"
              else "SETUP INSTALL/BUILD PHASE PASSED (PACKAGING/NEGATIVE MATRIX NOT REPLAYED)")
        return 0
    finally:
        NETWORK_GUARD_BIN = previous_network_guard
        if created_tmp and work.exists():
            shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
