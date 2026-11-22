# Independent Acceptance Review: Installer Transaction Repair (`016b96d5`)

Status: 2026-11-22. Independent acceptance review and bounded fixes for installer commit `016b96d599289ffc65753552b24072fffb89a5f0` (audited at `648b1459` on branch `t3/review-installer-transaction`).

**Verdict: `fix` (bounded fixes applied; all in-scope Linux, macOS, and Windows acceptance gates now pass).**

---

## 1. Summary of Independent Findings & Bounded Fixes

Baseline inspection of `016b96d5` (`scripts/install.sh`, `scripts/install.ps1`, `tests/installers/**`) plus real `package-cli.sh` packaging and live macOS / Windows execution uncovered 9 concrete defects in production installer logic and test fidelity. All 9 were fixed cleanly within owned installer files without altering `scripts/release/package-cli.sh` or any non-owned files:

| # | Area | Finding in `016b96d5` | Bounded Fix Applied |
| --- | --- | --- | --- |
| 1 | Dynamic library validation (`install.sh`) | Enforced an arbitrary non-empty `lib/*.so*` directory heuristic on Linux (failing valid self-contained/static archives without an unshipped `checksums.json`), while `otool -L` was not checked on macOS and unknown binary formats were not rejected before execution. | Removed the arbitrary `*.so*` heuristic; enforced real ELF64/endian/machine + clean-env `(unset LD_LIBRARY_PATH; ldd)` checks on Linux, real Mach-O/`lipo` + `otool -L` relative (`@executable_path/`, `@loader_path/`, `@rpath/`) checks on macOS, PE rejection on Unix, and fail-closed rejection of unknown binary magic. |
| 2 | Atomic symlink replacement (`install.sh`) | `atomic_replace_symlink` silently fell back to non-atomic `ln -sfn` when GNU `mv -T`, `python3`, and `perl` were absent, and preferred `python3` before `perl` on macOS (risking macOS `/usr/bin/python3` Xcode CLT stub failures). | Added preflight `select_atomic_symlink_tool()` failing closed before download/mutation when no `rename(2)` tool is available; ordered `perl` before `python3` on Darwin/BSD (native `/usr/bin/perl` requires no CLT). |
| 3 | `previous` pointer preservation (`install.sh`, `install.ps1`) | Failure or crash after `current` flipped and `previous` was updated did not preserve or restore the prior `previous` target (`OLD_PREV_TARGET` / `oldPrevTarget`), leaving `current == previous` or dropping rollback history. | Recorded `OLD_PREV_TARGET` / `oldPrevTarget` in `.tx-journal` / `.tx-journal.json` and restored `previous` accurately during both in-flight rollback and crash recovery. |
| 4 | Rollback-failure safety (`install.sh`, `install.ps1`) | If rollback itself failed (e.g., EACCES/rename failure), both scripts still deleted the new generation directory and `.tx-journal` / `.tx-journal.json`, creating a dangling `current` pointer and erasing crash-recovery state. | Tracked rollback completion; when rollback encounters an error, neither the active generation directory pointed to by `current` nor `.tx-journal` / `.tx-journal.json` is deleted, enabling clean recovery on the next run. |
| 5 | Mode B (`custom-dir`) & `fresh` crash recovery (`install.sh`, `install.ps1`) | Mode B lacked `.tx-journal` / `.tx-journal.json` crash recovery, `install.sh` moved `lakeport` aside before `ln -s` (brief missing-binary window), and `install.ps1` left stale `lakeport-init.exe` behind when rolling back to a generation without it. | Added full 4-mode journaling (`steady-swap`, `legacy-migration`, `custom-dir`, `fresh`), `rename(2)` per-binary symlink replacement in `install.sh`, and stale `lakeport-init.exe` cleanup in `install.ps1`. |
| 6 | Relative `--dir` handling (`install.sh`) | Passing a relative `--dir ./prefix` produced broken Mode B symlinks and relative `PATH` exports in shell profiles. | Added `to_abs_path()` in `parse_args()` without touching disk on `--dry-run`. |
| 7 | Lock concurrency & host safety (`install.sh`) | Stale-lock recovery had a two-contender `rm -rf .install.lock` TOCTOU race and ignored host identity; PID-reuse refusal guidance was minimal. | Added atomic `pid`+`host` lock metadata, foreign-host refusal, invalid-PID refusal, PID-reuse safe refusal diagnostics, serialized `.install.lock.recover` mutex, and owner-PID check on unlock. |
| 8 | Windows PE memory, ZIP reparse points & smoke `PATH` (`install.ps1`) | `Assert-PeX64Binary` called `ReadAllBytes()` (~90 MB RAM for a real CLI); ZIP inspection did not check Windows ReparsePoint bit (`0x0400`); staging smoke inherited caller `PATH` (risking old installed DLLs masking missing deps). | Replaced `ReadAllBytes` with a 64+6 byte `FileStream.OpenRead` check; rejected ZIP `ExternalAttributes` bit `0x0400`; added `-CleanPath` isolation (`%SystemRoot%\System32;%SystemRoot%`) during Windows staging smoke. |
| 9 | Cross-platform test harness bugs (`test_install_sh.py`, `test_install_ps1.ps1`) | `test_install_sh.py` Part B only wrapped `mv` (failing on macOS where `perl`/`python3` performs `rename(2)`). `test_install_ps1.ps1` checked `Get-Command pwsh`, so running the suite under Windows PowerShell 5.1 actually invoked `install.ps1` under `pwsh 7.6`! | Wrapped `mv`/`perl`/`python3` in `test_install_sh.py` and fixed `test_install_ps1.ps1` to invoke `install.ps1` with `$PSHOME\powershell.exe` on WinPS 5.1 and `(Get-Process -Id $PID).Path` on PowerShell 7. |

---

## 2. Actual Release Package Compatibility (`linux-x64`)

### 2.1 Packaging & Digests (Actual Lakeport CLI)

Using the read-only prebuilt Lean 4.35.0 CLI from `/home/ubuntu/.t3/worktrees/lakeport/t3-678fff31/packages/lakeport-cli/bin/lakeport` (copied temporarily into our gitignored `packages/lakeport-cli/bin/lakeport`, packaged under existing `pure-compile.lock` -> `lean-build.lock`, then removed):

- Source read-only CLI SHA-256 (verified identical before and after): `3378f0680f14114bf0e757611afaaa568b68a79ac87e81bb6002bb2cdf39cc71`
- Packager command: `scripts/release/package-cli.sh --target linux-x64 --skip-build --version vtest` and `--version 0.0.1-test` (Lean toolchain 4.35.0, no edits needed to `package-cli.sh`)
- Deterministic output tarball (34,965,803 bytes; bit-for-bit identical for `vtest` and raw `0.0.1-test`):
  - `lakeport-vtest-linux-x64.tar.gz` / `lakeport-0.0.1-test-linux-x64.tar.gz`: `4fb290e4885db3556d55585af8aceea277d228fa3bb79369d11064e69dd501c2`
  - Patched `bin/lakeport` (`patchelf --set-rpath '$ORIGIN/../lib'`, 88,901,368 bytes): `d59781f30bfd40f64051ceb3c03b0967d13a19cf3b3c3cebe68c6e31de053fdc`
  - Standalone `bin/lakeport-init` (4,341,185 bytes): `b95da6613496bc589a21767aa62972c05bbf8744689d6fbc2d254f59acab11e2`
  - `lib/libz.so.1` (100,640 bytes): `d0aeafffcfe309a107a857dfa1f9afd0db90796d32c2b735a3959eccb317f5b4`
  - `lib/libgcc_s.so.1` (102,664 bytes): `3f499bb3b14f33c5c321f52015d385c145c7bd4551a66c5fcff4262c833f2d2a`

### 2.2 Installed Functional, P0 Attack, Rollback, Loader & Repo Discovery Receipts

- **Fresh install (`vtest`)**: `sh scripts/install.sh --version vtest --dir <prefix> --base-url file://<out-vtest> --no-modify-path` -> `rc=0`.
  - `<prefix>/bin/lakeport --version` -> `lakeport 1.0.0 (Lean 4.35.0 native ELF)` (`rc=0`).
  - `<prefix>/bin/lakeport-init --help` -> `rc=0`.
- **Old P0 attack reproduction against the actual installed CLI prefix**: Crafted a valid-checksum tarball (`lakeport-vbad-linux-x64.tar.gz`) containing a poisoned `lib/libz.so.1` and omitting `bin/lakeport`.
  - `sh scripts/install.sh --version vbad --dir <prefix> ...` -> **`rc=1`** (`lakeport install: archive did not contain a valid non-empty bin/lakeport executable`).
  - Verified exact SHA-256 unchanged for `bin/lakeport` (`d59781f3...`), `lib/libz.so.1` (`d0aeafff...`), and `lib/libgcc_s.so.1` (`3f499bb3...`).
- **Raw version upgrade (`0.0.1-test`) & explicit `--rollback`**:
  - Upgraded `<prefix>` to `releases/0.0.1-test-linux-x64-4fb290e4885d-...` (`rc=0`), then ran `sh scripts/install.sh --rollback --dir <prefix> --no-modify-path` -> restored `releases/vtest-linux-x64-4fb290e4885d-...` (`rc=0`) with exact original CLI and library hashes.
- **Project initialization**: `<prefix>/bin/lakeport init <sample-app> --template default --yes` -> `rc=0`, created `AGENTS.md`, `.gitignore`, `lakefile.toml`, and `src/`.
- **Real glibc loader trace (`LD_DEBUG=libs <prefix>/bin/lakeport --version`)**: Confirmed `ld-linux-x86-64.so.2` resolved `$ORIGIN/../lib` via `/proc/self/exe` directly to `<prefix>/releases/<gen-id>/bin/../lib/{libz.so.1,libgcc_s.so.1}` (immutable generation isolation), while `libc.so.6`, `libm.so.6`, and `ld-linux-x86-64.so.2` resolved from `/lib/x86_64-linux-gnu/`.
- **Installed CLI repository/toolchain discovery (`doctor --json`)**:
  - Outside a checkout without env vars: `core: missing` (`rc=1`, expected because the standalone CLI discovers repo/toolchain config from CWD ancestry or explicit env vars).
  - With `LAKEPORT_REPO=<repo>` and `LAKEPORT_TOOLCHAIN_CONFIG=<common>/.lakeport/toolchain.json`: `core: ready` (`missing: 0, failed: 0`; in an isolated `HOME` without pre-installed Tailwind, `web` reports only `web.tailwind` missing).

---

## 3. Cross-Platform Synthetic & Native-Fixture Verification Receipts

All tests below executed the actual production `scripts/install.sh` or `scripts/install.ps1` scripts (never mocks of the installer). Evidence class is explicitly labeled:

| Host / OS / Runtime | Evidence Class | Suite & Scope | Result |
| --- | --- | --- | --- |
| Local Linux x64 (`sh`, `dash`, `bash`, Python 3.12, `cc`) | Synthetic archives + **real compiled C ELF `$ORIGIN/../lib` fixture** + local HTTP 302 + fault/`SIGTERM`/lock injection | `sh -n && dash -n && bash -n` + `python3 tests/installers/test_install_sh.py` (21 tests: P0 rejection, empty-lib acceptance, unknown-bin rejection, `ldd` missing-dep rejection, concurrent v1/v2 process `$ORIGIN/../lib` isolation, fault after `current` before `previous`, rollback-failure preservation + recovery, Mode B fault/crash/relative `--dir`, `SIGTERM`, foreign-host/corrupt-PID locks, fail-closed no-atomic-tool, CRLF + compact JSON) | **PASS (`21/21 ok`, 0 orphans)** |
| Local Linux x64 (`python3`) | Static contract check (no local `pwsh`) | `python3 tests/installers/test_install_ps1.py` | **PASS (`3 ok, 1 skipped`)** |
| Remote `macos-vm` (`macOS 26.7.2` / `Darwin 25.6.0 x86_64`, `bsdtar 3.5.3`, `shasum`, `otool`, `lipo`, `perl`, `python3`, `cc`) | Synthetic archives + **real compiled C Mach-O `@executable_path/../lib` fixture** (1 tiny C compile; **not** a Lakeport macOS CLI binary) | `sh -n && bash -n` + `python3 tests/installers/test_install_sh.py` (21 tests) + explicit `perl`-only and `python3`-only atomic `rename(2)` runs + fail-closed neither-tool run | **PASS (`21/21 ok`, `MACOS_PERL-ONLY=PASS`, `MACOS_PYTHON3-ONLY=PASS`)** |
| Remote `windows-dev` (`Windows 11 Pro 10.0.26300`, `C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe` `5.1.26100.9818`) | Synthetic local ZIPs + **Windows System32 PE x64 placeholders** (`tar.exe`, `curl.exe`, `where.exe`; **not** Lakeport Windows CLI binaries) | `test_install_ps1.ps1` (10 tests: AST parse, dry-run/URLs, upgrade/rollback exact hashes, P0 missing CLI, non-PE/smoke/tampered/truncated rejection, Zip Slip/Unix symlink/case-dup/Windows ReparsePoint `0x0400`, exclusive lock, legacy crash recovery + rollback, empty `lib/` acceptance, `steady-swap` `oldPrevTarget` recovery, `custom-dir` recovery + foreign file preservation) | **PASS (`10/10 ok` under true WinPS 5.1)** |
| Remote `windows-dev` (`Windows 11 Pro 10.0.26300`, `C:\Program Files\PowerShell\7\pwsh.exe` `7.6.10`) | Same synthetic ZIPs + Windows System32 PE placeholders | `test_install_ps1.ps1` (10 tests) | **PASS (`10/10 ok` under `pwsh 7.6.10`)** |

---

## 4. Loader, Atomicity, Concurrency & Trust Boundaries

- **Dynamic loader path isolation**:
  - Linux ELF (`RPATH=$ORIGIN/../lib`): kernel/glibc resolves `$ORIGIN` via `/proc/self/exe` to `<root>/releases/<gen-id>/bin`, so an already-running v1 process and a newly launched v2 process load libraries exclusively from their own immutable generation directories (verified both with `LD_DEBUG=libs` on the actual Lean 4.35.0 CLI and with a concurrent held C ELF fixture).
  - macOS Mach-O (`@executable_path/../lib`): `dyld` resolves `@executable_path` to the realpath of the binary inside `<root>/releases/<gen-id>/bin`, providing identical immutable-generation isolation (verified on `macos-vm` with a concurrent held C Mach-O fixture and `otool -L` missing-dylib rejection).
  - Windows PE (`win32-x64`): staging smoke runs with `PATH` isolated to `%SystemRoot%\System32;%SystemRoot%` so the Windows PE loader rejects missing DLLs instead of silently loading stale DLLs from a prior prefix on `PATH`.
  - Trusted host boundary: OS/kernel/system libraries (`/lib`, `/usr/lib`, `/System/Library`, `%SystemRoot%\System32`) are trusted host boundaries.
- **Atomicity claims**:
  - Unix Mode A steady-state `current` flip: single `rename(2)` syscall (GNU `mv -Tf` on Linux; `perl` or `python3` `rename(2)` on macOS/BSD; fail-closed if none exists).
  - Unix legacy real-directory migration, Unix Mode B per-binary updates, and Windows NTFS directory junction swaps: **multi-step staged transactions** protected by lock + `.tx-journal`/`.tx-journal.json` + automatic rollback + next-run crash recovery (not single-syscall multi-file kernel atomicity).
- **Trust & proof honesty**:
  - `SHA256SUMS.txt` fetched from the same release host verifies download integrity only, **not** independent publisher authenticity (no Cosign/GPG/Authenticode verification yet).
  - No Lean theorem or formal model is claimed to prove shell or PowerShell installer execution.

---

## 5. Per-Platform Unrun Gates

- **Linux (`linux-arm64`)**: Native ARM64 execution and real packaged `linux-arm64` Lean CLI artifact were not run (only `linux-x64` real package + synthetic ARM64 ELF `e_machine=0xb7` header checks).
- **macOS (`darwin-arm64`, `darwin-x64`)**: Real compiled Lakeport macOS CLI release package and native Apple Silicon (`darwin-arm64`) runtime were not run (`macos-vm` is `darwin-x64` and ran a C Mach-O fixture, not a Lean Lakeport macOS binary; Rosetta 2 detection was tested via synthetic `uname`/`sysctl` shims).
- **Windows (`win32-x64`)**: Real compiled Lakeport Windows CLI release package (`lakeport.exe` + `lakeport-init.exe`) was not built or installed on `windows-dev` (lightweight System32 PE placeholders were used only, respecting `windows-dev` memory limits and compiler ownership).
- **Live Release Distribution & Signing**: Live GitHub Releases download from `github.com/lakeport/lakeport` and independent cryptographic signing (Cosign/GPG/Authenticode/notarization) remain unrun/unimplemented.

---

## 6. Resource Safety & Cleanup Receipts

- Local scratch `/home/ubuntu/.cache/lakeport/tasks/review-installer-pkg-20261122` deleted (`LOCAL_SCRATCH_CLEAN=OK`); temporary copy `packages/lakeport-cli/bin/lakeport` removed; read-only source CLI in `t3-678fff31` verified bit-for-bit untouched (`3378f0680f14114bf0e757611afaaa568b68a79ac87e81bb6002bb2cdf39cc71`).
- Remote `macos-vm` scratch `$HOME/.cache/lakeport/tasks/review-installer-macos` deleted (`MACOS_CLEANUP_VERIFIED=OK`).
- Remote `windows-dev` scratch `C:\Users\russell\AppData\Local\Temp\lakeport-review-ps1` deleted (`WINDOWS_CLEANUP=True`).
- Post-cleanup local host headroom: `42 GiB` MemAvailable, `49 GiB` disk available; zero background tasks or `/dev/shm` usage.
