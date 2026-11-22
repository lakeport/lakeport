#!/usr/bin/env python3
"""Standalone documentation hygiene checker for Lakeport.

Checks:
  1. Markdown relative links (inline, image, and reference definitions) against
     actual filesystem paths with proper ?query, #fragment, percent-decoding,
     code-fence, inline-code, and repo-boundary handling.
  2. Duplicate numbered ID prefixes (e.g. `264-a.md` + `264-b.md`) in
     `docs/implementation/` without requiring historical files to be renamed.

Policy:
  - Never trusts vague prose words like "archived" or "historical" to skip checks.
  - Allows ONLY exact historical missing/out-of-repo links and exact historical
    duplicate-prefix filename sets declared in `scripts/docs-hygiene-baseline.json`.
  - Rejects any NEW missing link, any extra occurrence of a baselined missing
    link, any out-of-repo path, any NEW duplicate numbered prefix, and any new
    file added to an existing historical duplicate prefix.
  - Always keeps matched historical baseline entries visibly reported in output.

Intended CI invocation:
  python3 scripts/check-docs-hygiene.py
"""

from __future__ import annotations

import argparse
import json
import re
import sys
import urllib.parse
from collections import Counter, defaultdict
from dataclasses import dataclass
from pathlib import Path
from typing import Iterable

FENCE_RE = re.compile(r"^[ ]{0,3}(`{3,}|~{3,})(.*)$")
REF_DEF_RE = re.compile(r"^[ ]{0,3}\[([^\]]+)\]:[ \t]*(.+?)[ \t]*$")
SCHEME_RE = re.compile(r"^[a-zA-Z][a-zA-Z0-9+.-]*:")
DOC_NUM_RE = re.compile(r"^(\d+)-.+\.md$")
HEADING_RE = re.compile(r"^[ ]{0,3}#{1,6}[ \t]+(.*?)(?:[ \t]+#+)?[ \t]*$")
HTML_ANCHOR_RE = re.compile(r"""<(?:a|div|span|h[1-6])\b[^>]*\b(?:id|name)=["']([^"']+)["']""", re.I)
LINE_FRAG_RE = re.compile(r"^L\d+(?:-L\d+)?$")


@dataclass(frozen=True)
class LinkOccurrence:
    source_file: str  # repo-relative POSIX path
    line: int
    raw_target: str
    path_part: str
    query: str
    fragment: str
    reason: str  # "missing" | "out_of_repo" | "missing_fragment"


def strip_inline_code(line: str) -> str:
    """Replace inline markdown code spans (`...`, ``...``, etc.) with spaces."""
    out: list[str] = []
    i = 0
    n = len(line)
    while i < n:
        if line[i] == "\\":
            out.append(line[i : i + 2])
            i += 2
            continue
        if line[i] == "`":
            j = i
            while j < n and line[j] == "`":
                j += 1
            ticks = line[i:j]
            end = line.find(ticks, j)
            if end != -1:
                out.append(" " * (end + len(ticks) - i))
                i = end + len(ticks)
                continue
            out.append(ticks)
            i = j
            continue
        out.append(line[i])
        i += 1
    return "".join(out)


def extract_destination(raw: str) -> str:
    """Extract the URL/path destination from a markdown link target payload."""
    s = raw.strip()
    if not s:
        return ""
    if s.startswith("<"):
        close = s.find(">")
        if close != -1:
            return s[1:close].strip()
    # Otherwise destination runs until unescaped whitespace (before optional title).
    dest_chars: list[str] = []
    i = 0
    while i < len(s):
        ch = s[i]
        if ch == "\\" and i + 1 < len(s):
            dest_chars.append(s[i + 1])
            i += 2
            continue
        if ch.isspace():
            break
        dest_chars.append(ch)
        i += 1
    return "".join(dest_chars)


def extract_inline_targets(line: str) -> list[str]:
    """Extract inline markdown link/image targets from a code-stripped line."""
    targets: list[str] = []
    i = 0
    n = len(line)
    while i < n:
        if line[i] == "\\":
            i += 2
            continue
        if line[i] == "[":
            # Find matching closing bracket, allowing nested [...]
            depth = 1
            j = i + 1
            while j < n and depth > 0:
                if line[j] == "\\":
                    j += 2
                    continue
                if line[j] == "[":
                    depth += 1
                elif line[j] == "]":
                    depth -= 1
                j += 1
            if depth == 0 and j < n and line[j] == "(":
                # Parse destination inside (...), respecting <...>, quotes, and nested (...)
                k = j + 1
                pdepth = 1
                in_angle = False
                in_quote: str | None = None
                while k < n and pdepth > 0:
                    ch = line[k]
                    if ch == "\\":
                        k += 2
                        continue
                    if in_quote:
                        if ch == in_quote:
                            in_quote = None
                        k += 1
                        continue
                    if in_angle:
                        if ch == ">":
                            in_angle = False
                        k += 1
                        continue
                    if ch == "<" and k == j + 1:
                        in_angle = True
                    elif ch in ('"', "'"):
                        in_quote = ch
                    elif ch == "(":
                        pdepth += 1
                    elif ch == ")":
                        pdepth -= 1
                        if pdepth == 0:
                            break
                    k += 1
                if pdepth == 0:
                    raw = line[j + 1 : k]
                    dest = extract_destination(raw)
                    if dest:
                        targets.append(dest)
                    i = k + 1
                    continue
        i += 1
    return targets


def iter_markdown_links(md_path: Path) -> Iterable[tuple[int, str]]:
    """Yield (1-based line_number, destination) for all markdown links in md_path."""
    text = md_path.read_text(encoding="utf-8", errors="replace")
    fence_char: str | None = None
    fence_len = 0

    for lineno, line in enumerate(text.splitlines(), 1):
        fm = FENCE_RE.match(line)
        if fm:
            marker = fm.group(1)
            rest = fm.group(2).strip()
            if fence_char is None:
                fence_char = marker[0]
                fence_len = len(marker)
                continue
            if marker[0] == fence_char and len(marker) >= fence_len and not rest:
                fence_char = None
                fence_len = 0
                continue
        if fence_char is not None:
            continue

        rm = REF_DEF_RE.match(line)
        if rm:
            dest = extract_destination(rm.group(2))
            if dest:
                yield (lineno, dest)
            continue

        cleaned = strip_inline_code(line)
        for dest in extract_inline_targets(cleaned):
            yield (lineno, dest)


def github_slug(heading: str) -> str:
    s = re.sub(r"`([^`]*)`", r"\1", heading)
    s = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", s)
    s = s.strip().lower()
    kept = [ch for ch in s if ch.isalnum() or ch in (" ", "-", "_")]
    return "".join(kept).replace(" ", "-")


def collect_md_anchors(md_path: Path, cache: dict[Path, set[str]]) -> set[str]:
    if md_path in cache:
        return cache[md_path]
    anchors: set[str] = set()
    counts: dict[str, int] = {}
    fence_char: str | None = None
    fence_len = 0
    for line in md_path.read_text(encoding="utf-8", errors="replace").splitlines():
        fm = FENCE_RE.match(line)
        if fm:
            marker = fm.group(1)
            rest = fm.group(2).strip()
            if fence_char is None:
                fence_char = marker[0]
                fence_len = len(marker)
                continue
            if marker[0] == fence_char and len(marker) >= fence_len and not rest:
                fence_char = None
                fence_len = 0
                continue
        if fence_char is not None:
            continue
        hm = HEADING_RE.match(line)
        if hm:
            base = github_slug(hm.group(1))
            n = counts.get(base, 0)
            counts[base] = n + 1
            anchors.add(base if n == 0 else f"{base}-{n}")
        for am in HTML_ANCHOR_RE.finditer(line):
            anchors.add(am.group(1).strip().lower())
    cache[md_path] = anchors
    return anchors


def collect_markdown_files(repo_root: Path, roots: list[str]) -> list[Path]:
    files: set[Path] = set()
    for rel in roots:
        p = (repo_root / rel).resolve()
        if not p.exists():
            raise FileNotFoundError(f"Configured scan root does not exist: {rel} ({p})")
        if p.is_file():
            if p.suffix.lower() == ".md":
                files.add(p)
        else:
            for md in p.rglob("*.md"):
                if md.is_file():
                    files.add(md.resolve())
    return sorted(files)


def scan_links(
    repo_root: Path,
    md_files: list[Path],
    check_fragments: bool = False,
) -> tuple[int, list[LinkOccurrence]]:
    total_checked = 0
    problems: list[LinkOccurrence] = []
    anchor_cache: dict[Path, set[str]] = {}

    for md in md_files:
        src_rel = md.relative_to(repo_root).as_posix()
        for lineno, dest in iter_markdown_links(md):
            if not dest or dest.startswith("//") or SCHEME_RE.match(dest):
                continue

            parsed = urllib.parse.urlsplit(dest)
            raw_path = parsed.path
            decoded_path = urllib.parse.unquote(raw_path)
            query = parsed.query
            fragment = urllib.parse.unquote(parsed.fragment)

            if not decoded_path:
                # Pure same-file fragment or query link
                if check_fragments and fragment and not LINE_FRAG_RE.match(fragment):
                    total_checked += 1
                    anchors = collect_md_anchors(md, anchor_cache)
                    if fragment.lower() not in anchors:
                        problems.append(
                            LinkOccurrence(
                                source_file=src_rel,
                                line=lineno,
                                raw_target=dest,
                                path_part="",
                                query=query,
                                fragment=fragment,
                                reason="missing_fragment",
                            )
                        )
                continue

            total_checked += 1

            # Leading '/' or '..' escaping repo_root is always out-of-repo.
            if decoded_path.startswith("/"):
                problems.append(
                    LinkOccurrence(
                        source_file=src_rel,
                        line=lineno,
                        raw_target=dest,
                        path_part=decoded_path,
                        query=query,
                        fragment=fragment,
                        reason="out_of_repo",
                    )
                )
                continue

            resolved = (md.parent / decoded_path).resolve()
            if not resolved.is_relative_to(repo_root):
                problems.append(
                    LinkOccurrence(
                        source_file=src_rel,
                        line=lineno,
                        raw_target=dest,
                        path_part=decoded_path,
                        query=query,
                        fragment=fragment,
                        reason="out_of_repo",
                    )
                )
                continue

            if not resolved.exists():
                problems.append(
                    LinkOccurrence(
                        source_file=src_rel,
                        line=lineno,
                        raw_target=dest,
                        path_part=decoded_path,
                        query=query,
                        fragment=fragment,
                        reason="missing",
                    )
                )
                continue

            if (
                check_fragments
                and fragment
                and not LINE_FRAG_RE.match(fragment)
                and resolved.is_file()
                and resolved.suffix.lower() == ".md"
            ):
                anchors = collect_md_anchors(resolved, anchor_cache)
                if fragment.lower() not in anchors:
                    problems.append(
                        LinkOccurrence(
                            source_file=src_rel,
                            line=lineno,
                            raw_target=dest,
                            path_part=decoded_path,
                            query=query,
                            fragment=fragment,
                            reason="missing_fragment",
                        )
                    )

    return total_checked, problems


def scan_duplicate_prefixes(impl_dir: Path) -> dict[str, list[str]]:
    if not impl_dir.exists():
        return {}
    by_num: dict[int, list[str]] = defaultdict(list)
    for entry in sorted(impl_dir.iterdir()):
        if entry.is_file():
            m = DOC_NUM_RE.match(entry.name)
            if m:
                by_num[int(m.group(1))].append(entry.name)
    return {
        str(num): sorted(names)
        for num, names in sorted(by_num.items())
        if len(names) > 1
    }


def load_baseline(path: Path) -> dict:
    data = json.loads(path.read_text(encoding="utf-8"))
    if data.get("schema") != "lakeport.docs-hygiene-baseline/1":
        raise ValueError(f"Unsupported baseline schema in {path}: {data.get('schema')!r}")
    return data


def build_baseline_payload(
    problems: list[LinkOccurrence],
    duplicates: dict[str, list[str]],
    pinned_sha: str,
) -> dict:
    counts: Counter[tuple[str, str, str]] = Counter(
        (p.source_file, p.path_part, p.reason) for p in problems
    )
    missing_entries = [
        {"file": src, "target": target, "reason": reason, "count": cnt}
        for (src, target, reason), cnt in sorted(counts.items())
    ]
    return {
        "schema": "lakeport.docs-hygiene-baseline/1",
        "source_baseline_sha": pinned_sha,
        "note": (
            "Explicit exact historical missing-link and duplicate-prefix baseline. "
            "Do NOT use prose words like 'archived' to bypass checks; any new missing "
            "link, extra occurrence, out-of-repo path, or new duplicate numbered doc ID "
            "outside this exact inventory fails docs hygiene."
        ),
        "missing_links": missing_entries,
        "duplicate_prefixes": duplicates,
    }


def evaluate(
    repo_root: Path,
    roots: list[str],
    impl_dir_rel: str,
    baseline_data: dict | None,
    check_fragments: bool = False,
) -> dict:
    md_files = collect_markdown_files(repo_root, roots)
    total_links, problems = scan_links(repo_root, md_files, check_fragments=check_fragments)
    duplicates = scan_duplicate_prefixes((repo_root / impl_dir_rel).resolve())

    # Map explicit baseline missing links: (file, target, reason) -> allowed exact count
    allowed_links: dict[tuple[str, str, str], int] = {}
    if baseline_data:
        for item in baseline_data.get("missing_links", []):
            key = (item["file"], item["target"], item.get("reason", "missing"))
            allowed_links[key] = int(item["count"])

    seen_counts: Counter[tuple[str, str, str]] = Counter()
    known_baseline_links: list[dict] = []
    new_invalid_links: list[dict] = []

    for p in problems:
        key = (p.source_file, p.path_part, p.reason)
        seen_counts[key] += 1
        allowed = allowed_links.get(key, 0)
        entry = {
            "file": p.source_file,
            "line": p.line,
            "raw_target": p.raw_target,
            "target": p.path_part,
            "reason": p.reason,
        }
        if seen_counts[key] <= allowed:
            known_baseline_links.append(entry)
        else:
            if allowed > 0:
                entry["detail"] = f"exceeds exact baseline count ({allowed})"
            new_invalid_links.append(entry)

    stale_baseline_links: list[dict] = []
    for (src, target, reason), allowed in sorted(allowed_links.items()):
        actual = seen_counts.get((src, target, reason), 0)
        if actual < allowed:
            stale_baseline_links.append(
                {
                    "file": src,
                    "target": target,
                    "reason": reason,
                    "baseline_count": allowed,
                    "actual_count": actual,
                }
            )

    # Evaluate duplicate prefixes against explicit baseline
    allowed_dups: dict[str, set[str]] = {}
    if baseline_data:
        for num, names in baseline_data.get("duplicate_prefixes", {}).items():
            allowed_dups[str(num)] = set(names)

    known_baseline_dups: dict[str, list[str]] = {}
    new_duplicate_prefixes: list[dict] = []
    stale_baseline_dups: list[dict] = []

    for num, names in sorted(duplicates.items(), key=lambda kv: int(kv[0])):
        allowed_set = allowed_dups.get(num)
        if allowed_set is not None and set(names).issubset(allowed_set):
            known_baseline_dups[num] = names
        else:
            unexpected = sorted(set(names) - (allowed_set or set()))
            new_duplicate_prefixes.append(
                {
                    "prefix": num,
                    "files": names,
                    "unexpected_files": unexpected,
                    "baselined_files": sorted(allowed_set) if allowed_set else [],
                }
            )

    for num, allowed_set in sorted(allowed_dups.items(), key=lambda kv: int(kv[0])):
        actual_set = set(duplicates.get(num, []))
        if actual_set != allowed_set:
            missing_from_tree = sorted(allowed_set - actual_set)
            if missing_from_tree:
                stale_baseline_dups.append(
                    {
                        "prefix": num,
                        "baselined_files": sorted(allowed_set),
                        "actual_files": sorted(actual_set),
                    }
                )

    return {
        "ok": len(new_invalid_links) == 0 and len(new_duplicate_prefixes) == 0,
        "files_scanned": len(md_files),
        "relative_links_checked": total_links,
        "valid_links": total_links - len(problems),
        "new_invalid_links": new_invalid_links,
        "known_baseline_missing_links": known_baseline_links,
        "stale_baseline_links": stale_baseline_links,
        "new_duplicate_prefixes": new_duplicate_prefixes,
        "known_baseline_duplicate_prefixes": known_baseline_dups,
        "stale_baseline_duplicate_prefixes": stale_baseline_dups,
    }


def main(argv: list[str] | None = None) -> int:
    default_repo = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(
        description="Check Lakeport markdown relative links and docs/implementation numeric ID uniqueness."
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=default_repo,
        help="Repository root directory (default: parent of scripts/).",
    )
    parser.add_argument(
        "--roots",
        nargs="+",
        default=["docs", "README.md"],
        help="Repo-relative directories or markdown files to scan (default: docs README.md).",
    )
    parser.add_argument(
        "--impl-dir",
        default="docs/implementation",
        help="Repo-relative directory checked for duplicate numbered prefixes (default: docs/implementation).",
    )
    parser.add_argument(
        "--baseline",
        type=Path,
        default=None,
        help="Path to explicit historical baseline JSON (default: <repo-root>/scripts/docs-hygiene-baseline.json).",
    )
    parser.add_argument(
        "--no-baseline",
        action="store_true",
        help="Disable baseline allowance (treat all missing links and duplicate prefixes as failures).",
    )
    parser.add_argument(
        "--check-fragments",
        action="store_true",
        help="Also verify #fragment anchors exist in target markdown files.",
    )
    parser.add_argument(
        "--show-baseline",
        action="store_true",
        help="Print every matched historical baseline missing link and duplicate prefix.",
    )
    parser.add_argument(
        "--strict-baseline",
        action="store_true",
        help="Fail if baseline contains stale entries no longer present in the repo.",
    )
    parser.add_argument(
        "--write-baseline",
        type=Path,
        default=None,
        help="Write exact baseline JSON from current scan and exit 0.",
    )
    parser.add_argument(
        "--baseline-sha",
        default="850eee9506a25189d43d5612b544fc4492fbc21b",
        help="Source baseline SHA recorded when using --write-baseline.",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        dest="json_output",
        help="Emit machine-readable JSON summary.",
    )

    args = parser.parse_args(argv)
    repo_root = args.repo_root.resolve()

    if args.write_baseline is not None:
        md_files = collect_markdown_files(repo_root, args.roots)
        _, problems = scan_links(repo_root, md_files, check_fragments=args.check_fragments)
        duplicates = scan_duplicate_prefixes((repo_root / args.impl_dir).resolve())
        payload = build_baseline_payload(problems, duplicates, args.baseline_sha)
        args.write_baseline.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
        print(
            f"Wrote baseline to {args.write_baseline}: "
            f"{len(payload['missing_links'])} unique missing-link entries "
            f"({sum(x['count'] for x in payload['missing_links'])} occurrences), "
            f"{len(payload['duplicate_prefixes'])} duplicate-prefix groups."
        )
        return 0

    baseline_data: dict | None = None
    if not args.no_baseline:
        baseline_path = (
            args.baseline.resolve()
            if args.baseline is not None
            else (repo_root / "scripts" / "docs-hygiene-baseline.json")
        )
        if not baseline_path.exists():
            print(f"ERROR: Baseline file not found: {baseline_path}", file=sys.stderr)
            return 2
        baseline_data = load_baseline(baseline_path)

    report = evaluate(
        repo_root=repo_root,
        roots=args.roots,
        impl_dir_rel=args.impl_dir,
        baseline_data=baseline_data,
        check_fragments=args.check_fragments,
    )

    strict_stale_fail = args.strict_baseline and (
        len(report["stale_baseline_links"]) > 0
        or len(report["stale_baseline_duplicate_prefixes"]) > 0
    )
    ok = report["ok"] and not strict_stale_fail
    report["ok"] = ok

    if args.json_output:
        print(json.dumps(report, indent=2))
        return 0 if ok else 1

    print(
        f"docs-hygiene: scanned {report['files_scanned']} markdown files, "
        f"{report['relative_links_checked']} relative links "
        f"({report['valid_links']} valid)"
    )

    known_links = report["known_baseline_missing_links"]
    known_link_files = len({x["file"] for x in known_links})
    known_dups = report["known_baseline_duplicate_prefixes"]
    print(
        f"known historical archived baseline (visible, explicitly enumerated): "
        f"{len(known_links)} missing/external link occurrences across {known_link_files} files; "
        f"{len(known_dups)} historical duplicate doc prefixes "
        f"({', '.join(sorted(known_dups.keys(), key=int)) if known_dups else 'none'})"
    )

    if args.show_baseline:
        for item in known_links:
            print(
                f"  [baseline-link:{item['reason']}] {item['file']}:{item['line']} -> {item['raw_target']}"
            )
        for num, names in sorted(known_dups.items(), key=lambda kv: int(kv[0])):
            print(f"  [baseline-dup] {num}: {', '.join(names)}")

    if report["stale_baseline_links"] or report["stale_baseline_duplicate_prefixes"]:
        print(
            f"NOTE: {len(report['stale_baseline_links'])} stale baseline link entries, "
            f"{len(report['stale_baseline_duplicate_prefixes'])} stale baseline duplicate-prefix entries"
        )

    if report["new_invalid_links"]:
        print(f"FAIL: {len(report['new_invalid_links'])} NEW invalid/missing links:")
        for item in report["new_invalid_links"]:
            extra = f" ({item['detail']})" if "detail" in item else ""
            print(
                f"  - [{item['reason']}] {item['file']}:{item['line']} -> {item['raw_target']}{extra}"
            )

    if report["new_duplicate_prefixes"]:
        print(
            f"FAIL: {len(report['new_duplicate_prefixes'])} NEW duplicate numbered prefixes in {args.impl_dir}:"
        )
        for item in report["new_duplicate_prefixes"]:
            print(
                f"  - prefix {item['prefix']}: files={item['files']} "
                f"(unexpected={item['unexpected_files']})"
            )

    if strict_stale_fail:
        print("FAIL: --strict-baseline enabled and stale baseline entries exist.")

    if ok:
        print("PASS: zero new missing links and zero new duplicate numbered doc prefixes.")
        return 0
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
