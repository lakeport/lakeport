#!/usr/bin/env python3
"""Conservative repository input snapshots plus actual GCC user-header dependencies.

The snapshot includes all tracked and non-ignored untracked files in the declared
source trees, including files not used by a particular build. GCC -MMD records
the actual user dependencies separately. System headers/toolchains and generated
app sources retain their separate provenance; this is an unsigned local receipt.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import pathlib
import stat
import subprocess

ROOTS = (
    "packages/lakeport-desktop/linux",
    "packages/lakeport-desktop/tests/linux-compiled-conformance",
    "packages/lakeport-host/native",
    "packages/lakeport-web/host",
    "packages/lakeport-ios/Tests/Standalone/AppleHybridConformanceApp",
)
SCHEMA = "lakeport.linux-source-inventory/1"


def sha(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def regular(path: pathlib.Path) -> None:
    if not stat.S_ISREG(path.lstat().st_mode):
        raise ValueError(f"Expected regular input file, refusing symlink: {path}")
    if path.resolve() != path.absolute():
        raise ValueError(f"Symlinked input path: {path}")


def snapshot(repo: pathlib.Path) -> dict:
    repo = repo.resolve(strict=True)
    files = subprocess.check_output(
        ["git", "-C", str(repo), "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", *ROOTS],
        timeout=30,
    ).decode().split("\0")
    hashes = {}
    for rel in sorted(set(files) - {""}):
        path = repo / rel
        regular(path)
        hashes[rel] = sha(path)
    if not hashes or any(not any(p.startswith(root + "/") for p in hashes) for root in ROOTS):
        raise ValueError("Empty or missing declared source tree")
    return {"schema": SCHEMA, "roots": list(ROOTS), "files_sha256": hashes}


def dependencies(text: str) -> list[str]:
    """Decode one GCC -MMD rule, including Make escapes and $$ literal dollars."""
    text = text.replace("\\\r\n", "").replace("\\\n", "")
    tokens: list[str] = []
    token = ""
    separator = False
    i = 0
    while i < len(text):
        ch = text[i]
        if ch == "\\":
            i += 1
            if i == len(text):
                raise ValueError("Truncated dependency escape")
            token += text[i]
        elif ch == "$":
            i += 1
            if i == len(text) or text[i] != "$":
                raise ValueError("Unsupported Make expansion in dependency file")
            token += "$"
        elif ch == ":":
            if separator or not token:
                raise ValueError("Expected exactly one dependency rule")
            separator = True
            token = ""
        elif ch.isspace():
            if token:
                if not separator:
                    raise ValueError("Expected one dependency target")
                tokens.append(token)
                token = ""
        elif ch == "#":
            raise ValueError("Unescaped dependency comment")
        else:
            token += ch
        i += 1
    if token:
        tokens.append(token)
    if not separator or not tokens:
        raise ValueError("Empty dependency rule")
    return sorted(set(tokens))


def verify(repo: pathlib.Path, before: dict, build: pathlib.Path) -> dict:
    current = snapshot(repo)
    if before != current:
        raise ValueError("Repository input inventory changed during acceptance")
    depfiles = sorted(build.rglob("*.o.d"))
    objects = sorted(build.rglob("*.o"))
    if not depfiles or not objects:
        raise ValueError("Missing compiler dependencies or objects")
    for obj in objects:
        if not obj.with_name(obj.name + ".d").is_file():
            raise ValueError(f"Object lacks compiler dependency file: {obj}")
    records = {}
    dep_records = {}
    repo = repo.resolve(strict=True)
    for dep in depfiles:
        regular(dep)
        dep_records[str(dep)] = sha(dep)
        for name in dependencies(dep.read_text()):
            p = pathlib.Path(name)
            if not p.is_absolute():
                raise ValueError(f"Dependency must be absolute: {name}")
            p = pathlib.Path(os.path.abspath(p))
            regular(p)
            digest = sha(p)
            if p.is_relative_to(repo):
                rel = str(p.relative_to(repo))
                if current["files_sha256"].get(rel) != digest:
                    raise ValueError(f"Repository dependency outside captured inventory: {rel}")
            records[str(p)] = digest
    return {"schema": "lakeport.linux-compiler-dependencies/1", "source_inventory": current,
            "dependency_files_sha256": dep_records, "user_dependencies_sha256": records,
            "boundary": "GCC -MMD user dependencies; system headers excluded; external/generated inputs hashed after compilation"}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("capture", "verify"))
    parser.add_argument("--repo", type=pathlib.Path, required=True)
    parser.add_argument("--snapshot", type=pathlib.Path, required=True)
    parser.add_argument("--build", type=pathlib.Path)
    parser.add_argument("--out", type=pathlib.Path)
    args = parser.parse_args()
    if args.mode == "capture":
        if args.snapshot.exists():
            raise ValueError("Refusing to overwrite prior input snapshot")
        result = snapshot(args.repo)
        output = args.snapshot
    else:
        if args.build is None or args.out is None:
            parser.error("verify requires --build and --out")
        result = verify(args.repo, json.loads(args.snapshot.read_text()), args.build)
        output = args.out
    if output.resolve().is_relative_to(pathlib.Path("/dev/shm")):
        raise ValueError("Refusing shared-memory evidence path")
    with output.open("x") as stream:
        json.dump(result, stream, indent=2)
        stream.write("\n")


if __name__ == "__main__":
    main()
