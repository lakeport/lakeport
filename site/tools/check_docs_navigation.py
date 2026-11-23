#!/usr/bin/env python3
"""Check chapter discovery in saved, pre-hydration /docs HTML. No network/JS."""
import argparse
import hashlib
from html.parser import HTMLParser
import json
from pathlib import Path
import re
from urllib.parse import urljoin, urlsplit


class Links(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.stack = []
        self.anchors = []
        self.buttons = 0
        self.base_href = None

    def handle_starttag(self, tag, attrs):
        first_attrs = {}
        for key, value in attrs:
            first_attrs.setdefault(key, value)
        attrs = first_attrs
        if tag == "base" and self.base_href is None and "href" in attrs:
            self.base_href = attrs["href"]
        hidden = (any(item[1] for item in self.stack) or
                  tag in {"script", "style", "template"} or
                  "hidden" in attrs or "inert" in attrs or
                  attrs.get("aria-hidden", "").lower() == "true")
        anchor = None
        if tag == "a":
            anchor = {"href": attrs.get("href"), "hidden": hidden,
                      "label": attrs.get("aria-label", ""), "text": "",
                      "disabled": attrs.get("aria-disabled") == "true"}
            self.anchors.append(anchor)
        if tag == "button":
            self.buttons += 1
        if tag == "img" and not hidden:
            self.handle_data(attrs.get("alt", ""))
        if tag not in {"area", "base", "br", "col", "embed", "hr", "img",
                       "input", "link", "meta", "param", "source", "track", "wbr"}:
            self.stack.append((tag, hidden, anchor))

    def handle_endtag(self, tag):
        for i in range(len(self.stack) - 1, -1, -1):
            if self.stack[i][0] == tag:
                del self.stack[i:]
                break

    def handle_data(self, data):
        if any(item[1] for item in self.stack):
            return
        for _, _, anchor in self.stack:
            if anchor is not None:
                anchor["text"] += data


def chapter_paths(content_dir):
    files = sorted(Path(content_dir).glob("*.mdx"))
    if not files:
        raise ValueError("no MDX chapters found")
    paths = ["/docs/" + re.sub(r"^\d+-", "", p.stem) for p in files]
    if len(paths) != len(set(paths)):
        raise ValueError("duplicate chapter slug")
    return paths


def inspect_html(html, expected, page_url="https://lakeport.dev/docs"):
    base = urlsplit(page_url)
    if base.scheme not in {"http", "https"} or not base.netloc:
        raise ValueError("page URL must have an HTTP(S) origin")
    parser = Links()
    parser.feed(html)
    effective_base = urljoin(page_url, parser.base_href or "")
    found = set()
    for a in parser.anchors:
        if a["hidden"] or a["disabled"] or not a["href"]:
            continue
        if not (a["label"].strip() or a["text"].strip()):
            continue
        try:
            target = urlsplit(urljoin(effective_base, a["href"]))
        except ValueError:
            continue
        if (target.scheme, target.netloc) == (base.scheme, base.netloc):
            found.add(target.path)
    missing = sorted(set(expected) - found)
    return {"ok": not missing, "scope": "static docs-index chapter anchors only",
            "expectedChapters": len(expected), "anchors": len(parser.anchors),
            "buttons": parser.buttons, "missingChapterLinks": missing}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("html", type=Path, help="saved /docs index HTML, before JS")
    ap.add_argument("--content-dir", type=Path,
                    default=Path(__file__).resolve().parents[1] / "content/docs")
    ap.add_argument("--page-url", default="https://lakeport.dev/docs")
    args = ap.parse_args()
    raw = args.html.read_bytes()
    result = inspect_html(raw.decode("utf-8"), chapter_paths(args.content_dir), args.page_url)
    result["htmlSha256"] = hashlib.sha256(raw).hexdigest()
    print(json.dumps(result, indent=2))
    return 0 if result["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
