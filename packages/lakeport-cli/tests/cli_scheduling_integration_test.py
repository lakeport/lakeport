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
    env.setdefault("EMCC_CORES", "1")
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
        print("[1/7] Invalid LAKEPORT_JOBS / LAKEPORT_LEAN_JOBS refusal before disk mutation...", flush=True)
        invalid_cases = [
            ("LAKEPORT_JOBS", "0", "check", {}),
            ("LAKEPORT_JOBS", "17", "check", {}),
            ("LAKEPORT_JOBS", "abc", "check", {}),
            ("LAKEPORT_JOBS", "", "check", {}),
            ("LAKEPORT_JOBS", "0", "build-web", {}),
            ("LAKEPORT_JOBS", "0", "build-linux", {"LAKEPORT_LEAN_JOBS": "1"}),
            ("LAKEPORT_LEAN_JOBS", "0", "check", {}),
            ("LAKEPORT_LEAN_JOBS", "17", "check", {}),
            ("LAKEPORT_LEAN_JOBS", "abc", "check", {}),
            ("LAKEPORT_LEAN_JOBS", "", "check", {}),
            ("LAKEPORT_LEAN_JOBS", "0", "build-web", {}),
        ]
        invalid_results = []
        for idx, (var_name, val, mode, extra_env) in enumerate(invalid_cases):
            proj = make_project(run_dir / f"invalid-{idx}")
            overrides = dict(extra_env)
            overrides[var_name] = val
            env = clean_env(os.environ, tmp_dir, overrides)
            if mode == "check":
                cmd = [str(cli), "check", str(proj), "--no-reachability"]
            elif mode == "build-web":
                cmd = [str(cli), "build", "web", str(proj)]
            else:
                cmd = [str(cli), "build", "linux", str(proj)]
            res = run_cli_measured(cmd, env)
            assert res["returncode"] != 0, f"expected nonzero for {var_name}={val!r} ({mode}), got 0:\n{res['output']}"
            assert var_name in res["output"], f"expected {var_name} named in error for {val!r}:\n{res['output']}"
            assert not (proj / ".lakeport").exists(), f".lakeport mutated on invalid {var_name}={val!r} ({mode})"
            assert not (proj / "dist").exists(), f"dist mutated on invalid {var_name}={val!r} ({mode})"
            invalid_results.append({
                "var": var_name, "value": val, "mode": mode,
                "returncode": res["returncode"], "no_disk_mutation": True,
            })

        # Also verify build.sh rejects symlink paths resolving into /dev/shm before creating dirs.
        shm_symlink = run_dir / "shm-link"
        if shm_symlink.is_symlink() or shm_symlink.exists():
            shm_symlink.unlink()
        shm_symlink.symlink_to("/dev/shm")
        shm_probe = shm_symlink / "lakeport-cli-review-must-not-exist"
        env_shm = clean_env(os.environ, tmp_dir, {"LAKEPORT_CLI_BUILD_DIR": str(shm_probe)})
        res_shm = run_cli_measured(["bash", str(repo_root / "packages/lakeport-cli/build.sh")], env_shm)
        assert res_shm["returncode"] != 0, f"build.sh accepted /dev/shm symlink path:\n{res_shm['output']}"
        assert "refusing /dev/shm" in res_shm["output"].lower(), f"expected refusing /dev/shm error from build.sh:\n{res_shm['output']}"
        assert not Path("/dev/shm/lakeport-cli-review-must-not-exist").exists(), "build.sh created dir inside /dev/shm!"
        receipt["checks"]["invalid_env_refusal"] = {
            "pass": True,
            "cases": invalid_results,
            "build_sh_dev_shm_symlink_refused": True,
        }
        save_receipt()
        print(f"  PASS ({len(invalid_results)} invalid knob cases + build.sh /dev/shm symlink refused before disk mutation)", flush=True)

    # ------------------------------------------------------------------
    # 2. Malformed graphs rejected BEFORE any Lean subprocess
    # ------------------------------------------------------------------
    if want("graph"):
        print("[2/7] Malformed graphs (self-import, 2-cycle, missing import) rejected before subprocess...", flush=True)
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
        print("[3/7] Failing-first / slow-second real Lean wave regression (LAKEPORT_LEAN_JOBS=2)...", flush=True)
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
    # 4. Positive cold + warm web build + runtime SHA256 (honors LAKEPORT_TEST_MAX_JOBS)
    # ------------------------------------------------------------------
    web_jobs = os.environ.get("LAKEPORT_TEST_MAX_JOBS", "2")
    web_jobs_int = int(web_jobs)
    env_web_jobs = clean_env(os.environ, tmp_dir, {"LAKEPORT_JOBS": web_jobs})
    proj_web = run_dir / "web-2worker"
    manifest_path = proj_web / ".lakeport/build/web/build-manifest.json"
    if want("web") or want("precedence"):
        print(f"[4/7] Positive (LAKEPORT_JOBS={web_jobs}) cold + warm web build + runtime SHA256...", flush=True)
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
        res_web_cold = run_cli_measured([str(cli), "build", "web", str(proj_web)], env_web_jobs)
        (run_dir / "web-cold.log").write_text(res_web_cold["output"])
        assert res_web_cold["returncode"] == 0, f"cold web build failed:\n{res_web_cold['output']}"

        assert manifest_path.exists(), f"missing {manifest_path}"
        m_cold = json.loads(manifest_path.read_text())
        lean_ph = m_cold["phases"]["lean"]
        obj_ph = m_cold["phases"]["object_cache"]
        assert lean_ph["wave_plan_validated"] is True, f"wave_plan_validated not true: {lean_ph}"
        assert len(lean_ph["waves"]) >= 2, f"expected >=2 waves: {lean_ph['waves']}"
        assert lean_ph["worker_budget"] == web_jobs_int, f"expected lean worker_budget={web_jobs_int}: {lean_ph}"
        assert lean_ph["worker_budget_source"] == "env:LAKEPORT_JOBS", f"unexpected lean budget source: {lean_ph}"
        assert lean_ph["worker_budget_default_max"] == 4
        assert lean_ph["worker_budget_hard_max"] == 16
        assert lean_ph["proof_admission"]["policy"] == "lakeport-proof-admission/2"
        assert lean_ph["proof_admission"]["all_modules_admitted"] is True
        assert obj_ph["worker_budget"] == web_jobs_int, f"expected object_cache worker_budget={web_jobs_int}: {obj_ph}"
        assert obj_ph["worker_budget_source"] == "env:LAKEPORT_JOBS", f"unexpected obj budget source: {obj_ph}"

        # Verify packaged boot.mjs, dom-renderer.mjs, and hydration-scheduler.mjs SHA256
        dist_rt = proj_web / "dist/web/runtime"
        rt_sha_receipt = {}
        for rt_name in ["boot.mjs", "dom-renderer.mjs", "hydration-scheduler.mjs"]:
            src_sha = sha256_file(web_runtime_dir / rt_name)
            dst_sha = sha256_file(dist_rt / rt_name)
            manifest_sha = m_cold["phases"]["dist_web"]["runtime_sha256"][rt_name]
            assert src_sha == dst_sha == manifest_sha, (
                f"{rt_name} SHA256 mismatch: src={src_sha}, dist={dst_sha}, manifest={manifest_sha}"
            )
            rt_sha_receipt[rt_name] = dst_sha

        # Warm web build with LAKEPORT_JOBS=<web_jobs>
        res_web_warm = run_cli_measured([str(cli), "build", "web", str(proj_web)], env_web_jobs)
        (run_dir / "web-warm.log").write_text(res_web_warm["output"])
        assert res_web_warm["returncode"] == 0, f"warm web build failed:\n{res_web_warm['output']}"

        # Cache-hit path must NOT bypass admission when worker env knobs are invalid
        for var_name in ("LAKEPORT_JOBS", "LAKEPORT_LEAN_JOBS"):
            env_warm_bad = clean_env(os.environ, tmp_dir, {var_name: "0"})
            res_warm_bad = run_cli_measured([str(cli), "check", str(proj_web), "--no-reachability"], env_warm_bad)
            assert res_warm_bad["returncode"] != 0, f"warm cache-hit check bypassed invalid {var_name}=0:\n{res_warm_bad['output']}"
            assert var_name in res_warm_bad["output"], f"warm cache-hit error did not mention {var_name}:\n{res_warm_bad['output']}"

        receipt["checks"]["web_2worker_cold_warm"] = {
            "pass": True,
            "cold": {"elapsed_s": res_web_cold["elapsed_s"], "peak_child_rss_mib": res_web_cold["peak_child_rss_mib"]},
            "warm": {"elapsed_s": res_web_warm["elapsed_s"], "peak_child_rss_mib": res_web_warm["peak_child_rss_mib"]},
            "warm_cache_hit_rejects_invalid_env": True,
            "waves": lean_ph["waves"],
            "lean_worker_budget": lean_ph["worker_budget"],
            "lean_worker_budget_source": lean_ph["worker_budget_source"],
            "emcc_worker_budget": obj_ph["worker_budget"],
            "emcc_worker_budget_source": obj_ph["worker_budget_source"],
            "proof_admission_policy": lean_ph["proof_admission"]["policy"],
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
        print("[5/7] Knob precedence (LAKEPORT_JOBS=2 + LAKEPORT_LEAN_JOBS=1)...", flush=True)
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
    # 6. Positive cold + warm Linux native build + --smoke (honors LAKEPORT_TEST_MAX_JOBS)
    # ------------------------------------------------------------------
    if want("linux"):
        print(f"[6/7] Positive (LAKEPORT_JOBS={web_jobs}) cold + warm Linux native build + --smoke...", flush=True)
        proj_linux = make_project(
            run_dir / "linux-2worker",
            heading="Linux 2-Worker Scheduling",
            extra_imports="import UtilA\nimport UtilB",
            extra_files={
                "src/UtilA.lean": "namespace UtilA\ndef labelA : String := \"A\"\nend UtilA\n",
                "src/UtilB.lean": "namespace UtilB\ndef labelB : String := \"B\"\nend UtilB\n",
            },
        )
        res_lin_cold = run_cli_measured([str(cli), "build", "linux", str(proj_linux)], env_web_jobs)
        (run_dir / "linux-cold.log").write_text(res_lin_cold["output"])
        assert res_lin_cold["returncode"] == 0, f"cold linux build failed:\n{res_lin_cold['output']}"

        lin_stamp = json.loads((proj_linux / ".lakeport/build/linux/stamps/App.json").read_text())
        assert lin_stamp["schema"] == "lakeport-lean-stamp/5"
        assert lin_stamp["admission"]["policy"] == "lakeport-proof-admission/2"

        dist_linux = proj_linux / "dist/linux"
        assert dist_linux.exists(), f"missing {dist_linux}"
        exe = next(
            (p for p in dist_linux.iterdir() if p.is_file() and p.suffix == "" and os.access(p, os.X_OK)),
            None,
        )
        assert exe is not None, f"no Linux executable found in {dist_linux}"

        res_smoke = run_cli_measured(
            [str(exe), "--smoke", "--expect-text", "Linux 2-Worker Scheduling", "--click-text", "Ping"],
            env_web_jobs,
        )
        (run_dir / "linux-smoke.log").write_text(res_smoke["output"])
        assert res_smoke["returncode"] == 0, f"linux --smoke failed:\n{res_smoke['output']}"

        res_lin_warm = run_cli_measured([str(cli), "build", "linux", str(proj_linux)], env_web_jobs)
        (run_dir / "linux-warm.log").write_text(res_lin_warm["output"])
        assert res_lin_warm["returncode"] == 0, f"warm linux build failed:\n{res_lin_warm['output']}"

        receipt["checks"]["linux_2worker_cold_warm"] = {
            "pass": True,
            "jobs": web_jobs_int,
            "cold": {"elapsed_s": res_lin_cold["elapsed_s"], "peak_child_rss_mib": res_lin_cold["peak_child_rss_mib"]},
            "warm": {"elapsed_s": res_lin_warm["elapsed_s"], "peak_child_rss_mib": res_lin_warm["peak_child_rss_mib"]},
            "exe": str(exe),
            "smoke_pass": True,
            "stamp_schema": lin_stamp["schema"],
            "proof_admission_policy": lin_stamp["admission"]["policy"],
        }
        save_receipt()
        print(f"  PASS (cold={res_lin_cold['elapsed_s']}s / {res_lin_cold['peak_child_rss_mib']} MiB, "
              f"warm={res_lin_warm['elapsed_s']}s / {res_lin_warm['peak_child_rss_mib']} MiB, --smoke OK)", flush=True)

    # ------------------------------------------------------------------
    # 7. Compiled-.olean proof admission canaries, receipt tamper & HMR epoch retention
    # ------------------------------------------------------------------
    if want("admission"):
        print("[7/7] Proof admission canaries (sorry/admit/axiom/native_decide/macro/split-module/companions/extern/HMR)...", flush=True)
        adm_jobs = os.environ.get("LAKEPORT_TEST_MAX_JOBS", "2")
        env_adm = clean_env(os.environ, tmp_dir, {
            "LAKEPORT_JOBS": adm_jobs,
            "LAKEPORT_LEAN_JOBS": adm_jobs,
            "LAKEPORT_NO_SHARED_LEAN_CACHE": "1",
        })

        def make_adm_app(extra_imports="", extra_body="", heading="Adm", header_opts=""):
            return (
                f"import Hmr\nimport LakeportStyle.App\n{extra_imports}\n{header_opts}\n"
                "namespace App\nopen Lakeport.Signals LakeportStyle\n"
                f"{extra_body}\n"
                "abbrev V := StyledView Unit Unit\n"
                f"def view (_ : Unit) : V := <main><h1>{heading}</h1><button onClick={{()}}>Ping</button></main>\n"
                "def app : StyledApp Unit Empty Unit Unit Empty where\n"
                "  initial := fun _ => ()\n  view := view\n"
                "  handleEvent := fun state _ event => match event with\n"
                "    | ⟨.click, _⟩ => some (state, [])\n    | _ => none\n"
                "  edit := fun _ _ _ => none\n  message := fun _ msg => nomatch msg\n"
                "  decodeNamed := fun _ _ => .error (.codec .badTag)\n"
                "  commandImage := fun _ cmd => nomatch cmd\n  appCommit := fun _ => 0\n"
                "  descriptor := \"sched-admission/1\"\nend App\n"
            )

        init_marker = run_dir / "adm-init-side-effect.marker"
        if init_marker.exists():
            init_marker.unlink()

        adm_cases = [
            ("direct_sorry_no_warn_err", False, "sorryAx", "set_option warningAsError false", "", "theorem bad_sorry : False := by sorry", {}, None),
            ("direct_admit", False, "sorryAx", "", "", "theorem bad_admit : False := by admit", {}, None),
            ("hmr_law_sorry", False, "sorryAx", "", "", "", {},
             "namespace Hmr\ndef save (_ : Unit) : ByteArray := ByteArray.empty\ndef load (b : ByteArray) : Option Unit := if b.size == 0 then some () else none\ntheorem law (u : Unit) : load (save u) = some u := by sorry\nend Hmr\n"),
            ("imported_custom_axiom", False, "EvilAx.evil", "", "import EvilAx", "theorem bad_ax : False := EvilAx.evil",
             {"src/EvilAx.lean": "namespace EvilAx\naxiom evil : False\nend EvilAx\n"}, None),
            ("native_decide", False, "native_decide", "", "", "theorem bad_nd : (1 + 1 == 2) = true := by native_decide", {}, None),
            ("macro_sorry", False, "sorryAx", "", "", "macro \"sneaky_proof\" : tactic => `(tactic| sorry)\ntheorem bad_macro : False := by sneaky_proof", {}, None),
            ("split_module_private_sorry", False, "sorryAx", "", "import PrivMod", "def usePriv : Nat := okVal",
             {"src/PrivMod.lean": "module\npublic def okVal : Nat := 1\nprivate theorem hidden_sorry : False := by sorry\n"}, None),
            ("split_module_unused_private_axiom", False, "unused_priv_ax", "", "import PrivAxMod", "def usePrivAx : Nat := okVal",
             {"src/PrivAxMod.lean": "module\npublic def okVal : Nat := 1\nprivate axiom unused_priv_ax : False\n"}, None),
            ("transitive_unused_private_axiom", False, "deep_unused_ax", "", "import MidPrivMod", "def useDeep : Nat := okVal",
             {
                 "src/DeepPrivMod.lean": "module\npublic def deepVal : Nat := 7\nprivate axiom deep_unused_ax : False\n",
                 "src/MidPrivMod.lean": "module\npublic import DeepPrivMod\npublic def okVal : Nat := deepVal\n",
             }, None),
            ("transitive_unused_private_axiom_comment_split_import", False, "deep_unused_ax", "", "import MidPrivCommentMod", "def useDeepComment : Nat := okCommentVal",
             {
                 "src/DeepPrivMod.lean": "module\npublic def deepVal : Nat := 7\nprivate axiom deep_unused_ax : False\n",
                 "src/MidPrivCommentMod.lean": "module\npublic /- outer /- inner -/ outer -/ import DeepPrivMod\npublic def okCommentVal : Nat := deepVal\n",
             }, None),
            ("harmless_and_legit_extern", True, "", "", "import PrivCleanMod",
             "-- sorry admit native_decide Lean.ofReduceBool axiom\n/- nested sorry -/\ndef harmlessText : String := \"sorry admit native_decide\"\ndef useCleanPriv : Nat := okCleanVal\n@[extern \"lakeport_test_host_noop\"]\nopaque legitHostExtern : Nat → IO Nat\ntheorem ok_thm : 1 + 1 = 2 := rfl",
             {
                 "src/PrivCleanMod.lean": "module\npublic def okCleanVal : Nat := 1\nprivate theorem ok_priv_thm : 1 = 1 := rfl\n",
                 # Compiled and audited by ProofAudit (unimported by non-module App.lp so stock
                 # `lean` frontend does not execute its initialize hook during App elaboration;
                 # isolates ProofAudit's `loadExts=false` boundary directly).
                 "src/InitProbeMod.lean": f"def initProbeVal : Nat := 2\ninitialize IO.FS.writeFile \"{init_marker}\" \"EXECUTED\"\n",
             }, None),
        ]
        adm_case_results = []
        for label, expect_ok, expect_sub, hdr, extra_imp, extra_body, extra_files, hmr_override in adm_cases:
            pdir = make_project(run_dir / f"adm-{label}", extra_files=extra_files)
            if hmr_override is not None:
                (pdir / "src/Hmr.lean").write_text(hmr_override)
            (pdir / "src/App.lp").write_text(make_adm_app(extra_imp, extra_body, label, hdr))
            res = run_cli_measured([str(cli), "check", str(pdir), "--no-reachability"], env_adm)
            assert (res["returncode"] == 0) == expect_ok, f"admission case {label}: expected ok={expect_ok}, got rc={res['returncode']}:\n{res['output']}"
            if not expect_ok:
                assert "proof admission rejected" in res["output"].lower(), f"{label}: missing proof admission rejection:\n{res['output']}"
                assert expect_sub in res["output"], f"{label}: missing {expect_sub!r}:\n{res['output']}"
                assert not (pdir / ".lakeport/build/web/stamps/App.json").exists(), f"{label}: App stamp written on rejected proof!"
            else:
                assert not init_marker.exists(), f"{label}: InitProbeMod initialize side-effect executed during ProofAudit!"
                init_st_path = pdir / ".lakeport/build/web/stamps/InitProbeMod.json"
                assert init_st_path.exists(), f"{label}: InitProbeMod was not compiled/audited!"
                init_st = json.loads(init_st_path.read_text())
                assert init_st["admission"]["import_mode"] == "importAll=true,loadExts=false,setExporting=false"
                assert init_st["admission"]["ok"] is True
                assert init_st["admission"]["checked_constants"] >= 1
                # Direct isolated `lakeport __proof-audit` invocation on InitProbeMod.olean
                tc_cfg_path = os.environ.get("LAKEPORT_TOOLCHAIN_CONFIG", "")
                if tc_cfg_path and Path(tc_cfg_path).exists():
                    tc_lean_dir = json.loads(Path(tc_cfg_path).read_text()).get("leanTcDir", "")
                    if tc_lean_dir:
                        res_direct_pa = run_cli_measured(
                            [str(cli), "__proof-audit", str(pdir / ".lakeport/build/web/olean"),
                             str(Path(tc_lean_dir) / "lib/lean"), "InitProbeMod"],
                            env_adm,
                        )
                        assert res_direct_pa["returncode"] == 0, f"direct __proof-audit InitProbeMod failed:\n{res_direct_pa['output']}"
                        pa_env = json.loads(res_direct_pa["output"])
                        assert pa_env["schema"] == "lakeport-proof-audit-response/2"
                        assert pa_env["records"][0]["violations"] == []
                        assert not init_marker.exists(), "direct __proof-audit executed InitProbeMod initialize hook!"
                st_path = pdir / ".lakeport/build/web/stamps/App.json"
                st_json = json.loads(st_path.read_text())
                assert st_json["schema"] == "lakeport-lean-stamp/5"
                assert st_json["admission"]["policy"] == "lakeport-proof-admission/2"
                assert st_json["admission"]["trust_boundary"] == "unsigned_local_cache_receipt_not_cryptographic_certificate"
                assert st_json["admission"]["ok"] is True
                assert st_json["admission"]["non_standard_axioms"] == []
                assert len(st_json["admission"]["c_sha256"]) == 64

                # Verify split module stamp binds all 4 companions and rejects .olean.private corruption!
                priv_st_path = pdir / ".lakeport/build/web/stamps/PrivCleanMod.json"
                priv_st = json.loads(priv_st_path.read_text())
                assert priv_st["admission"]["split_module"] is True
                assert sorted(priv_st["admission"]["companions_sha256"].keys()) == ["ir", "ir.sig", "olean.private", "olean.server"]
                priv_comp_path = pdir / ".lakeport/build/web/olean/PrivCleanMod.olean.private"
                orig_priv_sha = sha256_file(priv_comp_path)
                priv_comp_path.write_bytes(b"CORRUPTED_PRIVATE_COMPANION_BYTES")
                res_priv_recheck = run_cli_measured([str(cli), "check", str(pdir), "--no-reachability"], env_adm)
                assert res_priv_recheck["returncode"] == 0, f"recheck after .olean.private corruption failed:\n{res_priv_recheck['output']}"
                assert sha256_file(priv_comp_path) == orig_priv_sha, "corrupted .olean.private was accepted via local cache hit!"

                # Verify tampering generated App.c rejects local cache hit and restores clean .c!
                app_c_path = pdir / ".lakeport/build/web/c/App.c"
                orig_c_sha = sha256_file(app_c_path)
                app_c_path.write_bytes(app_c_path.read_bytes() + b"\n/* TAMPERED_C */\n")
                res_c_recheck = run_cli_measured([str(cli), "check", str(pdir), "--no-reachability"], env_adm)
                assert res_c_recheck["returncode"] == 0, f"recheck after App.c tamper failed:\n{res_c_recheck['output']}"
                assert sha256_file(app_c_path) == orig_c_sha, "tampered App.c was accepted via local cache hit!"

                # Tamper with cached admission receipt policy -> next check must reject cache hit and rewrite valid receipt
                st_json["admission"]["policy"] = "tampered-policy/0"
                st_path.write_text(json.dumps(st_json))
                res_recheck = run_cli_measured([str(cli), "check", str(pdir), "--no-reachability"], env_adm)
                assert res_recheck["returncode"] == 0, f"recheck after receipt tamper failed:\n{res_recheck['output']}"
                st_fixed = json.loads(st_path.read_text())
                assert st_fixed["admission"]["policy"] == "lakeport-proof-admission/2", "tampered cached admission receipt was accepted without re-audit!"
            adm_case_results.append({"case": label, "expect_ok": expect_ok, "returncode": res["returncode"]})

        # Productive Lean 4.35 header syntax E2E check: nested block comments, newline-split
        # modifiers, consecutive imports on one line, single-line `module public import`,
        # guillemet identifiers, doc-comment/body boundaries, depPairs binding, and warm cache hit.
        p_hdr = make_project(
            run_dir / "adm-productive-lean435-headers",
            extra_files={
                "src/HdrModA.lean": "module\npublic def hdrA : Nat := 11\n",
                "src/HdrModB.lean": "module\npublic def hdrB : Nat := 13\n",
                "src/HdrCommentMod.lean": (
                    "module public /- outer /- inner -/ outer -/ import HdrModA\n"
                    "public def hdrCommentVal : Nat := hdrA\n"
                ),
                "src/HdrNewlineMod.lean": (
                    "module\npublic\nmeta\nimport\nHdrModB\n"
                    "public -- line comment\nimport\nHdrModA\n"
                    "public def hdrNewlineVal : Nat := hdrA\n"
                ),
                "src/HdrConsecMod.lean": (
                    "import HdrModA import «HdrModB» def hdrConsecVal : Nat := hdrA + hdrB\n"
                    "/-! module doc mentioning import FakeMod -/\n"
                    "def hdrHarmlessStr : String := \"public import FakeStr\"\n"
                ),
            },
        )
        (p_hdr / "src/App.lp").write_text(
            make_adm_app(
                "import HdrCommentMod\nimport HdrNewlineMod\nimport HdrConsecMod",
                "def useHdrs : Nat := hdrCommentVal + hdrNewlineVal + hdrConsecVal",
                "ProductiveHeaders",
            )
        )
        res_hdr_cold = run_cli_measured([str(cli), "check", str(p_hdr), "--no-reachability"], env_adm)
        assert res_hdr_cold["returncode"] == 0, f"productive Lean 4.35 header check failed:\n{res_hdr_cold['output']}"
        hdr_comment_st = json.loads((p_hdr / ".lakeport/build/web/stamps/HdrCommentMod.json").read_text())
        assert hdr_comment_st["admission"]["split_module"] is True, "single-line `module public ...` not tracked as split_module!"
        assert "HdrModA" in hdr_comment_st["deps"], f"HdrModA missing from HdrCommentMod deps: {hdr_comment_st['deps']}"
        hdr_nl_st = json.loads((p_hdr / ".lakeport/build/web/stamps/HdrNewlineMod.json").read_text())
        assert sorted(hdr_nl_st["deps"].keys()) == ["HdrModA", "HdrModB"], f"newline-split deps mismatch: {hdr_nl_st['deps']}"
        hdr_consec_st = json.loads((p_hdr / ".lakeport/build/web/stamps/HdrConsecMod.json").read_text())
        assert sorted(hdr_consec_st["deps"].keys()) == ["HdrModA", "HdrModB"], f"consecutive/guillemet deps mismatch: {hdr_consec_st['deps']}"
        res_hdr_warm = run_cli_measured([str(cli), "check", str(p_hdr), "--no-reachability"], env_adm)
        assert res_hdr_warm["returncode"] == 0, f"warm recheck on productive Lean 4.35 headers failed:\n{res_hdr_warm['output']}"
        adm_case_results.append({"case": "productive_lean435_headers_cold_warm", "expect_ok": True, "returncode": 0})

        # Verify shared cache hit also rejects corrupted .olean.private companion (isolated XDG_CACHE_HOME)
        shared_xdg = run_dir / "adm-shared-xdg"
        if shared_xdg.exists():
            shutil.rmtree(shared_xdg)
        shared_xdg.mkdir(parents=True)
        env_shared = clean_env(os.environ, tmp_dir, {
            "XDG_CACHE_HOME": str(shared_xdg),
            "LAKEPORT_JOBS": adm_jobs,
            "LAKEPORT_LEAN_JOBS": adm_jobs,
            "LAKEPORT_NO_SHARED_LEAN_CACHE": None,
        })
        p_sh1 = make_project(
            run_dir / "adm-shared-1",
            extra_files={"src/PrivSh.lean": "module\npublic def shVal : Nat := 42\nprivate theorem ok_sh : 1 = 1 := rfl\n"},
        )
        (p_sh1 / "src/App.lp").write_text(make_adm_app("import PrivSh", "def useSh : Nat := shVal", "Shared1"))
        res_sh1 = run_cli_measured([str(cli), "check", str(p_sh1), "--no-reachability"], env_shared)
        assert res_sh1["returncode"] == 0, f"shared cache populate failed:\n{res_sh1['output']}"
        sh_priv_stamp = json.loads((p_sh1 / ".lakeport/build/web/stamps/PrivSh.json").read_text())
        sh_cache_key = sh_priv_stamp["admission"]["cache_key"]
        sh_cache_dir = shared_xdg / "lakeport/shared/olean-c-cache-v1"
        sh_priv_comp = sh_cache_dir / f"{sh_cache_key}.olean.private"
        assert sh_priv_comp.exists(), f"missing shared cache companion {sh_priv_comp}"
        orig_sh_priv_sha = sha256_file(sh_priv_comp)
        sh_priv_comp.write_bytes(b"POISONED_SHARED_PRIVATE_COMPANION")
        p_sh2 = make_project(
            run_dir / "adm-shared-2",
            extra_files={"src/PrivSh.lean": "module\npublic def shVal : Nat := 42\nprivate theorem ok_sh : 1 = 1 := rfl\n"},
        )
        (p_sh2 / "src/App.lp").write_text(make_adm_app("import PrivSh", "def useSh : Nat := shVal", "Shared1"))
        res_sh2 = run_cli_measured([str(cli), "check", str(p_sh2), "--no-reachability"], env_shared)
        assert res_sh2["returncode"] == 0, f"shared cache recovery failed:\n{res_sh2['output']}"
        assert sha256_file(p_sh2 / ".lakeport/build/web/olean/PrivSh.olean.private") == orig_sh_priv_sha, (
            "poisoned shared-cache .olean.private was accepted without recompilation!"
        )

        # Verify build web rejects erased sorry before dist creation
        p_sorry = run_dir / "adm-direct_sorry_no_warn_err"
        res_sorry_web = run_cli_measured([str(cli), "build", "web", str(p_sorry)], env_adm)
        assert res_sorry_web["returncode"] != 0 and "sorryAx" in res_sorry_web["output"]
        assert not (p_sorry / "dist/web").exists(), "build web created dist/web on rejected proof"

        # Same-batch failing-proof + slow-clean-sibling settling (explicitly bounded 2 workers):
        # Batch 0 = [AaaSorry (compiles exit 0, rejected by proof admission), BbbCleanSlow (valid)]
        # Verify BbbCleanSlow settled, ZERO partial stamps published, locks free, and Wave 1 (AaaMid) never launched.
        env_adm_settle = clean_env(os.environ, tmp_dir, {
            "LAKEPORT_JOBS": "2",
            "LAKEPORT_LEAN_JOBS": "2",
            "LAKEPORT_NO_SHARED_LEAN_CACHE": "1",
        })
        bbb_clean = "\n".join(
            ["namespace BbbCleanSlow"]
            + [f"theorem t{i} (a b : Nat) : a + b + {i} = b + a + {i} := by omega" for i in range(40)]
            + ["def okVal : Nat := 9", "end BbbCleanSlow\n"]
        )
        p_batch = make_project(
            run_dir / "adm-batch-settle",
            extra_imports="import AaaMid",
            extra_files={
                "src/AaaSorry.lean": "namespace AaaSorry\ntheorem bad : False := by sorry\ndef v : Nat := 1\nend AaaSorry\n",
                "src/BbbCleanSlow.lean": bbb_clean,
                "src/AaaMid.lean": "import AaaSorry\nimport BbbCleanSlow\nnamespace AaaMid\ndef m : Nat := AaaSorry.v + BbbCleanSlow.okVal\nend AaaMid\n",
            },
        )
        res_batch = run_cli_measured([str(cli), "check", str(p_batch), "--no-reachability"], env_adm_settle)
        assert res_batch["returncode"] != 0 and "sorryAx" in res_batch["output"], f"batch proof failure expected:\n{res_batch['output']}"
        assert check_flock_free(pure_lock), "pure-compile.lock still held after proof-failed batch!"
        assert check_flock_free(lean_lock), "lean-build.lock still held after proof-failed batch!"
        bw = p_batch / ".lakeport/build/web"
        assert not (bw / "olean/AaaSorry.olean").exists(), "offending AaaSorry.olean was not removed!"
        assert not (bw / "stamps/AaaSorry.json").exists(), "offending AaaSorry stamp was written!"
        assert (bw / "olean/BbbCleanSlow.olean").exists(), "clean sibling BbbCleanSlow did not settle before return!"
        assert not (bw / "stamps/BbbCleanSlow.json").exists(), "partial stamp written for sibling in proof-failed batch!"
        assert not (bw / "olean/AaaMid.olean").exists(), "next wave AaaMid launched after proof-failed batch!"

        # Live dev HMR previous-checked-epoch retention: start clean web dev, inject sorry, verify previous wasm kept!
        p_hmr = make_project(run_dir / "adm-hmr-retention", heading="Epoch 1 Checked")
        ready_port_file = run_dir / "adm-hmr-ready.port"
        stop_flag = run_dir / "adm-hmr-stop.flag"
        hmr_log = run_dir / "adm-hmr-dev.log"
        if ready_port_file.exists():
            ready_port_file.unlink()
        if stop_flag.exists():
            stop_flag.unlink()
        hmr_log_fp = open(hmr_log, "w")
        dev_proc = subprocess.Popen(
            [str(cli), "dev", str(p_hmr), "--platform", "web", "--host", "127.0.0.1", "--port", "0",
             "--no-mcp", "--ready-port-file", str(ready_port_file), "--stop-flag-file", str(stop_flag)],
            env=env_adm,
            stdout=hmr_log_fp,
            stderr=subprocess.STDOUT,
        )
        try:
            deadline = time.monotonic() + 180.0
            while not ready_port_file.exists() and time.monotonic() < deadline:
                assert dev_proc.poll() is None, f"dev exited early ({dev_proc.returncode}):\n{hmr_log.read_text()}"
                time.sleep(0.25)
            assert ready_port_file.exists(), f"dev did not become ready:\n{hmr_log.read_text()}"
            wasm_epoch1 = p_hmr / "dist/web/wasm/app_lp2.wasm"
            assert wasm_epoch1.exists(), "missing epoch 1 dist/web/wasm/app_lp2.wasm"
            epoch1_sha = sha256_file(wasm_epoch1)

            # Inject erased sorry into App.lp and wait for HMR proof-admission rejection diagnostic
            (p_hmr / "src/App.lp").write_text(
                make_adm_app("", "theorem hmr_bad_sorry : False := by sorry", "Epoch 2 Unproved")
            )
            rejected_seen = False
            hmr_deadline = time.monotonic() + 90.0
            while time.monotonic() < hmr_deadline:
                txt = hmr_log.read_text()
                if "rebuild failed in proof-admission" in txt and "sorryAx" in txt:
                    rejected_seen = True
                    break
                assert dev_proc.poll() is None, f"dev crashed on HMR proof rejection:\n{txt}"
                time.sleep(0.25)
            assert rejected_seen, f"dev did not log proof-admission rejection on HMR sorry edit:\n{hmr_log.read_text()}"
            assert sha256_file(wasm_epoch1) == epoch1_sha, "epoch 1 dist wasm changed after rejected HMR proof!"
            assert not (p_hmr / "dist/web/__lakeport_generations/1/wasm/app_lp2.wasm").exists(), (
                "rejected HMR candidate wrote generation 1 wasm!"
            )
        finally:
            stop_flag.write_text("stop")
            try:
                dev_proc.wait(timeout=15)
            except subprocess.TimeoutExpired:
                dev_proc.terminate()
                dev_proc.wait(timeout=5)
            hmr_log_fp.close()

        receipt["checks"]["proof_admission_canaries"] = {
            "pass": True,
            "jobs": int(adm_jobs),
            "cases": adm_case_results,
            "build_web_rejected_sorry": True,
            "batch_proof_failure_settled_no_partial_stamps": True,
            "local_companion_and_c_tamper_rejected": True,
            "shared_cache_companion_tamper_rejected": True,
            "imported_initialize_not_executed": True,
            "cached_receipt_tamper_rejected": True,
            "hmr_previous_epoch_retained": True,
        }
        save_receipt()
        print(f"  PASS ({len(adm_case_results)} canaries, companion/.c local+shared tamper, init non-exec, & live HMR epoch retention)", flush=True)

    receipt["result"] = "pass"
    save_receipt()
    print(f"SCHEDULING INTEGRATION CHECKS PASSED ({len(receipt['checks'])} check group(s)). Receipt: {receipt_path}", flush=True)


if __name__ == "__main__":
    main()
