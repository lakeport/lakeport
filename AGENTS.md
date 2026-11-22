# Lakeport persistent project instructions

## Build storage and cleanup (Russell, 2026-11-10)

Do not create build, check, temporary compiler, or evidence artifacts in
`/dev/shm`. Use disk-backed task directories under
`/home/ubuntu/.cache/lakeport/tasks` (including TMPDIR), checking available disk
space before large work. Clean obsolete owned artifacts after preserving needed
source and evidence. Coordinate shared dependency and toolchain ownership before
moving or removing files. Never delete the active toolchain at
`/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu`.
Existing receipts retain their historical paths; record relocation separately
with hashes rather than rewriting accepted evidence. Existing zero-byte compile
locks remain coordination-only until all owners agree on a replacement; do not
split lock identity during a running job. Do not change VM resources.

Russell authorizes implementation of the full framework under the existing
architecture and staged roadmap. Read `docs/architecture.md`, `docs/implementation-roadmap.md`, and
`docs/research/08-decisions-and-counsel.md` before architectural work; retain their guarantees and gates.

Parent orchestration and delegated threads/subagents use Gemini 4 Carbon
(`gemini-4-carbon`) or GPT-6.1 Sol (`gpt-6.1-sol` at `medium` reasoning effort)
(Russell, 2026-11-13: move threads and subagents off Claude models to Sol 6.1
medium or Carbon 4 to avoid Claude usage limits). Delegate large independent
modules only after interfaces stabilize.
Follow the applicable native/T3 delegation tool instructions; this file does not
override tool policies or authorize unsupported model selection.

Compiled Lean Wasm is the preferred web route. No silent JavaScript or remote
execution fallback. Inventory trust and actual build receipts; a model proof is
not a runtime conformance proof. Preserve explicit unknown, incomplete and failed
gates rather than reporting unsupported success.

Application releases are frontend before backend (Russell, 2026-11-15). Keep
versioned contracts in a shared package consumed by both sides; compile all
consumers against changes. Ship frontend support before the backend advertises
new capabilities, retain compatibility for installed older clients, and prefer
hiding new feature controls until capability negotiation enables them. Final UX
is application-owned; command admission must still reject unsupported features.
See `docs/release-strategy.md`. Author demo backend business logic in Lean with
proofs of the actual executed decisions; inventory trusted platform glue and
avoid claiming the proofs exclude every possible fault.

Bare-metal access requires Russell's explicit request for that host and scope.
Do not access or probe `ovh-host`, `baremetal`, or `10.77.0.1` through SSH, API,
remote tools or indirect routes merely for t3-dev/project/tooling work. Protect
credentials and pinned host-key checks. Authorized host changes require backups.

For Apple verification, check linked `macos-vm` and existing SSH access and use
its installed Xcode before claiming Linux blocks native builds. Simulator
interaction uses device_list/device_open and the returned agent-device command.
Do not reach the VM through bare-metal access.

For Drive uploads copy original files into `/home/ubuntu/GoogleDrive`, preserving
archives as single files, and verify remote completion through rclone metadata or
checksums. Never print rclone configuration or credentials.
