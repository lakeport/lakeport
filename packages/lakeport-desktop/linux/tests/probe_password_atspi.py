#!/usr/bin/env python3
"""
External Private-Bus AT-SPI2 Verifier for Host-Only Password Accessibility &
Runtime `ordinary <-> password` Mode Transitions.

Drives `password_accessibility_test --interactive-bus` over an isolated Xvfb
display and private D-Bus / AT-SPI2 session, reusing the exact strict
confidentiality gates from `drive_linux_gtk_e2e.py`.
"""
import argparse
import json
import os
import signal
import subprocess
import sys
import time
from pathlib import Path

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi

CONFORMANCE_DIR = Path(__file__).resolve().parents[2] / "tests" / "linux-compiled-conformance"
sys.path.insert(0, str(CONFORMANCE_DIR))

from drive_linux_gtk_e2e import (  # noqa: E402
    click_center,
    find_app_frame,
    find_first,
    get_x11_window_rect,
    pump_glib,
    read_clipboard,
    require_deep_redacted_password_accessibility,
    require_redacted_text_changed_events,
    start_clip_setter,
    states_of,
    xdotool,
)


def send_cmd(proc: subprocess.Popen, cmd: str, timeout: float = 5.0) -> str:
    assert proc.stdin is not None and proc.stdout is not None
    proc.stdin.write(cmd + "\n")
    proc.stdin.flush()
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        line = proc.stdout.readline()
        if line == "":
            rc = proc.poll()
            err = proc.stderr.read() if proc.stderr else ""
            raise RuntimeError(f"Probe exited (rc={rc}) while waiting for ACK to {cmd!r}; stderr:\n{err}")
        s = line.strip()
        if s.startswith("ACK ") or s.startswith("ERR "):
            return s
        time.sleep(0.02)
    raise RuntimeError(f"Timed out waiting for ACK to {cmd!r}")


def find_named_text(frame, name: str, timeout: float = 6.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        node = find_first(
            frame,
            lambda n: (n.get_name() or "") == name
            and n.get_role_name() in ("text", "password text"),
        )
        if node is not None:
            return node
        pump_glib(0.08)
    raise AssertionError(f"AT-SPI2 node {name!r} not found within {timeout}s")


def accessible_path(node) -> str:
    p = getattr(node, "path", None)
    if not isinstance(p, str) or not p:
        raise AssertionError(f"Expected non-empty AT-SPI2 D-Bus object path, got {p!r}")
    return p


def assert_stale_node_cannot_leak(old_node, forbidden_secrets: list[str]) -> dict:
    """Verify a cached pre-transition ordinary GtkText reference is defunct/unreadable."""
    try:
        st = states_of(old_node)
    except Exception as exc:
        return {"defunct_or_unreachable": True, "reason": f"states raised {type(exc).__name__}"}
    try:
        ti = old_node.get_text_iface()
        if ti is not None:
            txt = Atspi.Text.get_text(ti, 0, -1)
            if isinstance(txt, str):
                for secret in forbidden_secrets:
                    if secret and secret in txt:
                        raise AssertionError(
                            "Cached pre-transition AT-SPI2 object path leaked post-transition password plaintext!"
                        )
                if "defunct" not in st and txt != "":
                    raise AssertionError(
                        f"Cached pre-transition AT-SPI2 object remained active and readable (states={st}, len={len(txt)})"
                    )
    except AssertionError:
        raise
    except Exception as exc:
        return {"defunct_or_unreachable": True, "reason": f"text read raised {type(exc).__name__}"}
    return {"defunct_or_unreachable": True, "states": st}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--bin", required=True)
    ap.add_argument("--out-json", required=True)
    args = ap.parse_args()

    Atspi.init()
    proc = subprocess.Popen(
        [args.bin, "--interactive-bus"],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        start_new_session=True,
    )
    clip_proc = None
    summary: dict = {"pid": proc.pid, "checks": {}}

    try:
        ready = proc.stdout.readline().strip()
        if ready != "READY":
            err = proc.stderr.read() if proc.stderr else ""
            raise RuntimeError(f"Probe binary failed to start: got {ready!r}, stderr={err!r}")

        _, frame = find_app_frame(proc.pid, "Lakeport Password Accessibility Probe", timeout=12.0)
        pump_glib(0.25)
        wx, wy, _, _ = get_x11_window_rect(proc.pid)
        win_origin = (wx, wy)

        # 1. Inspect Transition Field in initial ordinary mode and cache its AT-SPI2 reference & path.
        old_ordinary = find_named_text(frame, "Transition Field")
        old_path = accessible_path(old_ordinary)
        old_ti = old_ordinary.get_text_iface()
        assert old_ti is not None, "Ordinary input must expose AT-SPI Text"
        initial_text = Atspi.Text.get_text(old_ti, 0, -1)
        assert initial_text == "InitialPlain", f"Expected 'InitialPlain', got {initial_text!r}"
        summary["checks"]["initial_ordinary_path"] = old_path

        # 2. Transition ordinary -> password; verify fresh AT-SPI2 path & live event/Text redaction.
        assert send_cmd(proc, "mode password") == "ACK mode password"
        pump_glib(0.25)

        pw_node = find_named_text(frame, "Transition Field")
        pw_path = accessible_path(pw_node)
        assert pw_path != old_path, (
            f"Password transition reused stale ordinary AT-SPI2 object path: {pw_path!r}"
        )

        events: list[dict] = []

        def on_text_changed(ev):
            try:
                src_pid = ev.source.get_process_id() if ev.source else -1
            except Exception:
                src_pid = proc.pid
            if src_pid == proc.pid:
                events.append(
                    {
                        "type": str(ev.type),
                        "detail1": int(ev.detail1),
                        "detail2": int(ev.detail2),
                        "any_data": ev.any_data,
                    }
                )

        listener = Atspi.EventListener.new(on_text_changed)
        assert listener.register("object:text-changed")
        try:
            click_center(pw_node, win_origin)
            pump_glib(0.15)
            assert "focused" in states_of(pw_node), f"Transitioned password node missing focused state: {states_of(pw_node)}"

            xdotool("key", "ctrl+a", "BackSpace")
            pump_glib(0.15)
            xdotool("type", "--delay", "25", "S3cr3t!Pass")
            pump_glib(0.22)

            xdotool("key", "ctrl+a")
            pump_glib(0.12)
            deep_pw = require_deep_redacted_password_accessibility(
                pw_node, "S3cr3t!Pass", expected_len=11
            )
            assert deep_pw["selection"] == [0, 11], f"Unexpected selection after Ctrl+A: {deep_pw['selection']!r}"

            xdotool("key", "Right", "BackSpace")
            pump_glib(0.18)
            require_deep_redacted_password_accessibility(pw_node, "S3cr3t!Pas", expected_len=10)
        finally:
            listener.deregister("object:text-changed")

        ev_summary = require_redacted_text_changed_events(
            events, ["S3cr3t!Pass", "InitialPlain"], require_insert=True, require_delete=True
        )
        stale_check = assert_stale_node_cannot_leak(old_ordinary, ["S3cr3t!Pass", "S3cr3t!Pas"])
        summary["checks"]["ordinary_to_password"] = {
            "new_path": pw_path,
            "path_changed": pw_path != old_path,
            "deep": deep_pw,
            "events": ev_summary,
            "stale_ordinary_check": stale_check,
        }

        # 3. Multi-byte Unicode secret ("é秘密🔐!" = 5 codepoints) over live AT-SPI2
        assert send_cmd(proc, "unicode") == "ACK unicode"
        pump_glib(0.2)
        pw_node = find_named_text(frame, "Transition Field")
        unicode_deep = require_deep_redacted_password_accessibility(
            pw_node, "é秘密🔐!", expected_len=5
        )
        summary["checks"]["unicode_password"] = unicode_deep

        # 4. Repeat transition: password -> ordinary -> password
        assert send_cmd(proc, "mode ordinary") == "ACK mode ordinary"
        pump_glib(0.25)
        ord_again = find_named_text(frame, "Transition Field")
        ord_again_path = accessible_path(ord_again)
        assert ord_again_path != pw_path, "password -> ordinary transition should recreate accessible object"

        assert send_cmd(proc, "mode password") == "ACK mode password"
        pump_glib(0.25)
        pw_again = find_named_text(frame, "Transition Field")
        pw_again_path = accessible_path(pw_again)
        assert pw_again_path != ord_again_path, "repeat ordinary -> password transition must use fresh object path"
        require_deep_redacted_password_accessibility(pw_again, "é秘密🔐!", expected_len=5)
        stale_ord_again = assert_stale_node_cannot_leak(ord_again, ["é秘密🔐!"])
        summary["checks"]["repeat_transition"] = {
            "ord_again_path": ord_again_path,
            "pw_again_path": pw_again_path,
            "stale_check": stale_ord_again,
        }

        # 5. Vault Passcode: live typing + paste + backspace + clipboard refusal
        vault = find_named_text(frame, "Vault Passcode")
        clip_sentinel = "LP_VAULT_PASTE_7741"
        clip_proc = start_clip_setter(clip_sentinel)
        assert read_clipboard() == clip_sentinel

        vault_events: list[dict] = []

        def on_vault_changed(ev):
            try:
                src_pid = ev.source.get_process_id() if ev.source else -1
            except Exception:
                src_pid = proc.pid
            if src_pid == proc.pid:
                vault_events.append(
                    {
                        "type": str(ev.type),
                        "detail1": int(ev.detail1),
                        "detail2": int(ev.detail2),
                        "any_data": ev.any_data,
                    }
                )

        v_listener = Atspi.EventListener.new(on_vault_changed)
        assert v_listener.register("object:text-changed")
        try:
            click_center(vault, win_origin)
            pump_glib(0.15)
            xdotool("type", "--delay", "25", "Ab1!")
            pump_glib(0.18)
            xdotool("key", "ctrl+v")
            pump_glib(0.2)
            expected_total = 4 + len(clip_sentinel)
            vault_deep = require_deep_redacted_password_accessibility(
                vault, clip_sentinel, expected_len=expected_total
            )
            xdotool("key", "ctrl+a", "ctrl+c")
            pump_glib(0.15)
            assert read_clipboard() == clip_sentinel, "Vault Passcode leaked to clipboard!"
            xdotool("key", "BackSpace")
            pump_glib(0.18)
            require_deep_redacted_password_accessibility(vault, clip_sentinel, expected_len=0)
        finally:
            v_listener.deregister("object:text-changed")

        vault_ev_summary = require_redacted_text_changed_events(
            vault_events, ["Ab1!", clip_sentinel], require_insert=True, require_delete=True
        )
        summary["checks"]["vault_passcode"] = {
            "deep": vault_deep,
            "events": vault_ev_summary,
        }

        # Clean shutdown so ASan/LSan leak check runs at process exit
        assert send_cmd(proc, "quit") == "ACK quit"
        rc = proc.wait(timeout=8.0)
        stderr_txt = proc.stderr.read() if proc.stderr else ""
        if rc != 0:
            raise AssertionError(f"Probe exited with rc={rc}; stderr:\n{stderr_txt}")

        out_path = Path(args.out_json)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(json.dumps(summary, indent=2) + "\n")
        print("PASS: all live private-bus AT-SPI2 password accessibility & transition checks passed")
        return 0
    finally:
        if clip_proc is not None:
            try:
                clip_proc.terminate()
                clip_proc.wait(timeout=2)
            except Exception:
                clip_proc.kill()
        if proc.poll() is None:
            try:
                os.killpg(os.getpgid(proc.pid), signal.SIGTERM)
                proc.wait(timeout=3)
            except Exception:
                try:
                    os.killpg(os.getpgid(proc.pid), signal.SIGKILL)
                except Exception:
                    pass


if __name__ == "__main__":
    raise SystemExit(main())
