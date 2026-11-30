#!/usr/bin/env python3
"""End-to-end tests for Lakeport CLI live phase output, heartbeats, completion lines,
and `--progress=json` / `LAKEPORT_PROGRESS=json` NDJSON (`lakeport.progress/1`).
"""

import json
import os
import pathlib
import shutil
import stat
import subprocess
import sys

REPO_ROOT = pathlib.Path(__file__).resolve().parents[3]
DEFAULT_CLI = REPO_ROOT / "packages" / "lakeport-cli" / "bin" / "lakeport"
SCHEMA_ID = "lakeport.progress/1"


def parse_ndjson(stderr_text: str):
    lines = [ln for ln in stderr_text.splitlines() if ln.strip()]
    events = []
    for idx, ln in enumerate(lines, 1):
        try:
            obj = json.loads(ln)
        except json.JSONDecodeError as exc:
            raise AssertionError(f"stderr line {idx} is not valid JSON: {exc}\nLINE: {ln}\nFULL STDERR:\n{stderr_text}")
        assert obj.get("v") == 1, f"line {idx}: expected v=1, got {obj}"
        assert obj.get("schema") == SCHEMA_ID, f"line {idx}: expected schema={SCHEMA_ID}, got {obj}"
        assert isinstance(obj.get("event"), str), f"line {idx}: missing event: {obj}"
        assert isinstance(obj.get("phase"), str), f"line {idx}: missing phase: {obj}"
        assert isinstance(obj.get("elapsed_ms"), int), f"line {idx}: missing elapsed_ms: {obj}"
        assert isinstance(obj.get("ts_ms"), int) and obj["ts_ms"] > 1_500_000_000_000, f"line {idx}: bad ts_ms: {obj}"
        events.append(obj)
    return events


def assert_balanced_phases(events, label: str):
    stack = []
    prev_el = 0
    prev_ts = 0
    for ev in events:
        assert ev["elapsed_ms"] >= prev_el, f"{label}: non-monotonic elapsed_ms: {ev}"
        assert ev["ts_ms"] >= prev_ts, f"{label}: non-monotonic ts_ms: {ev}"
        prev_el = ev["elapsed_ms"]
        prev_ts = ev["ts_ms"]
        kind = ev["event"]
        if kind == "phase_start":
            stack.append(ev["phase"])
        elif kind == "phase_end":
            assert isinstance(ev.get("ok"), bool), f"{label}: phase_end missing bool ok: {ev}"
            assert isinstance(ev.get("ms"), int), f"{label}: phase_end missing int ms: {ev}"
            assert stack and stack[-1] == ev["phase"], (
                f"{label}: unbalanced phase_end {ev['phase']!r}; open stack={stack}"
            )
            stack.pop()
    assert not stack, f"{label}: unclosed phases at end: {stack}"
    assert events and events[-1]["event"] == "done", f"{label}: last event must be done, got {events[-1] if events else None}"


def make_tiny_project(root: pathlib.Path, *, broken: bool = False, with_tailwind: bool = False, with_slow_test: bool = False):
    if root.exists():
        shutil.rmtree(root)
    (root / "src").mkdir(parents=True)
    css_line = 'css = "src/app.css"\n' if with_tailwind else ""
    (root / "lakefile.toml").write_text(
        f'name = "progtest"\ndefaultTargets = ["App"]\n\n'
        f'[[lean_lib]]\nname = "App"\nsrcDir = "src"\nroots = ["App"]\n\n'
        f'[lakeport]\nentry = "App"\n{css_line}',
        encoding="utf-8",
    )
    if with_tailwind:
        (root / "src" / "app.css").write_text('@import "tailwindcss";\n', encoding="utf-8")
    if broken:
        (root / "src" / "App.lean").write_text(
            "def broken : Nat := \"not a nat\"\n",
            encoding="utf-8",
        )
    else:
        (root / "src" / "App.lp").write_text(
            "import LakeportStyle.App\n"
            "namespace App\n"
            "open LakeportStyle\n"
            "def view (_ : Unit) : StyledView Empty Unit :=\n"
            "  <div>ok</div>\n"
            "def app : StyledApp Unit Empty Empty Unit Empty where\n"
            "  initial := fun _ => ()\n"
            "  view := view\n"
            "  handleEvent := fun _ ev _ => nomatch ev\n"
            "  edit := fun _ _ _ => none\n"
            "  message := fun _ msg => nomatch msg\n"
            "  decodeNamed := fun _ _ => .error (.codec .badTag)\n"
            "  commandImage := fun _ cmd => nomatch cmd\n"
            "  appCommit := fun _ => 1\n"
            "  descriptor := \"progtest/1\"\n"
            "end App\n",
            encoding="utf-8",
        )
    if with_slow_test:
        (root / "tests").mkdir(parents=True)
        (root / "tests" / "SlowSleep.lean").write_text(
            "def main : IO Unit := do\n"
            "  IO.sleep 600\n"
            "  IO.println \"slow-test-done\"\n",
            encoding="utf-8",
        )


def make_fake_slow_tailwind(script_path: pathlib.Path):
    script_path.write_text(
        "#!/usr/bin/env bash\n"
        "set -euo pipefail\n"
        'if [[ "${1:-}" == "--help" ]]; then\n'
        '  echo "≈ tailwindcss v4.3.5"\n'
        "  exit 0\n"
        "fi\n"
        'out=""\n'
        "while [[ $# -gt 0 ]]; do\n"
        '  if [[ "$1" == "-o" ]]; then out="$2"; shift 2; else shift; fi\n'
        "done\n"
        "sleep 0.65\n"
        'printf "/* fake slow tailwind */\\n.card { display: flex; }\\n" > "$out"\n',
        encoding="utf-8",
    )
    script_path.chmod(script_path.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)


def run_cli(cli: pathlib.Path, args, env_extra=None):
    env = os.environ.copy()
    if env_extra:
        env.update(env_extra)
    return subprocess.run(
        [str(cli), *args],
        text=True,
        capture_output=True,
        env=env,
        check=False,
    )


def main():
    cli = pathlib.Path(os.environ.get("LAKEPORT_CLI_BIN", str(DEFAULT_CLI)))
    assert cli.is_file(), f"CLI binary not found: {cli}"
    work_root = pathlib.Path(
        os.environ.get(
            "LAKEPORT_PROGRESS_TEST_DIR",
            str(pathlib.Path.home() / ".cache/lakeport/tasks/agent-dx-progress-20261129/progress-e2e"),
        )
    )
    work_root.mkdir(parents=True, exist_ok=True)
    assert not str(work_root.resolve()).startswith("/dev/shm"), "Refusing /dev/shm"

    # 1. Plain `lakeport check` (text mode): additive `▶`, existing `✓`, completion line on stdout, clean stderr
    proj_ok = work_root / "proj-ok"
    make_tiny_project(proj_ok, with_slow_test=True)
    r_plain = run_cli(cli, ["check", str(proj_ok), "--target", "web", "--no-reachability"])
    assert r_plain.returncode == 0, f"plain check failed:\nSTDOUT:\n{r_plain.stdout}\nSTDERR:\n{r_plain.stderr}"
    assert r_plain.stderr.strip() == "", f"plain check should not emit NDJSON on stderr:\n{r_plain.stderr}"
    stdout_lines = [ln for ln in r_plain.stdout.splitlines() if ln.strip()]
    assert any(ln.startswith("▶ config") for ln in stdout_lines), f"missing ▶ config:\n{r_plain.stdout}"
    assert any(ln.startswith("▶ lean") for ln in stdout_lines), f"missing ▶ lean:\n{r_plain.stdout}"
    assert any("✓ lean" in ln for ln in stdout_lines), f"missing ✓ lean:\n{r_plain.stdout}"
    assert stdout_lines[-1].startswith("lakeport check: ok ("), f"bad last stdout line: {stdout_lines[-1]}"
    print("PASS: plain check output additive + completion line")

    # 2. `lakeport check --progress=json` + `LAKEPORT_PROGRESS=json`
    for label, extra_args, extra_env in [
        ("flag --progress=json", ["--progress=json"], None),
        ("env LAKEPORT_PROGRESS=json", [], {"LAKEPORT_PROGRESS": "json"}),
    ]:
        r_json = run_cli(cli, ["check", str(proj_ok), "--target", "web"] + extra_args, extra_env)
        assert r_json.returncode == 0, f"{label} failed:\nSTDOUT:\n{r_json.stdout}\nSTDERR:\n{r_json.stderr}"
        events = parse_ndjson(r_json.stderr)
        assert_balanced_phases(events, label)
        started_phases = [e["phase"] for e in events if e["event"] == "phase_start"]
        for expected in ["config", "css:load", "lower", "css:bundle", "lean", "reachability"]:
            assert expected in started_phases, f"{label}: missing phase {expected} in {started_phases}"
        done_ev = events[-1]
        assert done_ev["ok"] is True and done_ev["command"] == "check"
        assert done_ev["output_path"] is not None
        out_lines = [ln for ln in r_json.stdout.splitlines() if ln.strip()]
        assert out_lines[-1].startswith("lakeport check: ok ("), f"{label}: bad last stdout line: {out_lines[-1]}"
        print(f"PASS: check with {label} ({len(events)} NDJSON events)")

    # 3. `lakeport prepare-native --progress=json` verifies output_path + report_path on done
    r_prep = run_cli(cli, ["prepare-native", str(proj_ok), "--target", "linux", "--progress=json"])
    assert r_prep.returncode == 0, f"prepare-native failed:\nSTDOUT:\n{r_prep.stdout}\nSTDERR:\n{r_prep.stderr}"
    prep_events = parse_ndjson(r_prep.stderr)
    assert_balanced_phases(prep_events, "prepare-native")
    prep_done = prep_events[-1]
    assert prep_done["ok"] is True and prep_done["command"] == "prepare-native"
    assert prep_done["output_path"] and prep_done["output_path"].endswith("/.lakeport/native/linux")
    assert prep_done["report_path"] and prep_done["report_path"].endswith("/build-manifest.json")
    prep_lines = [ln for ln in r_prep.stdout.splitlines() if ln.strip()]
    assert prep_lines[-1].startswith("lakeport prepare-native linux: ok -> "), f"bad last stdout line: {prep_lines[-1]}"
    print(f"PASS: prepare-native --progress=json ({len(prep_events)} NDJSON events)")

    # 4. Real heartbeat during slow subprocess via fake slow Tailwind binary (`LAKEPORT_TAILWIND_BIN`)
    proj_tw = work_root / "proj-slow-tw"
    make_tiny_project(proj_tw, with_tailwind=True)
    fake_tw = work_root / "fake-slow-tailwind.sh"
    make_fake_slow_tailwind(fake_tw)
    r_tw = run_cli(
        cli,
        ["check", str(proj_tw), "--target", "web", "--no-reachability", "--progress=json"],
        {"LAKEPORT_TAILWIND_BIN": str(fake_tw), "LAKEPORT_HEARTBEAT_MS": "150"},
    )
    assert r_tw.returncode == 0, f"slow tailwind check failed:\nSTDOUT:\n{r_tw.stdout}\nSTDERR:\n{r_tw.stderr}"
    tw_events = parse_ndjson(r_tw.stderr)
    assert_balanced_phases(tw_events, "slow-tailwind")
    tw_hbs = [e for e in tw_events if e["event"] == "heartbeat" and e["phase"] == "css:load"]
    assert len(tw_hbs) >= 2, f"expected >=2 heartbeats during slow tailwind, got {tw_hbs}\nALL:{tw_events}"
    assert all(e["subprocess"] == "tailwindcss" and e["status"] == "running" for e in tw_hbs)
    assert any(ln.startswith("… css:load ") and "(tailwindcss running)" in ln for ln in r_tw.stdout.splitlines()), (
        f"missing human heartbeat line in stdout:\n{r_tw.stdout}"
    )
    print(f"PASS: real subprocess heartbeat in css:load/tailwindcss ({len(tw_hbs)} heartbeats)")

    # 5. Real heartbeat during slow `lakeport test` subprocess
    r_test = run_cli(
        cli,
        ["test", str(proj_ok), "--target", "web", "--progress=json"],
        {"LAKEPORT_HEARTBEAT_MS": "150"},
    )
    assert r_test.returncode == 0, f"slow test failed:\nSTDOUT:\n{r_test.stdout}\nSTDERR:\n{r_test.stderr}"
    test_events = parse_ndjson(r_test.stderr)
    assert_balanced_phases(test_events, "slow-test")
    test_hbs = [e for e in test_events if e["event"] == "heartbeat" and e["phase"] == "test"]
    assert len(test_hbs) >= 2, f"expected >=2 heartbeats during slow test, got {test_hbs}"
    test_lines = [ln for ln in r_test.stdout.splitlines() if ln.strip()]
    assert test_lines[-1].startswith("lakeport test: ok ("), f"bad last stdout line: {test_lines[-1]}"
    print(f"PASS: real subprocess heartbeat in lakeport test ({len(test_hbs)} heartbeats)")

    # 6. Failure path: broken Lean project with `--progress=json` still emits pure NDJSON + balanced phases + stdout failed completion line
    proj_bad = work_root / "proj-bad"
    make_tiny_project(proj_bad, broken=True)
    r_bad = run_cli(cli, ["check", str(proj_bad), "--target", "web", "--progress=json"])
    assert r_bad.returncode == 1, f"expected rc=1 for broken project, got {r_bad.returncode}"
    bad_events = parse_ndjson(r_bad.stderr)
    assert_balanced_phases(bad_events, "broken-check")
    assert any(e["event"] == "diagnostic" and e["severity"] == "error" for e in bad_events), (
        f"missing error diagnostic event: {bad_events}"
    )
    assert bad_events[-1]["ok"] is False
    bad_stdout_lines = [ln for ln in r_bad.stdout.splitlines() if ln.strip()]
    assert bad_stdout_lines and bad_stdout_lines[-1].startswith("lakeport check: failed in "), (
        f"expected failed completion line on stdout, got:\n{r_bad.stdout}"
    )
    print(f"PASS: broken project emits pure NDJSON + balanced phases + stdout failed completion line")

    shutil.rmtree(work_root, ignore_errors=True)
    print("ALL PROGRESS CLI TESTS PASSED")


if __name__ == "__main__":
    main()
