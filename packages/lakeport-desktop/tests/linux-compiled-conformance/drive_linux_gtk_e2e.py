#!/usr/bin/env python3
"""
External X11 + AT-SPI2 + Clipboard + Screenshot E2E Driver for the Real
Standalone Compiled-Lean Linux GTK4 Conformance App.

Runs strictly against an isolated Xvfb display and private D-Bus / AT-SPI2 bus
provided by `run_linux_compiled_conformance.sh`. Never touches the user's
desktop display, clipboard, or remote devices.
"""
import argparse
import ctypes
import json
import os
import signal
import subprocess
import sys
import time
from pathlib import Path

from PIL import Image

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi, GLib


class _XImage(ctypes.Structure):
    _fields_ = [
        ("width", ctypes.c_int),
        ("height", ctypes.c_int),
        ("xoffset", ctypes.c_int),
        ("format", ctypes.c_int),
        ("data", ctypes.POINTER(ctypes.c_ubyte)),
        ("byte_order", ctypes.c_int),
        ("bitmap_unit", ctypes.c_int),
        ("bitmap_bit_order", ctypes.c_int),
        ("bitmap_pad", ctypes.c_int),
        ("depth", ctypes.c_int),
        ("bytes_per_line", ctypes.c_int),
        ("bits_per_pixel", ctypes.c_int),
        ("red_mask", ctypes.c_ulong),
        ("green_mask", ctypes.c_ulong),
        ("blue_mask", ctypes.c_ulong),
    ]


_X11 = ctypes.CDLL("libX11.so.6")
_X11.XOpenDisplay.argtypes = [ctypes.c_char_p]
_X11.XOpenDisplay.restype = ctypes.c_void_p
_X11.XDefaultRootWindow.argtypes = [ctypes.c_void_p]
_X11.XDefaultRootWindow.restype = ctypes.c_ulong
_X11.XGetImage.argtypes = [
    ctypes.c_void_p,
    ctypes.c_ulong,
    ctypes.c_int,
    ctypes.c_int,
    ctypes.c_uint,
    ctypes.c_uint,
    ctypes.c_ulong,
    ctypes.c_int,
]
_X11.XGetImage.restype = ctypes.POINTER(_XImage)
_X11.XDestroyImage.argtypes = [ctypes.POINTER(_XImage)]
_X11.XCloseDisplay.argtypes = [ctypes.c_void_p]


def read_rss_mib(pid: int) -> float:
    try:
        for line in Path(f"/proc/{pid}/status").read_text().splitlines():
            if line.startswith("VmRSS:"):
                kb = int(line.split()[1])
                return kb / 1024.0
    except OSError:
        return 0.0
    return 0.0


def xdotool(*args: str) -> None:
    subprocess.run(["xdotool", *args], check=True)


def capture_screen(display: str, screen_size: str, out_path: Path, crop_box=None) -> Path:
    sw, sh = (int(v) for v in screen_size.lower().split("x", 1))
    dpy = _X11.XOpenDisplay(display.encode("utf-8"))
    if not dpy:
        raise RuntimeError(f"XOpenDisplay({display!r}) failed")
    try:
        root = _X11.XDefaultRootWindow(dpy)
        ximg = _X11.XGetImage(dpy, root, 0, 0, sw, sh, 0xFFFFFFFF, 2)  # ZPixmap=2
        if not ximg:
            raise RuntimeError(f"XGetImage({display!r}, {sw}x{sh}) failed")
        try:
            xi = ximg.contents
            raw = ctypes.string_at(xi.data, xi.bytes_per_line * xi.height)
            if xi.bits_per_pixel == 32 and xi.red_mask == 0xFF0000 and xi.green_mask == 0xFF00 and xi.blue_mask == 0xFF:
                img = Image.frombytes("RGB", (xi.width, xi.height), raw, "raw", "BGRX", xi.bytes_per_line, 1)
            else:
                img = Image.frombytes("RGB", (xi.width, xi.height), raw, "raw", "RGBX", xi.bytes_per_line, 1)
        finally:
            _X11.XDestroyImage(ximg)
    finally:
        _X11.XCloseDisplay(dpy)
    if crop_box is not None:
        x, y, w, h = crop_box
        x0 = max(0, int(x))
        y0 = max(0, int(y))
        x1 = min(img.width, int(x + w))
        y1 = min(img.height, int(y + h))
        if x1 > x0 + 10 and y1 > y0 + 10:
            img = img.crop((x0, y0, x1, y1))
    img.save(out_path)
    return out_path


def states_of(node) -> list[str]:
    try:
        ss = node.get_state_set()
        if not ss:
            return []
        return [s.value_nick for s in ss.get_states()]
    except Exception:
        return []


def attrs_of(node) -> dict[str, str]:
    try:
        a = node.get_attributes()
        return dict(a) if a else {}
    except Exception:
        return {}


def text_of(node) -> str | None:
    try:
        ti = node.get_text_iface()
        if not ti:
            return None
        cnt = ti.get_character_count()
        if cnt <= 0:
            return ""
        return Atspi.Text.get_text(ti, 0, cnt)
    except Exception:
        return None


def require_redacted_password_accessibility(node, secret: str) -> dict:
    """A password confidentiality gate: an exposed Text interface must be queried.

    Do not use text_of(), whose best-effort failure handling is for tree snapshots.
    An AT-SPI read failure here is an inconclusive gate and must fail this test.
    """
    name = node.get_name() or ""
    description = node.get_description() or ""
    text_iface = node.get_text_iface()
    text = None
    if text_iface is not None:
        text = Atspi.Text.get_text(text_iface, 0, -1)
        if not isinstance(text, str):
            raise AssertionError("Password Text interface returned no verifiable text result")
    if any(secret in value for value in (name, description, text) if value is not None):
        raise AssertionError("Password plaintext exposed through AT-SPI name, description or Text.GetText")
    return {"name": name, "description": description, "text_interface_exposed": text_iface is not None}


def require_deep_redacted_password_accessibility(
    node,
    secret: str,
    expected_len: int | None = None,
    mask_char: str = "\u2022",
) -> dict:
    """Deep password confidentiality gate over all AT-SPI Text/EditableText/Component surfaces.

    Does not suppress AT-SPI exceptions: any query failure is inconclusive and fails.
    """
    base = require_redacted_password_accessibility(node, secret)

    child_count = node.get_child_count()
    if child_count != 0:
        raise AssertionError(
            f"Password accessible must not expose internal child accessibles (child_count={child_count})"
        )

    editable_iface = node.get_editable_text_iface()
    if editable_iface is not None:
        raise AssertionError(
            "Password accessible must not expose AT-SPI EditableText (CopyText/CutText bypass risk)"
        )

    text_iface = node.get_text_iface()
    subranges_checked = []
    granularities_checked = []
    char_count = 0
    caret_offset = 0
    n_selections = 0
    selection = None
    attrs_checked = False
    component_hit_checked = False

    if text_iface is not None:
        char_count = Atspi.Text.get_character_count(text_iface)
        if not isinstance(char_count, int) or char_count < 0:
            raise AssertionError(f"Invalid password character count: {char_count!r}")
        if expected_len is not None and char_count != expected_len:
            raise AssertionError(
                f"Password AT-SPI CharacterCount mismatch: expected {expected_len}, got {char_count}"
            )

        full = Atspi.Text.get_text(text_iface, 0, -1)
        if not isinstance(full, str):
            raise AssertionError("Password Text.GetText(0, -1) returned non-string")
        # Ensure strict valid UTF-8 and exact bullet masking.
        if full.encode("utf-8").decode("utf-8") != full:
            raise AssertionError("Password Text.GetText(0, -1) returned invalid UTF-8")
        expected_mask = mask_char * char_count
        if full != expected_mask:
            raise AssertionError(
                f"Password Text.GetText(0, -1) not strictly masked: len={len(full)} expected_len={char_count}"
            )
        if secret and secret in full:
            raise AssertionError("Password plaintext exposed in Text.GetText(0, -1)")

        if char_count > 0:
            ranges = [
                (0, min(3, char_count)),
                (min(2, char_count), char_count),
                (0, 1),
                (char_count - 1, char_count),
            ]
            for start, end in ranges:
                sub = Atspi.Text.get_text(text_iface, start, end)
                if not isinstance(sub, str) or sub != mask_char * (end - start):
                    raise AssertionError(
                        f"Password subrange Text.GetText({start}, {end}) not masked (len={len(sub) if isinstance(sub, str) else 'bad'})"
                    )
                if secret and secret in sub:
                    raise AssertionError(f"Password plaintext exposed in subrange ({start}, {end})")
                subranges_checked.append([start, end])

            for idx in range(char_count):
                ch = Atspi.Text.get_character_at_offset(text_iface, idx)
                if ch != ord(mask_char):
                    raise AssertionError(
                        f"Password Text.GetCharacterAtOffset({idx}) returned U+{ch:04X}, expected U+{ord(mask_char):04X}"
                    )

            for gran_name, gran in [
                ("CHAR", Atspi.TextGranularity.CHAR),
                ("WORD", Atspi.TextGranularity.WORD),
                ("SENTENCE", Atspi.TextGranularity.SENTENCE),
                ("LINE", Atspi.TextGranularity.LINE),
                ("PARAGRAPH", Atspi.TextGranularity.PARAGRAPH),
            ]:
                tr = Atspi.Text.get_string_at_offset(text_iface, 0, gran)
                if tr is None or not isinstance(tr.content, str):
                    raise AssertionError(
                        f"Password Text.GetStringAtOffset(0, {gran_name}) returned no verifiable TextRange"
                    )
                if tr.content.encode("utf-8").decode("utf-8") != tr.content:
                    raise AssertionError(f"Invalid UTF-8 in GetStringAtOffset({gran_name})")
                if secret and secret in tr.content:
                    raise AssertionError(f"Password plaintext exposed in GetStringAtOffset({gran_name})")
                want_end = 1 if gran_name == "CHAR" else char_count
                want_str = mask_char * want_end
                if tr.start_offset != 0 or tr.end_offset != want_end or tr.content != want_str:
                    raise AssertionError(
                        f"Password GetStringAtOffset(0, {gran_name}) mismatch: "
                        f"got range=({tr.start_offset}, {tr.end_offset}) len={len(tr.content)}, "
                        f"expected (0, {want_end}) masked"
                    )
                granularities_checked.append(gran_name)

        caret_offset = Atspi.Text.get_caret_offset(text_iface)
        if not isinstance(caret_offset, int) or caret_offset < 0 or caret_offset > char_count:
            raise AssertionError(f"Password caret offset out of range: {caret_offset!r} (len={char_count})")

        n_selections = Atspi.Text.get_n_selections(text_iface)
        if not isinstance(n_selections, int) or n_selections < 0:
            raise AssertionError(f"Invalid password selection count: {n_selections!r}")
        if n_selections > 0:
            sel = Atspi.Text.get_selection(text_iface, 0)
            if sel is None or sel.start_offset < 0 or sel.end_offset > char_count or sel.start_offset > sel.end_offset:
                raise AssertionError(f"Invalid password selection range: {sel!r}")
            selection = [int(sel.start_offset), int(sel.end_offset)]

        def_attrs = Atspi.Text.get_default_attributes(text_iface)
        if not isinstance(def_attrs, dict):
            raise AssertionError(f"GetDefaultAttributes returned non-dict: {type(def_attrs).__name__}")
        run_attrs = Atspi.Text.get_text_attributes(text_iface, 0)
        attr_run = Atspi.Text.get_attribute_run(text_iface, 0, False)
        _ = Atspi.Text.get_text_attribute_value(text_iface, 0, "family-name")
        for mapping in (def_attrs, run_attrs[0] if isinstance(run_attrs, tuple) else run_attrs,
                        attr_run[0] if isinstance(attr_run, tuple) else attr_run):
            if isinstance(mapping, dict) and secret:
                for k, v in mapping.items():
                    if secret in str(k) or secret in str(v):
                        raise AssertionError("Password plaintext exposed in AT-SPI text attributes")
        attrs_checked = True

    comp_iface = node.get_component_iface()
    if comp_iface is not None:
        ext = comp_iface.get_extents(Atspi.CoordType.WINDOW)
        if ext is not None and ext.width > 0 and ext.height > 0:
            hit = Atspi.Component.get_accessible_at_point(
                comp_iface,
                int(ext.x + ext.width // 2),
                int(ext.y + ext.height // 2),
                Atspi.CoordType.WINDOW,
            )
            component_hit_checked = True
            if hit is not None:
                require_redacted_password_accessibility(hit, secret)
                if hit.get_editable_text_iface() is not None:
                    raise AssertionError(
                        "Component.GetAccessibleAtPoint escaped to an EditableText accessible"
                    )

    return {
        **base,
        "child_count": child_count,
        "editable_text_exposed": False,
        "char_count": char_count,
        "caret_offset": caret_offset,
        "n_selections": n_selections,
        "selection": selection,
        "subranges_checked": subranges_checked,
        "granularities_checked": granularities_checked,
        "attrs_checked": attrs_checked,
        "component_hit_checked": component_hit_checked,
    }


def require_redacted_text_changed_events(
    events: list[dict],
    secrets: list[str] | str,
    mask_char: str = "\u2022",
    require_insert: bool = True,
    require_delete: bool = False,
) -> dict:
    """Verify live AT-SPI object:text-changed signals carry only masked bullets."""
    secret_list = [secrets] if isinstance(secrets, str) else list(secrets)
    secret_chars = {ch for s in secret_list for ch in s if ch != mask_char}
    insert_count = 0
    delete_count = 0
    for ev in events:
        etype = str(ev.get("type") or "")
        if "insert" in etype:
            insert_count += 1
        elif "delete" in etype:
            delete_count += 1
        payload = ev.get("any_data")
        detail2 = ev.get("detail2")
        if isinstance(detail2, int) and detail2 > 0:
            if not isinstance(payload, str) or len(payload) != detail2:
                raise AssertionError(
                    f"AT-SPI {etype} reported detail2={detail2} with unverifiable payload "
                    f"(type={type(payload).__name__}, len={len(payload) if isinstance(payload, str) else 'n/a'})"
                )
        if payload is not None:
            if not isinstance(payload, str):
                payload = str(payload)
            if payload.encode("utf-8").decode("utf-8") != payload:
                raise AssertionError(f"AT-SPI {etype} emitted invalid UTF-8 payload")
            for s in secret_list:
                if s and s in payload:
                    raise AssertionError(f"Password plaintext exposed in AT-SPI {etype} event payload")
            if any(ch in secret_chars for ch in payload):
                raise AssertionError(f"Password plaintext character exposed in AT-SPI {etype} event payload")
            if payload and any(ch != mask_char for ch in payload):
                raise AssertionError(
                    f"AT-SPI {etype} emitted non-masked payload (len={len(payload)})"
                )
    if require_insert and insert_count == 0:
        raise AssertionError("No AT-SPI object:text-changed:insert events observed during password edit")
    if require_delete and delete_count == 0:
        raise AssertionError("No AT-SPI object:text-changed:delete events observed during password delete")
    return {
        "total_events": len(events),
        "insert_events": insert_count,
        "delete_events": delete_count,
    }


def pump_glib(duration_s: float) -> None:
    ctx = GLib.MainContext.default()
    deadline = time.monotonic() + duration_s
    while True:
        while ctx.iteration(False):
            pass
        if time.monotonic() >= deadline:
            break
        time.sleep(0.015)


def extents_of(node, coord_type=Atspi.CoordType.WINDOW) -> tuple[int, int, int, int] | None:
    try:
        ci = node.get_component_iface()
        if not ci:
            return None
        r = ci.get_extents(coord_type)
        return (int(r.x), int(r.y), int(r.width), int(r.height))
    except Exception:
        return None


def dump_tree(node, depth: int = 0) -> dict:
    try:
        role = node.get_role_name()
    except Exception:
        role = "<err>"
    try:
        name = node.get_name() or ""
    except Exception:
        name = ""
    try:
        desc = node.get_description() or ""
    except Exception:
        desc = ""
    info = {
        "role": role,
        "name": name,
        "description": desc,
        "states": states_of(node),
        "attributes": attrs_of(node),
        "extents": extents_of(node),
        "text": text_of(node),
        "children": [],
    }
    if depth < 12:
        try:
            n_ch = node.get_child_count()
        except Exception:
            n_ch = 0
        for i in range(n_ch):
            try:
                ch = node.get_child_at_index(i)
            except Exception:
                ch = None
            if ch is not None:
                info["children"].append(dump_tree(ch, depth + 1))
    return info


def walk_nodes(node, out: list):
    out.append(node)
    try:
        n_ch = node.get_child_count()
    except Exception:
        n_ch = 0
    for i in range(n_ch):
        try:
            ch = node.get_child_at_index(i)
        except Exception:
            ch = None
        if ch is not None:
            walk_nodes(ch, out)


def find_app_frame(pid: int, title_substr: str, timeout: float = 12.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        desktop = Atspi.get_desktop(0)
        if desktop:
            for i in range(desktop.get_child_count()):
                app = desktop.get_child_at_index(i)
                if not app:
                    continue
                try:
                    app_pid = app.get_process_id()
                except Exception:
                    app_pid = -1
                if app_pid == pid:
                    for j in range(app.get_child_count()):
                        fr = app.get_child_at_index(j)
                        if fr and title_substr in (fr.get_name() or ""):
                            return app, fr
                    if app.get_child_count() > 0:
                        return app, app.get_child_at_index(0)
        time.sleep(0.15)
    raise RuntimeError(f"AT-SPI2 application frame for pid={pid} did not appear within {timeout}s")


def find_first(frame, predicate):
    nodes = []
    walk_nodes(frame, nodes)
    for n in nodes:
        if predicate(n):
            return n
    return None


def find_status_text(frame) -> str:
    nodes = []
    walk_nodes(frame, nodes)
    for n in nodes:
        name = n.get_name() or ""
        if name.startswith("N="):
            return name
        t = text_of(n)
        if t and t.startswith("N="):
            return t
    return ""


def wait_for_status(frame, predicate, desc: str, timeout: float = 5.0) -> str:
    deadline = time.monotonic() + timeout
    last = ""
    while time.monotonic() < deadline:
        last = find_status_text(frame)
        if last and predicate(last):
            return last
        time.sleep(0.08)
    raise AssertionError(f"Timed out waiting for status ({desc}); last='{last}'")


def find_badge_text(frame) -> str:
    nodes = []
    walk_nodes(frame, nodes)
    for n in nodes:
        name = n.get_name() or ""
        if name.startswith("NV#"):
            return name
        t = text_of(n)
        if t and t.startswith("NV#"):
            return t
    return ""


def assert_no_fallback(frame) -> None:
    nodes = []
    walk_nodes(frame, nodes)
    for n in nodes:
        for s in (n.get_name() or "", n.get_description() or "", text_of(n) or ""):
            if "FALLBACK_VISIBLE" in s:
                raise AssertionError(f"FALLBACK_VISIBLE leaked into AT-SPI node: {s!r}")


def get_x11_window_rect(pid: int) -> tuple[int, int, int, int]:
    try:
        out = subprocess.check_output(["xdotool", "search", "--pid", str(pid)], text=True).strip()
        wids = [w for w in out.splitlines() if w.strip()]
        for wid in wids:
            geo = subprocess.check_output(["xdotool", "getwindowgeometry", "--shell", wid], text=True)
            kv = {}
            for line in geo.splitlines():
                if "=" in line:
                    k, v = line.split("=", 1)
                    kv[k.strip()] = int(v.strip())
            if kv.get("WIDTH", 0) >= 200 and kv.get("HEIGHT", 0) >= 200:
                return (kv.get("X", 0), kv.get("Y", 0), kv["WIDTH"], kv["HEIGHT"])
    except Exception:
        pass
    return (0, 0, 460, 820)


def click_center(node, win_origin: tuple[int, int], offset_x: int = 0, offset_y: int = 0) -> tuple[int, int]:
    ext = extents_of(node)
    if not ext or ext[2] <= 0 or ext[3] <= 0:
        raise AssertionError(f"Node has invalid extents: {ext} (name={node.get_name()!r})")
    cx = win_origin[0] + ext[0] + ext[2] // 2 + offset_x
    cy = win_origin[1] + ext[1] + ext[3] // 2 + offset_y
    xdotool("mousemove", "--sync", str(cx), str(cy), "click", "1")
    time.sleep(0.18)
    return (cx, cy)


def count_red_pixels(img: Image.Image, box: tuple[int, int, int, int]) -> int:
    x0, y0, x1, y1 = box
    x0 = max(0, x0)
    y0 = max(0, y0)
    x1 = min(img.width, x1)
    y1 = min(img.height, y1)
    cnt = 0
    px = img.load()
    for y in range(y0, y1):
        for x in range(x0, x1):
            r, g, b = px[x, y]
            if r > 180 and g < 95 and b < 95:
                cnt += 1
    return cnt


def count_dark_pixels(img: Image.Image, box: tuple[int, int, int, int]) -> int:
    x0, y0, x1, y1 = box
    x0 = max(0, x0)
    y0 = max(0, y0)
    x1 = min(img.width, x1)
    y1 = min(img.height, y1)
    cnt = 0
    px = img.load()
    for y in range(y0, y1):
        for x in range(x0, x1):
            r, g, b = px[x, y]
            if r < 90 and g < 90 and b < 110:
                cnt += 1
    return cnt


CLIP_HELPER_CODE = r"""
import sys, gi
gi.require_version("Gtk", "4.0")
from gi.repository import Gtk, Gdk, GLib

mode = sys.argv[1]
Gtk.init()
dpy = Gdk.Display.get_default()
cb = dpy.get_clipboard()

if mode == "set":
    val = sys.argv[2]
    cb.set(val)
    print("CLIP_SET_READY", flush=True)
    loop = GLib.MainLoop()
    loop.run()
elif mode == "get":
    loop = GLib.MainLoop()
    out = [None]
    def on_done(source, res):
        try:
            out[0] = source.read_text_finish(res)
        except Exception:
            out[0] = ""
        loop.quit()
    cb.read_text_async(None, on_done)
    GLib.timeout_add(1500, loop.quit)
    loop.run()
    print(out[0] or "", end="", flush=True)
"""


def start_clip_setter(sentinel: str) -> subprocess.Popen:
    p = subprocess.Popen(
        [sys.executable, "-c", CLIP_HELPER_CODE, "set", sentinel],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    line = p.stdout.readline().strip()
    if line != "CLIP_SET_READY":
        err = p.stderr.read()
        p.kill()
        raise RuntimeError(f"Clipboard helper failed: {line!r} {err!r}")
    return p


def read_clipboard() -> str:
    res = subprocess.run(
        [sys.executable, "-c", CLIP_HELPER_CODE, "get"],
        capture_output=True,
        text=True,
        timeout=5,
        check=True,
    )
    return res.stdout


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--app-bin", required=True)
    ap.add_argument("--out-dir", required=True)
    ap.add_argument("--screen-size", default="640x900")
    args = ap.parse_args()

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    display = os.environ["DISPLAY"]

    Atspi.init()

    # Launch ONE owned standalone compiled-Lean GTK4 app PID in its own process group.
    app_log = (out_dir / "app_stdout_stderr.log").open("w")
    proc = subprocess.Popen(
        [args.app_bin],
        stdout=app_log,
        stderr=subprocess.STDOUT,
        start_new_session=True,
    )
    clip_proc = None
    peak_rss_mib = 0.0
    summary = {
        "pid": proc.pid,
        "display": display,
        "steps": {},
        "screenshots": {},
        "atspi_checks": {},
    }

    def check_rss(tag: str):
        nonlocal peak_rss_mib
        if proc.poll() is not None:
            raise RuntimeError(f"App exited prematurely at {tag} with rc={proc.returncode}")
        rss = read_rss_mib(proc.pid)
        if rss > peak_rss_mib:
            peak_rss_mib = rss
        if rss > 2048.0:
            raise RuntimeError(f"Per-child RSS exceeded 2048 MiB at {tag}: {rss:.1f} MiB")

    try:
        _, frame = find_app_frame(proc.pid, "Lakeport Linux Compiled Conformance", timeout=15.0)
        time.sleep(0.4)
        check_rss("startup")

        win_ext = get_x11_window_rect(proc.pid)
        wx, wy, ww, wh = win_ext
        win_origin = (wx, wy)
        summary["window_extents"] = win_ext

        # Dump initial full AT-SPI2 tree
        initial_tree = dump_tree(frame)
        (out_dir / "atspi_initial_tree.json").write_text(json.dumps(initial_tree, indent=2))

        # Verify initial semantic state & AT-SPI2 roles/labels/heading/states
        st0 = wait_for_status(
            frame,
            lambda s: s == "N=|PL=0|L=LOCKED-42|B=|C=0|E=0|F=0|SC=0|DH=0",
            "initial statusLine",
        )
        assert_no_fallback(frame)
        badge0 = find_badge_text(frame)
        assert badge0.startswith("NV#1") and "ready=true" in badge0 and "clicks=0;enter=0;scroll=0" in badge0, (
            f"Unexpected initial badge text: {badge0!r}"
        )

        heading = find_first(
            frame,
            lambda n: (n.get_role_name() == "heading")
            and "LAKEPORT HYBRID CONFORMANCE" in (n.get_name() or ""),
        )
        assert heading is not None, "AT-SPI heading 'LAKEPORT HYBRID CONFORMANCE' not found"
        heading_attrs = attrs_of(heading)
        # GTK 4.14.5 gtkatspicontext.c stores GTK_ACCESSIBLE_PROPERTY_LEVEL in GtkATContext
        # (verified in-process) but does not serialize "level" in AT-SPI GetAttributes();
        # assert level=="1" whenever GTK exposes it and record exact attrs honestly.
        if "level" in heading_attrs:
            assert heading_attrs.get("level") == "1", (
                f"Expected AT-SPI heading level='1' for H1, got attrs={heading_attrs!r}"
            )

        name_node = find_first(frame, lambda n: (n.get_name() or "") == "Display name" and n.get_role_name() == "text")
        pass_node = find_first(
            frame,
            lambda n: (n.get_name() or "") == "Passcode" and n.get_role_name() in ("password text", "text"),
        )
        locked_node = find_first(frame, lambda n: (n.get_name() or "") == "Locked code" and n.get_role_name() == "text")
        notes_node = find_first(frame, lambda n: (n.get_name() or "") == "Bio notes" and n.get_role_name() == "text")
        inc_btn = find_first(frame, lambda n: (n.get_name() or "") == "Increment counter" and n.get_role_name() == "push button")
        dis_btn = find_first(frame, lambda n: (n.get_name() or "") == "Disabled action" and n.get_role_name() == "push button")
        reset_btn = find_first(frame, lambda n: (n.get_name() or "") == "Reset" and n.get_role_name() == "push button")
        scroll_btn = find_first(frame, lambda n: (n.get_name() or "") == "Scroll bottom action" and n.get_role_name() == "push button")
        footer_node = find_first(frame, lambda n: "FOOTER_RED_SENTINEL" in (n.get_name() or ""))

        assert all([name_node, pass_node, locked_node, notes_node, inc_btn, dis_btn, reset_btn, scroll_btn, footer_node]), (
            f"Missing expected AT-SPI2 nodes: name={bool(name_node)} pass={bool(pass_node)} locked={bool(locked_node)} "
            f"notes={bool(notes_node)} inc={bool(inc_btn)} dis={bool(dis_btn)} reset={bool(reset_btn)} "
            f"scroll={bool(scroll_btn)} footer={bool(footer_node)}"
        )
        locked_states = states_of(locked_node)
        assert "editable" not in locked_states and "read-only" in locked_states, (
            f"Locked code should be read-only and non-editable: states={locked_states}"
        )
        dis_states = states_of(dis_btn)
        assert "sensitive" not in dis_states, (
            f"Disabled action should be insensitive/disabled: states={dis_states}"
        )
        notes_states = states_of(notes_node)
        assert "multi-line" in notes_states, f"Bio notes expected multi-line state, got {notes_states}"

        name_ext0 = extents_of(name_node)
        pass_ext0 = extents_of(pass_node)
        footer_ext0 = extents_of(footer_node)

        shot1 = capture_screen(display, args.screen_size, out_dir / "01_initial.png", win_ext)
        summary["screenshots"]["01_initial"] = str(shot1)
        summary["atspi_checks"]["initial"] = {
            "heading_level": heading_attrs.get("level"),
            "passcode_role": pass_node.get_role_name(),
            "locked_states": locked_states,
            "disabled_btn_states": dis_states,
            "notes_states": notes_states,
            "badge": badge0,
            "name_ext0": name_ext0,
            "pass_ext0": pass_ext0,
        }
        print(
            f"PASS [E2E-1] initial AT-SPI tree, heading role={heading.get_role_name()!r} attrs={heading_attrs}, "
            f"passcode role={pass_node.get_role_name()!r}, badge='{badge0}'"
        )

        # Step 2: Click Increment counter & Disabled action via real X11 events
        click_center(inc_btn, win_origin)
        st_inc = wait_for_status(frame, lambda s: "|C=1|" in s, "increment click")
        badge_inc = find_badge_text(frame)
        assert "clicks=1;enter=0;scroll=0" in badge_inc, f"Badge did not update after click: {badge_inc!r}"

        click_center(dis_btn, win_origin)
        time.sleep(0.25)
        st_dis = find_status_text(frame)
        assert st_dis.endswith("|DH=0"), f"Disabled button was not refused! status={st_dis!r}"
        print(f"PASS [E2E-2] real X11 click inc-btn -> C=1, badge updated; disabled-btn refused (DH=0)")

        # Step 3: Focus Display name, type "bad", verify error layout shift + AT-SPI invalid + red pixels
        click_center(name_node, win_origin)
        wait_for_status(frame, lambda s: "|F=1|" in s, "focus name-input")
        name_states_foc = states_of(name_node)
        assert "focused" in name_states_foc, f"Display name missing AT-SPI focused state: {name_states_foc}"

        xdotool("type", "--delay", "25", "bad")
        st_bad = wait_for_status(frame, lambda s: s.startswith("N=bad|"), "type bad")
        time.sleep(0.25)
        check_rss("name_bad")

        name_states_bad = states_of(name_node)
        name_desc_bad = name_node.get_description() or ""
        assert "invalid-entry" in name_states_bad or "Name cannot be bad" in name_desc_bad, (
            f"Expected invalid-entry/description on Display name, got states={name_states_bad} desc={name_desc_bad!r}"
        )
        assert "Name cannot be bad" in name_desc_bad, (
            f"Expected AT-SPI description 'Name cannot be bad', got {name_desc_bad!r}"
        )
        name_ext_bad = extents_of(name_node)
        pass_ext_bad = extents_of(pass_node)
        shift_px = pass_ext_bad[1] - pass_ext0[1]
        assert name_ext_bad[3] == name_ext0[3], (
            f"GtkText frame height changed under error! before={name_ext0[3]} after={name_ext_bad[3]}"
        )
        assert shift_px >= 14, f"Passcode did not shift down enough for error label: shift={shift_px}px"
        assert name_ext_bad[1] + name_ext_bad[3] < pass_ext_bad[1], "Overlap between Display name and Passcode!"

        shot2 = capture_screen(display, args.screen_size, out_dir / "02_name_error_bad.png", win_ext)
        img2 = Image.open(shot2)
        # Error band in window-local coordinates: strictly below name-input border-box bottom (name_ext + 7px padding/border) to pass-input border-box top
        err_y0 = name_ext_bad[1] + name_ext_bad[3] + 7
        err_y1 = pass_ext_bad[1] - 7
        red_bad = count_red_pixels(img2, (10, err_y0, ww - 10, err_y1))
        assert red_bad >= 35, f"Expected visible red error label pixels in band y=[{err_y0},{err_y1}], got {red_bad}"
        summary["screenshots"]["02_name_error_bad"] = str(shot2)
        summary["atspi_checks"]["name_bad"] = {
            "states": name_states_bad,
            "description": name_desc_bad,
            "pass_shift_px": shift_px,
            "red_error_pixels": red_bad,
        }
        print(f"PASS [E2E-3] 'bad' error: AT-SPI invalid+desc, Passcode shifted +{shift_px}px, red_pixels={red_bad}")

        # Step 4: Replace "bad" with "Ada" + press Enter -> error clears, snap-back, E=1
        xdotool("key", "ctrl+a", "BackSpace")
        time.sleep(0.12)
        xdotool("type", "--delay", "25", "Ada")
        time.sleep(0.12)
        xdotool("key", "Return")
        st_ada = wait_for_status(frame, lambda s: s.startswith("N=Ada|") and "|E=1|" in s, "Ada + Enter")
        time.sleep(0.25)

        pass_ext_clear = extents_of(pass_node)
        assert abs(pass_ext_clear[1] - pass_ext0[1]) <= 1, (
            f"Passcode did not snap back after clearing error: got {pass_ext_clear[1]}, initial {pass_ext0[1]}"
        )
        assert "invalid-entry" not in states_of(name_node), "invalid-entry did not clear!"
        assert (name_node.get_description() or "") == "", f"Error description did not clear: {name_node.get_description()!r}"
        badge_enter = find_badge_text(frame)
        assert "clicks=1;enter=1;scroll=0" in badge_enter, f"Badge missing enter=1: {badge_enter!r}"

        shot3 = capture_screen(display, args.screen_size, out_dir / "03_name_cleared_enter.png", win_ext)
        img3 = Image.open(shot3)
        red_clear = count_red_pixels(img3, (10, err_y0, ww - 10, err_y1))
        assert red_clear == 0, f"Expected 0 red error pixels after clear, got {red_clear}"
        summary["screenshots"]["03_name_cleared_enter"] = str(shot3)
        print(f"PASS [E2E-4] cleared to 'Ada' + Enter: E=1, Passcode snapped back, red_pixels={red_clear}")

        # Step 4b: Real keyboard Tab focus traversal from Display name -> Passcode
        xdotool("key", "Tab")
        time.sleep(0.2)
        pass_states_tab = states_of(pass_node)
        assert "focused" in pass_states_tab, (
            f"Keyboard Tab from Display name did not move AT-SPI focus to Passcode: states={pass_states_tab}"
        )
        summary["atspi_checks"]["tab_focus_to_passcode"] = True
        print("PASS [E2E-4b] keyboard Tab moved AT-SPI focused state from Display name -> Passcode")

        # Step 5: Password input masking + deep AT-SPI redaction + live event payload + clipboard refusal
        clip_sentinel = "LP_CLIP_SENTINEL_9421"
        clip_proc = start_clip_setter(clip_sentinel)
        assert read_clipboard() == clip_sentinel, "Clipboard sentinel setup failed"

        pw_events: list[dict] = []

        def on_text_changed(ev):
            try:
                src_pid = ev.source.get_process_id() if ev.source else -1
            except Exception:
                src_pid = proc.pid
            if src_pid == proc.pid:
                pw_events.append(
                    {
                        "type": str(ev.type),
                        "detail1": int(ev.detail1),
                        "detail2": int(ev.detail2),
                        "any_data": ev.any_data,
                    }
                )

        text_listener = Atspi.EventListener.new(on_text_changed)
        assert text_listener.register("object:text-changed"), "Failed to register AT-SPI object:text-changed listener"
        try:
            xdotool("type", "--delay", "25", "Secr3t!")
            st_pw = wait_for_status(frame, lambda s: "|PL=7|" in s, "password length 7")
            pump_glib(0.2)

            xdotool("key", "ctrl+a")
            pump_glib(0.12)
            # Check selection + deep AT-SPI redaction while all 7 chars are selected
            pw_deep_selected = require_deep_redacted_password_accessibility(
                pass_node, "Secr3t!", expected_len=7
            )
            assert pw_deep_selected["selection"] == [0, 7], (
                f"Expected password AT-SPI selection [0, 7] after Ctrl+A, got {pw_deep_selected['selection']!r}"
            )

            xdotool("key", "ctrl+c")
            pump_glib(0.18)
            clip_after = read_clipboard()
            assert "Secr3t!" not in clip_after and clip_after == clip_sentinel, (
                f"Password leaked to X11 clipboard! got={clip_after!r}"
            )

            # Collapse selection, delete 1 char, paste clipboard sentinel, then restore "Secr3t!"
            # so live object:text-changed:insert and :delete payloads are verified across type/delete/paste.
            xdotool("key", "Right", "BackSpace")
            wait_for_status(frame, lambda s: "|PL=6|" in s, "password backspace to length 6")
            pump_glib(0.18)
            require_deep_redacted_password_accessibility(pass_node, "Secr3t", expected_len=6)

            xdotool("key", "ctrl+v")
            wait_for_status(frame, lambda s: f"|PL={6 + len(clip_sentinel)}|" in s, "password paste length")
            pump_glib(0.18)
            require_deep_redacted_password_accessibility(
                pass_node, clip_sentinel, expected_len=6 + len(clip_sentinel)
            )

            xdotool("key", "ctrl+a", "BackSpace")
            wait_for_status(frame, lambda s: "|PL=0|" in s, "password cleared")
            pump_glib(0.15)
            xdotool("type", "--delay", "25", "Secr3t!")
            st_pw = wait_for_status(frame, lambda s: "|PL=7|" in s, "password restored length 7")
            pump_glib(0.25)
        finally:
            text_listener.deregister("object:text-changed")

        pw_event_summary = require_redacted_text_changed_events(
            pw_events,
            ["Secr3t!", clip_sentinel],
            require_insert=True,
            require_delete=True,
        )

        # Upstream GTK behavior does not exempt the host from confidentiality.
        # This must fail if the installed GTK exposes the native password buffer.
        pw_accessibility = require_deep_redacted_password_accessibility(
            pass_node, "Secr3t!", expected_len=7
        )
        pw_name = pw_accessibility["name"]
        pw_desc = pw_accessibility["description"]
        assert pw_name == "Passcode", f"Passcode AT-SPI name mutated: {pw_name!r}"

        shot4 = capture_screen(display, args.screen_size, out_dir / "04_password_masked.png", win_ext)
        img4 = Image.open(shot4)
        pw_local = (
            pass_ext_clear[0],
            pass_ext_clear[1],
            pass_ext_clear[0] + pass_ext_clear[2],
            pass_ext_clear[1] + pass_ext_clear[3],
        )
        dark_pw = count_dark_pixels(img4, pw_local)
        assert dark_pw >= 25, f"Expected dark bullet glyphs rendered in Passcode box, got {dark_pw}"
        summary["screenshots"]["04_password_masked"] = str(shot4)
        summary["atspi_checks"]["password"] = {
            "role": pass_node.get_role_name(),
            "name": pw_name,
            "description": pw_desc,
            "plaintext_exposed": False,
            "text_interface_exposed": pw_accessibility["text_interface_exposed"],
            "editable_text_exposed": pw_accessibility["editable_text_exposed"],
            "child_count": pw_accessibility["child_count"],
            "char_count": pw_accessibility["char_count"],
            "caret_offset": pw_accessibility["caret_offset"],
            "selection_after_ctrl_a": pw_deep_selected["selection"],
            "subranges_checked": pw_accessibility["subranges_checked"],
            "granularities_checked": pw_accessibility["granularities_checked"],
            "attrs_checked": pw_accessibility["attrs_checked"],
            "component_hit_checked": pw_accessibility["component_hit_checked"],
            "text_changed_events": pw_event_summary,
            "clipboard_preserved_sentinel": clip_after == clip_sentinel,
            "dark_bullet_pixels": dark_pw,
        }
        print(
            f"PASS [E2E-5] password masked: PL=7, AT-SPI name={pw_name!r}, role={pass_node.get_role_name()!r}, "
            f"deep Text/EditableText/Component + {pw_event_summary['total_events']} live text-changed events checked, "
            f"clipboard preserved, bullets_px={dark_pw}"
        )

        # Step 6: readOnly refusal on Locked code
        click_center(locked_node, win_origin)
        xdotool("type", "--delay", "20", "HACK")
        xdotool("key", "BackSpace", "BackSpace")
        time.sleep(0.2)
        st_ro = find_status_text(frame)
        assert "|L=LOCKED-42|" in st_ro, f"readOnly input was mutated! status={st_ro!r}"
        print("PASS [E2E-6] readOnly Locked code refused typing & backspace (L=LOCKED-42)")

        # Step 7: Multiline Bio notes with real newline
        click_center(notes_node, win_origin)
        xdotool("type", "--delay", "20", "Line1")
        xdotool("key", "Return")
        xdotool("type", "--delay", "20", "Line2")
        st_notes = wait_for_status(frame, lambda s: "|B=Line1\nLine2|" in s, "multiline Bio notes")
        print("PASS [E2E-7] multiline Bio notes committed real newline (B=Line1\\nLine2)")

        # Step 8: Scroll #scroll-box via real X11 wheel events, click #scroll-btn, verify footer clip
        # Re-query live footer extents (statusBar grew vertically when Bio notes gained a newline)
        footer_node_live = find_first(frame, lambda n: "FOOTER_RED_SENTINEL" in (n.get_name() or ""))
        assert footer_node_live is not None
        footer_ext_live = extents_of(footer_node_live)
        assert footer_ext_live is not None
        # Position pointer inside #scroll-box (above footer, below native-view badge)
        sb_x = wx + ww // 2
        sb_y = wy + footer_ext_live[1] - 60
        xdotool("mousemove", "--sync", str(sb_x), str(sb_y))
        for _ in range(8):
            xdotool("click", "5")
            time.sleep(0.06)
        time.sleep(0.25)

        scroll_btn = find_first(frame, lambda n: (n.get_name() or "") == "Scroll bottom action" and n.get_role_name() == "push button")
        assert scroll_btn is not None
        sbtn_ext = extents_of(scroll_btn)
        assert sbtn_ext[1] + sbtn_ext[3] // 2 < footer_ext_live[1], (
            f"Scrolled button overlaps footer! sbtn={sbtn_ext} footer={footer_ext_live}"
        )
        click_center(scroll_btn, win_origin)
        st_final = wait_for_status(frame, lambda s: "|SC=1|" in s, "scroll-btn click")
        badge_final = find_badge_text(frame)
        assert "clicks=1;enter=1;scroll=1" in badge_final, f"Badge missing scroll=1: {badge_final!r}"
        assert_no_fallback(frame)
        check_rss("final")

        shot5 = capture_screen(display, args.screen_size, out_dir / "05_scrolled_and_final.png", win_ext)
        img5 = Image.open(shot5)
        ft_y0 = footer_ext_live[1] + 2
        ft_y1 = footer_ext_live[1] + footer_ext_live[3] - 2
        # Check clean #DC2626 red bar across right half of footer (away from white text) with zero scroll bleed
        red_footer = count_red_pixels(img5, (ww // 2, ft_y0, ww - 10, ft_y1))
        footer_area = max(1, (ww - 10 - ww // 2) * max(1, ft_y1 - ft_y0))
        red_ratio = red_footer / footer_area
        assert red_ratio >= 0.95, f"FOOTER_RED_SENTINEL bleed detected! red_ratio={red_ratio:.3f}"

        final_tree = dump_tree(frame)
        (out_dir / "atspi_final_tree.json").write_text(json.dumps(final_tree, indent=2))

        summary["screenshots"]["05_scrolled_and_final"] = str(shot5)
        summary["final_status"] = st_final
        summary["final_badge"] = badge_final
        summary["footer_red_ratio"] = round(red_ratio, 4)
        summary["peak_rss_mib"] = round(peak_rss_mib, 2)
        (out_dir / "e2e_summary.json").write_text(json.dumps(summary, indent=2))
        print(f"PASS [E2E-8] scrolled #scroll-btn -> SC=1, badge='{badge_final}', footer_red_ratio={red_ratio:.3f}, peak_rss={peak_rss_mib:.1f} MiB")
        print(f"FINAL STATUS: {st_final!r}")
        print("ALL LINUX STANDALONE COMPILED-LEAN GTK4 E2E + AT-SPI2 CHECKS PASSED")
        return 0
    finally:
        if clip_proc is not None:
            try:
                clip_proc.terminate()
                clip_proc.wait(timeout=2)
            except Exception:
                clip_proc.kill()
        try:
            os.killpg(os.getpgid(proc.pid), signal.SIGTERM)
            proc.wait(timeout=3)
        except Exception:
            try:
                os.killpg(os.getpgid(proc.pid), signal.SIGKILL)
            except Exception:
                pass
        app_log.close()


if __name__ == "__main__":
    raise SystemExit(main())
