#!/usr/bin/env python3
"""Real CLI scheduling, budget precedence, graph rejection, wave settling & build integration test.

Usage:
  python3 packages/lakeport-cli/tests/cli_scheduling_integration_test.py /abs/path/to/lakeport

All temporary work and receipts are stored under disk-backed
LAKEPORT_SCHEDULING_TEST_ROOT (default: ~/.cache/lakeport/tasks/cli-scheduling-integration/integration-tests).
Refuses /dev/shm. Caps all compiler worker counts at <= 2 and runs sequentially.
"""
from pathlib import Path
import hashlib
import json
import os
import resource
import shutil
import subprocess
import sys
import tempfile
import time


def sha256_file(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def check_flock_free(lock_path: Path) -> bool:
    if not lock_path.exists():
        return True
    p = subprocess.run(["flock", "-n", str(lock_path), "-c", "true"],
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    return p.returncode == 0


def run_cli_measured(cmd: list[str], env: dict[str, str], cwd: Path | None = None) -> dict:
    """Run a subprocess via a tiny Python child wrapper so ru_maxrss reflects THIS run's peak child RSS."""
    wrapper = r"""
import json, resource, subprocess, sys, time
cmd = json.loads(sys.argv[1])
t0 = time.monotonic()
p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
dt = time.monotonic() - t0
ru = resource.getrusage(resource.RUSAGE_CHILDREN)
meta = {
    "returncode": p.returncode,
    "elapsed_s": round(dt, 3),
    "peak_child_rss_kib": ru.ru_maxrss,
    "peak_child_rss_mib": round(ru.ru_maxrss / 1024.0, 2),
}
sys.stderr.write(json.dumps(meta) + "\n")
sys.stdout.buffer.write(p.stdout)
sys.exit(0)
"""
    outer = subprocess.run(
        [sys.executable, "-c", wrapper, json.dumps(cmd)],
        env=env,
        cwd=str(cwd) if cwd else None,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    assert outer.returncode == 0, f"wrapper failed: {outer.stderr.decode(errors='replace')}"
    meta_line = outer.stderr.decode("utf-8", errors="replace").strip().splitlines()[-1]
    meta = json.loads(meta_line)
    meta["output"] = outer.stdout.decode("utf-8", errors="replace")
    return meta


BASE_LAKEFILE = """name = "sched_app"
version = "0.1.0"
[[lean_lib]]
name = "App"
srcDir = "src"
roots = ["App"]
[lakeport]
entry = "App"
app = "App.app"
hmrSave = "Hmr.save"
hmrLoad = "Hmr.load"
hmrLaw = "Hmr.law"
css = "src/app.css"
outDir = "dist"
"""

BASE_CSS = "main { width: 100%; min-height: 100vh; background: white; }\n"

BASE_HMR = """namespace Hmr
def save (_ : Unit) : ByteArray := ByteArray.empty
def load (b : ByteArray) : Option Unit := if b.size == 0 then some () else none
theorem law (u : Unit) : load (save u) = some u := by
  cases u
  rfl
end Hmr
"""

BASE_APP = """import Hmr
import LakeportStyle.App
{extra_imports}
namespace App
open Lakeport.Signals LakeportStyle
abbrev V := StyledView Unit Unit
def view (_ : Unit) : V :=
  <main><h1>{heading}</h1><button onClick={{()}}>Ping</button></main>
def app : StyledApp Unit Empty Unit Unit Empty where
  initial := fun _ => ()
  view := view
  handleEvent := fun state _ event => match event with
    | ⟨.click, _⟩ => some (state, [])
    | _ => none
  edit := fun _ _ _ => none
  message := fun _ msg => nomatch msg
  decodeNamed := fun _ _ => .error (.codec .badTag)
  commandImage := fun _ cmd => nomatch cmd
  appCommit := fun _ => 0
  descriptor := "sched-integration/1"
end App
"""


def make_project(root: Path, heading: str = "Scheduling OK", extra_imports: str = "", extra_files: dict[str, str] | None = None) -> Path:
    if root.exists():
        shutil.rmtree(root)
    (root / "src").mkdir(parents=True)
    (root / "lakefile.toml").write_text(BASE_LAKEFILE)
    (root / "src/app.css").write_text(BASE_CSS)
    (root / "src/Hmr.lean").write_text(BASE_HMR)
    (root / "src/App.lp").write_text(BASE_APP.format(extra_imports=extra_imports, heading=heading))
    for rel, content in (extra_files or {}).items():
        fp = root / rel
        fp.parent.mkdir(parents=True, exist_ok=True)
        fp.write_text(content)
    return root


def clean_env(base_env: dict[str, str], tmp_dir: Path, overrides: dict[str, str | None]) -> dict[str, str]:
    env = dict(base_env)
    env["TMPDIR"] = str(tmp_dir)
    env["TEMP"] = str(tmp_dir)
    env["TMP"] = str(tmp_dir)
    env.pop("LAKEPORT_JOBS", None)
    env.pop("LAKEPORT_LEAN_JOBS", None)
    for k, v in overrides.items():
        if v is None:
            env.pop(k, None)
        else:
            env[k] = v
    return env


def main() -> None:
    if len(sys.argv) < 2 or len(sys.argv) > 4:
        raise SystemExit(__doc__)
    cli = Path(sys.argv[1]).resolve(strict=True)
    only_steps: set[str] | None = None
    if len(sys.argv) == 4 and sys.argv[2] == "--only":
        only_steps = {s.strip() for s in sys.argv[3].split(",") if s.strip()}
    elif len(sys.argv) != 2:
        raise SystemExit(__doc__)

    def want(step: str) -> bool:
        return only_steps is None or step in only_steps

    repo_root = Path(__file__).resolve().parents[3]
    web_runtime_dir = repo_root / "packages/lakeport-cli/web-runtime"
    assert (web_runtime_dir / "boot.mjs").exists(), f"missing {web_runtime_dir / 'boot.mjs'}"
    assert (web_runtime_dir / "hydration-scheduler.mjs").exists(), f"missing {web_runtime_dir / 'hydration-scheduler.mjs'}"

    task_parent = Path(os.environ.get(
        "LAKEPORT_SCHEDULING_TEST_ROOT",
        str(Path.home() / ".cache/lakeport/tasks/cli-scheduling-integration/integration-tests"),
    )).resolve()
    if str(task_parent).startswith("/dev/shm"):
        raise SystemExit("disk-backed task storage required (refusing /dev/shm)")
    task_parent.mkdir(parents=True, exist_ok=True)
    if shutil.disk_usage(task_parent).free < 2 * 1024**3:
        raise SystemExit("insufficient disk space (< 2 GiB free)")

    run_dir = Path(tempfile.mkdtemp(prefix="sched-run-", dir=task_parent))
    tmp_dir = run_dir / "tmp"
    tmp_dir.mkdir(parents=True, exist_ok=True)
    print(f"Evidence dir: {run_dir}", flush=True)

    locks_dir = Path.home() / ".cache/lakeport/locks"
    pure_lock = locks_dir / "pure-compile.lock"
    lean_lock = locks_dir / "lean-build.lock"

    receipt: dict = {
        "schema": "lakeport.cli-scheduling-integration/1",
        "cli": str(cli),
        "cli_sha256": sha256_file(cli),
        "evidence_dir": str(run_dir),
        "note": "Single-run raw observations; NOT p50/p95 benchmarks.",
        "checks": {},
    }
    receipt_path = run_dir / "receipt.json"

    def save_receipt() -> None:
        receipt_path.write_text(json.dumps(receipt, indent=2) + "\n")

    # ------------------------------------------------------------------
    # 1. Invalid worker env knobs refused BEFORE any disk mutation
    # ------------------------------------------------------------------
    if want("invalid"):
        print("[1/6] Invalid LAKEPORT_JOBS / LAKEPORT_LEAN_JOBS refusal before disk mutation...", flush=True)
        invalid_cases = [
            ("LAKEPORT_JOBS", "0", "check"),
            ("LAKEPORT_JOBS", "17", "check"),
            ("LAKEPORT_JOBS", "abc", "check"),
            ("LAKEPORT_JOBS", "", "check"),
            ("LAKEPORT_JOBS", "0", "build-web"),
            ("LAKEPORT_LEAN_JOBS", "0", "check"),
            ("LAKEPORT_LEAN_JOBS", "17", "check"),
            ("LAKEPORT_LEAN_JOBS", "abc", "check"),
            ("LAKEPORT_LEAN_JOBS", "", "check"),
            ("LAKEPORT_LEAN_JOBS", "0", "build-web"),
        ]
        invalid_results = []
        for idx, (var_name, val, mode) in enumerate(invalid_cases):
            proj = make_project(run_dir / f"invalid-{idx}")
            env = clean_env(os.environ, tmp_dir, {var_name: val})
            cmd = [str(cli), "check", str(proj), "--no-reachability"] if mode == "check" else [str(cli), "build", "web", str(proj)]
            res = run_cli_measured(cmd, env)
            assert res["returncode"] != 0, f"expected nonzero for {var_name}={val!r} ({mode}), got 0:\n{res['output']}"
            assert var_name in res["output"], f"expected {var_name} named in error for {val!r}:\n{res['output']}"
            assert not (proj / ".lakeport").exists(), f".lakeport mutated on invalid {var_name}={val!r} ({mode})"
            assert not (proj / "dist").exists(), f"dist mutated on invalid {var_name}={val!r} ({mode})"
            invalid_results.append({
                "var": var_name, "value": val, "mode": mode,
                "returncode": res["returncode"], "no_disk_mutation": True,
            })
        receipt["checks"]["invalid_env_refusal"] = {"pass": True, "cases": invalid_results}
        save_receipt()
        print(f"  PASS ({len(invalid_results)} invalid knob cases refused before disk mutation)", flush=True)

    # ------------------------------------------------------------------
    # 2. Malformed graphs rejected BEFORE any Lean subprocess
    # ------------------------------------------------------------------
    if want("graph"):
        print("[2/6] Malformed graphs (self-import, 2-cycle, missing import) rejected before subprocess...", flush=True)
        graph_cases = [
            (
                "self-import",
                "import SelfMod",
                {"src/SelfMod.lean": "import SelfMod\ndef selfVal : Nat := 1\n"},
                "cycle",
            ),
            (
                "two-cycle",
                "import CycA",
                {
                    "src/CycA.lean": "import CycB\ndef aVal : Nat := 1\n",
                    "src/CycB.lean": "import CycA\ndef bVal : Nat := 2\n",
                },
                "cycle",
            ),
            (
                "missing-import",
                "import MissingLocalModule999",
                {},
                "unknown module",
            ),
        ]
        graph_results = []
        for label, extra_imp, extra_files, expect_substr in graph_cases:
            proj = make_project(run_dir / f"graph-{label}", extra_imports=extra_imp, extra_files=extra_files)
            env = clean_env(os.environ, tmp_dir, {"LAKEPORT_JOBS": "2"})
            res = run_cli_measured([str(cli), "check", str(proj), "--no-reachability"], env)
            assert res["returncode"] != 0, f"expected failure for {label}:\n{res['output']}"
            assert expect_substr in res["output"].lower(), f"expected {expect_substr!r} in {label} output:\n{res['output']}"
            logs_dir = proj / ".lakeport/build/web/logs"
            lean_logs = sorted(p.name for p in logs_dir.glob("lean-*.log")) if logs_dir.exists() else []
            assert lean_logs == [], f"expected zero lean subprocess logs for {label}, found {lean_logs}"
            graph_results.append({
                "case": label, "returncode": res["returncode"], "lean_subprocesses_logged": len(lean_logs),
            })
        receipt["checks"]["malformed_graphs_rejected"] = {"pass": True, "cases": graph_results}
        save_receipt()
        print(f"  PASS ({len(graph_results)} malformed graphs rejected with 0 lean subprocesses)", flush=True)

    # ------------------------------------------------------------------
    # 3. Failing-first / slow-second real Lean wave regression (LAKEPORT_LEAN_JOBS=2)
    # ------------------------------------------------------------------
    if want("settling"):
        print("[3/6] Failing-first / slow-second real Lean wave regression (LAKEPORT_LEAN_JOBS=2)...", flush=True)
        # DFS from App visits sorted deps ["AaaMid", "Hmr"], so AaaMid's deps are discovered first:
        # Wave 0 order = ["AaaFail", "BbbSlow", "CccBatchTwo", "Hmr"].
        # With LAKEPORT_LEAN_JOBS=2:
        #   - Batch 0 = [AaaFail (fails fast), BbbSlow (valid slow elaboration)]
        #   - Batch 1 = [CccBatchTwo, Hmr] -> MUST NOT launch after Batch 0 fails
        #   - Wave 1  = [AaaMid] -> MUST NOT launch after Wave 0 fails
        aaa_fail = """namespace AaaFail
def broken : Nat := definitelyMissingIdentifierForSettlingTest + 1
end AaaFail
"""
        bbb_lines = ["namespace BbbSlow"]
        for i in range(60):
            bbb_lines.append(
                f"theorem t{i} (a b c : Nat) : (a + b) + c + {i} = a + (b + c) + {i} := by omega"
            )
        bbb_lines.append("def okVal : Nat := 42")
        bbb_lines.append("end BbbSlow\n")
        bbb_slow = "\n".join(bbb_lines)
        ccc_batch2 = """namespace CccBatchTwo
def neverRunVal : Nat := 7
end CccBatchTwo
"""
        mid_src = """import AaaFail
import BbbSlow
import CccBatchTwo
namespace AaaMid
def combined : Nat := AaaFail.broken + BbbSlow.okVal + CccBatchTwo.neverRunVal
end AaaMid
"""
        proj_settle = make_project(
            run_dir / "wave-settling",
            extra_imports="import AaaMid",
            extra_files={
                "src/AaaFail.lean": aaa_fail,
                "src/BbbSlow.lean": bbb_slow,
                "src/CccBatchTwo.lean": ccc_batch2,
                "src/AaaMid.lean": mid_src,
            },
        )
        env_settle = clean_env(os.environ, tmp_dir, {
            "LAKEPORT_LEAN_JOBS": "2",
            "LAKEPORT_NO_SHARED_LEAN_CACHE": "1",
        })
        res_settle = run_cli_measured([str(cli), "check", str(proj_settle), "--no-reachability"], env_settle)
        (run_dir / "wave-settling.log").write_text(res_settle["output"])
        assert res_settle["returncode"] != 0, f"expected wave failure:\n{res_settle['output']}"
        assert "definitelyMissingIdentifierForSettlingTest" in res_settle["output"], (
            f"expected root AaaFail diagnostic preserved:\n{res_settle['output']}"
        )
        # Compile locks must be free immediately after CLI exits
        assert check_flock_free(pure_lock), "pure-compile.lock still held after failed wave!"
        assert check_flock_free(lean_lock), "lean-build.lock still held after failed wave!"
        build_web = proj_settle / ".lakeport/build/web"
        # Failed AaaFail leaves no stale .olean/.c
        assert not (build_web / "olean/AaaFail.olean").exists(), "failed AaaFail left .olean behind"
        assert not (build_web / "c/AaaFail.c").exists(), "failed AaaFail left .c behind"
        # Slow sibling BbbSlow ran in batch 0 alongside AaaFail and must have settled before return
        bbb_olean = build_web / "olean/BbbSlow.olean"
        assert bbb_olean.exists(), "slow sibling BbbSlow did not settle its compilation before return!"
        # No partial stamps published for failed batch
        assert not (build_web / "stamps/BbbSlow.json").exists(), "failed wave published partial batch stamp!"
        # Batch 1 in the SAME wave (CccBatchTwo, Hmr) must NOT have been launched
        assert not (build_web / "olean/CccBatchTwo.olean").exists(), "same-wave batch 1 (CccBatchTwo) ran after batch 0 failure!"
        assert not (build_web / "olean/Hmr.olean").exists(), "same-wave batch 1 (Hmr) ran after batch 0 failure!"
        # Next waves (AaaMid, App) must NOT have been launched
        assert not (build_web / "olean/AaaMid.olean").exists(), "next-wave AaaMid was compiled after wave-0 failure!"
        assert not (build_web / "c/AaaMid.c").exists(), "next-wave AaaMid.c was generated after wave-0 failure!"
        assert not (build_web / "olean/App.olean").exists(), "later-wave App was compiled after wave-0 failure!"
        # Verify no lingering lean worker process referencing our temp project
        ps_out = subprocess.run(["pgrep", "-af", str(proj_settle)], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        lingering = [ln for ln in ps_out.stdout.decode(errors="replace").splitlines() if "pgrep" not in ln]
        assert lingering == [], f"orphan worker processes still running after CLI exit: {lingering}"

        receipt["checks"]["failing_first_slow_second_wave"] = {
            "pass": True,
            "returncode": res_settle["returncode"],
            "elapsed_s": res_settle["elapsed_s"],
            "peak_child_rss_mib": res_settle["peak_child_rss_mib"],
            "root_error_preserved": True,
            "slow_sibling_bbb_settled_olean": bbb_olean.exists(),
            "no_partial_batch_stamps": not (build_web / "stamps/BbbSlow.json").exists(),
            "same_wave_batch1_not_launched": not (build_web / "olean/CccBatchTwo.olean").exists(),
            "next_wave_mid_not_launched": not (build_web / "olean/AaaMid.olean").exists(),
            "compile_locks_released": True,
            "lingering_processes": 0,
        }
        save_receipt()
        print(f"  PASS (elapsed={res_settle['elapsed_s']}s, peak_rss={res_settle['peak_child_rss_mib']} MiB, "
              f"BbbSlow settled, batch 1 & AaaMid not launched, locks released)", flush=True)

    # ------------------------------------------------------------------
    # 4. Precedence check & positive 2-worker cold + warm web build + boot.mjs SHA256
    # ------------------------------------------------------------------
    env_web2 = clean_env(os.environ, tmp_dir, {"LAKEPORT_JOBS": "2"})
    proj_web = run_dir / "web-2worker"
    manifest_path = proj_web / ".lakeport/build/web/build-manifest.json"
    if want("web") or want("precedence"):
        print("[4/6] Positive 2-worker (LAKEPORT_JOBS=2) cold + warm web build + runtime SHA256...", flush=True)
        # Multi-module DAG so waves have >1 module in wave 0
        make_project(
            proj_web,
            heading="Web 2-Worker Scheduling",
            extra_imports="import UtilA\nimport UtilB",
            extra_files={
                "src/UtilA.lean": "namespace UtilA\ndef labelA : String := \"A\"\nend UtilA\n",
                "src/UtilB.lean": "namespace UtilB\ndef labelB : String := \"B\"\nend UtilB\n",
            },
        )
        res_web_cold = run_cli_measured([str(cli), "build", "web", str(proj_web)], env_web2)
        (run_dir / "web-cold.log").write_text(res_web_cold["output"])
        assert res_web_cold["returncode"] == 0, f"cold web build failed:\n{res_web_cold['output']}"

        assert manifest_path.exists(), f"missing {manifest_path}"
        m_cold = json.loads(manifest_path.read_text())
        lean_ph = m_cold["phases"]["lean"]
        obj_ph = m_cold["phases"]["object_cache"]
        assert lean_ph["wave_plan_validated"] is True, f"wave_plan_validated not true: {lean_ph}"
        assert len(lean_ph["waves"]) >= 2, f"expected >=2 waves: {lean_ph['waves']}"
        assert lean_ph["worker_budget"] == 2, f"expected lean worker_budget=2: {lean_ph}"
        assert lean_ph["worker_budget_source"] == "env:LAKEPORT_JOBS", f"unexpected lean budget source: {lean_ph}"
        assert lean_ph["worker_budget_default_max"] == 4
        assert lean_ph["worker_budget_hard_max"] == 16
        assert obj_ph["worker_budget"] == 2, f"expected object_cache worker_budget=2: {obj_ph}"
        assert obj_ph["worker_budget_source"] == "env:LAKEPORT_JOBS", f"unexpected obj budget source: {obj_ph}"

        # Verify packaged boot.mjs and hydration-scheduler.mjs SHA256 against packages/lakeport-cli/web-runtime/ (dc8ddd86)
        dist_rt = proj_web / "dist/web/runtime"
        rt_sha_receipt = {}
        for rt_name in ["boot.mjs", "hydration-scheduler.mjs"]:
            src_sha = sha256_file(web_runtime_dir / rt_name)
            dst_sha = sha256_file(dist_rt / rt_name)
            manifest_sha = m_cold["phases"]["dist_web"]["runtime_sha256"][rt_name]
            assert src_sha == dst_sha == manifest_sha, (
                f"{rt_name} SHA256 mismatch: src={src_sha}, dist={dst_sha}, manifest={manifest_sha}"
            )
            rt_sha_receipt[rt_name] = dst_sha

        # Warm web build with LAKEPORT_JOBS=2
        res_web_warm = run_cli_measured([str(cli), "build", "web", str(proj_web)], env_web2)
        (run_dir / "web-warm.log").write_text(res_web_warm["output"])
        assert res_web_warm["returncode"] == 0, f"warm web build failed:\n{res_web_warm['output']}"

        receipt["checks"]["web_2worker_cold_warm"] = {
            "pass": True,
            "cold": {"elapsed_s": res_web_cold["elapsed_s"], "peak_child_rss_mib": res_web_cold["peak_child_rss_mib"]},
            "warm": {"elapsed_s": res_web_warm["elapsed_s"], "peak_child_rss_mib": res_web_warm["peak_child_rss_mib"]},
            "waves": lean_ph["waves"],
            "lean_worker_budget": lean_ph["worker_budget"],
            "lean_worker_budget_source": lean_ph["worker_budget_source"],
            "emcc_worker_budget": obj_ph["worker_budget"],
            "emcc_worker_budget_source": obj_ph["worker_budget_source"],
            "runtime_sha256": rt_sha_receipt,
        }
        save_receipt()
        print(f"  PASS (cold={res_web_cold['elapsed_s']}s / {res_web_cold['peak_child_rss_mib']} MiB, "
              f"warm={res_web_warm['elapsed_s']}s / {res_web_warm['peak_child_rss_mib']} MiB, "
              f"waves={len(lean_ph['waves'])}, runtime SHA256 matched)", flush=True)

    # ------------------------------------------------------------------
    # 5. Precedence: LAKEPORT_JOBS=2 + LAKEPORT_LEAN_JOBS=1
    # ------------------------------------------------------------------
    if want("precedence"):
        print("[5/6] Knob precedence (LAKEPORT_JOBS=2 + LAKEPORT_LEAN_JOBS=1)...", flush=True)
        env_prec = clean_env(os.environ, tmp_dir, {"LAKEPORT_JOBS": "2", "LAKEPORT_LEAN_JOBS": "1"})
        res_prec = run_cli_measured([str(cli), "build", "web", str(proj_web)], env_prec)
        (run_dir / "web-precedence.log").write_text(res_prec["output"])
        assert res_prec["returncode"] == 0, f"precedence web build failed:\n{res_prec['output']}"
        m_prec = json.loads(manifest_path.read_text())
        assert m_prec["phases"]["lean"]["worker_budget"] == 1
        assert m_prec["phases"]["lean"]["worker_budget_source"] == "env:LAKEPORT_LEAN_JOBS"
        assert m_prec["phases"]["object_cache"]["worker_budget"] == 2
        assert m_prec["phases"]["object_cache"]["worker_budget_source"] == "env:LAKEPORT_JOBS"
        receipt["checks"]["knob_precedence"] = {
            "pass": True,
            "elapsed_s": res_prec["elapsed_s"],
            "peak_child_rss_mib": res_prec["peak_child_rss_mib"],
            "lean_worker_budget": m_prec["phases"]["lean"]["worker_budget"],
            "lean_worker_budget_source": m_prec["phases"]["lean"]["worker_budget_source"],
            "emcc_worker_budget": m_prec["phases"]["object_cache"]["worker_budget"],
            "emcc_worker_budget_source": m_prec["phases"]["object_cache"]["worker_budget_source"],
        }
        save_receipt()
        print("  PASS (Lean=1 via env:LAKEPORT_LEAN_JOBS, emcc=2 via env:LAKEPORT_JOBS)", flush=True)

    # ------------------------------------------------------------------
    # 6. Positive 2-worker (LAKEPORT_JOBS=2) cold + warm Linux native build + --smoke
    # ------------------------------------------------------------------
    if want("linux"):
        print("[6/6] Positive 2-worker (LAKEPORT_JOBS=2) cold + warm Linux native build + --smoke...", flush=True)
        proj_linux = make_project(
            run_dir / "linux-2worker",
            heading="Linux 2-Worker Scheduling",
            extra_imports="import UtilA\nimport UtilB",
            extra_files={
                "src/UtilA.lean": "namespace UtilA\ndef labelA : String := \"A\"\nend UtilA\n",
                "src/UtilB.lean": "namespace UtilB\ndef labelB : String := \"B\"\nend UtilB\n",
            },
        )
        res_lin_cold = run_cli_measured([str(cli), "build", "linux", str(proj_linux)], env_web2)
        (run_dir / "linux-cold.log").write_text(res_lin_cold["output"])
        assert res_lin_cold["returncode"] == 0, f"cold linux build failed:\n{res_lin_cold['output']}"

        dist_linux = proj_linux / "dist/linux"
        assert dist_linux.exists(), f"missing {dist_linux}"
        exe = next(
            (p for p in dist_linux.iterdir() if p.is_file() and p.suffix == "" and os.access(p, os.X_OK)),
            None,
        )
        assert exe is not None, f"no Linux executable found in {dist_linux}"

        res_smoke = run_cli_measured(
            [str(exe), "--smoke", "--expect-text", "Linux 2-Worker Scheduling", "--click-text", "Ping"],
            env_web2,
        )
        (run_dir / "linux-smoke.log").write_text(res_smoke["output"])
        assert res_smoke["returncode"] == 0, f"linux --smoke failed:\n{res_smoke['output']}"

        res_lin_warm = run_cli_measured([str(cli), "build", "linux", str(proj_linux)], env_web2)
        (run_dir / "linux-warm.log").write_text(res_lin_warm["output"])
        assert res_lin_warm["returncode"] == 0, f"warm linux build failed:\n{res_lin_warm['output']}"

        receipt["checks"]["linux_2worker_cold_warm"] = {
            "pass": True,
            "cold": {"elapsed_s": res_lin_cold["elapsed_s"], "peak_child_rss_mib": res_lin_cold["peak_child_rss_mib"]},
            "warm": {"elapsed_s": res_lin_warm["elapsed_s"], "peak_child_rss_mib": res_lin_warm["peak_child_rss_mib"]},
            "exe": str(exe),
            "smoke_pass": True,
        }
        save_receipt()
        print(f"  PASS (cold={res_lin_cold['elapsed_s']}s / {res_lin_cold['peak_child_rss_mib']} MiB, "
              f"warm={res_lin_warm['elapsed_s']}s / {res_lin_warm['peak_child_rss_mib']} MiB, --smoke OK)", flush=True)

    receipt["result"] = "pass"
    save_receipt()
    print(f"SCHEDULING INTEGRATION CHECKS PASSED ({len(receipt['checks'])} check group(s)). Receipt: {receipt_path}", flush=True)


if __name__ == "__main__":
    main()
