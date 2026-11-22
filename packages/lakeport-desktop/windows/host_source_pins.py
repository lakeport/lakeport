#!/usr/bin/env python3
"""Bind copied native host sources to their original paths, refusing copy races.

App Lean C and stylesheet bytes are deliberately outside the resident SDK.
The publisher checks these pins before *every* code or CSS publication.
"""
import hashlib
import json
import pathlib
import sys


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def source_pins(stage, repo, windows, plugins=None):
    roots = {
        "host": repo / "packages/lakeport-web/host",
        "lakeport-web/host": repo / "packages/lakeport-web/host",
        "lakeport-host/native": repo / "packages/lakeport-host/native",
        "lakeport-desktop/linux": repo / "packages/lakeport-desktop/linux",
        "lakeport-desktop/windows": windows,
        "runtime/crt-min": repo / "packages/lakeport-desktop/windows/runtime/crt-min",
    }
    if plugins:
        roots["plugins-win"] = plugins
    pins = {}
    for relative, original in roots.items():
        for snapshot in sorted((stage / relative).rglob("*")):
            if not snapshot.is_file() or snapshot.suffix not in {".c", ".h", ".cpp", ".inc"}:
                continue
            path = original / snapshot.relative_to(stage / relative)
            sha = digest(snapshot)
            if digest(path) != sha:
                raise ValueError(f"native SDK changed while staging: {path}")
            pins[str(path.resolve())] = sha
    snapshot = stage / "runtime/lp2_win_msvc_compat.c"
    path = repo / "packages/lakeport-desktop/windows/runtime/lp2_win_msvc_compat.c"
    if digest(snapshot) != digest(path):
        raise ValueError(f"native SDK changed while staging: {path}")
    pins[str(path.resolve())] = digest(snapshot)
    return dict(sorted(pins.items()))


if __name__ == "__main__":
    stage, repo, windows = map(pathlib.Path, sys.argv[1:4])
    plugins = pathlib.Path(sys.argv[4]) if len(sys.argv) > 4 and sys.argv[4] else None
    print(json.dumps(source_pins(stage, repo, windows, plugins), sort_keys=True))
