# Managed-Runtime Bootstrap Repair Evidence (`lakeport setup`)

## 1. Confirmed Before-Fix P0 Defects

Reproduced both in prior root audit (`53e267fe...`, source `6ad2a3c7`, see `docs/implementation/managed-runtime-bootstrap-findings.md`) and directly re-confirmed read-only against the root-integrated official-parser CLI binary `/home/ubuntu/.t3/worktrees/lakeport/t3-3cd206b3/packages/lakeport-cli/bin/lakeport` (SHA-256 `5038da1970b2674e30740ab8680ad4fc87c86f4639ae94bc8707ba05f87ef350`, source `2fc63f994cee405019a9b581ee23be10899bfc10`):

1. **Broken default release repository, route, and asset naming (Repro 1)**:
   - Command: `lakeport setup --web --dry-run --force --json` in an isolated `LAKEPORT_HOME` with empty config.
   - Observed before-fix (`5038da19...`): planned `https://github.com/lakeport-dev/lakeport/releases/download/latest/lakeport-runtime-linux-x64.tar.gz` and `https://github.com/lakeport-dev/lakeport/releases/download/latest/SHA256SUMS.txt`.
   - Defects: wrong org (`lakeport-dev` instead of canonical `lakeport/lakeport`), wrong GitHub latest route (`/releases/download/latest/` instead of `/releases/latest/download/`), and unversioned nonexistent asset name (`lakeport-runtime-linux-x64.tar.gz` instead of packager's `lakeport-runtime-<VERSION>-<TARGET>.tar.gz`).
2. **Unsafe admission & destructive prefix/config overwrite (Repro 2)**:
   - Command: `lakeport setup --web --offline --json` with a seeded managed prefix (`manifest.json` + `old-generation.txt` + `toolchain.json` containing `operatorCustomKey`) and a checksum-valid local tarball containing only `manifest.json` (`{"schema":"wrong/1"}`) + `new-only.txt`.
   - Observed before-fix (`5038da19...`): exited `0` with `setup.runtime.outcome = "installed"`, deleted `old-generation.txt`, left `new-only.txt` installed, and overwrote `toolchain.json` destroying `operatorCustomKey`.
   - Root causes: `Setup.lean` previously performed only outer tar SHA-256 + `tar -tzf` path-name check (permitting symlinks/hardlinks/FIFOs/setuid modes), unconditionally `rm -rf`'d the active runtime directory before renaming, performed no bundle manifest/schema/target/pin/file-bijection/archive-magic validation, held no prefix or compile locks, and overwrote `toolchain.json` wholesale.

## 2. Shared Versioned Contract & Architecture

### Single Shared Contract (`runtime-bundle-contract.json`)
- File: `packages/lakeport-cli/src/LakeportCli/runtime-bundle-contract.json`
- SHA-256: `238e7da41ffee08a762a8dda17b837cdfcaf428653317b3cdf4152ba76d91f13`
- Contract schema: `lakeport.runtime-bundle-contract/1`
- Runtime bundle schema: `lakeport.runtime-bundle/2` (legacy `lakeport.runtime-bundle/1` explicitly recognized and rejected with actionable error)
- Consumed by **both** frontend (`Setup.lean` via `include_str "runtime-bundle-contract.json"`) and producer (`scripts/release/package-cli.sh` step `[4b/5]`).
- Pins enforced by both sides:
  - `release_repository`: `lakeport/lakeport`
  - `default_release_base_url`: `https://github.com/lakeport/lakeport/releases`
  - `pins`: Lean `4.35.0` (`leanprover/lean4:v4.35.0`), EMSDK `3.1.44`, Tailwind `4.3.5`
  - `required_webrt_pins`: pinned SHA-256s for `webrt/build/init/libInit.a`, `webrt/build/leanrt/libleanrt.a`, `webrt/build/libuv/libuv.a`
  - `allowed_top_level_dirs`: `archives`, `closure`, `webrt`, `em-cache`, `sdk`; `allowed_top_level_files`: `manifest.json`
  - `required_files`: `manifest.json`, `archives/libStd.a`, `closure/archives/libComponentEntry2Closure.a`, `closure/historical-receipt.json`, `closure/relocation-manifest.json`, `webrt/build/{init/libInit.a,leanrt/libleanrt.a,libuv/libuv.a,include/lean/lean.h}`, `em-cache/sysroot/lib/wasm32-emscripten/{libc.a,libc++-noexcept.a,libc++abi-noexcept.a,libcompiler_rt.a}`, `sdk/packages/lakeport-cli/src/.lakeport-sdk-marker`, `sdk/packages/lakeport-style/LakeportStyle.lean`, `sdk/web-runtime/boot.mjs`
  - `required_non_empty_prefixes`: `closure/lib/`, `webrt/build/include/`, `em-cache/`, `sdk/packages/lakeport-style/`, `sdk/packages/lakeport-cli/src/`, `sdk/templates/`, `sdk/web-runtime/`

### Consumer Repair (`packages/lakeport-cli/src/LakeportCli/Setup.lean`)
- **Release URL planning & strict `SHA256SUMS.txt` resolution**:
  - Default `latest` queries `https://github.com/lakeport/lakeport/releases/latest/download/SHA256SUMS.txt` (following HTTP 302 redirects via hardened `curl --proto =http,https --proto-redir =http,https --max-redirs 5 --connect-timeout 20 --max-time 600 --fail --location`) and resolves the unique versioned `lakeport-runtime-<VERSION>-<TARGET>.tar.gz` asset from strict-parsed `SHA256SUMS.txt`.
  - Legacy `LAKEPORT_RELEASE_BASE_URL` overrides ending in `/releases/download` or `/releases/latest/download` normalize cleanly to `/releases`.
  - Explicit `LAKEPORT_RELEASE_VERSION` supports both raw (`0.0.0-starter.1`) and `v`-prefixed (`v0.0.0-starter.1`), routing to `/releases/download/v<raw>/SHA256SUMS.txt` while rejecting empty, non-alphanumeric-leading, slash, query/fragment/percent, control-char, and `..` tokens.
  - `file://` and local directory mirrors support flat and tag-subdirectory layouts.
  - Local `LAKEPORT_RUNTIME_TARBALL` overrides require a valid non-zero 64-hex `LAKEPORT_RUNTIME_SHA256` (or sibling `SHA256SUMS.txt` exact entry) and reject missing/placeholder/mismatched checksums.
- **Pre/post-extraction tar security & full bundle admission**:
  - Pre-extraction dual audit (`tar -tzf` + `tar -tvzf`) via `validateTarListingPure`: rejects empty archives, line-count mismatches (embedded newlines), non-regular/non-dir types (symlinks, hardlinks, FIFOs, devices, sockets), setuid/setgid/sticky mode bits, absolute/drive-prefixed/`..`/backslash/control-char paths, duplicate entries, paths outside contract top-level dirs/files, and prebaked `closure/receipt.json`.
  - Extraction via `tar --no-same-owner --no-same-permissions -xzf` into a disk-backed staging directory under `toolchains/.staging/`, refusing `/dev/shm` paths.
  - Post-extraction filesystem audit via `find` (rejecting any non-regular file or symlink/special file), full SHA-256 bijection against `manifest.json` (zero missing, zero mismatched, zero stray files), `!<arch>\n` magic verification on all required `.a` archives, and `closure/historical-receipt.json` + `closure/relocation-manifest.json` coherence verification.
  - Materializes derived `closure/receipt.json` (leaving `closure/historical-receipt.json` byte-for-byte untouched) with rewritten managed `closure/lib/` and `closure/archives/libComponentEntry2Closure.a` paths plus top-level `relocation_provenance`.
- **Transactional activation, locking, recovery & config preservation**:
  - Acquires non-blocking prefix lock `toolchains/.setup-runtime.lock` (`flock -n`).
  - During the brief activation critical section only, acquires canonical compile locks (`pure-compile.lock` then `lean-build.lock` under `Toolchain.locksDir`) via non-blocking `flock -n` so active `lakeport check`/`build` invocations never observe a torn runtime tree.
  - Promotes validated staging directory to `toolchains/runtime-generations/<gen>`, writes `.runtime-tx-journal.json`, atomically swaps symlinks (`toolchains/runtime -> runtime-generations/<gen>`, `toolchains/repo -> runtime/sdk`) and temp+rename `toolchains/toolchain.json` (preserving all unrelated operator keys and unrelated `sha256` map entries while persisting freshly discovered/installed tool paths such as `tailwindBin`), and removes the journal on commit.
  - Automatic rollback on commit failure and automatic crash-journal recovery on next invocation.
  - Zero disk mutation on `--dry-run` and `--check`; `--check` re-validates the full active bundle on disk (detecting 1-byte tampering).
  - Honest `os_action_required` guidance on `win32-*` hosts without claiming Windows runtime bootstrap works.

### Producer Repair (`scripts/release/package-cli.sh`)
- Added `--runtime-only` and `--sdk-source-dir <path>` flags to allow deterministic runtime-bundle packaging without rebuilding CLI tarballs.
- Step `[4b/5]` reads `packages/lakeport-cli/src/LakeportCli/runtime-bundle-contract.json`, verifies coherence between `closure/historical-receipt.json`, all 224 `closure/lib/` artifacts, `closure/archives/libComponentEntry2Closure.a`, `archives/libStd.a`, `webrt/build/{init,leanrt,libuv,include}`, `em-cache/`, and an explicit `git ls-files` snapshot of bundled SDK packages (`lakeport-style`, `lakeport-router`, `lakeport-effects`, `lakeport-json`, `lakeport-xml`, `lakeport-cli/src` marker, `templates`, `web-runtime`, host bridges), emits `closure/relocation-manifest.json` + `manifest.json` (`lakeport.runtime-bundle/2`), and records `runtime_bundle_schema` and `runtime_bundle_contract_schema` in `release-manifest.json`.

## 3. Executed Verification Results

### Built Binary & Packaging Artifacts (Observed Pre-Deferral)
- Built repaired CLI binary (before the final pure kernel-reduction refactor in `Setup.lean`):
  - Path: `/home/ubuntu/.cache/lakeport/tasks/setup-bootstrap-repair-20261123/bin/lakeport`
  - SHA-256: `74c48f348b6b991fc153240dd5f360610667f556dc04e9ce7c90a53979780773`
- Packaged v2 runtime bundle (`scripts/release/package-cli.sh --runtime-only --target linux-x64 --version 0.0.0-starter.1`):
  - Asset: `lakeport-runtime-0.0.0-starter.1-linux-x64.tar.gz`
  - Size: `79,799,508` bytes
  - SHA-256: `d1dea577c5b0102e5b921ceb386eeba32065ae6cd97df2d13c87380da8d7d285`
  - Contents: `1,724` manifest-attested files (`archives`: 1, `closure`: 227 [224 `closure/lib/` artifacts + `historical-receipt.json` + `relocation-manifest.json` + `libComponentEntry2Closure.a`], `webrt`: 10, `em-cache`: 1,370, `sdk`: 116).

### Automated Integration Suite (`packages/lakeport-cli/tests/setup_managed_runtime_test.py --skip-full-build`)
Command executed against `74c48f348b6b...`:
```bash
python3 packages/lakeport-cli/tests/setup_managed_runtime_test.py \
  --cli-bin /home/ubuntu/.cache/lakeport/tasks/setup-bootstrap-repair-20261123/bin/lakeport \
  --work-dir /home/ubuntu/.cache/lakeport/tasks/setup-bootstrap-repair-20261123/test-run-fast \
  --skip-full-build \
  --summary-out /home/ubuntu/.cache/lakeport/tasks/setup-bootstrap-repair-20261123/fast-summary.json
```
Observed exit code `0` (`ALL SETUP MANAGED-RUNTIME TESTS PASSED`):
- **TEST 1**: Repro 1 (`--dry-run --force --json` selects canonical `https://github.com/lakeport/lakeport/releases/latest/download/SHA256SUMS.txt` and `lakeport-runtime-<version>-linux-x64.tar.gz` with zero filesystem mutation), legacy `/releases/download` normalization, explicit raw & `v`-prefixed version routing, `file://` layout, tag-injection & unsafe-URL rejection.
- **TEST 2**: Repro 2 (`manifest.json` wrong schema + `new-only.txt` rejected with exit `1` and byte-for-byte preservation of seeded prefix & `toolchain.json`) + **22 negative admission/tar/checksum/`/dev/shm` cases** (missing/zero/mismatched tar checksums, legacy v1 rejection, wrong target/Lean/EMSDK pins, missing required archive, corrupted disk file, stray undeclared file, tar symlink/hardlink/FIFO/setuid/traversal/absolute/duplicate/prebaked-receipt, unversioned/ambiguous/duplicate/malformed `SHA256SUMS.txt`, `/dev/shm` `LAKEPORT_HOME` refusal).
- **TEST 3**: Productive v2 bundle packaging via `package-cli.sh --runtime-only`, plus **bad `!<arch>\n` magic rejection** on a SHA-256-consistent mutated copy of the productive bundle with byte-for-byte prefix/config preservation.
- **TEST 4**: Controlled loopback HTTP 302 redirect install (`/releases/latest/download/SHA256SUMS.txt` 302 -> `/releases/download/v0.0.0-starter.1/SHA256SUMS.txt` 200 -> tarball 302 -> 200), explicit raw & `v`-prefixed direct HTTP 200 installs, legacy `/releases/download` override over HTTP 302, atomic generation symlink layout, operator config (`operatorCustomKey`, `/operator/custom.a`) + fresh `tailwindBin` persistence, unchanged `closure/historical-receipt.json` (`84559092...`), derived `closure/receipt.json` verified coherent across `closureArchive` + all `220` module `.olean` SHA-256s + all `9` closure-provided `LakeportStyle` SDK module sources, `--check` intact (`cached`, `ready: true`), and isolated `lakeport doctor --target web --json` (`ok: true`, `pinsVerified: true`) + isolated `lakeport init` with zero ambient repo/toolchain env vars.
- **TEST 5**: Non-blocking prefix `.setup-runtime.lock` contention, non-blocking isolated `pure-compile.lock` contention, crash-journal recovery removing an uncommitted dangling generation while preserving active state, and 1-byte tamper detection under `--check`.

### Static Checks & Read-Only Borrowed-Artifact Integrity
- `bash -n scripts/release/package-cli.sh`: exit `0`
- `python3 -m py_compile packages/lakeport-cli/tests/setup_managed_runtime_test.py`: exit `0`
- Read-only borrowed artifacts verified byte-for-byte untouched: `historical-receipt.json` (`84559092...`), `libComponentEntry2Closure.a` (`d8392de4...`), `libStd.a` (`24e41851...`), `libleanrt.a` (`a48a2400...`), and before-fix official-parser CLI binary (`5038da19...`).
- Host `/proc/vmstat` `oom_kill` remained unchanged at `11`.

## 4. Explicit UNRUN Handoff (Deferred per Compiler-Wave Coordination)

Per parent compiler-wave coordination, after `task-149` settled and Tests 1–5 passed on `74c48f348b6b...`, we completed a pure kernel-reduction refactoring in `packages/lakeport-cli/src/LakeportCli/Setup.lean` (replacing `strDropRightWhile`, `Array.contains`, `Array.qsort`, and `Std.Range.forIn` inside pure admission functions with structurally recursive `pureDropRightWhile`, `pureContains`, `pureMergeSort`, and `List` helpers) and aligned the proof tactics in `packages/lakeport-cli/tests/setup_admission_proofs.lean`, and **deferred all new Lean/CLI compilation and heavy `lakeport check`/`build web` invocations** until the parent's serialized renderer 221-SDK execution wave settles.

**Exact UNRUN verification commands for the parent's single combined build (`Setup` + official-parser `2fc63f994cee405019a9b581ee23be10899bfc10` + coherent 221-SDK)**:

1. **Combined CLI compile & link** (acquiring canonical `pure-compile.lock` then `lean-build.lock`, checking `MemAvailable >= 16 GiB`, finite ancestor cgroup headroom `>= 16 GiB`, `DiskFree >= 10 GiB`):
   ```bash
   /usr/bin/flock -n /home/ubuntu/.cache/lakeport/locks/pure-compile.lock \
     /usr/bin/flock -n /home/ubuntu/.cache/lakeport/locks/lean-build.lock \
     bash packages/lakeport-cli/build.sh
   ```
2. **Kernel proof verification** (confirming zero errors, zero warnings, and `#print axioms` showing zero `sorryAx`, zero `Lean.ofReduceBool`/`Lean.trustCompiler`):
   ```bash
   /usr/bin/flock -n /home/ubuntu/.cache/lakeport/locks/pure-compile.lock \
     /usr/bin/flock -n /home/ubuntu/.cache/lakeport/locks/lean-build.lock \
     env LEAN_PATH="<cli-build-olean-dir>" \
     /home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin/lean \
     -j1 packages/lakeport-cli/tests/setup_admission_proofs.lean
   ```
3. **Full Tests 1–6 acceptance including isolated fresh-project `init -> check -> build web`** (do NOT wrap in `flock` — Test 6 invokes `lakeport check` and `lakeport build web` which acquire canonical compile locks internally):
   ```bash
   python3 packages/lakeport-cli/tests/setup_managed_runtime_test.py \
     --cli-bin "<combined-lakeport-bin>" \
     --overlay-config "<coherent-221-sdk-overlay-toolchain.json>" \
     --sdk-source-dir "<coherent-221-sdk-repo-root>" \
     --work-dir /home/ubuntu/.cache/lakeport/tasks/setup-bootstrap-final-acceptance \
     --summary-out /home/ubuntu/.cache/lakeport/tasks/setup-bootstrap-final-acceptance/summary.json
   ```

## 5. Trust Boundary & Honest Limitations

- **Kernel-proved vs. trusted IO/OS boundary**:
  - `packages/lakeport-cli/tests/setup_admission_proofs.lean` targets ONLY pure decision functions in `Setup.lean` (`validateVersionToken`, `normalizeReleaseBaseUrl`, `planRuntimeRelease`, `parseSha256SumsStrict`, `resolveRuntimeChecksumEntry`, `validateTarEntryPair`, `validateTarListingPure`, `validateBundleManifestPure`, `mergeAssocList`, `mergeToolchainConfigJson`).
  - The IO/OS boundary remains explicitly trusted and empirically tested (not kernel-proved): `curl`, `tar`, `find`, `flock`, `ln -sfn` / `rename(2)`, `Ffi.sha256File`, and OS filesystem semantics.
- **Integrity vs. cryptographic publisher authenticity**:
  - Verifying tarballs against `SHA256SUMS.txt` hosted on the same GitHub release authority protects against transport corruption, truncation, mismatched assets, and unversioned route drift, **not** against a compromised release host or repository account. Independent cryptographic authenticity (detached signatures / Sigstore / cosign verification against pinned public keys) is a future release-hardening step and is not claimed here.
- **Multi-step swap atomicity**:
  - Replacing `toolchains/runtime` symlink, `toolchains/repo` symlink, and `toolchains/toolchain.json` is three POSIX rename operations wrapped by `.runtime-tx-journal.json`, rollback on error, and crash-journal recovery on next run — not a single kernel transaction.
- **Platform scope**:
  - Packaging and runtime bootstrap were executed on `linux-x64` only. `darwin-arm64`, `darwin-x64`, and `linux-arm64` runtime bundles were not packaged or executed on those host OSes, and `win32-*` honestly reports `os_action_required`.

## Parent integration review — candidate remains unpromoted

The audit branch integrates `9f809d65` as a review candidate, not final acceptance. Its final source after the pure reduction refactor, kernel proof suite, and isolated fresh-project check/build remain unrun until a coordinated compiler wave and coherent current SDK are available. Earlier tests used the separately identified pre-refactor binary.

Parent source review identified follow-up transaction questions: crash recovery catches individual restoration failures and then deletes the journal; recovery runs under the setup-prefix lock before acquiring the canonical compile-lock pair; previous absent runtime/repo/config states are not fully represented or restored in every path. These require fault-injection acceptance before promotion. Archive `!<arch>` magic alone establishes a container format, not the actual Wasm object target or complete linkability.

The embedded `runtime-bundle-contract.json` is also a CLI build input. Parent integration now hashes it for incremental `Setup` invalidation and includes it in the native build receipt's source closure. [The recording-compiler fixture](../../packages/lakeport-cli/tests/test_embedded_contract_build.py) executes the production Lean-stage body and verifies cold/unchanged builds, changed contract bytes with preserved timestamp, failed compile without stamp publication, and downstream rebuild. This fixture does not execute Lean or link a CLI. The observed build-capture recipe already hashes the full `src` directory, including JSON.
