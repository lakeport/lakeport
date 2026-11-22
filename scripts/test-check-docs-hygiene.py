#!/usr/bin/env python3
"""Fixture tests for scripts/check-docs-hygiene.py.

Proves:
  1. Valid relative links pass (including ?query, #fragment, %20, <spaces>,
     nested parens, reference links, and ignored code fences/inline spans).
  2. New invalid links fail — including with ?query#fragment and even when
     surrounding prose says "archived" / "historical external path".
  3. Out-of-repo path traversal and leading-slash host paths fail.
  4. Exact historical missing-link baseline passes while remaining visible in
     output, and exceeding exact baseline count fails.
  5. New duplicate numbered prefixes (including leading-zero collisions) and
     new files added to historical duplicate prefixes fail, while exact
     historical duplicate prefixes stay visible and pass.
  6. The live Lakeport repository passes with scripts/docs-hygiene-baseline.json.

All temporary fixtures are disk-backed (never /dev/shm) and cleaned up on exit.
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
CHECKER = REPO_ROOT / "scripts" / "check-docs-hygiene.py"
LIVE_BASELINE = REPO_ROOT / "scripts" / "docs-hygiene-baseline.json"


def disk_tmp_parent() -> Path:
    preferred = Path.home() / ".cache" / "lakeport" / "tasks" / "docs-hygiene-tests"
    try:
        preferred.mkdir(parents=True, exist_ok=True)
        return preferred
    except OSError:
        env_tmp = Path(os.environ.get("TMPDIR", "/tmp")).resolve()
        if env_tmp == Path("/dev/shm") or Path("/dev/shm") in env_tmp.parents:
            raise RuntimeError("Refusing to create temporary fixtures in /dev/shm")
        env_tmp.mkdir(parents=True, exist_ok=True)
        return env_tmp


def run_checker(args: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, str(CHECKER), *args],
        capture_output=True,
        text=True,
        check=False,
    )


def write_file(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")


def write_baseline(path: Path, missing_links: list[dict], duplicate_prefixes: dict[str, list[str]]) -> None:
    payload = {
        "schema": "lakeport.docs-hygiene-baseline/1",
        "source_baseline_sha": "fixture",
        "missing_links": missing_links,
        "duplicate_prefixes": duplicate_prefixes,
    }
    write_file(path, json.dumps(payload, indent=2) + "\n")


def test_valid_relative_links_and_query_fragment_handling(tmp_root: Path) -> None:
    fx = tmp_root / "fx_valid"
    write_file(fx / "README.md", "# Root\n\nSee [Guide](docs/guide.md?mode=full#intro-section).\n")
    write_file(
        fx / "docs" / "guide.md",
        "# Guide\n\n## Intro Section\n\n"
        "- [Same-dir](./sub/note%20one.md?v=2#details)\n"
        "- [Angle](<sub/note one.md#details> \"with title\")\n"
        "- [Parens](sub/item(1).md?raw=1)\n"
        "- [Dir](sub/)\n"
        "- [Parent](../README.md#root)\n"
        "- [Local anchor](#intro-section)\n"
        "- [External](https://example.com/missing?x=1#y)\n"
        "- [Ref link][r1]\n"
        "- Inline code ignored: `[bad](does-not-exist.md)` and ``[bad2](nope.md)``\n\n"
        "```markdown\n[fenced-bad](also-does-not-exist.md)\n```\n\n"
        "[r1]: sub/item(1).md#frag-ignored-when-no-heading \"ref title\"\n",
    )
    write_file(fx / "docs" / "sub" / "note one.md", "# Note\n\n## Details\n\nOK.\n")
    write_file(fx / "docs" / "sub" / "item(1).md", "# Item\n\n<a id=\"frag-ignored-when-no-heading\"></a>\n")
    write_file(fx / "docs" / "implementation" / "01-alpha.md", "# Alpha\n")
    write_file(fx / "docs" / "implementation" / "02-beta.md", "# Beta\n")

    res = run_checker(
        ["--repo-root", str(fx), "--no-baseline", "--check-fragments", "--json"]
    )
    assert res.returncode == 0, f"Expected valid fixture to pass:\n{res.stdout}\n{res.stderr}"
    data = json.loads(res.stdout)
    assert data["ok"] is True
    assert data["new_invalid_links"] == []
    assert data["new_duplicate_prefixes"] == []
    assert data["valid_links"] >= 8, f"Expected >= 8 valid links, got {data['valid_links']}"


def test_new_invalid_link_rejected_even_with_archived_prose_and_query_fragment(tmp_root: Path) -> None:
    fx = tmp_root / "fx_bad_link"
    write_file(fx / "README.md", "# Root\n")
    write_file(
        fx / "docs" / "implementation" / "10-note.md",
        "# Archived Historical Evidence\n\n"
        "> Archived external historical paths below (must NOT skip link checks!):\n\n"
        "See [missing receipt](../../evidence/new-missing.json?foo=1#bar) and "
        "[missing doc](./nonexistent-doc.md#sec).\n",
    )
    bl = fx / "scripts" / "docs-hygiene-baseline.json"
    write_baseline(bl, missing_links=[], duplicate_prefixes={})

    res = run_checker(["--repo-root", str(fx), "--baseline", str(bl), "--json"])
    assert res.returncode == 1, f"Expected invalid links in 'archived' prose to fail:\n{res.stdout}"
    data = json.loads(res.stdout)
    assert data["ok"] is False
    targets = {item["target"] for item in data["new_invalid_links"]}
    assert "../../evidence/new-missing.json" in targets
    assert "./nonexistent-doc.md" in targets


def test_missing_fragment_rejected_with_check_fragments(tmp_root: Path) -> None:
    fx = tmp_root / "fx_bad_frag"
    write_file(fx / "README.md", "# Root\n")
    write_file(fx / "docs" / "a.md", "# A\n\n[Bad frag](b.md?x=1#does-not-exist)\n")
    write_file(fx / "docs" / "b.md", "# B\n\n## Real Heading\n")

    res = run_checker(["--repo-root", str(fx), "--no-baseline", "--check-fragments", "--json"])
    assert res.returncode == 1, f"Expected missing fragment to fail:\n{res.stdout}"
    data = json.loads(res.stdout)
    assert any(x["reason"] == "missing_fragment" for x in data["new_invalid_links"])


def test_out_of_repo_paths_rejected(tmp_root: Path) -> None:
    fx = tmp_root / "fx_out_of_repo"
    write_file(fx / "README.md", "# Root\n")
    write_file(
        fx / "docs" / "a.md",
        "# Escape test\n\n"
        "- [Abs](/etc/hosts)\n"
        "- [Traversal](../../../../../../../../etc/hosts)\n",
    )

    res = run_checker(["--repo-root", str(fx), "--no-baseline", "--json"])
    assert res.returncode == 1, f"Expected out-of-repo links to fail:\n{res.stdout}"
    data = json.loads(res.stdout)
    assert len(data["new_invalid_links"]) == 2
    assert all(x["reason"] == "out_of_repo" for x in data["new_invalid_links"])


def test_explicit_baseline_visible_and_extra_occurrence_rejected(tmp_root: Path) -> None:
    fx = tmp_root / "fx_baseline"
    write_file(fx / "README.md", "# Root\n")
    write_file(
        fx / "docs" / "implementation" / "README.md",
        "# Index\n\nSee [old archive](../../experiments/old/receipt.json).\n",
    )
    write_file(fx / "docs" / "implementation" / "214-old-a.md", "# A\n")
    write_file(fx / "docs" / "implementation" / "214-old-b.md", "# B\n")
    bl = fx / "scripts" / "docs-hygiene-baseline.json"
    write_baseline(
        bl,
        missing_links=[
            {
                "file": "docs/implementation/README.md",
                "target": "../../experiments/old/receipt.json",
                "reason": "missing",
                "count": 1,
            }
        ],
        duplicate_prefixes={"214": ["214-old-a.md", "214-old-b.md"]},
    )

    # Human output must pass AND keep known archived baseline visibly reported
    res_ok = run_checker(["--repo-root", str(fx), "--baseline", str(bl), "--show-baseline"])
    assert res_ok.returncode == 0, f"Expected exact baseline to pass:\n{res_ok.stdout}\n{res_ok.stderr}"
    assert "known historical archived baseline" in res_ok.stdout
    assert "../../experiments/old/receipt.json" in res_ok.stdout
    assert "214-old-a.md" in res_ok.stdout

    # JSON output must also expose known baseline visibly
    res_json = run_checker(["--repo-root", str(fx), "--baseline", str(bl), "--json"])
    assert res_json.returncode == 0
    data = json.loads(res_json.stdout)
    assert len(data["known_baseline_missing_links"]) == 1
    assert "214" in data["known_baseline_duplicate_prefixes"]

    # Adding a SECOND occurrence of the same baselined link must FAIL
    write_file(
        fx / "docs" / "implementation" / "README.md",
        "# Index\n\nSee [old1](../../experiments/old/receipt.json) and "
        "[old2](../../experiments/old/receipt.json).\n",
    )
    res_extra = run_checker(["--repo-root", str(fx), "--baseline", str(bl), "--json"])
    assert res_extra.returncode == 1, f"Expected extra occurrence beyond baseline count to fail:\n{res_extra.stdout}"
    data_extra = json.loads(res_extra.stdout)
    assert len(data_extra["known_baseline_missing_links"]) == 1
    assert len(data_extra["new_invalid_links"]) == 1
    assert "exceeds exact baseline count" in data_extra["new_invalid_links"][0]["detail"]


def test_duplicate_numbered_prefixes_rejected(tmp_root: Path) -> None:
    fx = tmp_root / "fx_dup"
    write_file(fx / "README.md", "# Root\n")
    write_file(fx / "docs" / "implementation" / "259-a.md", "# A\n")
    write_file(fx / "docs" / "implementation" / "259-b.md", "# B\n")
    write_file(fx / "docs" / "implementation" / "259-new-sneak.md", "# Sneak\n")
    write_file(fx / "docs" / "implementation" / "264-first.md", "# First\n")
    write_file(fx / "docs" / "implementation" / "264-second.md", "# Second\n")
    write_file(fx / "docs" / "implementation" / "0265-padded.md", "# Padded\n")
    write_file(fx / "docs" / "implementation" / "265-unpadded.md", "# Unpadded\n")
    bl = fx / "scripts" / "docs-hygiene-baseline.json"
    write_baseline(
        bl,
        missing_links=[],
        duplicate_prefixes={"259": ["259-a.md", "259-b.md"]},
    )

    res = run_checker(["--repo-root", str(fx), "--baseline", str(bl), "--json"])
    assert res.returncode == 1, f"Expected duplicate prefixes to fail:\n{res.stdout}"
    data = json.loads(res.stdout)
    bad_prefixes = {item["prefix"]: item for item in data["new_duplicate_prefixes"]}
    assert "259" in bad_prefixes
    assert bad_prefixes["259"]["unexpected_files"] == ["259-new-sneak.md"]
    assert "264" in bad_prefixes
    assert "265" in bad_prefixes


def test_live_repository_passes_and_keeps_baseline_visible() -> None:
    res = run_checker(
        [
            "--repo-root",
            str(REPO_ROOT),
            "--baseline",
            str(LIVE_BASELINE),
            "--strict-baseline",
            "--check-fragments",
            "--json",
        ]
    )
    assert res.returncode == 0, f"Live repo hygiene check failed:\n{res.stdout}\n{res.stderr}"
    data = json.loads(res.stdout)
    assert data["ok"] is True
    assert data["new_invalid_links"] == []
    assert data["new_duplicate_prefixes"] == []
    assert len(data["known_baseline_missing_links"]) > 0
    assert sorted(data["known_baseline_duplicate_prefixes"].keys(), key=int) == [
        "214",
        "215",
        "216",
        "217",
        "250",
        "259",
        "262",
    ]


def main() -> int:
    tests = [
        test_valid_relative_links_and_query_fragment_handling,
        test_new_invalid_link_rejected_even_with_archived_prose_and_query_fragment,
        test_missing_fragment_rejected_with_check_fragments,
        test_out_of_repo_paths_rejected,
        test_explicit_baseline_visible_and_extra_occurrence_rejected,
        test_duplicate_numbered_prefixes_rejected,
    ]
    parent = disk_tmp_parent()
    with tempfile.TemporaryDirectory(prefix="fixture-", dir=parent) as td:
        tmp_root = Path(td)
        for fn in tests:
            fn(tmp_root)
            print(f"PASS {fn.__name__}")
    test_live_repository_passes_and_keeps_baseline_visible()
    print("PASS test_live_repository_passes_and_keeps_baseline_visible")
    print(f"ALL {len(tests) + 1} DOCS-HYGIENE TESTS PASSED.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
