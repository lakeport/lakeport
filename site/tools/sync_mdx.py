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
    # The repository is private: publish the Markdown sources as static files under site/public so
    # llms.txt links resolve on lakeport.dev (served verbatim from public/, no new SSG routes).
    repo_root = ROOT.parent
    default_desc = (
        "A Lean 4 framework in development with standard CSS, native text controls, "
        "optional Tailwind plugin support, 120Hz native motion, and compiler-checked state proofs "
        "across Web, iOS, Android, macOS, Windows, and Linux."
    )
    cookbook_entries = [
        ("http-json", "HTTP and JSON requests", "Outbound HTTP GET/POST/httpRequest via LakeportEffects and JSON decoding via LakeportJson."),
        ("kv-storage", "Key-value storage", "Persistent KV read/write/delete with explicit EffectError handling."),
        ("timers", "Timers, debounce, and backoff", "Delayed wakeups via EffectReq.sleepMs, reqId-based debouncing, and capped exponential backoff."),
        ("outbox", "Durable idempotent outbox", "Track sending/delivered/unknownOutcome writes and retry safely with the same clientMsgId."),
        ("effect-limits", "Effect payload limits and wire codec", "Verified LPDT 1 MiB effectLimits, StyledApp.profile batch caps, and command/named-message codecs."),
        ("json-codec", "JSON parsing and codecs", "Pure-Init RFC 8259 Json, lossless JsonNumber, ToJson/FromJson, and field helpers."),
        ("elements", "Elements, attributes, and .lp views", "Typed .lp JSX tags, forms, links, dialogs, SVG, KeyedView, and LakeportStyle/LakeportPrimitives builders."),
        ("events-and-units", "Events and coordinate units", "Dependent ViewApi.ElementEvent payloads and signed milli-pixel (1 px = 1000) coordinate/scroll units."),
        ("keyboard-focus", "Keyboard input and focus management", "ViewApi.KeyData, Modifiers, FocusCommand, FocusState, RovingTabIndex, and FocusScope."),
        ("virtual-lists", "Virtualized lists", "Windowed rendering via LakeportStyle.VirtualWindow.virtualSlice and LakeportVirtual.VirtualListState."),
        ("routing-startup", "Routing and startup effects", "LakeportRouter.UrlCodec, RouterState, decodeRouterNamed?, and current web startup navigate status."),
        ("command-limits", "Command batch limits", "Configuring Lakeport.Web.Session2.Profile and BatchBounds for multi-command steps."),
        ("test-ids-a11y", "Test IDs and accessibility attributes", "data-testid hooks and typed WAI-ARIA 1.2 attributes (role, tabIndex, aria-*) across targets."),
        ("lpcss", "Stylesheets and .lpcss compilation", "Compiling and inspecting binary .lpcss stylesheets with lakeport compile-lpcss and inspect-lpcss."),
        ("lean-string", "Lean 4.35 String cheat sheet", "Verified Lean 4.35 String, String.Slice, Char, Nat/Int parsing APIs and removed/deprecated names."),
        ("proofs-opt-in", "Opt-in proofs", "App code compiles and ships without proofs; how to opt in later and why laws erase to 0 bytes."),
        ("tactic-recipes", "Tactic recipes and proof troubleshooting", "Compiled state-machine law proofs and fixes for split, rewrite, simp, omega, heartbeats, and termination."),
        ("lp-elaboration-errors", ".lp elaboration errors", "Fixing dotted-identifier, type-mismatch, and attribute diagnostics in .lp views."),
    ]
    api_packages = [
        ("LakeportEffects", "Typed host effects (HTTP, KV, timers, WebSockets, plugins), wire codecs, and Outbox."),
        ("LakeportJson", "RFC 8259 JSON AST, lossless JsonNumber, parser, serializer, and ToJson/FromJson codecs."),
        ("LakeportStyle", "StyledApp, StyledView, Attrs, typed elements, ReactiveStyledApp, and VirtualWindow."),
        ("LakeportRouter", "UrlCodec, LawfulUrlCodec, RouterState, Protocol named messages, and RouterShell UI."),
        ("LakeportVirtual", "Fenwick-backed variable-height VirtualListState, VirtualGrid, sticky headers, and scroll anchoring."),
        ("LakeportPrimitives", "Headless accessible primitives: Slot, PortalStack, DismissableLayer, FocusScope, RovingFocus."),
        ("LakeportCore", "Core ViewApi element, event, accessibility, presentation, and layout types."),
        ("LakeportWeb", "Entry2 root, Session2.Profile, Wire2 framing, and runtime session protocol."),
    ]
    llms_lines = [
        "# Lakeport",
        "",
        "> Apps your agents can prove. A Lean 4 framework in development for Web, iOS, Android, macOS, Windows, and Linux with standard CSS, optional Tailwind CSS, real native OS controls, 120Hz motion, and compiler-checked proofs.",
        "",
        "## Offline Docs CLI",
        "",
        "- Run `lakeport docs <slug>` to print any cookbook topic offline (bundled with the CLI).",
        "- Run `lakeport docs api <Name>` to inspect generated API reference declarations offline.",
        "",
        "## Site Pages",
        "",
        f"- [Overview]({site_origin}/): {default_desc}",
        f"- [Why Lean]({site_origin}/why-lean): Why coding agents write Lean proofs while builders review the rules.",
        f"- [Packages]({site_origin}/ecosystem): Accessible primitives, Tailwind CSS integration, copy-owned Tailwind UI templates, virtualized lists, 120Hz motion, host-dependent device plugins, and editor extensions.",
        f"- [Examples]({site_origin}/showcase): CSS conformance gallery, Tailwind component showcase, 120Hz virtualized lists, Lakeport Chat, and lakeport.dev.",
        f"- [Documentation Index]({site_origin}/docs): Complete four-part developer and contributor manual.",
        "",
        "## Documentation Chapters",
        "",
        *[f"- [{e['title']}]({site_origin}/docs/{e['slug']}): {e['summary']}" for e in entries],
        "",
        "## Cookbook",
        "",
        "Each cookbook page is also available offline via `lakeport docs <slug>`.",
        "",
        *[f"- [{title}]({site_origin}/cookbook/{slug}.md) (`lakeport docs {slug}`): {desc}" for slug, title, desc in cookbook_entries
          if (repo_root / "docs" / "cookbook" / f"{slug}.md").is_file()],
        "",
        "## API Reference",
        "",
        "Generated package API references are also indexed offline via `lakeport docs api <Name>`.",
        "",
        *[f"- [{pkg}]({site_origin}/api/{pkg}.md) (`lakeport docs api {pkg}`): {desc}" for pkg, desc in api_packages
          if (repo_root / "docs" / "api" / f"{pkg}.md").is_file()],
        "",
    ]
    published = 0
    for sub in ("cookbook", "api"):
        src_dir = repo_root / "docs" / sub
        dst_dir = ROOT / "public" / sub
        dst_dir.mkdir(parents=True, exist_ok=True)
        wanted = {f.name for f in src_dir.glob("*.md")} if src_dir.is_dir() else set()
        for stale in dst_dir.glob("*.md"):
            if stale.name not in wanted:
                stale.unlink()
        for name in sorted(wanted):
            data = (src_dir / name).read_bytes()
            dst = dst_dir / name
            if not dst.exists() or dst.read_bytes() != data:
                dst.write_bytes(data)
            published += 1
    llms_path = ROOT / "public" / "llms.txt"
    llms_path.parent.mkdir(parents=True, exist_ok=True)
    llms_path.write_text("\n".join(llms_lines), encoding="utf-8")
    print(f"Synced {len(entries)} MDX files -> {OUT_FILE} & {llms_path}; published {published} cookbook/api pages to public/")


if __name__ == "__main__":
    main()

