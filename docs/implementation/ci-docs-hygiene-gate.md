# CI Docs Hygiene Gate Wiring

Date: 2026-11-22
Status: Bounded CI wiring verified locally in lightweight mode; hosted GitHub Actions execution and all C/Lean/Wasm/browser/native build gates remain unrun in this tranche.
Scope: [`.github/workflows/ci.yml`](../../.github/workflows/ci.yml), [`tests/workflows/verify_workflows.py`](../../tests/workflows/verify_workflows.py), and this note.

> **Trust & proof boundary:** Workflow YAML, shell syntax checks, Python docs-hygiene checks, and `verify_workflows.py` are **trusted operational glue verified empirically** — not Lean kernel proofs. No `.lean` source, proof, axiom closure, scheduler, CLI, runtime, or docs-hygiene checker/baseline file was modified. `verify_workflows.py` evaluates a bounded GitHub Actions expression subset and isolated local fixtures; it does **not** establish full hosted GitHub Actions runtime parity.

---

## 1. Changes Implemented

1. **[`.github/workflows/ci.yml`](../../.github/workflows/ci.yml) (`scripts-and-manifests` job):**
   - Updated job display name to `Scripts, Manifests, Docs Hygiene & Workflow Verification`.
   - Added unconditional step `docs_hygiene` (`Check documentation hygiene and fixture tests`) running the existing standalone docs hygiene checker and 7-test fixture suite from commit `7b0ab38a`:
     - `python3 scripts/check-docs-hygiene.py --strict-baseline --check-fragments`
     - `python3 scripts/test-check-docs-hygiene.py`
   - Preserved [`scripts/docs-hygiene-baseline.json`](../../scripts/docs-hygiene-baseline.json) verbatim (no allowlist broadening, no baseline suppression).

2. **[`tests/workflows/verify_workflows.py`](../../tests/workflows/verify_workflows.py) (`verify_ci_workflow`):**
   - Verified `scripts-and-manifests` declares an unconditional `docs_hygiene` step without inline `${{` expressions, invoking both [`scripts/check-docs-hygiene.py`](../../scripts/check-docs-hygiene.py) (with strictly `--strict-baseline` and `--check-fragments`, rejecting shell suppression such as `|| true`) and [`scripts/test-check-docs-hygiene.py`](../../scripts/test-check-docs-hygiene.py), and checked existence of [`scripts/docs-hygiene-baseline.json`](../../scripts/docs-hygiene-baseline.json).
   - Executed the extracted `ci.yml` checker command inside an isolated disk-backed `work_dir` (refusing `/dev/shm`, idempotent across `--work-dir` reuse) against three negative fixtures (`bad-missing-link`, `bad-fragment`, `stale-baseline`), asserting non-zero rejection (`rc=1`) on each.

---

## 2. Local Verification Receipts (Lightweight Mode)

Executed on the combined worktree tree (parent base `a24318f2`, containing reviewed CI/runtime `90a04fe3`, docs checker `7b0ab38a`, and unvalidated scheduler `b0e14590`, with only this tranche's files modified). Scratch artifacts used disk-backed `/home/ubuntu/.cache/lakeport/tasks/ci-docs-hygiene` (zero `/dev/shm` usage) and were cleaned after verification.

| Command | Result | Observed Details |
| --- | --- | --- |
| `python3 scripts/check-docs-hygiene.py --strict-baseline --check-fragments` | **PASS** (`rc=0`) | Scanned 247 markdown files, 631 relative links (466 valid); preserved exact visible historical baseline: 165 missing/external link occurrences across 34 files and 7 historical duplicate doc prefixes (`214, 215, 216, 217, 250, 259, 262`); 0 new missing links, 0 stale baseline entries, 0 new duplicate prefixes. |
| `python3 scripts/test-check-docs-hygiene.py` | **PASS** (`rc=0`) | `7/7` tests passed (6 isolated fixture suites + live repository check). |
| `python3 tests/workflows/verify_workflows.py` (lightweight, without `--execute-ci-motion`, plus repeated `--work-dir` idempotency check) | **PASS** (`rc=0`) | YAML + `bash -n` (`ci.yml`: 19 steps, `release-cli.yml`: 9 steps), `docs_hygiene` references + 3 negative fixture rejections, `ci.yml` structure/honesty, `release-cli.yml` subset `if:` + verbatim `ver`/`mode`/`status`/`publish-npm` checks. |
| `bash -n` on all 6 `scripts-and-manifests` shell scripts | **PASS** (`rc=0`) | `packages/lakeport-cli/build.sh`, `scripts/install.sh`, `scripts/release/package-cli.sh`, `tools/lean-verify/build.sh`, `packages/lakeport-context/build.sh`, `packages/lakeport-context/check.sh`. |

Measured host headroom during verification: `MemAvailable` `49 GiB` -> `47 GiB` (`59 GiB` total), `/` free `65 GiB` -> `64 GiB` (`85%` used), peak child RSS `18,160 KiB` (~`17.7 MiB`).

---

## 3. Explicitly Unrun Gates

- **Hosted GitHub Actions execution** of updated `.github/workflows/ci.yml` (`ubuntu-24.04`, `macos-15`, `windows-2022`) and `.github/workflows/release-cli.yml`: **Unrun** (no push, PR update, tag, release, or live CI trigger in this bounded worktree task).
- **`verify_workflows.py --execute-ci-motion`** (native motion C ASan/UBSan + standalone Node web motion), C/Lean/Wasm/LSP/browser/native host builds and test suites: **Unrun** (excluded by low-resource scope; see [`ci-motion-release-gates.md`](ci-motion-release-gates.md) and [`review-startup-and-ci-gates.md`](review-startup-and-ci-gates.md) for prior local receipts).
- **Lean kernel proof replay** and scheduler validation (`b0e14590`): **Unrun** (out of scope for this CI docs-hygiene commit).
