# S1 native runtime probe

2026-11-10. **Passed only for a command-line x86_64 macOS process:** compiled Lean 4.35 initializes its runtime and generated module, allocates and releases a Lean string, and executes an exported UInt32 transition. This is narrow native runtime-link evidence, not a UI backend or the F06/S4 native capability gate. No iOS runtime, signing, device launch, accessibility, editable text, lifecycle, callback/thread ownership, reload or native conformance claim follows.

## Reproduction and provenance

Sources and receipts live in `experiments/native-runtime/`. `Transition.lean` SHA256 is `8218930a1b26c1aef23b9131c2ca173bd1239d317906cb8c0b30fab32840b534`. Its pure exported handler adds two UInt32 values. C emission was reproduced byte-for-byte using stock Lean 4.35.0, commit `eb6cafb7290e8bd5f2937522d8d804f58f02bafc`, on Linux:

```sh
lean -c /dev/shm/lakeport-native-transition-reproduced.c experiments/native-runtime/Transition.lean
cmp experiments/native-runtime/Transition.c /dev/shm/lakeport-native-transition-reproduced.c
```

Only emitted C and handwritten C glue were transferred to macOS; no Linux object or runtime was linked. The official release archive is `https://github.com/leanprover/lean4/releases/download/v4.35.0/lean-4.35.0-darwin.tar.zst`, 576516478 bytes, SHA256 `0b43be5c7ecfb36016566a41005ab62bdb04743e6bfd5837e45f796ef4750b4e`, matching the release API digest retained in the task cache. The cached archive was reused after interruption; no second download or global installation was needed. The release headers and Darwin `libInit.a`, `libleanrt.a`, `libuv.a`, `libgmp.a` are the matching 4.35 runtime inputs. Their hashes, object hashes, executable hash, SDK path, tool versions and dynamic dependencies are retained in `macos-build-receipt.txt`.

Run `bash build-macos.sh` in a task directory containing the two C sources and the extracted `lean-4.35.0-darwin/` release subset. Current remote task directory is `/Users/russell/lakeport-native-runtime/20261110-stock435`, accessed using the existing `ssh macos-vm` route. The script uses Xcode clang and explicitly selects x86_64 and the installed macOS SDK. macOS 26.7.2 (25G332), Xcode 26.6 (17F113), macOS SDK 26.5 produced a Mach-O x86_64 executable. It printed:

```text
native-runtime-linked: 40+2=42; uint32-wrap=0
```

The driver checks initialization failure and both handler results, and releases the initialization result and allocated string. This tests one main-thread process lifetime, not exhaustive allocation or shutdown correctness. The executable SHA256 for this run is `2b94cf9d2ab978cfeadd5144aea3c852713cd0d74d8d8bfb78cd3b7e81dde99c`. Its dynamic dependencies are Apple's libc++ and libSystem; the selected Lean/uv/gmp archives are static inputs. C emission, compiler, runtime, glue, linker and OS remain trusted; the handler has no runtime conformance proof.

## Failure and remaining gates

The interrupted first link failed with `ld: library 'uv' not found`; its actual diagnostic is preserved in `macos-build-failed-missing-uv.txt`. The diagnosed repair extracted the already bundled matching `libuv.a` and `libgmp.a` and added the release `lib/` search directory. No substitute system dependency or mixed-version runtime was used.

At the completion of this macOS experiment, no matching iOS Lean runtime artifact or iOS link had been produced. This is a historical boundary: [09](09-ios-runtime.md) subsequently records genuine simulator/device cross-links, with iOS execution still unobserved. Darwin macOS libraries are not iOS runtime evidence. The early desktop runtime question has bounded positive evidence; mobile execution and native UI gates remain open. No bare-metal host access occurred.

The independently inspected macOS executable targets macOS 26.0 minimum, SDK 26.5; no older-version support is established. After [review 16](16-native-runtime-review.md), the local driver was amended to release owned objects on its failure paths and print an initialization-failure diagnostic. Historical executable receipts cover the earlier driver bytes; the amended driver has not yet been built or executed.
