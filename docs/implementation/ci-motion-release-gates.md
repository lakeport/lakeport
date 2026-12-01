# CI Motion, Sanitizer & Release Publication Gates

Date: 2026-11-22
Status: Bounded workflow tranche verified locally; hosted GitHub Actions execution of updated workflows and wider host/platform gates remain unrun.
Scope: `.github/workflows/ci.yml`, `.github/workflows/release-cli.yml`, `tests/workflows/verify_workflows.py`, and this evidence note.

> **Trust & proof boundary:** Workflow YAML, shell glue, stubbed `npm` verification harnesses, and C/Node test invocations are **trusted operational glue verified empirically**, not Lean kernel proofs. No source proof claim is made for workflow files.

---

## 1. Baseline CI Run `45060041817` — Bound to Limited Actual Scope

Inspected baseline GitHub Actions run:
- **Run ID:** `45060041817` ([actions/runs/45060041817](https://github.com/lakeport/lakeport/actions/runs/45060041817))
- **Workflow:** `Lakeport CI` (`.github/workflows/ci.yml`)
- **Branch / Head SHA:** `main` at `850eee9506a25189d43d5612b544fc4492fbc21b`
- **Window:** `2026-11-22T19:18:55Z` to `2026-11-22T19:28:34Z` (`conclusion: success`)

### What Run `45060041817` Actually Executed

| Job | Job ID | Actual Executed Scope |
| --- | --- | --- |
| `Scripts & npm Manifests` | `137323777037` | `bash -n` on 6 shell scripts; JSON `name`/`version` presence check on 10 `package.json` files. |
| `C FFI & Native Motion ASan/UBSan` | `137323777043` | Installed Lean 4.35.0 via `elan`, then **compile-only (`-c`)** of `packages/lakeport-cli/c/cli_ffi.c` to `/tmp/cli_ffi_asan.o` with `-Wall -Wextra -fsanitize=address,undefined`. **Zero native motion files were compiled and zero ASan/UBSan binaries were executed.** |
| `CLI, LSP, Lean Verifier & Router` | `137323776854` | Built `lakeport` CLI on `ubuntu-24.04`; verified `lp-tsx-schema.json`; built `LakeportStyle` SDK oleans; built & tested `tools/lakeport-lsp`; built & self-tested `tools/lean-verify`; ran `lake -d packages/lakeport-router build`; ran 3 offline-safe CLI framework subsets (`-k tsx.`, `-k lpcss`, `-k native_inputs`). |
| `Cross-Platform CLI Build (darwin-arm64)` | `137323777061` | Built `lakeport` CLI and ran `lakeport --version` on `macos-15`. |
| `Cross-Platform CLI Build (win32-x64)` | `137323777021` | Prepared MSYS2 MinGW headers/zlib, built `lakeport.exe`, and ran `lakeport.exe --version` on `windows-2022`. |

### What Run `45060041817` Did NOT Establish

- No native motion C compilation or ASan/UBSan runtime execution (`test_lp_gesture_spring.c`, `test_lp_gesture_spring_plugin.c`).
- No runtime sanitizer execution of `packages/lakeport-cli/c/cli_ffi.c` (compile-only).
- No standalone web motion/virtual tests (`packages/lakeport-web/tests/motion_virtual_test.mjs`).
- No EMSDK/Wasm codec or browser tests (`W0`–`W6`, `multi_instance_reduced_motion.test.mjs`, `test_web_router_motion.mjs`).
- No full `lakeport test` suite, no Linux/macOS/Windows/iOS/Android GUI host execution, and no `.github/workflows/release-cli.yml` run.

---

## 2. Workflow Changes Implemented

### A. `.github/workflows/ci.yml`

1. **Corrected misleading job/step naming and added real bounded native motion ASan/UBSan runtime tests (`c-sanitizers`):**
   - Renamed job `c-sanitizers` from `C FFI & Native Motion ASan/UBSan` to **`Native Motion ASan/UBSan Tests & C FFI Compile Check`**.
   - Added step `motion_core_san`: compiles `packages/lakeport-native-motion/src/lp_gesture_spring.c` + `packages/lakeport-native-motion/tests/test_lp_gesture_spring.c` with `-std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer -lm` and executes it with `ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1`.
   - Added step `motion_plugin_san`: compiles `packages/lakeport-virtual/native/linux/lp_gesture_spring_plugin.c` + `packages/lakeport-native-motion/tests/test_lp_gesture_spring_plugin.c` with `-DLAKEPORT_PLUGIN_NO_GTK` (zero GTK or Lean dependency) under the same ASan/LSan/UBSan flags and executes it.
   - Explicitly labeled `cli_ffi_compile` as **`Compile-check cli_ffi.c with -Wall -Wextra -fsanitize=address,undefined (compile-only)`** so compile-only checking is never conflated with runtime sanitizer coverage.
2. **Added standalone web motion & virtual viewport tests (`web-motion-standalone`):**
   - Added job `web-motion-standalone` (`Web Motion & Virtual Standalone Tests (Node)`) running `node packages/lakeport-web/tests/motion_virtual_test.mjs` on Node 22 (`ubuntu-24.04`).
   - **Prerequisite inspection note (no mocking):** Inspected `packages/lakeport-web/tests/multi_instance_reduced_motion.test.mjs` and `packages/lakeport-cli/tests/test_web_router_motion.mjs`. Both import `packages/lakeport-cli/tests/fixtures/actual-codec.mjs`, which requires a compiled EMSDK/Wasm codec fixture (`LAKEPORT_TEST_CODEC_WASM` / `app_lp2.wasm`; see `packages/lakeport-cli/tests/run_web_fixture_units.sh`). They are therefore **not** standalone Node tests and remain gated on EMSDK/Wasm CI rather than mocked.
3. **Added workflow regression gate & bounded job timeouts:**
   - Added `python3 tests/workflows/verify_workflows.py` to `scripts-and-manifests` (renamed `Scripts, Manifests & Workflow Verification`).
   - Added bounded `timeout-minutes` to every job in `ci.yml` (`10`–`30` min).

### B. `.github/workflows/release-cli.yml`

1. **Fail-closed npm publication prerequisites (`publish-npm`):**
   - Removed the silent `exit 0` when `NPM_TOKEN` (`NODE_AUTH_TOKEN`) is empty.
   - Since 2026-12-01 npm publication is dispatch-only: a `push` of tag `refs/tags/v*` creates the GitHub release but never publishes to npm (the package names are not yet claimed). When npm publication is requested (`workflow_dispatch` with `publish_npm: true`), `publish-npm` now **fails clearly (`exit 1`)** with `publish_status=failed`, `publish_reason=missing_npm_token`, `published_count=0`, stderr diagnostics, and `$GITHUB_STEP_SUMMARY` output if `NPM_TOKEN` is absent.
   - Before invoking `npm publish` on any tarball, `publish-npm` runs a preflight check verifying all 7 expected tarballs exist unambiguously (`@lakeport/cli-{linux-x64,linux-arm64,darwin-arm64,darwin-x64,win32-x64}`, `lakeport`, `create-lakeport`), failing before any upload (`publish_reason=missing_tarballs`) if any tarball is absent or ambiguous. Multi-package `npm publish` itself is **not** atomic on npm; a mid-sequence failure exits non-zero with `publish_status=failed`, `publish_reason=npm_publish_failed`, the actual `published_count`, and a step summary listing packages already uploaded for manual reconciliation.
   - Emits `publish_status=published`, `publish_reason=ok`, `published_count=7` only after all 7 `npm publish --access public --provenance` calls succeed.
2. **Preserved build-only dispatch and explicit skipped vs published outputs (`publish-release`):**
   - `workflow_dispatch` with default `publish_npm: false` (including when dispatched on a tag ref) continues to build/package/smoke-test all 5 targets, merge `SHA256SUMS.txt` and `release-manifest.json`, skip `Create GitHub Release`, and skip `publish-npm`.
   - Added job outputs `release_mode`, `github_release_status` (`published` vs `skipped`), `npm_publish_requested` (`true` vs `false`), and `npm_publish_expected_status` (`requested` vs `skipped`) plus `$GITHUB_STEP_SUMMARY` reporting.
   - Added bounded `timeout-minutes` (`45` for `build-cli`, `15` for `publish-release` and `publish-npm`).

### C. `tests/workflows/verify_workflows.py`

Lightweight non-mirroring behavioral verification script:
- Parses both workflow YAML files, enforces bounded `timeout-minutes`, checks `bash -n` on all bash steps, verifies job dependencies, output wiring, `build-cli` matrix-to-`publish-npm` target parity, and existence of referenced repo files.
- Parses and evaluates the boolean `if:` expressions with a bounded subset evaluator (`startsWith`, `||`, `&&`, `==`, `!=`, `!` — not full GitHub-hosted Actions runtime parity) across tag push, branch push, build-only dispatch (on branch and tag refs), and `publish_npm=true` dispatch.
- Extracts and **executes verbatim** the bash scripts from `release-cli.yml` (`build-cli/ver`, `publish-release/mode`, `publish-release/status`, `publish-npm/publish`) in an isolated disk-backed work directory (refusing `/dev/shm`) using a stubbed `npm` binary on `PATH` across positive and negative cases (including missing `NPM_TOKEN`, missing/ambiguous tarballs, unexpected triggers, exact 7-package publish order with `--access public --provenance`, and mid-stream non-atomic `npm` failure reporting).
- With `--execute-ci-motion`, extracts and **executes verbatim** the `ci.yml` `motion_core_san`, `motion_plugin_san`, and `web_motion_test` steps.

---

## 3. Executed Local Verification Receipts

- **Host resources before tests:** `MemAvailable = 49–51 GiB` (`59 GiB` total, well above `16 GiB` floor); `/` disk available `69–70 GiB`; disk-backed scratch under `/home/ubuntu/.cache/lakeport/tasks/ci-motion-release-gates` (zero `/dev/shm` usage).
- **Toolchain observed:** `cc (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0`, Node `v22.23.4`, Python `3` with system `PyYAML 6.0.1` (`python3-yaml`).

| Check Command | Result | Scope / Notes |
| --- | --- | --- |
| `python3 tests/workflows/verify_workflows.py` | **PASS** (`rc=0`) | YAML + `bash -n` (`ci.yml`: 18 steps, `release-cli.yml`: 9 steps), GHA `if:` truth tables (4 modes), verbatim `ver` (7 cases), `mode`/`status` (4 cases), `publish-npm` (8 positive/negative cases with stub `npm`). |
| `python3 tests/workflows/verify_workflows.py --work-dir /home/ubuntu/.cache/lakeport/tasks/ci-motion-release-gates/final-verify --execute-ci-motion` | **PASS** (`rc=0`, `4.60s`, peak child RSS `84,764 KiB` / ~`83 MiB`) | Executed verbatim `ci.yml` steps: `test_lp_gesture_spring` (`6/6` suites, ASan+LSan+UBSan, `~4.1 µs/frame` 120Hz bench), `test_lp_gesture_spring_plugin` (ASan+LSan+UBSan headless `-DLAKEPORT_PLUGIN_NO_GTK`), `motion_virtual_test.mjs` (`7/7` suites, Node 22). |
| `bash -n` on 6 scripts + Node manifest validation (10 `package.json` files) | **PASS** (`rc=0`) | Exact `scripts-and-manifests` shell/manifest checks passed locally. |

---

## 4. Unrun Hosted Gates & Remaining Work

| Gate | Status | Notes |
| --- | --- | --- |
| Hosted GitHub Actions run of updated `.github/workflows/ci.yml` (`ubuntu-24.04`, `macos-15`, `windows-2022`) | **Unrun** | Branch not pushed/merged in this bounded worktree task; requires PR/push to execute on GitHub-hosted runners. |
| Hosted GitHub Actions run of updated `.github/workflows/release-cli.yml` (5-target build, build-only dispatch, tag release, real npm publish) | **Unrun** | No tags, deployments, publishing, or secret requests performed in this task. |
| `packages/lakeport-cli/c/cli_ffi.c` runtime execution under ASan/UBSan | **Unrun / Compile-only in CI** | `c-sanitizers` honestly labels `cli_ffi.c` as compile-only (`-c`); runtime sanitizer tests would need a Lean-linked or standalone FFI test harness. |
| EMSDK/Wasm web motion & router tests (`multi_instance_reduced_motion.test.mjs`, `test_web_router_motion.mjs`, `run_web_fixture_units.sh`, W0–W6 browser gates) | **Unrun** | Require compiled Wasm codec fixture / EMSDK / browser runners; excluded from standalone Node CI job rather than mocked. |
| Platform-native motion adapters (`lp_motion_gtk.c` with live GTK4, `LpMotionApple.swift`, `LpMotionAndroid.java`, `lp_motion_win32.cpp`) | **Unrun** | Outside this lightweight workflow tranche; require target SDKs/OS hosts and GUI/device gates. |
| Full `lakeport test` suite, Lean/CLI builds, and cross-platform app conformance | **Unrun in this tranche** | Intentionally excluded by low-resource scope; this tranche is not a substitution for wider host/platform gates. |
