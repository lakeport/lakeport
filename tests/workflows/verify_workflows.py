#!/usr/bin/env python3
"""Lightweight behavioral verification for Lakeport CI and release workflows.

Parses `.github/workflows/ci.yml` and `.github/workflows/release-cli.yml` as YAML,
evaluates their boolean `if:` expressions with a bounded subset evaluator
(`startsWith`, `||`, `&&`, `==`, `!=`, `!` — NOT full GitHub-hosted Actions
runtime parity: no implicit `success()` wrapper, case-insensitive string
comparison, or GHA type coercion), validates shell syntax (`bash -n`), and
executes extracted workflow step scripts inside an isolated disk-backed
temporary directory with a stubbed `npm` binary.

With `--execute-ci-motion`, also executes the verbatim native motion ASan/UBSan
runtime test steps and standalone Node web motion step extracted from `ci.yml`.
"""

from __future__ import annotations

import argparse
import json
import os
import pathlib
import re
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile
from typing import Any

try:
    import yaml
except ModuleNotFoundError as exc:
    raise SystemExit(
        "PyYAML (python3-yaml) is required to run verify_workflows.py: "
        "install python3-yaml or PyYAML before running workflow verification."
    ) from exc

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
CI_WORKFLOW = REPO_ROOT / ".github" / "workflows" / "ci.yml"
RELEASE_WORKFLOW = REPO_ROOT / ".github" / "workflows" / "release-cli.yml"
EXPECTED_TARGETS = ("linux-x64", "linux-arm64", "darwin-arm64", "darwin-x64", "win32-x64")


# ---------------------------------------------------------------------------
# Minimal GitHub Actions boolean `if:` expression parser & evaluator
# ---------------------------------------------------------------------------

TOKEN_RE = re.compile(
    r"""
    \s*(?:
        (?P<LPAREN>\() |
        (?P<RPAREN>\)) |
        (?P<COMMA>,) |
        (?P<OR>\|\|) |
        (?P<AND>&&) |
        (?P<EQ>==) |
        (?P<NE>!=) |
        (?P<NOT>!) |
        (?P<STR>'(?:[^']|'')*') |
        (?P<IDENT>[A-Za-z_][A-Za-z0-9_.-]*)
    )
    """,
    re.VERBOSE,
)


def tokenize_gha_expr(expr: str) -> list[tuple[str, str]]:
    tokens: list[tuple[str, str]] = []
    pos = 0
    while pos < len(expr):
        if expr[pos].isspace():
            pos += 1
            continue
        m = TOKEN_RE.match(expr, pos)
        if not m:
            raise ValueError(f"Unsupported token in GHA expression at {pos}: {expr[pos:]!r}")
        kind = m.lastgroup
        assert kind is not None
        tokens.append((kind, m.group(kind)))
        pos = m.end()
    return tokens


class GhaExprParser:
    def __init__(self, expr: str, ctx: dict[str, Any]) -> None:
        self.tokens = tokenize_gha_expr(expr)
        self.pos = 0
        self.ctx = ctx

    def peek(self) -> tuple[str, str] | None:
        return self.tokens[self.pos] if self.pos < len(self.tokens) else None

    def consume(self, expected: str | None = None) -> tuple[str, str]:
        tok = self.peek()
        if tok is None:
            raise ValueError(f"Unexpected end of expression (expected {expected})")
        if expected is not None and tok[0] != expected:
            raise ValueError(f"Expected {expected}, got {tok}")
        self.pos += 1
        return tok

    def parse(self) -> Any:
        val = self.parse_or()
        if self.peek() is not None:
            raise ValueError(f"Trailing tokens: {self.tokens[self.pos:]}")
        return val

    def parse_or(self) -> Any:
        val = self.parse_and()
        while self.peek() and self.peek()[0] == "OR":
            self.consume("OR")
            rhs = self.parse_and()
            val = bool(val) or bool(rhs)
        return val

    def parse_and(self) -> Any:
        val = self.parse_cmp()
        while self.peek() and self.peek()[0] == "AND":
            self.consume("AND")
            rhs = self.parse_cmp()
            val = bool(val) and bool(rhs)
        return val

    def parse_cmp(self) -> Any:
        val = self.parse_unary()
        while self.peek() and self.peek()[0] in ("EQ", "NE"):
            op = self.consume()[0]
            rhs = self.parse_unary()
            val = (val == rhs) if op == "EQ" else (val != rhs)
        return val

    def parse_unary(self) -> Any:
        if self.peek() and self.peek()[0] == "NOT":
            self.consume("NOT")
            return not bool(self.parse_unary())
        return self.parse_primary()

    def parse_primary(self) -> Any:
        tok = self.peek()
        if tok is None:
            raise ValueError("Unexpected end of expression")
        kind, text = tok
        if kind == "LPAREN":
            self.consume("LPAREN")
            val = self.parse_or()
            self.consume("RPAREN")
            return val
        if kind == "STR":
            self.consume("STR")
            return text[1:-1].replace("''", "'")
        if kind == "IDENT":
            self.consume("IDENT")
            if self.peek() and self.peek()[0] == "LPAREN":
                self.consume("LPAREN")
                args: list[Any] = []
                if self.peek() and self.peek()[0] != "RPAREN":
                    args.append(self.parse_or())
                    while self.peek() and self.peek()[0] == "COMMA":
                        self.consume("COMMA")
                        args.append(self.parse_or())
                self.consume("RPAREN")
                return self.call_fn(text, args)
            if text == "true":
                return True
            if text == "false":
                return False
            if text == "null":
                return None
            return self.lookup(text)
        raise ValueError(f"Unexpected token {tok}")

    def lookup(self, dotted: str) -> Any:
        cur: Any = self.ctx
        for part in dotted.split("."):
            if isinstance(cur, dict) and part in cur:
                cur = cur[part]
            else:
                return ""
        return cur

    def call_fn(self, name: str, args: list[Any]) -> Any:
        if name == "startsWith":
            if len(args) != 2:
                raise ValueError("startsWith expects 2 args")
            return str(args[0] or "").startswith(str(args[1] or ""))
        raise ValueError(f"Unsupported GHA function: {name}")


def eval_gha_if(expr: str, ctx: dict[str, Any]) -> bool:
    return bool(GhaExprParser(expr, ctx).parse())


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------


def load_workflow(path: pathlib.Path) -> dict[str, Any]:
    data = yaml.safe_load(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict) or "jobs" not in data:
        raise AssertionError(f"Invalid workflow YAML: {path}")
    return data


def find_step(job: dict[str, Any], *, step_id: str | None = None, name: str | None = None) -> dict[str, Any]:
    for step in job.get("steps", []):
        if step_id is not None and step.get("id") == step_id:
            return step
        if name is not None and step.get("name") == name:
            return step
    raise AssertionError(f"Step not found (id={step_id!r}, name={name!r})")


def parse_github_output(path: pathlib.Path) -> dict[str, str]:
    out: dict[str, str] = {}
    if not path.is_file():
        return out
    for line in path.read_text(encoding="utf-8").splitlines():
        if "=" in line:
            k, v = line.split("=", 1)
            out[k] = v
    return out


def run_bash_script(
    script: str,
    *,
    env: dict[str, str],
    cwd: pathlib.Path = REPO_ROOT,
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["bash", "-e", "-c", script],
        cwd=str(cwd),
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )


def ensure_non_shm(path: pathlib.Path) -> None:
    resolved = str(path.resolve())
    if resolved == "/dev/shm" or resolved.startswith("/dev/shm/"):
        raise AssertionError(f"Refusing /dev/shm work path: {resolved}")


def check_shell_syntax(wf_name: str, wf: dict[str, Any]) -> int:
    checked = 0
    expr_re = re.compile(r"\$\{\{[^}]+\}\}")
    for job_id, job in wf["jobs"].items():
        if not isinstance(job.get("timeout-minutes"), int) or not (1 <= job["timeout-minutes"] <= 60):
            raise AssertionError(f"{wf_name}:{job_id} must declare bounded timeout-minutes (1..60)")
        for idx, step in enumerate(job.get("steps", [])):
            run_body = step.get("run")
            if not run_body:
                continue
            shell = step.get("shell", "bash")
            if shell not in ("bash", "sh"):
                continue
            # Substitute GHA expressions with safe placeholder tokens only for syntax check.
            sanitized = expr_re.sub("GHA_EXPR_PLACEHOLDER", run_body)
            res = subprocess.run(
                ["bash", "-n"],
                input=sanitized,
                text=True,
                capture_output=True,
                check=False,
            )
            if res.returncode != 0:
                raise AssertionError(
                    f"bash -n failed for {wf_name}:{job_id} step #{idx + 1} ({step.get('name')}):\n{res.stderr}"
                )
            checked += 1
    return checked


# ---------------------------------------------------------------------------
# CI workflow checks
# ---------------------------------------------------------------------------


def verify_ci_workflow(ci: dict[str, Any], work_dir: pathlib.Path, execute_motion: bool) -> list[str]:
    results: list[str] = []
    jobs = ci["jobs"]

    # 1. Verify scripts-and-manifests wires workflow verification and referenced scripts exist.
    scripts_job = jobs["scripts-and-manifests"]
    verify_step = find_step(scripts_job, step_id="verify_workflows")
    if "tests/workflows/verify_workflows.py" not in verify_step.get("run", ""):
        raise AssertionError("scripts-and-manifests verify_workflows step does not invoke verify_workflows.py")

    syntax_step = find_step(scripts_job, name="Validate shell scripts syntax")
    for line in syntax_step["run"].splitlines():
        line = line.strip()
        if line.startswith("bash -n "):
            rel = line.split("bash -n ", 1)[1].strip()
            if not (REPO_ROOT / rel).is_file():
                raise AssertionError(f"CI references missing shell script: {rel}")

    docs_step = find_step(scripts_job, step_id="docs_hygiene")
    if "if" in docs_step:
        raise AssertionError(f"scripts-and-manifests docs_hygiene step must run unconditionally: {docs_step['if']!r}")
    docs_run = docs_step.get("run", "")
    if "${{" in docs_run:
        raise AssertionError("scripts-and-manifests docs_hygiene step must not interpolate inline GHA expressions")

    docs_cmds: list[list[str]] = []
    for raw_line in docs_run.splitlines():
        stripped = raw_line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        lexer = shlex.shlex(stripped, posix=True, punctuation_chars=True)
        lexer.whitespace_split = True
        docs_cmds.append(list(lexer))

    checker_cmd: list[str] | None = None
    test_cmd: list[str] | None = None
    for argv in docs_cmds:
        if len(argv) >= 2 and argv[0] in ("python3", "python") and argv[1] == "scripts/check-docs-hygiene.py":
            if len(argv) != 4 or set(argv[2:]) != {"--strict-baseline", "--check-fragments"}:
                raise AssertionError(
                    f"docs_hygiene check command must pass only --strict-baseline and --check-fragments: {argv!r}"
                )
            checker_cmd = argv
        elif argv in (["python3", "scripts/test-check-docs-hygiene.py"], ["python", "scripts/test-check-docs-hygiene.py"]):
            test_cmd = argv
        else:
            raise AssertionError(f"Unexpected command in scripts-and-manifests docs_hygiene step: {argv!r}")

    if checker_cmd is None or test_cmd is None:
        raise AssertionError(
            "scripts-and-manifests docs_hygiene step must run both scripts/check-docs-hygiene.py "
            "(--strict-baseline --check-fragments) and scripts/test-check-docs-hygiene.py"
        )
    for rel in (
        "scripts/check-docs-hygiene.py",
        "scripts/test-check-docs-hygiene.py",
        "scripts/docs-hygiene-baseline.json",
    ):
        if not (REPO_ROOT / rel).is_file():
            raise AssertionError(f"CI docs_hygiene references missing file: {rel}")

    docs_fx_root = work_dir / "docs-hygiene-fixtures"
    if docs_fx_root.exists():
        shutil.rmtree(docs_fx_root)
    docs_fx_root.mkdir(parents=True, exist_ok=True)

    def make_docs_fixture(name: str, files: dict[str, str], missing_links: list[dict[str, Any]]) -> pathlib.Path:
        fx = docs_fx_root / name
        fx.mkdir(parents=True, exist_ok=True)
        for rel, content in files.items():
            target = fx / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(content, encoding="utf-8")
        baseline_file = fx / "scripts" / "docs-hygiene-baseline.json"
        baseline_file.parent.mkdir(parents=True, exist_ok=True)
        baseline_file.write_text(
            json.dumps(
                {
                    "schema": "lakeport.docs-hygiene-baseline/1",
                    "source_baseline_sha": "workflow-verify-fixture",
                    "missing_links": missing_links,
                    "duplicate_prefixes": {},
                },
                indent=2,
            )
            + "\n",
            encoding="utf-8",
        )
        return fx

    docs_env = os.environ.copy()
    docs_env["TMPDIR"] = str(docs_fx_root)
    negative_fixtures = (
        (
            "bad-missing-link",
            {"README.md": "# Root\n", "docs/page.md": "# Page\n\nSee [broken](./missing.md).\n"},
            [],
            "FAIL:",
        ),
        (
            "bad-fragment",
            {
                "README.md": "# Root\n",
                "docs/page.md": "# Page\n\nSee [bad anchor](target.md#nonexistent-anchor).\n",
                "docs/target.md": "# Target\n\n## Real Heading\n",
            },
            [],
            "missing_fragment",
        ),
        (
            "stale-baseline",
            {"README.md": "# Root\n", "docs/page.md": "# Page\n"},
            [{"file": "docs/page.md", "target": "./removed.md", "reason": "missing", "count": 1}],
            "--strict-baseline",
        ),
    )
    for fx_name, fx_files, fx_missing, expected_marker in negative_fixtures:
        fx_dir = make_docs_fixture(fx_name, fx_files, fx_missing)
        proc = subprocess.run(
            [sys.executable, str(REPO_ROOT / checker_cmd[1]), *checker_cmd[2:], "--repo-root", str(fx_dir)],
            cwd=str(REPO_ROOT),
            env=docs_env,
            capture_output=True,
            text=True,
            check=False,
        )
        if proc.returncode != 1 or expected_marker not in proc.stdout:
            raise AssertionError(
                f"Extracted CI docs_hygiene command failed to reject {fx_name} "
                f"(rc={proc.returncode}, expected {expected_marker!r}):\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}"
            )
    results.append(
        "ci.yml scripts-and-manifests docs_hygiene references verified and extracted checker rejected "
        "missing-link, missing-fragment, and stale-baseline fixtures"
    )

    # 2. Verify c-sanitizers honesty: compile-only cli_ffi + real runtime motion ASan/UBSan tests.
    csan = jobs["c-sanitizers"]
    csan_name = csan.get("name", "")
    if "Compile Check" not in csan_name or "Motion" not in csan_name:
        raise AssertionError(f"c-sanitizers job name should accurately reflect runtime motion + compile check: {csan_name!r}")

    core_step = find_step(csan, step_id="motion_core_san")
    plugin_step = find_step(csan, step_id="motion_plugin_san")
    ffi_step = find_step(csan, step_id="cli_ffi_compile")

    for label, step, required_paths in (
        (
            "motion_core_san",
            core_step,
            [
                "packages/lakeport-native-motion/src/lp_gesture_spring.c",
                "packages/lakeport-native-motion/tests/test_lp_gesture_spring.c",
            ],
        ),
        (
            "motion_plugin_san",
            plugin_step,
            [
                "packages/lakeport-virtual/native/linux/lp_gesture_spring_plugin.c",
                "packages/lakeport-native-motion/tests/test_lp_gesture_spring_plugin.c",
            ],
        ),
    ):
        body = step["run"]
        if "${{" in body:
            raise AssertionError(f"{label} should use env vars rather than inline GHA expressions")
        if "-fsanitize=address,undefined" not in body:
            raise AssertionError(f"{label} missing -fsanitize=address,undefined")
        if " -c " in body:
            raise AssertionError(f"{label} must compile and execute, not compile-only (-c)")
        if '"$out"' not in body:
            raise AssertionError(f"{label} must execute compiled sanitizer binary")
        for rel in required_paths:
            if rel not in body:
                raise AssertionError(f"{label} missing source/test {rel}")
            if not (REPO_ROOT / rel).is_file():
                raise AssertionError(f"{label} references missing file {rel}")

    if "compile-only" not in ffi_step.get("name", "").lower():
        raise AssertionError(f"cli_ffi_compile step must clearly state compile-only: {ffi_step.get('name')!r}")
    if " -c " not in ffi_step["run"] or "packages/lakeport-cli/c/cli_ffi.c" not in ffi_step["run"]:
        raise AssertionError("cli_ffi_compile step must compile-check packages/lakeport-cli/c/cli_ffi.c with -c")
    if not (REPO_ROOT / "packages/lakeport-cli/c/cli_ffi.c").is_file():
        raise AssertionError("Missing packages/lakeport-cli/c/cli_ffi.c")

    # 3. Verify standalone web motion test job exists and targets the real standalone test.
    web_job = jobs["web-motion-standalone"]
    web_step = find_step(web_job, step_id="web_motion_test")
    if "packages/lakeport-web/tests/motion_virtual_test.mjs" not in web_step["run"]:
        raise AssertionError("web-motion-standalone must run packages/lakeport-web/tests/motion_virtual_test.mjs")
    if not (REPO_ROOT / "packages/lakeport-web/tests/motion_virtual_test.mjs").is_file():
        raise AssertionError("Missing packages/lakeport-web/tests/motion_virtual_test.mjs")

    results.append("ci.yml structure, timeouts, file existence, and job-scope honesty verified")

    if execute_motion:
        run_tmp = work_dir / "ci-motion-runner-temp"
        run_tmp.mkdir(parents=True, exist_ok=True)
        base_env = os.environ.copy()
        base_env["RUNNER_TEMP"] = str(run_tmp)
        base_env["TMPDIR"] = str(run_tmp)

        for label, step in (
            ("ci:c-sanitizers/motion_core_san", core_step),
            ("ci:c-sanitizers/motion_plugin_san", plugin_step),
            ("ci:web-motion-standalone/web_motion_test", web_step),
        ):
            proc = run_bash_script(step["run"], env=base_env, cwd=REPO_ROOT)
            if proc.returncode != 0:
                raise AssertionError(
                    f"Extracted CI step {label} failed (rc={proc.returncode}):\n"
                    f"STDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}"
                )
            first_pass = [ln for ln in proc.stdout.splitlines() if "[PASS]" in ln]
            summary = first_pass[-1] if first_pass else proc.stdout.strip().splitlines()[-1]
            results.append(f"executed verbatim {label}: {summary}")

    return results


# ---------------------------------------------------------------------------
# Release workflow checks (conditions + verbatim script execution)
# ---------------------------------------------------------------------------


def make_fake_npm_bin(bin_dir: pathlib.Path, log_path: pathlib.Path, fail_on: str | None = None) -> None:
    bin_dir.mkdir(parents=True, exist_ok=True)
    npm_path = bin_dir / "npm"
    fail_snippet = ""
    if fail_on:
        fail_snippet = f'if [[ "$*" == *"{fail_on}"* ]]; then echo "simulated npm publish failure on {fail_on}" >&2; exit 42; fi\n'
    npm_path.write_text(
        f"#!/usr/bin/env bash\n"
        f"set -euo pipefail\n"
        f'printf "%s\\n" "$*" >> "{log_path}"\n'
        f"{fail_snippet}",
        encoding="utf-8",
    )
    npm_path.chmod(npm_path.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)


def populate_tarballs(
    artifacts_dir: pathlib.Path,
    *,
    version: str = "1.2.3",
    omit_targets: set[str] | None = None,
    include_meta: bool = True,
    extra_meta: bool = False,
    include_create: bool = True,
) -> None:
    omit_targets = omit_targets or set()
    for target in EXPECTED_TARGETS:
        if target in omit_targets:
            continue
        npm_dir = artifacts_dir / f"release-{target}" / "npm"
        npm_dir.mkdir(parents=True, exist_ok=True)
        (npm_dir / f"lakeport-cli-{target}-{version}.tgz").write_bytes(b"tarball")
        if target == "linux-x64":
            if include_meta:
                (npm_dir / f"lakeport-{version}.tgz").write_bytes(b"tarball")
            if extra_meta:
                (npm_dir / f"lakeport-{version}-dup.tgz").write_bytes(b"tarball")
            if include_create:
                (npm_dir / f"create-lakeport-{version}.tgz").write_bytes(b"tarball")


def verify_release_workflow(rel: dict[str, Any], work_dir: pathlib.Path) -> list[str]:
    results: list[str] = []
    jobs = rel["jobs"]

    # 0. Verify job graph, output wiring, and build-cli matrix parity with publish-npm targets.
    if jobs["publish-release"].get("needs") != "build-cli":
        raise AssertionError("publish-release must depend on build-cli")
    if jobs["publish-npm"].get("needs") != "publish-release":
        raise AssertionError("publish-npm must depend on publish-release")

    matrix_targets = tuple(entry["target"] for entry in jobs["build-cli"]["strategy"]["matrix"]["include"])
    if matrix_targets != EXPECTED_TARGETS:
        raise AssertionError(f"build-cli matrix targets {matrix_targets} differ from expected {EXPECTED_TARGETS}")

    pub_rel_outputs = jobs["publish-release"].get("outputs", {})
    for key in ("release_mode", "github_release_status", "npm_publish_requested", "npm_publish_expected_status"):
        if key not in pub_rel_outputs:
            raise AssertionError(f"publish-release missing required job output {key!r}")

    pub_npm_outputs = jobs["publish-npm"].get("outputs", {})
    for key in ("publish_status", "publish_reason", "published_count"):
        if key not in pub_npm_outputs:
            raise AssertionError(f"publish-npm missing required job output {key!r}")

    # 1. Evaluate actual GitHub Actions `if:` expressions across trigger matrix.
    pub_npm_if = jobs["publish-npm"]["if"]
    gh_rel_step = find_step(jobs["publish-release"], step_id="gh_release")
    gh_rel_if = gh_rel_step["if"]

    cases = [
        ("tag push v1.2.3", {"github": {"event_name": "push", "ref": "refs/tags/v1.2.3"}, "inputs": {}}, True, True),
        ("branch push main", {"github": {"event_name": "push", "ref": "refs/heads/main"}, "inputs": {}}, False, False),
        (
            "dispatch build-only on main (publish_npm=false)",
            {"github": {"event_name": "workflow_dispatch", "ref": "refs/heads/main"}, "inputs": {"publish_npm": False}},
            False,
            False,
        ),
        (
            "dispatch build-only on tag v1.2.3 (publish_npm=false)",
            {"github": {"event_name": "workflow_dispatch", "ref": "refs/tags/v1.2.3"}, "inputs": {"publish_npm": False}},
            False,
            False,
        ),
        (
            "dispatch publish_npm=true on main",
            {"github": {"event_name": "workflow_dispatch", "ref": "refs/heads/main"}, "inputs": {"publish_npm": True}},
            False,
            True,
        ),
        (
            "dispatch publish_npm=true on tag v1.2.3",
            {"github": {"event_name": "workflow_dispatch", "ref": "refs/tags/v1.2.3"}, "inputs": {"publish_npm": True}},
            False,
            True,
        ),
    ]
    for label, ctx, expect_gh_rel, expect_pub_npm in cases:
        got_gh = eval_gha_if(gh_rel_if, ctx)
        got_npm = eval_gha_if(pub_npm_if, ctx)
        if got_gh != expect_gh_rel:
            raise AssertionError(f"{label}: gh_release if={gh_rel_if!r} -> {got_gh}, expected {expect_gh_rel}")
        if got_npm != expect_pub_npm:
            raise AssertionError(f"{label}: publish-npm if={pub_npm_if!r} -> {got_npm}, expected {expect_pub_npm}")
    results.append("release-cli.yml GHA subset if: expressions verified across 6 trigger modes")

    # 2. Execute verbatim `ver` step from build-cli.
    ver_script = find_step(jobs["build-cli"], step_id="ver")["run"]
    ver_dir = work_dir / "ver"
    ver_dir.mkdir(parents=True, exist_ok=True)
    for idx, (inp_ver, ref_name, expect_ok, expect_out) in enumerate(
        [
            ("1.2.3", "main", True, "1.2.3"),
            ("1.2.3-rc.1+build.7", "main", True, "1.2.3-rc.1+build.7"),
            ("", "v2.0.0", True, "2.0.0"),
            ("not-a-version", "main", False, None),
            ("1.2", "main", False, None),
            ("1.2.3;echo pwn", "main", False, None),
            ("", "main", False, None),
        ]
    ):
        gh_out = ver_dir / f"out_{idx}.txt"
        gh_out.unlink(missing_ok=True)
        env = os.environ.copy()
        env["GITHUB_OUTPUT"] = str(gh_out)
        env["LAKEPORT_RELEASE_VERSION"] = inp_ver
        env["GITHUB_REF_NAME"] = ref_name
        proc = run_bash_script(ver_script, env=env)
        if (proc.returncode == 0) != expect_ok:
            raise AssertionError(f"ver case #{idx} ({inp_ver!r}, {ref_name!r}) rc={proc.returncode}, expected ok={expect_ok}")
        parsed = parse_github_output(gh_out)
        if expect_ok:
            if parsed.get("version") != expect_out:
                raise AssertionError(f"ver case #{idx} got {parsed!r}, expected version={expect_out!r}")
        else:
            if "version" in parsed:
                raise AssertionError(f"ver case #{idx} must not emit version on failure")
    results.append("release-cli.yml build-cli version validation script verified (3 valid, 4 invalid)")

    # 3. Execute verbatim `mode` and `status` steps from publish-release.
    mode_script = find_step(jobs["publish-release"], step_id="mode")["run"]
    status_script = find_step(jobs["publish-release"], step_id="status")["run"]
    pr_dir = work_dir / "publish-release"
    if pr_dir.exists():
        shutil.rmtree(pr_dir)
    pr_dir.mkdir(parents=True, exist_ok=True)

    for idx, (event_name, ref_val, inp_pub, gh_outcome, expect_ok, expect_outputs) in enumerate(
        [
            (
                "workflow_dispatch",
                "refs/heads/main",
                "false",
                "skipped",
                True,
                {
                    "release_mode": "dispatch-build-only",
                    "npm_publish_requested": "false",
                    "github_release_status": "skipped",
                    "npm_publish_expected_status": "skipped",
                },
            ),
            (
                "workflow_dispatch",
                "refs/tags/v1.2.3",
                "false",
                "skipped",
                True,
                {
                    "release_mode": "dispatch-build-only",
                    "npm_publish_requested": "false",
                    "github_release_status": "skipped",
                    "npm_publish_expected_status": "skipped",
                },
            ),
            (
                "workflow_dispatch",
                "refs/heads/main",
                "true",
                "skipped",
                True,
                {
                    "release_mode": "dispatch-publish-npm",
                    "npm_publish_requested": "true",
                    "github_release_status": "skipped",
                    "npm_publish_expected_status": "requested",
                },
            ),
            (
                "push",
                "refs/tags/v1.2.3",
                "",
                "success",
                True,
                {
                    "release_mode": "tag-release",
                    "npm_publish_requested": "true",
                    "github_release_status": "published",
                    "npm_publish_expected_status": "requested",
                },
            ),
            (
                "push",
                "refs/tags/v1.2.3",
                "",
                "failure",
                False,
                {},
            ),
        ]
    ):
        mode_out = pr_dir / f"mode_{idx}.txt"
        status_out = pr_dir / f"status_{idx}.txt"
        summary_file = pr_dir / f"summary_{idx}.md"

        env = os.environ.copy()
        env["GITHUB_OUTPUT"] = str(mode_out)
        env["GITHUB_EVENT_NAME_VALUE"] = event_name
        env["GITHUB_REF_VALUE"] = ref_val
        env["INPUT_PUBLISH_NPM"] = inp_pub
        proc_mode = run_bash_script(mode_script, env=env)
        if proc_mode.returncode != 0:
            raise AssertionError(f"publish-release mode #{idx} failed: {proc_mode.stderr}")
        mode_parsed = parse_github_output(mode_out)

        env2 = os.environ.copy()
        env2["GITHUB_OUTPUT"] = str(status_out)
        env2["GITHUB_STEP_SUMMARY"] = str(summary_file)
        env2["GH_RELEASE_OUTCOME"] = gh_outcome
        env2["RELEASE_MODE"] = mode_parsed["release_mode"]
        env2["NPM_PUBLISH_REQUESTED"] = mode_parsed["npm_publish_requested"]
        proc_status = run_bash_script(status_script, env=env2)
        if (proc_status.returncode == 0) != expect_ok:
            raise AssertionError(
                f"publish-release status #{idx} rc={proc_status.returncode}, expected ok={expect_ok}: {proc_status.stderr}"
            )
        if expect_ok:
            combined = {**mode_parsed, **parse_github_output(status_out)}
            for k, v in expect_outputs.items():
                if combined.get(k) != v:
                    raise AssertionError(f"publish-release #{idx} output {k}={combined.get(k)!r}, expected {v!r}")
    results.append("release-cli.yml publish-release mode/status outputs distinguish skipped vs requested vs published")

    # 4. Execute verbatim `publish` step from publish-npm with stubbed `npm`.
    pub_step = find_step(jobs["publish-npm"], step_id="publish")
    pub_script = pub_step["run"]
    if "${{" in pub_script:
        raise AssertionError("publish-npm publish step must use env vars rather than inline GHA expressions")

    npm_dir = work_dir / "publish-npm"
    if npm_dir.exists():
        shutil.rmtree(npm_dir)
    npm_dir.mkdir(parents=True, exist_ok=True)

    def run_publish_case(
        case_name: str,
        *,
        event_name: str,
        ref_val: str,
        inp_pub: str,
        token: str,
        artifacts: pathlib.Path | None,
        fail_on: str | None = None,
    ) -> tuple[subprocess.CompletedProcess[str], dict[str, str], list[str], str]:
        cdir = npm_dir / case_name
        if cdir.exists():
            shutil.rmtree(cdir)
        cdir.mkdir(parents=True, exist_ok=True)
        gh_out = cdir / "gh_output.txt"
        summary = cdir / "summary.md"
        log_path = cdir / "npm_calls.log"
        bin_dir = cdir / "bin"
        make_fake_npm_bin(bin_dir, log_path, fail_on=fail_on)

        env = os.environ.copy()
        env["PATH"] = f"{bin_dir}:{env.get('PATH', '')}"
        env["GITHUB_OUTPUT"] = str(gh_out)
        env["GITHUB_STEP_SUMMARY"] = str(summary)
        env["GITHUB_EVENT_NAME_VALUE"] = event_name
        env["GITHUB_REF_VALUE"] = ref_val
        env["INPUT_PUBLISH_NPM"] = inp_pub
        env["NODE_AUTH_TOKEN"] = token
        env["ARTIFACTS_DIR"] = str(artifacts) if artifacts is not None else str(cdir / "nonexistent")
        proc = run_bash_script(pub_script, env=env)
        calls = log_path.read_text(encoding="utf-8").splitlines() if log_path.is_file() else []
        summary_text = summary.read_text(encoding="utf-8") if summary.is_file() else ""
        return proc, parse_github_output(gh_out), calls, summary_text

    full_artifacts = npm_dir / "artifacts-full"
    populate_tarballs(full_artifacts, version="1.2.3")

    # 4a. dispatch publish_npm=true without NPM_TOKEN -> MUST FAIL clearly, 0 npm calls.
    proc, outs, calls, summary = run_publish_case(
        "dispatch-missing-token",
        event_name="workflow_dispatch",
        ref_val="refs/heads/main",
        inp_pub="true",
        token="",
        artifacts=full_artifacts,
    )
    assert proc.returncode != 0, "dispatch publish_npm=true without NPM_TOKEN must fail non-zero"
    assert outs.get("publish_status") == "failed", f"unexpected outputs: {outs}"
    assert outs.get("publish_reason") == "missing_npm_token", f"unexpected outputs: {outs}"
    assert outs.get("published_count") == "0", f"unexpected outputs: {outs}"
    assert calls == [], f"must not invoke npm without token: {calls}"
    assert "NPM_TOKEN" in proc.stderr and "workflow_dispatch" in proc.stderr
    assert "failed" in summary

    # 4b. tag push refs/tags/v1.2.3 without NPM_TOKEN -> MUST FAIL clearly, 0 npm calls.
    proc, outs, calls, _ = run_publish_case(
        "tag-missing-token",
        event_name="push",
        ref_val="refs/tags/v1.2.3",
        inp_pub="",
        token="",
        artifacts=full_artifacts,
    )
    assert proc.returncode != 0, "tag push without NPM_TOKEN must fail non-zero"
    assert outs.get("publish_status") == "failed" and outs.get("publish_reason") == "missing_npm_token"
    assert calls == [], f"must not invoke npm without token: {calls}"
    assert "refs/tags/v1.2.3" in proc.stderr

    # 4c. unexpected invocation without publish trigger (including dispatch on tag with publish_npm=false) -> fails closed.
    proc, outs, calls, summary = run_publish_case(
        "unexpected-trigger",
        event_name="workflow_dispatch",
        ref_val="refs/tags/v1.2.3",
        inp_pub="false",
        token="fake-token",
        artifacts=full_artifacts,
    )
    assert proc.returncode != 0, "publish-npm without explicit trigger must fail closed"
    assert outs.get("publish_reason") == "unexpected_trigger"
    assert "unexpected_trigger" in summary
    assert calls == []

    # 4d. missing artifacts directory -> fails clearly before npm publish.
    proc, outs, calls, _ = run_publish_case(
        "missing-artifacts-dir",
        event_name="workflow_dispatch",
        ref_val="refs/heads/main",
        inp_pub="true",
        token="fake-token",
        artifacts=None,
    )
    assert proc.returncode != 0 and outs.get("publish_reason") == "missing_artifacts_dir"
    assert calls == []

    # 4e. missing one platform tarball (win32-x64) -> fails preflight with 0 npm calls.
    partial_artifacts = npm_dir / "artifacts-missing-win32"
    populate_tarballs(partial_artifacts, version="1.2.3", omit_targets={"win32-x64"})
    proc, outs, calls, _ = run_publish_case(
        "missing-platform-tarball",
        event_name="workflow_dispatch",
        ref_val="refs/heads/main",
        inp_pub="true",
        token="fake-token",
        artifacts=partial_artifacts,
    )
    assert proc.returncode != 0 and outs.get("publish_reason") == "missing_tarballs"
    assert "win32-x64" in proc.stderr
    assert calls == [], f"must not start publishing when a platform tarball is missing: {calls}"

    # 4f. duplicate lakeport-*.tgz -> fails preflight ambiguously with 0 npm calls.
    dup_artifacts = npm_dir / "artifacts-dup-meta"
    populate_tarballs(dup_artifacts, version="1.2.3", extra_meta=True)
    proc, outs, calls, _ = run_publish_case(
        "duplicate-meta-tarball",
        event_name="workflow_dispatch",
        ref_val="refs/heads/main",
        inp_pub="true",
        token="fake-token",
        artifacts=dup_artifacts,
    )
    assert proc.returncode != 0 and outs.get("publish_reason") == "missing_tarballs"
    assert calls == []

    # 4g. valid full publish -> publishes 5 @lakeport/cli-* first, then lakeport, then create-lakeport.
    proc, outs, calls, summary = run_publish_case(
        "full-publish-ok",
        event_name="workflow_dispatch",
        ref_val="refs/heads/main",
        inp_pub="true",
        token="fake-token",
        artifacts=full_artifacts,
    )
    assert proc.returncode == 0, f"full publish failed: {proc.stderr}"
    assert outs == {"publish_status": "published", "publish_reason": "ok", "published_count": "7"}, f"unexpected outputs: {outs}"
    assert len(calls) == 7, f"expected 7 npm publish calls, got {len(calls)}: {calls}"
    expected_order = [
        "lakeport-cli-linux-x64-1.2.3.tgz",
        "lakeport-cli-linux-arm64-1.2.3.tgz",
        "lakeport-cli-darwin-arm64-1.2.3.tgz",
        "lakeport-cli-darwin-x64-1.2.3.tgz",
        "lakeport-cli-win32-x64-1.2.3.tgz",
        "lakeport-1.2.3.tgz",
        "create-lakeport-1.2.3.tgz",
    ]
    for got_call, expected_name in zip(calls, expected_order):
        assert got_call.startswith("publish "), f"unexpected npm command: {got_call}"
        assert expected_name in got_call, f"expected {expected_name} in {got_call}"
        assert "--access public --provenance" in got_call, f"missing provenance/public flags: {got_call}"
    assert "published" in summary

    # 4h. mid-stream npm publish failure (non-atomic) -> fails non-zero, reports partial count + reconciliation summary.
    proc, outs, calls, summary = run_publish_case(
        "mid-stream-npm-fail",
        event_name="push",
        ref_val="refs/tags/v1.2.3",
        inp_pub="",
        token="fake-token",
        artifacts=full_artifacts,
        fail_on="lakeport-cli-darwin-arm64-1.2.3.tgz",
    )
    assert proc.returncode != 0, "mid-stream npm failure must abort publish step"
    assert outs == {
        "publish_status": "failed",
        "publish_reason": "npm_publish_failed",
        "published_count": "2",
    }, f"expected partial failure outputs with published_count=2, got: {outs}"
    assert len(calls) == 3, f"expected stop at 3rd package, got {len(calls)}"
    assert "non-atomic" in proc.stderr and "lakeport-cli-linux-x64-1.2.3.tgz" in summary
    assert "lakeport-cli-linux-arm64-1.2.3.tgz" in summary and "lakeport-cli-darwin-arm64-1.2.3.tgz" in summary

    results.append("release-cli.yml publish-npm verbatim script verified across 8 positive/negative scenarios (incl. non-atomic partial failure)")
    return results


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify Lakeport CI and release workflow gates.")
    parser.add_argument(
        "--work-dir",
        type=pathlib.Path,
        default=None,
        help="Disk-backed scratch directory (must not be under /dev/shm).",
    )
    parser.add_argument(
        "--execute-ci-motion",
        action="store_true",
        help="Also compile/execute the verbatim CI native motion ASan/UBSan and standalone web motion steps.",
    )
    args = parser.parse_args()

    ci = load_workflow(CI_WORKFLOW)
    rel = load_workflow(RELEASE_WORKFLOW)

    ci_shells = check_shell_syntax("ci.yml", ci)
    rel_shells = check_shell_syntax("release-cli.yml", rel)

    cleanup_work = False
    if args.work_dir is not None:
        work_dir = args.work_dir
        work_dir.mkdir(parents=True, exist_ok=True)
    else:
        base_tmp = os.environ.get("RUNNER_TEMP") or os.environ.get("TMPDIR") or tempfile.gettempdir()
        ensure_non_shm(pathlib.Path(base_tmp))
        work_dir = pathlib.Path(tempfile.mkdtemp(prefix="lakeport-wf-verify-", dir=base_tmp))
        cleanup_work = True

    ensure_non_shm(work_dir)
    try:
        ci_results = verify_ci_workflow(ci, work_dir, execute_motion=args.execute_ci_motion)
        rel_results = verify_release_workflow(rel, work_dir)
    finally:
        if cleanup_work:
            shutil.rmtree(work_dir, ignore_errors=True)

    print(f"[PASS] YAML + bash -n syntax checked: ci.yml ({ci_shells} steps), release-cli.yml ({rel_shells} steps)")
    for item in ci_results + rel_results:
        print(f"[PASS] {item}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
