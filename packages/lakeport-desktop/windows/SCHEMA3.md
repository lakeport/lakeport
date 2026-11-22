# Windows ABI5 / schema3 migration

The host owns a per-instance runtime handle and calls the public uintptr_t ABI
directly. The singleton pointer adapter is deleted. Canonical native C owns
complete element decoding, generation-aware observation, ordered roots and
transactional mirror installation. Headers publish only after mirror admission;
released effects execute afterward. No LPST split/patch parser remains in host.

`LpLayoutNode.element` borrows the installed complete props. The projection is
valid only until the next mirror replacement/layout build. Native view create,
update and D2D callbacks borrow a `const LpElementValue *` native props value for
the call; clone explicitly to retain it. SVG/image painters consume typed queries.
The layout input substitutions retain existing sizing algorithms. This is the
narrow semantic/CSS handoff, not a new cascade or layout implementation.

`run_schema3_native_test.sh` snapshots and hashes its closure under
`/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/windows-schema3`, then
executes canonical decoder/mirror tests and compiles production host/runtime on
windows-dev. It also executes the production asynchronous effect enqueue/drain
path at former 64KiB boundaries, with embedded NUL and Unicode, invalid UTF8 and
actual codec refusal. Exact spans are admitted with the real effect codec before
enqueue; no sanitizer repairs invalid text or caps successful non-HTTP output.
The separate HTTP queue memory bound reports refusal rather than truncation.

Production app linking is a distinct gate. Current tailwind-parity linking fails
against the historical closure on Core.Presentation and ViewApi element symbols.
CLI/Toolchain owner must rebuild the Windows closure from current emitted C,
including Core.Presentation and the current ViewApi element/style definitions,
excluding the selected app root/app modules as usual. The app builder requires
compiler-emitted LakeportAppRoot.c and never clones Lean records in C.

The requested shared include/lakeport.h location is absent at this snapshot;
build scripts currently consume lakeport-web/host/lakeport.h and
lakeport_runtime.c. Central relocation is a parent-owned integration change.

Remaining gates: full production-root link and execution, all typed physical
pointer/key/focus/scroll/touch/gesture dispatch and cancellation, removal of older
hotkey/submit semantic attribute consumers, router registry consumption in the
layout projection, native HWND/D2D behavior and visual/accessibility/IME parity.
Translation-unit compilation and canonical mirror tests do not close these gates.
No overall Windows conformance or redesign completion is claimed.

Current integration follow-up (2026-11-17): `build_windows_runtime.sh` now validates
`.lakeport/toolchain.json`'s selected ordinary-C receipt (all module sources,
ordinary C, toolchain inputs and upstream oleans) and rejects alternate closure
directories and inventory-reducing exclusions. The current Windows archive has
167 members; historical archives are not its inputs. `build_windows_app.sh`
removes framework modules from app object compilation so copied web framework C
cannot override that archive. Its default epoch matches StyledApp's [42,1,1];
explicit lakefile hostEpoch still overrides it. Custom application epochs need
compiler-owned metadata rather than inference from emitted C (parent contract).
The host consumes the shared readonly reply-binding validator before mirror,
header and effects, and navigation projection consumes the typed router index.
Current commands, failures and source hashes belong to
`/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/windows-final-integration`.
This follow-up does not close plugin instance isolation or physical input gates.
