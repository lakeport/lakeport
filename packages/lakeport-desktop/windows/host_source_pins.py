#!/usr/bin/env python3
"""Bind copied native host sources to their original paths, refusing copy races.

App Lean C and stylesheet bytes are deliberately outside the resident SDK.
The publisher checks these pins before *every* code or CSS publication.
"""
import hashlib
import json
import pathlib
import sys

WINDOWS_FILES = (
    "lakeport_windows_host.cpp", "dev_hmr.inc", "dev_watch.inc", "lakeport_plugin_win.h",
    "render_d2d.cpp", "render_d2d.h", "svg_d2d.cpp", "svg_d2d.h", "effects_win.c", "effects_win.h",
    "native_http_buffered_win.h", "layout_win.h", "strings.h", "text_dwrite.cpp", "text_dwrite.h",
)
WINDOWS_HOST_FILES = (
    "host_state.h", "host_cli_headless.inc", "host_native_inputs.inc", "host_uia.inc",
    "host_events.inc", "host_frame_pipeline.inc",
)
LINUX_C_FILES = ("lp2_wire_native.c", "lpcss_native.c", "lp_native_pure.c", "layout_native.c")


def required_source_paths(repo, windows=None):
    """Resident source coverage required by build_windows_app.sh's staging recipe.

    Both producer and refusal consumer use this coverage contract. It is a
    conservative staging inventory, not actual compiler-generated dependencies.
    """
    windows = windows or repo / "packages/lakeport-desktop/windows"
    linux = repo / "packages/lakeport-desktop/linux"
    native = repo / "packages/lakeport-host/native"
    files = {windows / name for name in WINDOWS_FILES}
    files.update(windows / "host" / name for name in WINDOWS_HOST_FILES)
    files.update(linux / name for name in LINUX_C_FILES)
    files.update(repo / "packages/lakeport-web/host" / name for name in ("lakeport.h", "lakeport_runtime.c"))
    files.add(repo / "packages/lakeport-desktop/windows/runtime/lp2_win_msvc_compat.c")
    for parent, pattern in [(linux, "*.h"), (native, "*.h"), (native, "*.c"),
                            (native / "dev", "*.h"), (native / "dev", "*.c")]:
        group = {p for p in parent.glob(pattern) if p.is_file()}
        if not group:
            raise ValueError(f"missing resident source group: {parent}/{pattern}")
        files.update(group)
    crt = repo / "packages/lakeport-desktop/windows/runtime/crt-min"
    group = {p for p in crt.rglob("*") if p.is_file() and p.suffix in {".c", ".h", ".cpp", ".inc"}}
    if not group:
        raise ValueError(f"missing resident CRT source group: {crt}")
    files.update(group)
    return files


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
    required = {str(p.resolve()) for p in required_source_paths(repo, windows)}
    missing = required - pins.keys()
    if missing:
        raise ValueError("required resident source pins missing: " + ", ".join(sorted(missing)))
    return dict(sorted(pins.items()))


if __name__ == "__main__":
    stage, repo, windows = map(pathlib.Path, sys.argv[1:4])
    plugins = pathlib.Path(sys.argv[4]) if len(sys.argv) > 4 and sys.argv[4] else None
    print(json.dumps(source_pins(stage, repo, windows, plugins), sort_keys=True))
