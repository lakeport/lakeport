#!/usr/bin/env python3
"""Lightweight behavioral verification for Lakeport CI and release workflows.

Parses `.github/workflows/ci.yml` and `.github/workflows/release-cli.yml` as YAML,
evaluates their boolean `if:` expressions with a bounded subset evaluator
(`startsWith`, `||`, `&&`, `==`, `!=`, `!` — NOT full GitHub-hosted Actions
runtime parity: no implicit `success()` wrapper, case-insensitive string
comparison, or GHA type coercion), validates shell syntax (`bash -n` / `sh -n`),
verifies bounded cross-platform installer fixture gates (`installer-unix-tests`
with stubbed `python3`/`cc` exit-propagation and `/dev/shm` refusal checks, and
`installer-windows-tests` engine/flag/exit-propagation checks against
`tests/installers/test_install_ps1.ps1`), and executes extracted release
workflow step scripts inside an isolated disk-backed temporary directory with a
stubbed `npm` binary.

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
CONSUMER_CANARY_WORKFLOW = REPO_ROOT / ".github" / "workflows" / "consumer-canary.yml"
RELEASE_WORKFLOW = REPO_ROOT / ".github" / "workflows" / "release-cli.yml"
RELEASE_TARGET_WORKFLOW = REPO_ROOT / ".github" / "workflows" / "release-target.yml"
HERMETIC_STAGE_ACTION = REPO_ROOT / ".github" / "actions" / "hermetic-stage" / "action.yml"
EXPECTED_TARGETS = ("linux-x64", "darwin-arm64", "darwin-x64", "win32-x64")
ALLOWED_HOSTED_RUNNERS = frozenset({"ubuntu-24.04", "macos-15", "macos-15-intel", "windows-2022"})
DEFAULT_MAX_TIMEOUT_MINUTES = 60
RELEASE_MAX_TIMEOUT_MINUTES = 360
# The consumer canary builds the hermetic release before exercising it, so it cannot fit in 60 min.
CANARY_MAX_TIMEOUT_MINUTES = 300
RELEASE_WORKFLOW_NAMES = frozenset({"release-cli.yml", "release-target.yml"})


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


def check_shell_syntax(wf_name: str, wf: dict[str, Any], *, max_timeout: int | None = None) -> int:
    checked = 0
    expr_re = re.compile(r"\$\{\{[^}]+\}\}")
    timeout_limit = (
        max_timeout
        if max_timeout is not None
        else (
            RELEASE_MAX_TIMEOUT_MINUTES
            if wf_name in RELEASE_WORKFLOW_NAMES
            else CANARY_MAX_TIMEOUT_MINUTES if wf_name == "consumer-canary.yml" else DEFAULT_MAX_TIMEOUT_MINUTES
        )
    )
    for job_id, job in wf["jobs"].items():
        if "uses" in job:
            # GitHub Actions reusable workflow caller jobs delegate timeouts to the called workflow's jobs.
            if "timeout-minutes" in job:
                raise AssertionError(
                    f"{wf_name}:{job_id} reusable workflow call must not declare timeout-minutes directly"
                )
            uses_ref = str(job["uses"])
            if uses_ref.startswith("./") and not (REPO_ROOT / uses_ref[2:]).is_file():
                raise AssertionError(f"{wf_name}:{job_id} references missing reusable workflow: {uses_ref}")
            continue
        timeout = job.get("timeout-minutes")
        if isinstance(timeout, bool) or not isinstance(timeout, int) or not (1 <= timeout <= timeout_limit):
            raise AssertionError(
                f"{wf_name}:{job_id} must declare bounded timeout-minutes (1..{timeout_limit})"
            )
        for idx, step in enumerate(job.get("steps", [])):
            run_body = step.get("run")
            if not run_body:
                continue
            shell = step.get("shell", "bash")
            if shell not in ("bash", "sh"):
                continue
            # Substitute GHA expressions with safe placeholder tokens only for syntax check.
            sanitized = expr_re.sub("GHA_EXPR_PLACEHOLDER", run_body)
            checker = ["sh", "-n"] if shell == "sh" else ["bash", "-n"]
            res = subprocess.run(
                checker,
                input=sanitized,
                text=True,
                capture_output=True,
                check=False,
            )
            if res.returncode != 0:
                raise AssertionError(
                    f"{' '.join(checker)} failed for {wf_name}:{job_id} step #{idx + 1} ({step.get('name')}):\n{res.stderr}"
                )
            checked += 1
    return checked


def check_composite_action_shell_syntax(action_name: str, action: dict[str, Any]) -> int:
    checked = 0
    expr_re = re.compile(r"\$\{\{[^}]+\}\}")
    runs = action.get("runs")
    if not isinstance(runs, dict) or runs.get("using") != "composite":
        raise AssertionError(f"{action_name} must declare runs.using: composite")
    for idx, step in enumerate(runs.get("steps", [])):
        run_body = step.get("run")
        if not run_body:
            continue
        shell = step.get("shell", "bash")
        if shell not in ("bash", "sh"):
            continue
        sanitized = expr_re.sub("GHA_EXPR_PLACEHOLDER", run_body)
        checker = ["sh", "-n"] if shell == "sh" else ["bash", "-n"]
        res = subprocess.run(
            checker,
            input=sanitized,
            text=True,
            capture_output=True,
            check=False,
        )
        if res.returncode != 0:
            raise AssertionError(
                f"{' '.join(checker)} failed for {action_name} step #{idx + 1} ({step.get('name')}):\n{res.stderr}"
            )
        checked += 1
    return checked


# ---------------------------------------------------------------------------
# CI workflow checks
# ---------------------------------------------------------------------------


def _is_truthy_yaml_flag(val: Any) -> bool:
    if val is None or val is False:
        return False
    if isinstance(val, str) and val.strip().lower() in ("", "false", "0", "no"):
        return False
    return True


def _assert_unconditional_unsuppressed_job(job_id: str, job: Any, *, max_timeout: int = 30) -> dict[str, Any]:
    if not isinstance(job, dict):
        raise AssertionError(f"ci.yml missing required job {job_id!r}")
    if "if" in job:
        raise AssertionError(f"ci.yml:{job_id} must run unconditionally on PR/push (found if={job['if']!r})")
    if _is_truthy_yaml_flag(job.get("continue-on-error")):
        raise AssertionError(f"ci.yml:{job_id} must not set continue-on-error={job.get('continue-on-error')!r}")
    timeout = job.get("timeout-minutes")
    if isinstance(timeout, bool) or not isinstance(timeout, int) or not (1 <= timeout <= max_timeout):
        raise AssertionError(f"ci.yml:{job_id} must declare bounded timeout-minutes (1..{max_timeout}), got {timeout!r}")
    return job


def _assert_unconditional_unsuppressed_step(label: str, step: dict[str, Any]) -> str:
    if "if" in step:
        raise AssertionError(f"{label} must run unconditionally (found if={step['if']!r})")
    if _is_truthy_yaml_flag(step.get("continue-on-error")):
        raise AssertionError(f"{label} must not set continue-on-error={step.get('continue-on-error')!r}")
    body = step.get("run", "")
    if not isinstance(body, str) or not body.strip():
        raise AssertionError(f"{label} must declare a non-empty run script")
    if "${{" in body:
        raise AssertionError(f"{label} must not interpolate inline GHA expressions")
    return body


def _assert_has_checkout_step(job_id: str, job: dict[str, Any]) -> None:
    for step in job.get("steps", []):
        uses = str(step.get("uses", ""))
        if uses.startswith("actions/checkout@"):
            if "if" in step:
                raise AssertionError(f"ci.yml:{job_id} checkout step must be unconditional")
            return
    raise AssertionError(f"ci.yml:{job_id} missing actions/checkout step")


def _strip_hash_comments(body: str) -> list[str]:
    lines: list[str] = []
    for raw in body.splitlines():
        stripped = raw.strip()
        if not stripped or stripped.startswith("#"):
            continue
        lines.append(stripped)
    return lines


def _assert_no_shell_suppression(label: str, body: str) -> None:
    lines = _strip_hash_comments(body)
    joined = "\n".join(lines)
    forbidden_patterns = (
        (r"(?m)(?:^|[;&|]\s*)set\s+\+[^\n#]*e\b", "set +e"),
        (r"(?m)(?:^|[;&|]\s*)set\s+\+o\s+errexit\b", "set +o errexit"),
        (r"\|\|\s*(?:true|:|exit\s+0)\b", "|| true / || : / || exit 0"),
        (r";\s*(?:true|exit\s+0)\b", "; true / ; exit 0"),
        (r"(?m)(?<![>&])&(?![>&])\s*$", "backgrounding (&)"),
    )
    for pat, desc in forbidden_patterns:
        if re.search(pat, joined):
            raise AssertionError(f"{label} must not suppress exit codes ({desc})")
    for forbidden_tok in ("elan-init", "emsdk", "npm publish", "gh release"):
        if forbidden_tok in joined:
            raise AssertionError(f"{label} must not invoke unnecessary SDK download or publication ({forbidden_tok!r})")


def _parse_ps1_declared_params(ps1_path: pathlib.Path) -> set[str]:
    if not ps1_path.is_file():
        raise AssertionError(f"Missing PowerShell test script: {ps1_path}")
    text = ps1_path.read_text(encoding="utf-8")
    if re.search(r"Get-Command\s+pwsh\b", text, re.IGNORECASE):
        raise AssertionError(f"{ps1_path.name} must not auto-launch pwsh via Get-Command pwsh")
    if "$PSVersionTable.PSEdition" not in text:
        raise AssertionError(f"{ps1_path.name} must bind child installer engine via $PSVersionTable.PSEdition")

    m = re.search(r"\bparam\s*\(", text, re.IGNORECASE)
    if not m:
        raise AssertionError(f"{ps1_path.name} missing param(...) declaration")
    depth = 1
    pos = m.end()
    while pos < len(text) and depth > 0:
        if text[pos] == "(":
            depth += 1
        elif text[pos] == ")":
            depth -= 1
        pos += 1
    if depth != 0:
        raise AssertionError(f"{ps1_path.name} has unbalanced param(...) block")
    block = text[m.end() : pos - 1]
    return set(re.findall(r"\$([A-Za-z_][A-Za-z0-9_]*)", block))


def _assert_balanced_delims(label: str, text: str) -> None:
    for open_ch, close_ch in (("{", "}"), ("(", ")")):
        depth = 0
        in_sq = False
        in_dq = False
        for idx, ch in enumerate(text):
            prev = text[idx - 1] if idx > 0 else ""
            if ch == "'" and not in_dq:
                in_sq = not in_sq
            elif ch == '"' and not in_sq and prev != "`":
                in_dq = not in_dq
            elif not in_sq and not in_dq:
                if ch == open_ch:
                    depth += 1
                elif ch == close_ch:
                    depth -= 1
                    if depth < 0:
                        raise AssertionError(f"{label} has unbalanced {open_ch}{close_ch}")
        if depth != 0:
            raise AssertionError(f"{label} has unbalanced {open_ch}{close_ch} (delta={depth})")


def _verify_ps_installer_step(
    label: str,
    step: dict[str, Any],
    *,
    expected_shell: str,
    expected_edition: str,
    expected_exe: str,
    forbidden_exe: str,
    major_check_re: str,
    declared_params: set[str],
    repo_root: pathlib.Path,
) -> None:
    body = _assert_unconditional_unsuppressed_step(label, step)
    actual_shell = step.get("shell")
    if actual_shell != expected_shell:
        raise AssertionError(f"{label} must declare shell: {expected_shell!r}, got {actual_shell!r}")

    lines = _strip_hash_comments(body)
    joined = "\n".join(lines)
    _assert_balanced_delims(label, joined)

    # Error handling: require Stop and reject any suppression.
    if not re.search(r'\$ErrorActionPreference\s*=\s*["\']Stop["\']', joined):
        raise AssertionError(f"{label} must set $ErrorActionPreference = 'Stop'")
    if re.search(r'\$ErrorActionPreference\s*=\s*["\'](?:Continue|SilentlyContinue|Ignore)["\']', joined, re.IGNORECASE):
        raise AssertionError(f"{label} must not suppress errors via $ErrorActionPreference")
    if re.search(r"-ErrorAction\s+(?:Continue|SilentlyContinue|Ignore)\b", joined, re.IGNORECASE):
        raise AssertionError(f"{label} must not suppress errors via -ErrorAction")
    if re.search(r"\bcatch\s*\{", joined, re.IGNORECASE):
        raise AssertionError(f"{label} must not swallow exceptions in a catch block")
    if re.search(r"\|\|\s*(?:true|exit\s+0)\b", joined, re.IGNORECASE):
        raise AssertionError(f"{label} must not suppress exit codes with || true / exit 0")
    if re.search(r"if\s*\([^)]*-ne\s+0[^)]*\)\s*\{\s*exit\s+0\s*\}", joined, re.IGNORECASE):
        raise AssertionError(f"{label} must not map non-zero exit codes to exit 0")

    # Engine enforcement: verify edition, major version, and exact $PSHOME executable.
    if not re.search(rf'\$PSVersionTable\.PSEdition\s*-ne\s*["\']{re.escape(expected_edition)}["\']', joined):
        raise AssertionError(f"{label} must enforce $PSVersionTable.PSEdition == {expected_edition!r}")
    if not re.search(major_check_re, joined):
        raise AssertionError(f"{label} missing expected $PSVersionTable.PSVersion.Major check ({major_check_re})")
    if not re.search(rf'Join-Path\s+\$PSHOME\s+["\']{re.escape(expected_exe)}["\']', joined, re.IGNORECASE):
        raise AssertionError(f"{label} must resolve {expected_exe!r} via Join-Path $PSHOME")
    if re.search(rf"\b{re.escape(forbidden_exe)}\b", joined, re.IGNORECASE):
        raise AssertionError(f"{label} must not invoke or reference wrong engine {forbidden_exe!r}")
    if re.search(r"Get-Command\s+(?:pwsh|powershell)\b", joined, re.IGNORECASE):
        raise AssertionError(f"{label} must not auto-resolve PowerShell engine via Get-Command")

    # Scratch isolation: disk-backed RUNNER_TEMP, never /dev/shm.
    if "$env:RUNNER_TEMP" not in joined:
        raise AssertionError(f"{label} must use disk-backed $env:RUNNER_TEMP for scratch/temp")
    if "/dev/shm" in joined:
        raise AssertionError(f"{label} must not reference /dev/shm")
    if "$env:TEMP" not in joined or "$env:TMP" not in joined:
        raise AssertionError(f"{label} must isolate $env:TEMP and $env:TMP under $env:RUNNER_TEMP")

    # No SDK downloads or publication.
    for forbidden_tok in ("elan-init", "windows-cli-deps", "emsdk", "npm publish", "gh release"):
        if forbidden_tok.lower() in joined.lower():
            raise AssertionError(f"{label} must not download SDKs or publish ({forbidden_tok!r})")

    # Parse actual test runner invocation line and verify all flags against declared param(...).
    invoke_lines = [ln for ln in lines if ln.startswith("& ") and "-File" in ln]
    if len(invoke_lines) != 1:
        raise AssertionError(f"{label} must contain exactly one '& ... -File ...' test invocation, found {invoke_lines!r}")
    inv_tokens = [tok.strip("\"'") for tok in shlex.split(invoke_lines[0], posix=False)]
    if len(inv_tokens) < 6 or inv_tokens[0] != "&":
        raise AssertionError(f"{label} malformed PowerShell invocation: {inv_tokens!r}")
    if inv_tokens[1] not in ("$psExe",) and not inv_tokens[1].lower().endswith(expected_exe.lower()):
        raise AssertionError(f"{label} must invoke verified {expected_exe}, got {inv_tokens[1]!r}")

    lower_toks = [t.lower() for t in inv_tokens]
    if "-noprofile" not in lower_toks:
        raise AssertionError(f"{label} must pass -NoProfile")
    if "-executionpolicy" not in lower_toks:
        raise AssertionError(f"{label} must pass -ExecutionPolicy Bypass")
    ep_idx = lower_toks.index("-executionpolicy")
    if ep_idx + 1 >= len(inv_tokens) or inv_tokens[ep_idx + 1].lower() != "bypass":
        raise AssertionError(f"{label} must pass -ExecutionPolicy Bypass")

    file_idx = lower_toks.index("-file")
    if file_idx + 1 >= len(inv_tokens):
        raise AssertionError(f"{label} missing path after -File")
    test_script_rel = inv_tokens[file_idx + 1]
    if test_script_rel != "tests/installers/test_install_ps1.ps1":
        raise AssertionError(f"{label} must invoke tests/installers/test_install_ps1.ps1, got {test_script_rel!r}")
    if not (repo_root / test_script_rel).is_file():
        raise AssertionError(f"{label} references missing test script: {test_script_rel}")

    # Inspect all script parameters after -File <script>.
    script_args = inv_tokens[file_idx + 2 :]
    parsed_params: dict[str, str] = {}
    i = 0
    while i < len(script_args):
        tok = script_args[i]
        if tok in (";", "||", "&&"):
            raise AssertionError(f"{label} test invocation must not chain commands/suppression: {script_args!r}")
        if not tok.startswith("-"):
            raise AssertionError(f"{label} unexpected positional argument to test_install_ps1.ps1: {tok!r}")
        pname = tok[1:]
        if pname not in declared_params:
            raise AssertionError(
                f"{label} passes undeclared parameter -{pname} to test_install_ps1.ps1 "
                f"(declared: {sorted(declared_params)})"
            )
        if i + 1 >= len(script_args) or script_args[i + 1].startswith("-"):
            raise AssertionError(f"{label} missing value for -{pname}")
        parsed_params[pname] = script_args[i + 1]
        i += 2

    script_path_val = parsed_params.get("ScriptPath")
    if script_path_val != "scripts/install.ps1":
        raise AssertionError(f"{label} must pass -ScriptPath scripts/install.ps1, got {script_path_val!r}")
    if not (repo_root / script_path_val).is_file():
        raise AssertionError(f"{label} references missing installer script: {script_path_val}")

    scratch_val = parsed_params.get("ScratchBase")
    if not scratch_val:
        raise AssertionError(f"{label} must pass -ScratchBase derived from $env:RUNNER_TEMP")
    if scratch_val.startswith("$"):
        var_pat = rf"{re.escape(scratch_val)}\s*=\s*Join-Path\s+\$env:RUNNER_TEMP\b"
        if not re.search(var_pat, joined):
            raise AssertionError(f"{label} -ScratchBase {scratch_val} must be derived from $env:RUNNER_TEMP")
    elif "$env:RUNNER_TEMP" not in scratch_val:
        raise AssertionError(f"{label} -ScratchBase must derive from $env:RUNNER_TEMP, got {scratch_val!r}")

    # Require explicit child exit propagation via $LASTEXITCODE.
    if "$LASTEXITCODE" not in joined:
        raise AssertionError(f"{label} must inspect $LASTEXITCODE after invoking child PowerShell")
    has_direct_prop = bool(re.search(r"if\s*\(\s*\$LASTEXITCODE\s*-ne\s*0\s*\)\s*\{\s*exit\s+\$LASTEXITCODE\s*\}", joined))
    has_var_prop = bool(
        re.search(r"\$rc\s*=\s*\$LASTEXITCODE", joined)
        and re.search(r"if\s*\(\s*\$rc\s*-ne\s*0\s*\)\s*\{\s*exit\s+\$rc\s*\}", joined)
    )
    if not (has_direct_prop or has_var_prop):
        raise AssertionError(f"{label} must explicitly propagate non-zero $LASTEXITCODE via exit")


def _verify_unix_installer_step_behavior(step: dict[str, Any], work_dir: pathlib.Path) -> None:
    """Execute the verbatim Unix installer step script against stubbed python3/cc (no C compilation)."""
    script = step["run"]
    inst_dir = work_dir / "installer-unix-verify"
    if inst_dir.exists():
        shutil.rmtree(inst_dir)
    inst_dir.mkdir(parents=True, exist_ok=True)

    def make_bin_dir(name: str, *, include_cc: bool) -> pathlib.Path:
        bdir = inst_dir / name
        bdir.mkdir(parents=True, exist_ok=True)
        for tool in ("bash", "sh", "mkdir", "rm", "env", "dirname", "basename", "true", "false"):
            found = shutil.which(tool)
            if found and not (bdir / tool).exists():
                os.symlink(found, bdir / tool)
        py_stub = bdir / "python3"
        py_stub.write_text(
            "#!/usr/bin/env bash\n"
            "set -euo pipefail\n"
            'printf "ARGS=%s\\nSCRATCH=%s\\nTMPDIR=%s\\n" "$*" "${LAKEPORT_TEST_SCRATCH:-}" "${TMPDIR:-}" > "$FAKE_PY_LOG"\n'
            'exit "${FAKE_PY_RC:-0}"\n',
            encoding="utf-8",
        )
        py_stub.chmod(py_stub.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
        if include_cc:
            cc_stub = bdir / "cc"
            cc_stub.write_text("#!/usr/bin/env bash\nexit 0\n", encoding="utf-8")
            cc_stub.chmod(cc_stub.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
        return bdir

    with_cc_bin = make_bin_dir("bin-with-cc", include_cc=True)
    no_cc_bin = make_bin_dir("bin-no-cc", include_cc=False)

    def run_case(case_name: str, *, runner_temp: str, bin_dir: pathlib.Path, fake_rc: int) -> tuple[subprocess.CompletedProcess[str], dict[str, str], pathlib.Path]:
        cdir = inst_dir / case_name
        cdir.mkdir(parents=True, exist_ok=True)
        log_path = cdir / "py.log"
        env = {
            "PATH": str(bin_dir),
            "RUNNER_TEMP": runner_temp,
            "FAKE_PY_LOG": str(log_path),
            "FAKE_PY_RC": str(fake_rc),
        }
        proc = run_bash_script(script, env=env, cwd=REPO_ROOT)
        logged = parse_github_output(log_path)
        return proc, logged, log_path

    # Case 1: Normal pass — stub python3 sees test_install_sh.py + disk-backed scratch under RUNNER_TEMP, cleaned after exit.
    rt_ok = inst_dir / "rt-ok"
    rt_ok.mkdir(parents=True, exist_ok=True)
    proc_ok, log_ok, _ = run_case("case-ok", runner_temp=str(rt_ok), bin_dir=with_cc_bin, fake_rc=0)
    if proc_ok.returncode != 0:
        raise AssertionError(f"installer_sh_tests verbatim pass case failed (rc={proc_ok.returncode}): {proc_ok.stderr}")
    if log_ok.get("ARGS") != "tests/installers/test_install_sh.py":
        raise AssertionError(f"installer_sh_tests invoked unexpected python3 args: {log_ok.get('ARGS')!r}")
    scratch_used = log_ok.get("SCRATCH", "")
    tmpdir_used = log_ok.get("TMPDIR", "")
    if not scratch_used.startswith(str(rt_ok) + "/") or scratch_used.startswith("/dev/shm"):
        raise AssertionError(f"installer_sh_tests LAKEPORT_TEST_SCRATCH must reside under RUNNER_TEMP, got {scratch_used!r}")
    if not tmpdir_used.startswith(str(rt_ok) + "/") or tmpdir_used.startswith("/dev/shm"):
        raise AssertionError(f"installer_sh_tests TMPDIR must reside under RUNNER_TEMP, got {tmpdir_used!r}")
    if pathlib.Path(scratch_used).exists() or pathlib.Path(tmpdir_used).exists():
        raise AssertionError("installer_sh_tests must clean up its scratch/tmp directories on exit")

    # Case 2: Child non-zero exit propagation (exit 42 must NOT be swallowed by || true or EXIT trap).
    rt_fail = inst_dir / "rt-fail"
    rt_fail.mkdir(parents=True, exist_ok=True)
    proc_fail, log_fail, _ = run_case("case-fail", runner_temp=str(rt_fail), bin_dir=with_cc_bin, fake_rc=42)
    if proc_fail.returncode != 42:
        raise AssertionError(
            f"installer_sh_tests must propagate exact child exit code 42, got rc={proc_fail.returncode}"
        )
    if pathlib.Path(log_fail.get("SCRATCH", "")).exists():
        raise AssertionError("installer_sh_tests must clean up scratch directory on failure exit too")

    # Case 3: /dev/shm RUNNER_TEMP must fail closed before invoking python3.
    proc_shm, _, log_shm = run_case("case-shm", runner_temp="/dev/shm/lakeport-forbidden", bin_dir=with_cc_bin, fake_rc=0)
    if proc_shm.returncode == 0 or log_shm.exists():
        raise AssertionError("installer_sh_tests must reject /dev/shm RUNNER_TEMP before invoking python3")

    # Case 4: Missing cc compiler must fail closed before invoking python3 (prevent silent skip of native loader test 21).
    rt_nocc = inst_dir / "rt-nocc"
    rt_nocc.mkdir(parents=True, exist_ok=True)
    proc_nocc, _, log_nocc = run_case("case-nocc", runner_temp=str(rt_nocc), bin_dir=no_cc_bin, fake_rc=0)
    if proc_nocc.returncode == 0 or log_nocc.exists():
        raise AssertionError("installer_sh_tests must fail closed when cc is missing instead of silently skipping test 21")


def verify_scripts_verify_workflows_step(ci: dict[str, Any], *, repo_root: pathlib.Path = REPO_ROOT) -> None:
    scripts_job = _assert_unconditional_unsuppressed_job("scripts-and-manifests", ci["jobs"].get("scripts-and-manifests"))
    verify_step = find_step(scripts_job, step_id="verify_workflows")
    body = _assert_unconditional_unsuppressed_step("scripts-and-manifests:verify_workflows", verify_step)
    _assert_no_shell_suppression("scripts-and-manifests:verify_workflows", body)

    found_main = False
    found_tests = False
    for line in _strip_hash_comments(body):
        toks = shlex.split(line)
        if toks in (["python3", "tests/workflows/verify_workflows.py"], ["python", "tests/workflows/verify_workflows.py"]):
            found_main = True
        elif toks in (
            ["python3", "tests/workflows/test_verify_workflows.py"],
            ["python", "tests/workflows/test_verify_workflows.py"],
        ):
            found_tests = True
    if not found_main:
        raise AssertionError("scripts-and-manifests verify_workflows step must invoke tests/workflows/verify_workflows.py")
    if not found_tests:
        raise AssertionError(
            "scripts-and-manifests verify_workflows step must invoke tests/workflows/test_verify_workflows.py"
        )
    for rel in ("tests/workflows/verify_workflows.py", "tests/workflows/test_verify_workflows.py"):
        if not (repo_root / rel).is_file():
            raise AssertionError(f"CI verify_workflows references missing file: {rel}")


def verify_ci_installer_gates(
    ci: dict[str, Any],
    work_dir: pathlib.Path,
    *,
    repo_root: pathlib.Path = REPO_ROOT,
) -> list[str]:
    results: list[str] = []
    jobs = ci.get("jobs", {})

    # A. Unix installer matrix job (ubuntu-24.04 + macos-15).
    unix_job = _assert_unconditional_unsuppressed_job("installer-unix-tests", jobs.get("installer-unix-tests"), max_timeout=30)
    unix_name = str(unix_job.get("name", ""))
    if "fixture" not in unix_name.lower():
        raise AssertionError(f"installer-unix-tests job name must honestly indicate fixture scope: {unix_name!r}")
    if str(unix_job.get("runs-on", "")).strip() != "${{ matrix.os }}":
        raise AssertionError(f"installer-unix-tests must use runs-on: ${{{{ matrix.os }}}}, got {unix_job.get('runs-on')!r}")
    strategy = unix_job.get("strategy", {})
    if strategy.get("fail-fast") is not False:
        raise AssertionError("installer-unix-tests must set strategy.fail-fast: false")
    matrix = strategy.get("matrix", {})
    if matrix.get("exclude"):
        raise AssertionError(f"installer-unix-tests must not exclude matrix targets: {matrix.get('exclude')!r}")
    include = matrix.get("include")
    if not isinstance(include, list):
        raise AssertionError("installer-unix-tests must define strategy.matrix.include")
    matrix_oses = {entry.get("os") for entry in include if isinstance(entry, dict)}
    for required_os in ("ubuntu-24.04", "macos-15"):
        if required_os not in matrix_oses:
            raise AssertionError(f"installer-unix-tests matrix missing required hosted runner {required_os!r} (got {matrix_oses!r})")
    _assert_has_checkout_step("installer-unix-tests", unix_job)

    sh_syntax_step = find_step(unix_job, step_id="installer_sh_syntax")
    sh_syntax_body = _assert_unconditional_unsuppressed_step("installer-unix-tests:installer_sh_syntax", sh_syntax_step)
    _assert_no_shell_suppression("installer-unix-tests:installer_sh_syntax", sh_syntax_body)
    if sh_syntax_step.get("shell", "bash") not in ("bash", "sh"):
        raise AssertionError(f"installer_sh_syntax must use bash/sh shell, got {sh_syntax_step.get('shell')!r}")
    for req_cmd in ("sh -n scripts/install.sh", "bash -n scripts/install.sh"):
        if req_cmd not in sh_syntax_body:
            raise AssertionError(f"installer_sh_syntax missing required check: {req_cmd}")

    sh_test_step = find_step(unix_job, step_id="installer_sh_tests")
    sh_test_body = _assert_unconditional_unsuppressed_step("installer-unix-tests:installer_sh_tests", sh_test_step)
    _assert_no_shell_suppression("installer-unix-tests:installer_sh_tests", sh_test_body)
    if sh_test_step.get("shell", "bash") not in ("bash", "sh"):
        raise AssertionError(f"installer_sh_tests must use bash/sh shell, got {sh_test_step.get('shell')!r}")
    if "RUNNER_TEMP" not in sh_test_body or "LAKEPORT_TEST_SCRATCH" not in sh_test_body:
        raise AssertionError("installer_sh_tests must bind LAKEPORT_TEST_SCRATCH under RUNNER_TEMP")
    if re.search(r"LAKEPORT_TEST_SCRATCH\s*=\s*['\"]?/dev/shm", sh_test_body):
        raise AssertionError("installer_sh_tests must never point LAKEPORT_TEST_SCRATCH at /dev/shm")

    invoked_sh_test = False
    for line in _strip_hash_comments(sh_test_body):
        toks = shlex.split(line)
        # Allow leading VAR=VAL env assignments before python3 tests/installers/test_install_sh.py
        idx = 0
        while idx < len(toks) and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=.*$", toks[idx]):
            idx += 1
        cmd = toks[idx:]
        if cmd in (["python3", "tests/installers/test_install_sh.py"], ["python", "tests/installers/test_install_sh.py"]):
            invoked_sh_test = True
    if not invoked_sh_test:
        raise AssertionError("installer_sh_tests must execute python3 tests/installers/test_install_sh.py directly")

    for rel in ("scripts/install.sh", "tests/installers/test_install_sh.py"):
        if not (repo_root / rel).is_file():
            raise AssertionError(f"installer-unix-tests references missing file: {rel}")

    _verify_unix_installer_step_behavior(sh_test_step, work_dir)
    results.append(
        "ci.yml installer-unix-tests (ubuntu-24.04 + macos-15) structure, timeouts, scratch isolation, "
        "cc guard, and verbatim stubbed exit-propagation behavior verified"
    )

    # B. Windows installer job (true WinPS 5.1 + PowerShell 7 on windows-2022).
    win_job = _assert_unconditional_unsuppressed_job("installer-windows-tests", jobs.get("installer-windows-tests"), max_timeout=30)
    win_name = str(win_job.get("name", ""))
    if "fixture" not in win_name.lower() or "system32 pe" not in win_name.lower():
        raise AssertionError(f"installer-windows-tests job name must honestly reflect System32 PE fixture scope: {win_name!r}")
    if win_job.get("runs-on") != "windows-2022":
        raise AssertionError(f"installer-windows-tests must run on 'windows-2022', got {win_job.get('runs-on')!r}")
    _assert_has_checkout_step("installer-windows-tests", win_job)

    ps1_test_path = repo_root / "tests/installers/test_install_ps1.ps1"
    declared_params = _parse_ps1_declared_params(ps1_test_path)

    winps51_step = find_step(win_job, step_id="installer_ps1_winps51")
    _verify_ps_installer_step(
        "installer-windows-tests:installer_ps1_winps51",
        winps51_step,
        expected_shell="powershell",
        expected_edition="Desktop",
        expected_exe="powershell.exe",
        forbidden_exe="pwsh.exe",
        major_check_re=r"\$PSVersionTable\.PSVersion\.Major\s*-ne\s*5\b",
        declared_params=declared_params,
        repo_root=repo_root,
    )

    pwsh7_step = find_step(win_job, step_id="installer_ps1_pwsh7")
    _verify_ps_installer_step(
        "installer-windows-tests:installer_ps1_pwsh7",
        pwsh7_step,
        expected_shell="pwsh",
        expected_edition="Core",
        expected_exe="pwsh.exe",
        forbidden_exe="powershell.exe",
        major_check_re=r"\$PSVersionTable\.PSVersion\.Major\s*-lt\s*7\b",
        declared_params=declared_params,
        repo_root=repo_root,
    )

    results.append(
        "ci.yml installer-windows-tests (windows-2022 WinPS 5.1 Desktop + pwsh 7 Core) engine pinning, "
        "declared param flags, scratch isolation, and unsuppressed exit propagation verified"
    )
    return results


def verify_ci_workflow(ci: dict[str, Any], work_dir: pathlib.Path, execute_motion: bool) -> list[str]:
    results: list[str] = []
    jobs = ci["jobs"]

    # 1. Verify scripts-and-manifests wires workflow verification and referenced scripts exist.
    scripts_job = jobs["scripts-and-manifests"]
    verify_scripts_verify_workflows_step(ci)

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

    # 4. Verify bounded cross-platform installer fixture gates (Linux/macOS + Windows WinPS 5.1 & pwsh 7).
    results.extend(verify_ci_installer_gates(ci, work_dir))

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


def _as_needs_set(needs_val: Any) -> set[str]:
    if isinstance(needs_val, str):
        return {needs_val}
    if isinstance(needs_val, list):
        return {str(x) for x in needs_val}
    return set()


def verify_consumer_canary_workflow(canary: dict[str, Any]) -> list[str]:
    jobs = canary.get("jobs", {})
    cjob = jobs.get("canary")
    if not isinstance(cjob, dict):
        raise AssertionError("consumer-canary.yml missing 'canary' job")
    inc = cjob.get("strategy", {}).get("matrix", {}).get("include")
    if not isinstance(inc, list):
        raise AssertionError("consumer-canary.yml:canary must define strategy.matrix.include")
    matrix_targets = tuple(entry.get("target") for entry in inc if isinstance(entry, dict))
    if matrix_targets != EXPECTED_TARGETS:
        raise AssertionError(
            f"consumer-canary.yml matrix targets {matrix_targets} differ from expected {EXPECTED_TARGETS}"
        )
    for entry in inc:
        runner = entry.get("os")
        if runner not in ALLOWED_HOSTED_RUNNERS:
            raise AssertionError(
                f"consumer-canary.yml target {entry.get('target')!r} uses disallowed/retired runner {runner!r} "
                f"(allowed: {sorted(ALLOWED_HOSTED_RUNNERS)})"
            )
    return ["consumer-canary.yml hosted runner matrix and 300-minute timeout bound verified"]


def verify_release_workflow(
    rel: dict[str, Any],
    work_dir: pathlib.Path,
    *,
    rel_target: dict[str, Any] | None = None,
) -> list[str]:
    results: list[str] = []
    jobs = rel["jobs"]
    if rel_target is None:
        rel_target = load_workflow(RELEASE_TARGET_WORKFLOW)

    # 0. Verify top-level permissions, concurrency, job graph, output wiring, and hosted runner matrix.
    if rel.get("permissions") != {"contents": "read"}:
        raise AssertionError(f"release-cli.yml top-level permissions must be minimal (contents: read), got {rel.get('permissions')!r}")
    if not isinstance(rel.get("concurrency"), dict) or not rel["concurrency"].get("group"):
        raise AssertionError("release-cli.yml must declare a concurrency group")
    if jobs["build-target"].get("needs") != "prepare":
        raise AssertionError("build-target must depend on prepare")
    if jobs["build-target"].get("uses") != "./.github/workflows/release-target.yml":
        raise AssertionError(f"build-target must call ./.github/workflows/release-target.yml, got {jobs['build-target'].get('uses')!r}")
    if jobs["publish-release"].get("needs") != "build-target":
        raise AssertionError("publish-release must depend on build-target")
    if jobs["publish-npm"].get("needs") != "publish-release":
        raise AssertionError("publish-npm must depend on publish-release")
    if jobs["publish-release"].get("permissions") != {"contents": "write"}:
        raise AssertionError(f"publish-release permissions must be contents: write only, got {jobs['publish-release'].get('permissions')!r}")
    if jobs["publish-npm"].get("permissions") != {"contents": "read", "id-token": "write"}:
        raise AssertionError(f"publish-npm permissions must be contents: read + id-token: write, got {jobs['publish-npm'].get('permissions')!r}")

    matrix_entries = jobs["build-target"]["strategy"]["matrix"]["include"]
    matrix_targets = tuple(entry["target"] for entry in matrix_entries)
    if matrix_targets != EXPECTED_TARGETS:
        raise AssertionError(f"build-target matrix targets {matrix_targets} differ from expected {EXPECTED_TARGETS}")
    for entry in matrix_entries:
        runner = entry.get("os")
        if runner not in ALLOWED_HOSTED_RUNNERS:
            raise AssertionError(
                f"release-cli.yml target {entry['target']!r} uses disallowed/retired runner {runner!r} "
                f"(allowed: {sorted(ALLOWED_HOSTED_RUNNERS)})"
            )
        if entry["target"].startswith("darwin-") and entry.get("run_apple") is not True:
            raise AssertionError(f"release-cli.yml darwin target {entry['target']!r} must set run_apple: true")
        if not entry["target"].startswith("darwin-") and entry.get("run_apple") is not False:
            raise AssertionError(f"release-cli.yml non-darwin target {entry['target']!r} must set run_apple: false")
        if entry["target"] == "linux-x64" and entry.get("run_audit") is not True:
            raise AssertionError("release-cli.yml linux-x64 must set run_audit: true")
        if entry["target"] != "linux-x64" and entry.get("run_audit") is not False:
            raise AssertionError(f"release-cli.yml non-linux target {entry['target']!r} must set run_audit: false")

    # Verify per-target parallel DAG inside release-target.yml.
    tjobs = rel_target["jobs"]
    expected_dag_needs = {
        "stage-00-fetch": set(),
        "stage-20-webrt": {"stage-00-fetch"},
        "stage-30-android-runtime": {"stage-00-fetch"},
        "stage-35-apple-runtime": {"stage-00-fetch"},
        "stage-40-cli": {"stage-00-fetch"},
        "stage-50-closure": {"stage-20-webrt", "stage-30-android-runtime", "stage-35-apple-runtime", "stage-40-cli"},
        "stage-60-em-cache": {"stage-50-closure"},
        "stage-65-sdk-cache": {"stage-50-closure"},
        "stage-70-bundle": {"stage-60-em-cache", "stage-65-sdk-cache"},
        "stage-80-audit": {"stage-70-bundle"},
        "smoke-test": {"stage-70-bundle"},
    }
    for jid, want_needs in expected_dag_needs.items():
        if jid not in tjobs:
            raise AssertionError(f"release-target.yml missing required DAG job {jid!r}")
        got_needs = _as_needs_set(tjobs[jid].get("needs"))
        if got_needs != want_needs:
            raise AssertionError(f"release-target.yml:{jid} needs={sorted(got_needs)}, expected {sorted(want_needs)}")
        if str(tjobs[jid].get("runs-on", "")).strip() != "${{ inputs.os }}":
            raise AssertionError(f"release-target.yml:{jid} must use runs-on: ${{{{ inputs.os }}}}")
    audit_matrix = tuple(tjobs["stage-80-audit"].get("strategy", {}).get("matrix", {}).get("audit_stage", []))
    if audit_matrix != ("50-closure", "60-em-cache", "65-sdk-cache", "70-bundle"):
        raise AssertionError(f"release-target.yml:stage-80-audit must split across 50/60/65/70, got {audit_matrix!r}")
    if rel_target.get("permissions") != {"contents": "read"}:
        raise AssertionError(f"release-target.yml permissions must be minimal (contents: read), got {rel_target.get('permissions')!r}")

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
        # Tag pushes publish the GitHub release only; npm publication is dispatch-only (publish_npm=true).
        ("tag push v1.2.3", {"github": {"event_name": "push", "ref": "refs/tags/v1.2.3"}, "inputs": {}}, True, False),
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
    results.append("release-cli.yml + release-target.yml DAG, hosted runners, permissions, and 6 trigger modes verified")

    # 2. Execute verbatim `ver` step from prepare.
    ver_script = find_step(jobs["prepare"], step_id="ver")["run"]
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
    results.append("release-cli.yml prepare version validation script verified (3 valid, 4 invalid)")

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

    # 4b. tag push is not an npm publication trigger (dispatch-only), even with a token -> fails closed, 0 npm calls.
    proc, outs, calls, _ = run_publish_case(
        "tag-push-not-a-trigger",
        event_name="push",
        ref_val="refs/tags/v1.2.3",
        inp_pub="",
        token="fake-token",
        artifacts=full_artifacts,
    )
    assert proc.returncode != 0, "publish-npm on a tag push must fail closed"
    assert outs.get("publish_reason") == "unexpected_trigger", f"unexpected outputs: {outs}"
    assert calls == [], f"must not invoke npm on a tag push: {calls}"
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

    # 4g. valid full publish -> publishes 4 @lakeport/cli-* first, then lakeport, then create-lakeport.
    proc, outs, calls, summary = run_publish_case(
        "full-publish-ok",
        event_name="workflow_dispatch",
        ref_val="refs/heads/main",
        inp_pub="true",
        token="fake-token",
        artifacts=full_artifacts,
    )
    assert proc.returncode == 0, f"full publish failed: {proc.stderr}"
    assert outs == {"publish_status": "published", "publish_reason": "ok", "published_count": "6"}, f"unexpected outputs: {outs}"
    assert len(calls) == 6, f"expected 6 npm publish calls, got {len(calls)}: {calls}"
    expected_order = [
        "lakeport-cli-linux-x64-1.2.3.tgz",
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
        event_name="workflow_dispatch",
        ref_val="refs/tags/v1.2.3",
        inp_pub="true",
        token="fake-token",
        artifacts=full_artifacts,
        fail_on="lakeport-cli-darwin-x64-1.2.3.tgz",
    )
    assert proc.returncode != 0, "mid-stream npm failure must abort publish step"
    assert outs == {
        "publish_status": "failed",
        "publish_reason": "npm_publish_failed",
        "published_count": "2",
    }, f"expected partial failure outputs with published_count=2, got: {outs}"
    assert len(calls) == 3, f"expected stop at 3rd package, got {len(calls)}"
    assert "non-atomic" in proc.stderr and "lakeport-cli-linux-x64-1.2.3.tgz" in summary
    assert "lakeport-cli-darwin-arm64-1.2.3.tgz" in summary and "lakeport-cli-darwin-x64-1.2.3.tgz" in summary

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
    canary = load_workflow(CONSUMER_CANARY_WORKFLOW)
    rel = load_workflow(RELEASE_WORKFLOW)
    rel_target = load_workflow(RELEASE_TARGET_WORKFLOW)
    stage_action = yaml.safe_load(HERMETIC_STAGE_ACTION.read_text(encoding="utf-8"))

    ci_shells = check_shell_syntax("ci.yml", ci)
    canary_shells = check_shell_syntax("consumer-canary.yml", canary)
    rel_shells = check_shell_syntax("release-cli.yml", rel)
    rel_target_shells = check_shell_syntax("release-target.yml", rel_target)
    action_shells = check_composite_action_shell_syntax("hermetic-stage/action.yml", stage_action)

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
        canary_results = verify_consumer_canary_workflow(canary)
        rel_results = verify_release_workflow(rel, work_dir, rel_target=rel_target)
    finally:
        if cleanup_work:
            shutil.rmtree(work_dir, ignore_errors=True)

    print(
        f"[PASS] YAML + bash -n syntax checked: ci.yml ({ci_shells} steps), "
        f"consumer-canary.yml ({canary_shells} steps), release-cli.yml ({rel_shells} steps), "
        f"release-target.yml ({rel_target_shells} steps), hermetic-stage/action.yml ({action_shells} steps)"
    )
    for item in ci_results + canary_results + rel_results:
        print(f"[PASS] {item}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
