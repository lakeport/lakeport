#!/usr/bin/env python3
"""Sync `content/docs/*.mdx` files into `src/docs/CatalogGen.lean` for pure-Lean Wasm compilation."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent.parent
DOCS_DIR = ROOT / "content" / "docs"
OUT_FILE = ROOT / "src" / "docs" / "CatalogGen.lean"


def lean_escape(s: str) -> str:
    out = ['"']
    for ch in s:
        if ch == "\\":
            out.append("\\\\")
        elif ch == '"':
            out.append('\\"')
        elif ch == "\n":
            out.append("\\n")
        elif ch == "\t":
            out.append("\\t")
        elif ord(ch) < 0x20:
            out.append(f"\\x{ord(ch):02x}")
        else:
            out.append(ch)
    out.append('"')
    return "".join(out)


def to_camel(slug: str) -> str:
    parts = slug.split("-")
    return parts[0] + "".join(p.capitalize() for p in parts[1:])


def parse_frontmatter(raw: str) -> dict[str, str]:
    lines = raw.splitlines()
    if not lines or lines[0].strip() != "---":
        return {}
    meta: dict[str, str] = {}
    for line in lines[1:]:
        if line.strip() == "---":
            break
        if ":" in line:
            k, v = line.split(":", 1)
            meta[k.strip()] = v.strip().strip('"')
    return meta


def main() -> None:
    files = sorted(DOCS_DIR.glob("*.mdx"))
    entries = []
    for f in files:
        stem = re.sub(r"^\d+-", "", f.stem)
        ctor = to_camel(stem)
        raw = f.read_text(encoding="utf-8")
        meta = parse_frontmatter(raw)
        entries.append({
            "slug": stem,
            "ctor": ctor,
            "title": meta.get("title", stem),
            "summary": meta.get("summary", ""),
            "section": meta.get("section", "Guide"),
            "order": int(meta.get("order", "0")),
            "minutes": int(meta.get("readingMinutes", "5")),
            "updated": meta.get("updated", ""),
            "raw": raw,
        })

    lines = [
        "/-!",
        "# Generated MDX Documentation Catalog (`src/docs/CatalogGen.lean`)",
        "",
        "Generated from `content/docs/*.mdx` by `tools/sync_mdx.py` so every `.mdx` page",
        "is parsed, highlighted, and rendered in pure Lean Wasm (and pre-rendered via SSG).",
        "-/",
        "namespace Site.Docs",
        "",
        "inductive DocSlug where",
    ]
    for e in entries:
        lines.append(f"  | {e['ctor']}")
    lines += [
        "  deriving DecidableEq, Repr, Inhabited",
        "",
        "namespace DocSlug",
        "",
        "def all : List DocSlug := [",
        "  " + ", ".join(f".{e['ctor']}" for e in entries),
        "]",
        "",
        "def slug : DocSlug -> String",
    ]
    for e in entries:
        lines.append(f"  | .{e['ctor']} => {lean_escape(e['slug'])}")
    lines += ["", "def parse? : String -> Option DocSlug"]
    for e in entries:
        lines.append(f"  | {lean_escape(e['slug'])} => some .{e['ctor']}")
    lines.append("  | _ => none")
    lines += ["", "def title : DocSlug -> String"]
    for e in entries:
        lines.append(f"  | .{e['ctor']} => {lean_escape(e['title'])}")
    lines += ["", "def summary : DocSlug -> String"]
    for e in entries:
        lines.append(f"  | .{e['ctor']} => {lean_escape(e['summary'])}")
    lines += ["", "def sectionName : DocSlug -> String"]
    for e in entries:
        lines.append(f"  | .{e['ctor']} => {lean_escape(e['section'])}")
    lines += ["", "def rawMdx : DocSlug -> String"]
    for e in entries:
        lines.append(f"  | .{e['ctor']} => {lean_escape(e['raw'])}")
    lines += [
        "",
        "end DocSlug",
        "end Site.Docs",
        "",
    ]
    OUT_FILE.parent.mkdir(parents=True, exist_ok=True)
    OUT_FILE.write_text("\n".join(lines), encoding="utf-8")

    site_origin = "https://lakeport.dev"
    default_desc = (
        "An open-source Lean 4 app framework with full 3-browser Baseline W3C CSS, real native OS controls, "
        "optional Tailwind plugin support, 120Hz native motion, and compiler-checked state proofs "
        "across Web, iOS, Android, macOS, Windows, and Linux."
    )
    llms_lines = [
        "# Lakeport",
        "",
        "> Apps your agents can prove. An open-source Lean 4 framework for Web, iOS, Android, macOS, Windows, and Linux with full 3-browser Baseline W3C CSS, optional Tailwind CSS via @lakeport/plugin-tailwind, real native OS controls, 120Hz motion, and compiler-checked proofs.",
        "",
        "## Site Pages",
        "",
        f"- [Overview]({site_origin}/): {default_desc}",
        f"- [Why Lean]({site_origin}/why-lean): Why coding agents write Lean proofs while builders review the rules.",
        f"- [Packages]({site_origin}/ecosystem): Accessible primitives, optional @lakeport/plugin-tailwind, copy-owned Tailwind UI templates, virtualized lists, 120Hz motion, 6-target device plugins, and editor extensions.",
        f"- [Examples]({site_origin}/showcase): CSS conformance gallery, Tailwind component showcase, 120Hz virtualized lists, Lakeport Chat, and lakeport.dev.",
        f"- [Documentation Index]({site_origin}/docs): Complete four-part developer and contributor manual.",
        "",
        "## Documentation Chapters",
        "",
        *[f"- [{e['title']}]({site_origin}/docs/{e['slug']}): {e['summary']}" for e in entries],
        "",
    ]
    llms_path = ROOT / "public" / "llms.txt"
    llms_path.parent.mkdir(parents=True, exist_ok=True)
    llms_path.write_text("\n".join(llms_lines), encoding="utf-8")
    print(f"Synced {len(entries)} MDX files -> {OUT_FILE} & {llms_path}")


if __name__ == "__main__":
    main()

