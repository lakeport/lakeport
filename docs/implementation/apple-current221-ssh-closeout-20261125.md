# Apple Current-221 SSH-Only Preflight & Cross-Host Verifier Closeout Checkpoint (2026-11-25)

**Date:** 2026-11-25  
**Base Commit:** `0db984c6` (`main`, post-PR #7)  
**Remote Host (SSH-only):** `macos-vm` (`macOS 26.7.2` / `25G332`, Darwin `25.6.0` `x86_64`, Xcode `26.6` / Build `17F113`, `24.0 GiB` RAM, `51 GiB` free disk on `/`)  
**Interaction Policy:** `macos-vm` over **SSH only** (zero T3 device tools, zero bare-metal hosts, zero simulator/process interference)  
**Checkpoint Status:** **FAIL-CLOSED RESOURCE GUARD HALT** (`macos-vm` conservative free RAM `15.36 GiB` / `64% of 24.0 GiB < 16.00 GiB` floor)

> **Honest Scope & Gate Boundary:** This SSH-only pass audited and fixed a real cross-host offline replay path-aliasing defect in [`apple_archive_verifier.py`](../../packages/lakeport-ios/Tests/Standalone/apple_archive_verifier.py) (`--expected-fw-archive-raw`), verified **25/25** pure-Python verifier unit tests on both local Linux and remote Darwin (`macos-vm`), verified **221/221** exact source and emitted-C coherence for the repaired `eff0e335...` closure against `0db984c6`, verified all 8 pinned Lean `4.35.0` macOS/iOS Simulator runtime archives, 10 headers, and app fixture hashes on `macos-vm` and localhost, and collected a read-only `macos-vm` RAM/simulator occupancy breakdown.
>
> Remote `eff0e335` archive compilation (`fw-macos-221.a`, `fw-ios-221.a`), hardened conformance execution (`unit` 74/74, `AppKit` 57/57, iOS `.app`), post-link artifact retention, and live offline `verify-linked-binary` replay **did not run** because `macos-vm` failed the strict `check-resources --min-mem-gib 16.0 --min-disk-gib 10.0` guard (`15.36 GiB < 16.00 GiB`) due to four unowned booted iOS 26.5 simulators actively running unrelated apps (`PerfectFamily.app` and `Goodseat.app`). Per policy, the `16.0 GiB` guard was **not** weakened or bypassed, and zero unowned simulators or processes were touched.

---

## 1. Cross-Host Offline Replay Fix (`--expected-fw-archive-raw`)

Audit of `verify_linked_binary` in [`packages/lakeport-ios/Tests/Standalone/apple_archive_verifier.py`](../../packages/lakeport-ios/Tests/Standalone/apple_archive_verifier.py) identified a cross-host path-resolution bug when replaying retained macOS `ld64 -map` files offline on Linux:

- Previously, `verify_linked_binary` always compared `pathlib.Path(arch).resolve() == expected_fw_archive.resolve()`, which evaluates **local host** symlinks and CWD on remote macOS linker-map paths (for example, Linux-only symlinks such as `/var/run -> /run` or local directory aliases could falsely alias distinct paths, or a relative path could resolve against Linux CWD).
- **Fix:** Added `--expected-fw-archive-raw` CLI option (mutually exclusive required group with `--expected-fw-archive`) and `expected_fw_archive_raw: str | None = None` in `verify_linked_binary`:
  - Validates the input via `_validate_raw_posix_archive_path` (must be a normalized, non-root, absolute POSIX path with no `.`, `..`, `//`, trailing slash, or NUL).
  - Performs strict literal string equality (`arch_path == expected_fw_raw`) against Apple `ld64 -map` entries with **zero** local filesystem `.resolve()` calls.
  - Records `"expected_fw_archive_match_mode"` (`"raw"` vs. `"resolved"`) in the link-proof JSON and reads `link-map` / `symbols-file` with `encoding="utf-8", errors="replace"`.
- **Regression test:** Added `test_expected_fw_archive_raw_cross_host_offline_replay_and_symlink_immunity` in [`packages/lakeport-ios/Tests/Standalone/test_apple_archive_verifier.py`](../../packages/lakeport-ios/Tests/Standalone/test_apple_archive_verifier.py) proving end-to-end CLI replay, local symlink non-aliasing under raw mode, and refusal of relative/traversal/duplicate-slash/ambiguous arguments.

### Updated Harness File Digests

| File | SHA-256 |
| --- | --- |
| `packages/lakeport-ios/Tests/Standalone/apple_archive_verifier.py` | `c1e9a522938783b5f0b9c65634149822a6a2cfaba7662c65a633c7e8672ba630` |
| `packages/lakeport-ios/Tests/Standalone/build_apple_framework_archive.py` | `828f666ba1155b5277ceece433bfcdd90273d944af4dcca1ed65f05c7efc6a87` |
| `packages/lakeport-ios/Tests/Standalone/run_apple_hybrid_conformance.sh` | `c089058d14ccea0f47b0de2ac315f2c1d98146f2c6c02c53f6dc643ebe3e33b9` |
| `packages/lakeport-ios/Tests/Standalone/test_apple_archive_verifier.py` | `931fe0291bf473f4d543b86355551d4e3f90cc05c424d290046b065497cf8e78` |

---

## 2. Preflight Gate Matrix (2026-11-25)

| Gate | Status | Exact Measurement / Evidence |
| --- | --- | --- |
| `test_apple_archive_verifier.py` on local Linux | **PASS (25/25)** | `Ran 25 tests in 4.530s — OK` (`/home/ubuntu/.cache/lakeport/tasks/apple-current221-ssh-20261125/linux-unittest.log`) |
| `test_apple_archive_verifier.py` on `macos-vm` (Darwin) | **PASS (25/25)** | `Ran 25 tests in 25.831s — OK` (`/home/ubuntu/.cache/lakeport/tasks/apple-current221-ssh-20261125/macos-preflight.log`) |
| `bash -n run_apple_hybrid_conformance.sh` (Linux & macOS bash 3.2) | **PASS** | Zero syntax errors on both hosts |
| Repaired `eff0e335` 221-module closure coherence vs. HEAD `0db984c6` | **PASS (221/221)** | `/home/ubuntu/.cache/lakeport/tasks/renderer-detach-sdk-stress-20261123/closure/receipt.json` (`eff0e3353bb5fa18018159650ce9cc077df11b6d43150ea2e3459430baf7377d`), 0 source mismatches, 0 emitted-C mismatches, `lean_imports: []` |
| `eff0e335` vs. Nov 23 `7c1c9858` archive diff | **VERIFIED (Fresh Rebuild Required)** | 4 changed Lean sources (`BaseIndex`, `Forest`, `RemoveCreate`, `Operations`) and 3 changed emitted C files (`CompleteDiff`, `BaseIndex`, `Operations`); `eff0e335` is not yet synced to `macos-vm` |
| Pinned Lean `4.35.0` macOS & iOS Simulator runtime archives (8) + headers (10) on `macos-vm` | **PASS** | All 8 archives verified Mach-O `x86_64` (`MACOS` / `IOSSIMULATOR`), exact SHA-256 parity with pinned digests (`libStd`, `libInit`, `libleanrt`, `libuv`) |
| Reused 219-era app fixtures & plist/app JSON | **PASS** | Local `App.c` (`1247bc3d...`), `LakeportAppRoot.c` (`6603f074...`), `bundle.lpcss` (`b3330387...`), 5 fonts; remote `Info.plist` (`83e1f108...`) & `lakeport-app.json` (`479c5ad0...`) |
| `macos-vm` `check-resources --min-mem-gib 16.0 --min-disk-gib 10.0` | **HALTED (Fail-Closed, rc=1)** | `Resource guard halt: macOS conservative available RAM 15.36 GiB (64% of 24.0 GiB) < 16.00 GiB` (disk `51 GiB` free `>= 10.0 GiB`) |
| Fresh `eff0e335` `fw-macos-221.a` & `fw-ios-221.a` build (`-j1`) | **UNRUN (Halted by RAM guard)** | Blocked on `macos-vm >= 16.00 GiB` (`>= 67%` of `24.0 GiB`) |
| Hardened conformance run (`unit` 74/74, `AppKit` 57/57, iOS `.app`) | **UNRUN (Halted by RAM guard)** | Blocked on fresh `eff0e335` archives + `macos-vm >= 16.00 GiB` |
| Retained post-link executables/maps/nm/disasm + Linux offline `verify-linked-binary --expected-fw-archive-raw` replay | **UNRUN (Halted by RAM guard)** | Awaits fresh conformance run |
| Live interactive iOS Simulator UI Steps 1–6 | **UNRUN (SSH-only & halted)** | Out of scope for SSH-only closeout; requires interactive simulator session |
| Physical ARM64 hardware, production signing, hardware/CJK IME, spoken VoiceOver | **UNRUN** | Explicitly unverified in this environment |

---

## 3. Exact `macos-vm` RAM & Simulator Occupancy Breakdown (Read-Only)

Captured over SSH on 2026-11-25 (`memory_pressure -Q`: `64%` free = `15.36 GiB` of `24.0 GiB`; `df -h /`: `51 GiB` free):

### Booted Simulators (All 4 Unowned — Untouched)

| Simulator Name | UDID | Runtime | Active User App Observed (`ps aux`) | Ownership |
| --- | --- | --- | --- | --- |
| `HA-Portfolio-20261119` | `29B6B2A8-4A91-4E51-9A6D-0857DEBBC89A` | iOS 26.5 | `PerfectFamily.app/PerfectFamily -backendOverride http://127.0.0.1:19529` (PID 72653, `239.7 MiB` RSS) | **Unowned** |
| `Wordbox speed iPhone16Pro` | `DDDC4740-3372-43EC-867B-D4BB18DDCF06` | iOS 26.5 | `PerfectFamily.app/PerfectFamily -backendOverride http://127.0.0.1:19529` (PID 72754, `245.5 MiB` RSS) | **Unowned** |
| `iPhone 17 Pro` | `6457A3B5-5654-4784-9734-FF8C89DA2B40` | iOS 26.5 | `Goodseat.app/Goodseat` (PID 41821, `136.9 MiB` RSS; `Gratin` also installed) | **Unowned** |
| `iPhone 17e` | `9DB68F25-E924-4093-8BEE-B20493AA16A3` | iOS 26.5 | `Goodseat.app/Goodseat` (PID 47597, `126.0 MiB` RSS; `Gratin QA` also installed) | **Unowned** |

Lakeport's own simulator (`iPhone 17`, `B4DA3B89-AB5F-4DA0-9DC5-9F2977E1E351`) is already **Shutdown**, and zero Lakeport processes are running on `macos-vm`.

### Process-Group RSS & `vm_stat` Summary

- `CoreSimulator/iOS-Runtime`: `56,057.6 MiB` aggregate RSS across **1,039** processes (including 4 `SpringBoard` processes at `263–281 MiB` each and two `backboardd` processes at `167–169%` CPU)
- `macOS-Other`: `6,183.6 MiB` across `540` processes
- `T3-Code`: `377.1 MiB` across `6` processes
- `Spotlight/mds`: `258.4 MiB` across `4` processes
- `Xcode/Compiler`: `34.6 MiB` across `6` processes
- `vm_stat` (4 KiB pages): `14,501` free, `2,020,266` active, `2,024,492` inactive, `1,639,295` wired (`~6.25 GiB`), `2,209,811` anonymous (`~8.43 GiB`), `5,235,554` pages stored in compressor occupying `590,550` pages (`~2.25 GiB`).

Temporary preflight script staging (`~/lakeport-tasks/apple-current221-ssh-20261125`) was removed cleanly after verification; `~/lakeport-macos-runtime/x86_64`, `~/lakeport-ios-runtime/x86_64`, `~/lakeport-tasks/apple-conformance-20261122`, and `~/lakeport-tasks/apple-current221-acceptance-20261123` remain untouched.

---

## 4. Pre-Validated Launch Sequence (Once `macos-vm` Clears `>= 67%` / `>= 16.08 GiB` Free RAM)

Once unowned simulator occupancy drops so `ssh macos-vm 'memory_pressure -Q'` reports `>= 67%` (`>= 16.08 GiB` of `24.0 GiB`):

```bash
# 1. Stage current HEAD repo, repaired eff0e335 closure (c/ + receipt.json), and reused 219-era fixture C/CSS/fonts
REMOTE_ROOT='$HOME/lakeport-tasks/apple-current221-ssh-20261125'
ssh macos-vm "mkdir -p $REMOTE_ROOT/repo $REMOTE_ROOT/closure/c $REMOTE_ROOT/fixture/c $REMOTE_ROOT/fixture/assets"
rsync -az --exclude='.git' --exclude='.build' --exclude='target' --exclude='node_modules' ./ macos-vm:~/lakeport-tasks/apple-current221-ssh-20261125/repo/
rsync -az /home/ubuntu/.cache/lakeport/tasks/renderer-detach-sdk-stress-20261123/closure/receipt.json macos-vm:~/lakeport-tasks/apple-current221-ssh-20261125/closure/
rsync -az /home/ubuntu/.cache/lakeport/tasks/renderer-detach-sdk-stress-20261123/closure/c/ macos-vm:~/lakeport-tasks/apple-current221-ssh-20261125/closure/c/
rsync -az /home/ubuntu/.cache/lakeport/tasks/apple-acceptance-closeout-20261122/artifacts/c/ macos-vm:~/lakeport-tasks/apple-current221-ssh-20261125/fixture/c/
rsync -az /home/ubuntu/.cache/lakeport/tasks/apple-acceptance-closeout-20261122/artifacts/assets/ macos-vm:~/lakeport-tasks/apple-current221-ssh-20261125/fixture/assets/

# 2. Build fresh eff0e335 fw-macos-221.a and fw-ios-221.a sequentially (-j1) and run hardened conformance
ssh macos-vm 'set -euo pipefail
ROOT="$HOME/lakeport-tasks/apple-current221-ssh-20261125"
python3 "$ROOT/repo/packages/lakeport-ios/Tests/Standalone/build_apple_framework_archive.py" \
  --platform macos --closure-receipt "$ROOT/closure/receipt.json" --closure-c-dir "$ROOT/closure/c" \
  --lean-runtime-dir "$HOME/lakeport-macos-runtime/x86_64" --out-dir "$ROOT/fw-macos-221" \
  --archive-name fw-macos-221.a --source-root "$ROOT/repo" --min-mem-gib 16.0 --min-disk-gib 10.0 --rss-limit-mib 3072.0
python3 "$ROOT/repo/packages/lakeport-ios/Tests/Standalone/build_apple_framework_archive.py" \
  --platform ios-sim --closure-receipt "$ROOT/closure/receipt.json" --closure-c-dir "$ROOT/closure/c" \
  --lean-runtime-dir "$HOME/lakeport-ios-runtime/x86_64" --out-dir "$ROOT/fw-ios-221" \
  --archive-name fw-ios-221.a --source-root "$ROOT/repo" --min-mem-gib 16.0 --min-disk-gib 10.0 --rss-limit-mib 3072.0
FW_MAC_SHA="$(shasum -a 256 "$ROOT/fw-macos-221/fw-macos-221.a" | awk "{print \$1}")"
FW_IOS_SHA="$(shasum -a 256 "$ROOT/fw-ios-221/fw-ios-221.a" | awk "{print \$1}")"
bash "$ROOT/repo/packages/lakeport-ios/Tests/Standalone/run_apple_hybrid_conformance.sh" \
  --out "$ROOT/conformance-out" --ios-app --require-221-bijection --jobs 1 \
  --min-mem-gib 16.0 --min-disk-gib 10.0 --rss-limit-mib 3072.0 \
  --app-c "$ROOT/fixture/c/App.c" --expect-app-c-sha256 1247bc3d009a182a26c1ebde23d05d597618f91674c486dea496689d3aca167e \
  --root-c "$ROOT/fixture/c/LakeportAppRoot.c" --expect-root-c-sha256 6603f074311528781c6720121a174a37f8c97781b7cce2a8332fffff525e2ae3 \
  --lpcss "$ROOT/fixture/assets/bundle.lpcss" --expect-lpcss-sha256 b33303873fb196ae93b8f9ff0eb71db2cedda9b55a624a4344bb2a45706bf415 \
  --fonts "$ROOT/fixture/assets/fonts" \
  --closure-receipt "$ROOT/closure/receipt.json" --closure-c-dir "$ROOT/closure/c" --closure-source-root "$ROOT/repo" \
  --fw-archive "$ROOT/fw-macos-221/fw-macos-221.a" --expect-fw-macos-sha256 "$FW_MAC_SHA" \
  --ios-fw-archive "$ROOT/fw-ios-221/fw-ios-221.a" --expect-fw-ios-sha256 "$FW_IOS_SHA" \
  --lean-runtime "$HOME/lakeport-macos-runtime/x86_64" \
  --ios-lean-runtime "$HOME/lakeport-ios-runtime/x86_64" \
  --ios-info-plist "$HOME/lakeport-tasks/apple-conformance-20261122/build-ios/app/AppleHybridConformance.app/Info.plist" \
  --ios-app-json "$HOME/lakeport-tasks/apple-conformance-20261122/build-ios/app/AppleHybridConformance.app/lakeport-app.json" \
  --pin-runtime-sha256 macos/libStd_macos.a=b02baeefd1e527ada37b84e36a80ac3c5ad37f870d4c52a1f9b1192859b84958 \
  --pin-runtime-sha256 macos/libInit_macos.a=5989475856caf2e5903f788ee02c2af80af9d0f8aebabf08c7b036bea858f6ce \
  --pin-runtime-sha256 macos/libleanrt_macos.a=b5c594186c80d24194b85bdb0cdffedded7d4539c45b2a6d28d37ffe1ceb21e7 \
  --pin-runtime-sha256 macos/libuv.a=04a5df3117ec9515c908b7ae52e90f714a45c27924ff741d9f9a24d957000032 \
  --pin-runtime-sha256 ios/libStd_ios.a=e0cd82e592c52e9b7aa3c1528e5b6daa6c82db42ffd04e374ad2b2ecd0bdafa9 \
  --pin-runtime-sha256 ios/libInit_ios.a=9e094c91a2a5ec7f8e76dbffefb9135ef6c9204782ba22fbc881726f50a199c2 \
  --pin-runtime-sha256 ios/libleanrt_ios.a=c6c0936457e2779febde01909008570e6de106f6dd17c8644ba5a730a5aacb30 \
  --pin-runtime-sha256 ios/libuv.a=821a86ecbd3aad407e87e689b70366b5df0de577a8787143f385af824b7cdad6'

# 3. Copy retained executables, archives, receipts, maps, symbols, disasm, and logs locally, then replay offline on Linux:
LOCAL_OUT="/home/ubuntu/.cache/lakeport/tasks/apple-current221-ssh-20261125/retained"
mkdir -p "$LOCAL_OUT"
rsync -az macos-vm:~/lakeport-tasks/apple-current221-ssh-20261125/conformance-out/{AppleHybridUnitRegression,AppleAppKitHybridConformance,receipt.json,fresh-sources-sha256.json,canonical-shared-c-sha256.json,app,logs} "$LOCAL_OUT/"
python3 packages/lakeport-ios/Tests/Standalone/apple_archive_verifier.py verify-linked-binary \
  --binary "$LOCAL_OUT/AppleAppKitHybridConformance" --platform macos --label appkit \
  --link-map "$LOCAL_OUT/logs/appkit-link.map" \
  --expected-fw-archive-raw /Users/russell/lakeport-tasks/apple-current221-ssh-20261125/fw-macos-221/fw-macos-221.a \
  --symbols-file "$LOCAL_OUT/logs/appkit-symbols.txt" --disasm-file "$LOCAL_OUT/logs/appkit-disasm.txt" \
  --json-out "$LOCAL_OUT/offline-appkit-link-proof.json"
python3 packages/lakeport-ios/Tests/Standalone/apple_archive_verifier.py verify-linked-binary \
  --binary "$LOCAL_OUT/app/AppleHybridConformance.app/AppleHybridConformance" --platform ios-sim --label ios \
  --link-map "$LOCAL_OUT/logs/ios-link.map" \
  --expected-fw-archive-raw /Users/russell/lakeport-tasks/apple-current221-ssh-20261125/fw-ios-221/fw-ios-221.a \
  --symbols-file "$LOCAL_OUT/logs/ios-symbols.txt" --disasm-file "$LOCAL_OUT/logs/ios-disasm.txt" \
  --json-out "$LOCAL_OUT/offline-ios-link-proof.json"
```

---

## 5. Local Evidence Retained (Zero `/dev/shm` Usage)

- `/home/ubuntu/.cache/lakeport/tasks/apple-current221-ssh-20261125/linux-unittest.log` (25/25 PASS on Linux)
- `/home/ubuntu/.cache/lakeport/tasks/apple-current221-ssh-20261125/macos-preflight.log` (`check-resources` fail-closed halt, `bash -n` OK, 25/25 PASS on Darwin, 8 runtime archives + 10 headers + plist/app JSON verification)
- `/home/ubuntu/.cache/lakeport/tasks/apple-current221-ssh-20261125/closure-221-coherence.json` (221/221 `eff0e335` closure coherence against `0db984c6`)
- `/home/ubuntu/.cache/lakeport/tasks/apple-current221-ssh-20261125/checkpoint.json` (machine-readable checkpoint)
