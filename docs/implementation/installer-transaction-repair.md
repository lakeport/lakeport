# Installer Transaction, URL, and Shell Compatibility Repair

Status: 2026-11-22. Bounded P0 repair of [install.sh](../../scripts/install.sh) and [install.ps1](../../scripts/install.ps1), verified by isolated end-to-end test suites in [test_install_sh.py](../../tests/installers/test_install_sh.py), [test_install_ps1.py](../../tests/installers/test_install_ps1.py), and [test_install_ps1.ps1](../../tests/installers/test_install_ps1.ps1).

---

## 1. Confirmed Root Causes (Pre-Fix)

1. **Shell entrypoint mismatch ([install.sh](../../scripts/install.sh) lines 1–7, 39, 79–80, 104, 118–123, 173):**
   - Header comments advertised `curl -fsSL https://lakeport.dev/install.sh | sh` and `| sh -s -- ...`, but the script required Bash (`#!/usr/bin/env bash`, `set -euo pipefail`, `[[ ... ]]`, `=~`, and `< <(tar -tzf "$archive")` process substitution).
   - Pre-fix reproduction: `sh -n scripts/install.sh` exited `2` (`scripts/install.sh: 123: Syntax error: redirection unexpected`).
2. **Stale repository slug and broken GitHub `latest` route ([install.sh](../../scripts/install.sh) lines 12, 128–136; [install.ps1](../../scripts/install.ps1) lines 13, 45–54):**
   - Both scripts pointed to `https://github.com/lakeport-dev/lakeport/releases/download` instead of the unified `lakeport/lakeport` repository.
   - For `latest`, both scripts constructed `.../releases/download/latest/lakeport-<target>.<ext>` (a literal `latest` tag) instead of GitHub Releases' `.../releases/latest/download/lakeport-<target>.<ext>` redirect route.
   - Pre-fix reproduction: `bash scripts/install.sh --dry-run --no-modify-path` selected `https://github.com/lakeport-dev/lakeport/releases/download/latest/lakeport-linux-x64.tar.gz`.
3. **Partial in-place overwrite and false-positive success on incomplete archives ([install.sh](../../scripts/install.sh) lines 191–214; [install.ps1](../../scripts/install.ps1) lines 121–138):**
   - Despite the source comment claiming `# Atomic promotion`, both scripts replaced `lib/*` in place **before** verifying that `bin/lakeport` (`bin/lakeport.exe`) existed in the archive, then checked `-x "$LAKEPORT_INSTALL_DIR/lakeport"` (`Test-Path $lakeportExe`) against the **destination** directory where the prior binary still lived.
   - Pre-fix reproduction (isolated legacy prefix with old `bin/lakeport` + old `lib/libfixture.so`, checksum-valid archive containing only new `lib/libfixture.so` and no `bin/lakeport`): `install.sh` exited `0`, printed `Installed: Lakeport old-fixture`, left `bin/lakeport` unchanged (`1e889f0ec68b5f22...`), and silently mutated `lib/libfixture.so` (`ec2e9ba7f7d46e8c...` -> `6a817a5060e9991a...`), creating a corrupted old-binary/new-library mix.
4. **Incomplete archive safety and flag handling ([install.sh](../../scripts/install.sh) lines 30, 48, 114–124; [install.ps1](../../scripts/install.ps1) lines 100–115):**
   - `install.sh` inspected only `tar -tzf` entry names, allowing tar symlinks, hardlinks, FIFOs/devices, setuid bits, and duplicate entries to extract unchecked; `install.ps1` delegated to `Expand-Archive` without rejecting Unix symlink attributes, case-colliding duplicate entries, or non-PE / wrong-arch binaries.
   - `install.sh` documented `--setup [flags]` in `usage()` without accepting custom setup flags, lacked explicit `--rollback` support, and had no concurrency lock or crash recovery.

---

## 2. Repair Design & Loader Path Analysis

### 2.1 POSIX `sh` Compatibility (`scripts/install.sh`)

`scripts/install.sh` is rewritten in pure POSIX `sh` (`#!/bin/sh`, `set -eu`), eliminating all Bash-only constructs (`[[`, `=~`, `< <(...)`, arrays, `pipefail`). Every pipeline-sensitive step (checksum parsing, `tar -tzf`/`tar -tvzf` inspection) writes to files inside the disk-backed staging directory and checks exit codes directly. Both `curl -fsSL https://lakeport.dev/install.sh | sh` (and `sh -s -- ...`) and `bash scripts/install.sh ...` execute identically across `sh`, `dash`, and `bash`.

### 2.2 Release URL Resolution (`scripts/install.sh` & `scripts/install.ps1`)

- Default base URL: `https://github.com/lakeport/lakeport/releases`.
- Hosted GitHub-style `.../releases`:
  - `latest` -> `.../releases/latest/download/lakeport-<target>.{tar.gz,zip}` + `.../releases/latest/download/SHA256SUMS.txt`.
  - explicit `<ver>` -> `.../releases/download/<ver>/lakeport-<ver>-<target>.{tar.gz,zip}` + `.../releases/download/<ver>/SHA256SUMS.txt`.
- Legacy `--base-url .../releases/download` overrides automatically normalize `latest` to `.../releases/latest/download` while keeping explicit `<ver>` at `.../releases/download/<ver>`.
- Offline `file://` and local directory overrides resolve `<dir>/latest/download/`, `<dir>/latest/`, `<dir>/download/<ver>/`, `<dir>/<ver>/`, and flat `<dir>/` layouts so both versioned mirrors and direct outputs of [package-cli.sh](../../scripts/release/package-cli.sh) (as invoked in [release-cli.yml](../../.github/workflows/release-cli.yml)) work offline.

### 2.3 Pre-Activation Validation Gate

Before touching any installed directory or shell profile, both installers execute all checks inside an isolated disk-backed staging directory (refusing `/dev/shm` on Unix):

1. **Checksum verification:** Rejects missing, malformed, all-zeros, or conflicting duplicate `SHA256SUMS.txt` entries; enforces exact archive SHA-256 match.
2. **Pre-extraction archive safety:**
   - Unix (`install.sh`): Runs both `tar -tzf` and `tar -tvzf` (catching truncated/corrupt gzip/tar and embedded-newline name/line-count mismatches), rejects symlinks (`l`), hardlinks (`h` or ` link to `), special files (`b`/`c`/`p`/`s`), setuid/setgid/sticky bits, traversal (`..`), absolute/drive/backslash/`//`/`/./`/control-char paths, unexpected entries outside `bin/`, `lib/`, and root metadata, and duplicate normalized entries. Post-extraction `find` re-audits that only regular files (`nlink == 1`) and directories exist inside staging.
   - Windows (`install.ps1`): Inspects every `ZipArchiveEntry` via `System.IO.Compression.ZipFile` before writing any byte, rejecting traversal, drive/UNC paths, control chars, Unix symlink/special `ExternalAttributes` (`0xA000`/`0x1000`/`0x2000`/`0x6000`/`0xC000`), Windows ReparsePoint attribute bit (`0x0400`), case-insensitive duplicate entries, and unexpected paths, then extracts entry-by-entry checking canonical `Path.GetFullPath(...)` confinement under staging.
3. **Complete inventory, binary format, and real dynamic-loader checks:**
   - Requires non-empty regular `bin/lakeport` (`bin/lakeport.exe`), validates optional `bin/lakeport-init` (`bin/lakeport-init.exe`) if present, and requires the `lib/` directory. Empty `lib/` directories are permitted when the binary requires no bundled libraries (matching [package-cli.sh](../../scripts/release/package-cli.sh) on targets with static or system-only dependencies); no arbitrary non-empty `lib/*.so*` heuristic is applied.
   - Verifies all files declared in optional in-archive `MANIFEST.sha256` and/or `checksums.json` (including `target`, `status == "built"`, and explicit `version` match when declared, supporting CRLF line endings and compact single-line JSON).
   - Inspects native binary headers and dynamic dependencies before executing (failing closed on unrecognized binary formats or cross-OS executables):
     - Linux: ELF64 little-endian `e_machine` (`0x3e` for `linux-x64`, `0xb7` for `linux-arm64`) plus `(unset LD_LIBRARY_PATH; ldd)` verification rejecting any missing dynamic dependency.
     - macOS: Mach-O / fat magic + `lipo -archs` plus `otool -L` resolution of relative `@executable_path/`, `@loader_path/`, and `@rpath/` references inside the staged generation.
     - Windows x64: streaming 64+6 byte PE header check (`MZ` + `PE\0\0` + `0x8664`) via `FileStream.OpenRead` without loading the binary into RAM.
4. **Candidate smoke test in staging (clean environment):** Runs `<staging>/bin/lakeport --version` (requiring exit `0` and non-empty stdout) and `<staging>/bin/lakeport-init --help` (if present) against the candidate's own staged `lib/` directory with loader override variables cleared (`LD_LIBRARY_PATH`, `DYLD_LIBRARY_PATH`, `DYLD_FALLBACK_LIBRARY_PATH` unset on Unix; `PATH` isolated to `%SystemRoot%\System32;%SystemRoot%` on Windows) before acquiring the install lock or mutating the prefix.

### 2.4 Generation Layout, RPATH / Loader Paths, Rollback, and Recovery

Both installers stage verified candidates into immutable generation directories under `<INSTALL_ROOT>/releases/<gen-id>/{bin,lib}` (copied to `.staging.<gen-id>`, then renamed to `<gen-id>` and re-smoke-checked on the target filesystem):

- **Unix (`install.sh`):**
  - Resolves `--dir` to an absolute path during argument parsing (without creating directories on `--dry-run`) so relative `--dir` paths never corrupt symlinks, journals, or shell profile `PATH` lines.
  - Preflight requires an atomic `rename(2)` symlink replacement tool (`mv -Tf` on Linux; `perl` preferred before `python3` on Darwin/BSD to avoid macOS `/usr/bin/python3` Xcode CLT stubs) before downloading or mutating anything, failing closed rather than falling back to non-atomic `ln -sfn`.
  - Managed root (Mode A): `<root>/current -> releases/<gen-id>`, `<root>/previous -> releases/<prev-gen-id>`, `<root>/bin -> current/bin`, `<root>/lib -> current/lib`.
  - Steady-state upgrades swap `<root>/current` in a single `rename(2)` call, flipping both `bin` and `lib` together.
  - Dynamic loader consequence: binaries built by [package-cli.sh](../../scripts/release/package-cli.sh) embed `RPATH=$ORIGIN/../lib` (Linux ELF) or `@executable_path/../lib` (macOS Mach-O). Both `ld.so` and `dyld` resolve `$ORIGIN` / `@executable_path` to the executable's realpath (`<root>/releases/<gen-id>/bin`), so every launched process loads libraries exclusively from its own generation's `lib/` directory. Script/lexical callers using `<root>/bin/../lib` also traverse `bin -> current/bin` into the active generation's `lib/`.
  - Shared/custom `LAKEPORT_INSTALL_DIR` (Mode B): when `<install_dir>` differs from `<root>/bin` or already holds foreign executables, `<install_dir>` is never replaced with a directory symlink; per-binary symlinks (`lakeport`, `lakeport-init`) are replaced via `rename(2)` pointing through `<root>/current/bin/*` with full `.tx-journal` crash recovery, preserving all foreign files untouched.
  - Concurrency & recovery: atomic `mkdir` lock at `<root>/.install.lock` with atomic `pid`+`host` metadata, foreign-host refusal, invalid-PID refusal, PID-reuse safe refusal messaging, and serialized `.install.lock.recover` stale-lock recovery. All four activation modes (`steady-swap`, `legacy-migration`, `custom-dir`, `fresh`) write `<root>/.tx-journal` recording `OLD_PREV_TARGET`; rollback restores both `current` and `previous`, and if rollback itself fails, preserves both the active generation directory and `.tx-journal` for recovery on the next run.
  - Explicit `--rollback` smoke-checks `<root>/previous` (and `lakeport-init` if present) before atomically flipping `current` back.
- **Windows (`install.ps1`):**
  - Exclusive OS lock via `[System.IO.FileShare]::None` on `<root>\.install.lock` (kernel auto-releases on crash).
  - Managed root uses NTFS directory junctions (`current`, `previous`, `bin`, `lib`) with `.tx-journal.json` across all four modes (`steady-swap`, `legacy-migration`, `custom-dir`, `fresh`), `oldPrevTarget` preservation, legacy snapshot migration, stale `lakeport-init.exe` cleanup on rollback, rollback-failure journal/generation preservation, crash recovery on subsequent run, and explicit `-Rollback`.
- **Post-activation side effects (`MODIFY_PATH` and `RUN_SETUP`):**
  - Shell profile / User `PATH` updates execute only after verified activation succeeds; failures never mutate existing profiles.
  - `--setup` / `--setup=<flags>` / `--setup-args <flags>` (`-Setup` / `-SetupArgs` on Windows) runs only after verified activation. If `lakeport setup` exits non-zero, the verified CLI installation remains active and the installer prints an explicit diagnostic while propagating setup's non-zero exit code.

---

## 3. Honest Trust & Platform Atomicity Boundaries

- **Checksum trust boundary (no independent publisher authenticity yet):** `SHA256SUMS.txt` is fetched from the same release authority as the archive. Matching SHA-256 proves download byte integrity against corruption or truncation; it does **not** prove independent publisher authenticity because detached cryptographic signing (Cosign/Sigstore/GPG) and Windows Authenticode verification are not yet implemented.
- **System library boundary:** OS kernel/libc/system libraries (`/lib`, `/usr/lib`, `/System/Library`, `%SystemRoot%\System32`) remain the trusted host boundary; the installer validates bundled archive libraries via the host dynamic loader (`ldd`, `otool -L`, and clean-environment staging smoke).
- **Atomicity honesty:**
  - Unix steady-state upgrades (where `bin -> current/bin` and `lib -> current/lib` already exist) replace `current` via a single `rename(2)` syscall (GNU `mv -Tf` on Linux; `perl` or `python3` `rename(2)` on macOS/BSD; fail-closed if none is available). Even with atomic `rename(2)`, multi-syscall user scripts performing separate path lookups across `bin` and `lib` are subject to normal POSIX non-atomic multi-syscall semantics.
  - First-time migration from legacy real `bin/` + `lib/` directories on Unix, Mode B per-binary updates, and directory-junction swaps on Windows NTFS are **multi-step staged transactions with journaled rollback and crash recovery**, not single-syscall multi-file kernel atomicity (NTFS does not provide atomic overwrite of existing directory junctions).
- **Evidence boundary:** All verification below is empirical execution of the actual shell/PowerShell scripts against real packaged Linux x64 CLI artifacts (where noted) and synthetic local archives, native C dynamic-loader fixtures, controlled local HTTP redirects, and fault-injected failures. No Lean model theorem is offered as proof of shell or PowerShell execution.

---

## 4. Verification Receipts & Unrun Gates

For the complete independent review record, exact SHA-256 tables, and fault-injection receipts, see [installer-transaction-review.md](installer-transaction-review.md).

### 4.1 Executed Commands and Results

| Check | Host / Runtime | Evidence Class | Command & Outcome |
| --- | --- | --- | --- |
| POSIX & Bash syntax check | Linux x64 (`sh`, `dash`, `bash`) | Empirical syntax check | `sh -n scripts/install.sh && dash -n scripts/install.sh && bash -n scripts/install.sh` -> **PASS** (`rc=0`) |
| Actual packaged Linux CLI install, P0 rejection, upgrade & rollback | Linux x64 (`sh`, Lean 4.35.0 packaged via `package-cli.sh --skip-build`) | **Actual Lakeport release package** (`vtest` + raw `0.0.1-test`, tarball `4fb290e4885d...`) | Fresh install, P0 missing-CLI attack leaves `bin/lakeport` (`d59781f3...`), `libz.so.1` (`d0aeafff...`), `libgcc_s.so.1` (`3f499bb3...`) untouched; upgrade + `--rollback` exact restore; `lakeport --version`, `lakeport-init --help`, `lakeport init`, `LD_DEBUG=libs` `$ORIGIN/../lib` verified -> **PASS** |
| Unix end-to-end suite (21 test cases) | Linux x64 (`sh`, `dash`, `bash`, Python 3.12, `cc`) | Synthetic archives + native C ELF `$ORIGIN/../lib` loader fixture + local HTTP 302 + fault/signal/lock injection | `python3 tests/installers/test_install_sh.py` -> **PASS** (`21/21 ok`, 0 orphans) |
| Real macOS runtime suite (21 test cases + `perl`/`python3` atomic checks) | Linked `macos-vm` (`macOS 26.7.2` / `Darwin 25.6.0 x86_64`, `bsdtar 3.5.3`, `shasum`, `otool`, `lipo`, `cc`) | Synthetic archives + native C Mach-O `@executable_path/../lib` loader fixture + fault/signal/lock injection (not a Lakeport macOS CLI binary) | `sh -n` / `bash -n`, `python3 tests/installers/test_install_sh.py` -> **PASS** (`21/21 ok`), `MACOS_PERL-ONLY=PASS`, `MACOS_PYTHON3-ONLY=PASS`, fail-closed no-tool test PASS |
| `install.ps1` static contract check | Linux x64 (`python3`, `pwsh` absent locally) | Static source check (not PS runtime) | `python3 tests/installers/test_install_ps1.py` -> **PASS** (`3 ok`, `1 skipped: pwsh not installed locally`) |
| `install.ps1` live Windows runtime suite (10 test cases each) | Linked `windows-dev` (`Windows 11 Pro 10.0.26300`, true WinPS `5.1.26100.9818` & `pwsh 7.6.10`) | Actual `scripts/install.ps1` against synthetic local ZIPs and built-in Windows System32 x64 PE placeholders (`tar.exe`, `curl.exe`, `where.exe`; not Lakeport Windows CLI) | `test_install_ps1.ps1` under both `powershell.exe` 5.1 and `pwsh.exe` 7.6.10 -> **PASS** (`10/10 ok` on both engines) |

### 4.2 Explicitly Unrun / Open Gates

- **Actual compiled Lakeport CLI release packages on macOS (`darwin-arm64`, `darwin-x64`) and Windows (`win32-x64`)**: Real macOS and Windows installer runtimes were verified with native C Mach-O / System32 PE fixtures respectively, not compiled Lean Lakeport binaries for those targets.
- **Native `linux-arm64` and `darwin-arm64` runtime**: Architecture detection, Rosetta 2 handling, and ELF `e_machine` (`0xb7`) checks were exercised via synthetic fixtures on x64 hosts; native ARM64 execution was not run.
- **Live published GitHub Release download**: Hosted URL routing and HTTP 302 redirect behavior were tested against a controlled local `127.0.0.1` HTTP server; no real release was published or fetched from `github.com/lakeport/lakeport`.
- **Independent publisher signing / Authenticode / notarization**: Detached signature verification for tarballs/zips and Windows Authenticode signing remain unimplemented future release-signing gates.
