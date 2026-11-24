# Current repaired SDK Linux GTK4 consumer acceptance

Disposition: **STAGED COMPONENT PASS**, following `248b3009`. This closes the
Linux GTK4 fixture's integration check against the current insertion/detach
renderer SDK. It does not establish a fresh CLI native-app emission, physical
IME/screen-reader behavior, or all-host release readiness.

## Inputs and fresh versus reused work

The current source-bound 221-module closure was verified with
`tools/verify-runtime-closure.py`. Its receipt remains
`eff0e3353bb5fa18018159650ce9cc077df11b6d43150ea2e3459430baf7377d` and its
Linux archive remains
`96e0241dad3c79c024bf9a83b4131e99481cb3eaf184b1a86a5ae3755d2945f0`.
The [renderer core acceptance](renderer-operations-detach-core-acceptance.md)
retains the independent proof replay and native/Wasm stack-stress evidence.
This run linked that archive; it did not recompile the 221 framework modules.

The current GTK host, shared C helpers, fixture plugin and generated app C were
freshly compiled and linked. Host and plugin compilation used
`-Wall -Wextra -Werror`; the existing runner's generated-C/common-helper and
in-process harness flags retain their separately recorded warning policy.
GCC is Ubuntu 13.3.0. Sixteen depfiles bind 824 actual user dependencies to the
current source inventory. System headers are outside that inventory.

The fixture's generated `App.c`, `LakeportAppRoot.c` and `bundle.lpcss` were
explicitly reused from the [earlier accepted lifecycle wave](linux-password-lifecycle-ime-hmr-acceptance.md),
with SHA-256 verification before compilation. Current `App.lp` and `app.css`
also match that accepted record. Their hashes are respectively:

| Reused generated input | SHA-256 |
| --- | --- |
| `App.c` | `1247bc3d009a182a26c1ebde23d05d597618f91674c486dea496689d3aca167e` |
| `LakeportAppRoot.c` | `6603f074311528781c6720121a174a37f8c97781b7cce2a8332fffff525e2ae3` |
| `bundle.lpcss` | `b33303873fb196ae93b8f9ff0eb71db2cedda9b55a624a4344bb2a45706bf415` |

The earlier seven App proof subjects were not replayed in this run. No claim
that the current CLI re-emitted these files follows from recompiling their C.

## Executed stages

1. Fresh host/app/shared-C compilation and linking completed. Headless smoke
   returned `{"ok":true,"status":2,"nodes":40}`, and headless PNG rendering
   completed. The initial wrapper then failed at the GUI guard because its new
   `check_guard` function referenced an unexported `TASK` variable inside the
   private D-Bus shell. Its command remains failed (`rc=1`); compilation and
   smoke are recorded as completed stages, not as a green monolithic run.
2. The corrected GUI wrapper exported `TASK` and resumed only the GUI and
   dependency-inventory stages, using the freshly produced binaries and a
   hash-bound input-custody record. This command passed (`rc=0`). No compiler
   was repeated to disguise the wrapper failure.
3. **All eight in-process checks passed:** native mounting; validation error
   geometry; narrow wrapping; error clearing; selection/focus/scroll retention;
   redacted password accessibility and read-only mutation refusal; compiled
   native-view HMR refusal before publication; and password Cairo pixel parity.
4. **All standalone E2E steps passed** in Xvfb with a private D-Bus/AT-SPI2
   session: click dispatch, disabled-action refusal, error accessibility and
   layout, Enter, keyboard focus, password query/event redaction and clipboard
   refusal, locked input, multiline editing, scrolling and native plugin updates.
   Seventeen live password text-change events were checked. Final state was
   `N=Ada|PL=7|L=LOCKED-42|B=Line1\nLine2|C=1|E=1|F=1|SC=1|DH=0`, footer red ratio
   1.000, and app peak RSS 123.7 MiB.

GTK 4.14.5 still exposes the custom password surface as role `text`; the tested
privacy boundary is bullet-only Text, no EditableText escape, and no plaintext
in accessible names/events/clipboard/rendering. Physical Orca and IBus/Fcitx
delivery were not exercised. Desktop portal/FUSE/PipeWire warnings and two
deprecated AT-SPI query warnings remain visible in the retained stderr; this is
not a warning-free host-environment claim.

## Evidence and output custody

Task root:
`/home/ubuntu/.cache/lakeport/tasks/current-linux-consumer-20261123`.
The aggregate `acceptance.json` has SHA-256
`61e2d26f172192c7831ad5dba8ab7ecab97503d54018cfbae0adcf7a38945f86`.
It binds launch scripts, source/dependency inventory, both command records,
reused-input custody, objects/depfiles, screenshots, E2E summary and outputs.

| Fresh output | Bytes | SHA-256 |
| --- | ---: | --- |
| Standalone app | 17,778,000 | `45398f1998f0d5d4d1351ec6e79ceeb9a5a08130552cf6cebe478f36401d0a82` |
| Candidate `.lpdev.so` | 9,531,872 | `290b7e86a164bd96061b58d0492039de5dfa73f57512df61af9172828050fe4a` |
| In-process conformance binary | 18,669,056 | `082ccc6c29d8f7ae273d54ced1a76c0f3b9f9fcd278b2b56b97c262e42a63c54` |

The first command used 371.7 MiB observed peak RSS; the resumed GUI command used
476.7 MiB. Both used the 3072 MiB watchdog and mandatory memory/disk guards. Fresh
compilation used canonical nonblocking `pure-compile.lock` then `lean-build.lock`.
Final disk was 10.076 GiB; OOM remained 11. All scratch was disk-backed. No remote
host, device, `/dev/shm`, publication, push or merge was used.

Before admission, one additional completed doctor fixture CLI duplicate was
retired against an exact retained predecessor binary. The restoration journal
`initializer-reference-preflight-20261123/completed-doctor-root-cli-duplicate-v20/journal.jsonl`
has SHA-256 `579dbb623f79f59274be9aa57806e9934c524eb7a3ba5af66f935cac3fab0763`
and accounts for 90,570,752 allocated bytes. Restore that historical fixture path
before replaying it; its original receipt is unchanged.

Remaining separate gates include current CLI native emission/configuration,
positive HMR behavior replacement against this SDK, Windows and Apple consumer
reacceptance, independent initializer replay, final statistical benchmarks and
main/delivery integration. Earlier sanitizer evidence remains at its original
component identity; no new sanitizer replay is claimed here.

## Fresh CLI and positive HMR follow-up

The [current CLI/HMR acceptance](current-linux-cli-hmr-acceptance.md) subsequently closes fresh native emission, full CLI package/smoke/headless rendering, and positive actual-Lean HMR against the repaired SDK. Four emitted C units exactly match the live HMR fixture. This does not relabel the earlier archived fixture or add physical IME/Orca evidence.
