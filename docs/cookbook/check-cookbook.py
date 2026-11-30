#!/usr/bin/env python3
"""Verify Lakeport cookbook pages, verbatim snippet sync, `lakeport check`, and `lpcss` CLI checks."""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

EXPECTED_SLUGS = [
    "http-json",
    "kv-storage",
    "timers",
    "outbox",
    "effect-limits",
    "json-codec",
    "elements",
    "events-and-units",
    "keyboard-focus",
    "virtual-lists",
    "test-ids-a11y",
    "lpcss",
    "lean-string",
    "proofs-opt-in",
    "tactic-recipes",
    "routing-startup",
]

CHECKED_BY_RE = re.compile(r"^Checked by:\s*`([^`]+)`\s*$")
FENCE_START_RE = re.compile(r"^```(\w+)\s*$")


def normalize(text: str) -> str:
    return "\n".join(line.rstrip() for line in text.strip().splitlines())


def verify_docs_and_snippets(repo_root: Path) -> int:
    cookbook_dir = repo_root / "docs" / "cookbook"
    total_blocks = 0
    errors: list[str] = []

    for slug in EXPECTED_SLUGS:
        md_path = cookbook_dir / f"{slug}.md"
        if not md_path.is_file():
            errors.append(f"missing cookbook page: {md_path}")
            continue
        lines = md_path.read_text(encoding="utf-8").splitlines()
        if not any(line.strip().lower() == "## see also" for line in lines):
            errors.append(f"{md_path}: missing '## See also' section")

        current_fixture: Path | None = None
        i = 0
        matched_for_page = 0
        while i < len(lines):
            m_chk = CHECKED_BY_RE.match(lines[i].strip())
            if m_chk:
                current_fixture = repo_root / m_chk.group(1)
                if not current_fixture.is_file():
                    errors.append(f"{md_path}:{i + 1}: fixture does not exist: {current_fixture}")
                    current_fixture = None
                i += 1
                continue

            m_fence = FENCE_START_RE.match(lines[i].strip())
            if m_fence:
                lang = m_fence.group(1)
                start_line = i + 1
                i += 1
                body_lines: list[str] = []
                while i < len(lines) and lines[i].strip() != "```":
                    body_lines.append(lines[i])
                    i += 1
                i += 1  # consume closing fence
                if lang in {"lean", "lp", "css"} and current_fixture is not None:
                    snippet = normalize("\n".join(body_lines))
                    fixture_text = normalize(current_fixture.read_text(encoding="utf-8"))
                    if snippet not in fixture_text:
                        errors.append(
                            f"{md_path}:{start_line}: {lang} snippet does not appear verbatim in "
                            f"{current_fixture.relative_to(repo_root)}"
                        )
                    else:
                        total_blocks += 1
                        matched_for_page += 1
                continue
            i += 1

        if matched_for_page == 0:
            errors.append(f"{md_path}: no checked code snippets verified")

    if errors:
        for e in errors:
            print(f"ERROR: {e}", file=sys.stderr)
        return 1
    print(f"OK: {len(EXPECTED_SLUGS)} cookbook pages and {total_blocks} verbatim checked snippets verified.")
    return 0


def find_lakeport_bin(repo_root: Path, explicit: str | None) -> str:
    if explicit:
        return explicit
    env_bin = os.environ.get("LAKEPORT_BIN")
    if env_bin:
        return env_bin
    dev_bin = repo_root / "packages" / "lakeport-cli" / "bin" / "lakeport"
    if dev_bin.is_file() and os.access(dev_bin, os.X_OK):
        return str(dev_bin)
    found = shutil.which("lakeport")
    if found:
        return found
    raise FileNotFoundError("lakeport binary not found; pass --lakeport-bin or set LAKEPORT_BIN / PATH")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--lakeport-bin", default=None, help="Path to lakeport CLI binary")
    ap.add_argument("--snippets-only", action="store_true", help="Only check markdown + snippet sync")
    args = ap.parse_args()

    repo_root = Path(__file__).resolve().parents[2]
    rc = verify_docs_and_snippets(repo_root)
    if rc != 0 or args.snippets_only:
        return rc

    lakeport_bin = find_lakeport_bin(repo_root, args.lakeport_bin)
    fixtures_dir = repo_root / "docs" / "cookbook" / "fixtures"
    print(f"Running: {lakeport_bin} check {fixtures_dir}")
    res = subprocess.run([lakeport_bin, "check", str(fixtures_dir)], check=False)
    if res.returncode != 0:
        return res.returncode

    tmp_base = os.environ.get("TMPDIR")
    if tmp_base and str(Path(tmp_base).resolve()).startswith("/dev/shm"):
        print("ERROR: TMPDIR must not be in /dev/shm", file=sys.stderr)
        return 2
    with tempfile.TemporaryDirectory(prefix="lakeport-cookbook-lpcss-", dir=tmp_base) as td:
        out_lpcss = Path(td) / "app.lpcss"
        out_json = Path(td) / "app.rules.json"
        css_in = fixtures_dir / "src" / "app.css"
        print(f"Running: {lakeport_bin} compile-lpcss {css_in} {out_lpcss} --json {out_json}")
        r1 = subprocess.run(
            [lakeport_bin, "compile-lpcss", str(css_in), str(out_lpcss), "--json", str(out_json)],
            check=False,
        )
        if r1.returncode != 0:
            return r1.returncode
        print(f"Running: {lakeport_bin} inspect-lpcss {out_lpcss}")
        r2 = subprocess.run([lakeport_bin, "inspect-lpcss", str(out_lpcss)], check=False)
        if r2.returncode != 0:
            return r2.returncode

    print("PASS: cookbook snippets, lakeport check, compile-lpcss, and inspect-lpcss succeeded.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
