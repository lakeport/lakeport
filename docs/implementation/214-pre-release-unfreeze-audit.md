# 214 audit supplement — pre-release freezes, limits and obsolete paths

Research snapshot: 2026-11-16; HEAD a373781288aeb7fbd2b7cf4cb155b207c5d640ae, with concurrent uncommitted implementation. Source inspection only: no builds, theorem replay, platform execution, SSH, website changes or subdelegation. This supplement does not alter the plan or certify its implementation. Lines below identify the observed snapshot, not immutable future positions.

Read AGENTS.md and 214 plan; architecture, roadmap and counsel establish the proof/runtime trust distinction. Starting inputs are `current-candidates.json` and `audit.txt` under `/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze`. Raw search includes historical copies. The appendix assigns every supplied candidate to a disposition; **unknown is an open disposition, not closure**. New searches also exposed sites absent from the supplied list (notably macOS HTTP prefix and Linux production fallback). No exhaustive active-source closure is claimed.

## Current reading guide (2026-11-17)

The findings and path/line appendix below are the initial source snapshot, not
current implementation status. Current authority for every historical freeze is
[214 plan](214-pre-release-unfreeze-plan.md); none of the old milestone or decision
records constrains pre-1.0 interfaces. Current doctor, per-instance ABI5/schema3,
unified elements, checked semantic Request/Reply, source-built closure, shared
C hosts and retired old engines supersede the corresponding initial findings.
The plan and task reports retain exact source subjects and open gates. Historical
oracles/accepted evidence remain immutable subjects; this is distinct from a
frozen production interface. CLI C I/O bounds and transport inherited payload
budgets are newly confirmed work, not assumed covered by earlier passes.

## Priority findings and dependency ledger

### A — current tooling versus historical pin replay (order 0)

Exact paths: `packages/lakeport-cli/src/LakeportCli/Toolchain.lean` (55, 87–120, 258, 388–407), `Build.lean` (776, 981, 1450–1455), `Cli.lean` (34, 623–628, 661), `VerifyStage3b.lean` (341–352, 554–558), `Mcp/Inspect.lean` (789–800); all CLI filenames in this paragraph have the same `packages/lakeport-cli/src/LakeportCli/` prefix.

Confirmed: toolchainPins are executable/shared-library hashes, webrtPins archive/cflags hashes; **markdown pins are in frozenPins**, not toolchainPins. Build verifies executable pins and separately the frozen shim. Historical VerifyStage3b and MCP inspection consume frozenPins including reports 128–132, old renderer, status table and receipt subjects. The CLI dispatch provides `verify-stage3b`; `doctor` is absent from Cli.lean's command dispatch/help. Do not claim a failed or passing doctor, or that ordinary build hashes every markdown pin. Those claims require a real command/call-chain.

Root cause: historical validation and current readiness are coupled through shared constants and source pins. Redesign: explicit historical replay subject versus current dependency manifest; current builds hash actual inputs, discover paths/configuration, reject tampered dependencies. Delete current-source freeze enforcement only after replacement, preserve historical receipt bytes and replay. Tests: documentation-only edit leaves current build validation unaffected; modified shim invalidates current evidence; dependency corruption rejected; relocated clean-user build. No such tests executed here. Hardcoded workstation/toolchain directories remain portability work, not proof of silent payload loss.

### B — singleton and fixed copy capacity (order 1, coordinated core migration)

Exact paths: `packages/lakeport-web/host/lp2_shim.c`, `lp2.h`, `renderer_host.c`; `packages/lakeport-cli/web-runtime/lp2-abi.mjs`; `packages/lakeport-web/browser2/lp2-abi.mjs`; `packages/lakeport-android/c/lp2_android_adapter.c`, `lp2_jni.c`; `packages/lakeport-ios/Sources/CLakeportLP2/lp2_ios_adapter.c`; `packages/lakeport-desktop/windows/runtime/lp2_win_adapter.c`.

Confirmed shim arrays: g_input_buf 65536, g_pub_buf/g_held_buf 1048576 each; global context/token/busy/lifecycle; g_abandoned[4] parks references on retirement, with no release. Dispatch rejects input/cap overflow and checks full output sizes before copying, publishes after both copies, checks token exhaustion. **These checks are explicit refusal, not silent truncation.** Single global state still prevents independent instances; abandoned-slot capacity/terminal retention need lifecycle accounting. Native adapters include/access shim internals; changing only header names cannot produce isolation. Old renderer_host.c remains live source and is pinned; browser/ versus browser2/ and CLI web-runtime copies need caller inventory before deletion. Their presence is retirement debt; actual deployment reachability of every old entry remains unknown.

Redesign/delete: owned opaque lp_* instance, reserve checked buffers, one ABI/schema, migrate all native and Wasm export/copy callers together; retire old singleton and renderer implementation after zero active callers. Preserve preflight/no-partial-install, token freshness, reentry retirement, RC and terminal guarantees. Prove replacement equivalents of Root.allowed_of_c_preflight_u32 and stepWith_next_of_not_installed; run two-instance, exact boundary, stale-token, memory-growth, allocation failure, ASan/UBSan/UAF tests. Linux `packages/lakeport-desktop/linux/lakeport_linux_host.c:800–803` instead mallocs pub_len/held_len then copies without a visible allocation-null guard at that site: allocation-failure handling is a separate open safety concern, not fixed-array truncation. Swift client path is `packages/lakeport-ios/Sources/LakeportIOS/Session/Lp2Client.swift` (case-sensitive). Fixed copy arrays in other consumers remain **unknown** until each allocation/copy length/refusal path is traced; the shim arrays alone do not establish every consumer's safety.

### C — actual effect loss, separated by platform (order 2)

* Web: `packages/lakeport-cli/web-runtime/lpst.mjs:434–452` truncateEffectText caps every encodeEffectResponse payload to 64000 UTF-8 bytes without changing success status. Boot uses this codec; boot's chunked base64, byte-copy slices and short hash display are not equivalent defects. Lean `packages/lakeport-effects/src/LakeportEffects/Codec.lean:26–27` limits LPDT to 65536 while JS EFFECT_LIMITS is 1048576: increasing one side alone does not fix interoperability.
* Android: `packages/lakeport-android/java/dev/lakeport/runtime/session/HostEffects.java:780–793,875,1180` caps general payload/HTTP body; 1191 shortens error text; 1592 caps WS close reason to 123 bytes. Successful body truncation is confirmed code behavior; diagnostic text and protocol-limited close reasons require separate API-contract decisions, not automatic removal.
* iOS: `packages/lakeport-ios/Sources/LakeportIOS/Session/HostEffects.swift:472,822,1110,1301,1307,1346,1359,1366,1454,1513,1670,1740,1959,1998,2004` truncate buffered HTTP, general effects, stream chunks/tail, plugin results/events and other text bodies. Stream sequencing does not restore a discarded chunk suffix. Error-only caps at 897,1084,1098,1134,1373,1460,1531 are bounded diagnostics, unless callers rely on full structured error data (unknown).
* macOS: `packages/lakeport-desktop/macos/LakeportMacRenderer.swift:510–519` performHTTP deliver retains status while decoding only first 48000 bytes; may replace a split UTF-8 character. Distinct from intentional CoreText ellipsis at 1418/2024 and ordinary little-endian UInt8(truncatingIfNeeded:) byte extraction.
* Linux: `packages/lakeport-desktop/linux/lakeport_linux_host.c:1180–1217` HTTP tags 11–14 explicitly fail invalid UTF-8/over-64000 response, cancel request and enqueue failure. Preserve this refusal. Non-HTTP branch uses utf8_safe_prefix and g_strndup without a too-large status: actual cap, affected event families require caller tracing. Trailing newline removal at 1661 is SSE parsing, not by itself loss evidence.
* Windows: `packages/lakeport-desktop/windows/effects_win.c:1112–1145` similarly rejects HTTP spans; non-HTTP lpw_utf8_sanitize_cap silently changes data. Resource/input validity limits at 1398/1448/1465 are refusals, not demonstrated truncation.

Root cause: host codecs silently fit a smaller ingress envelope. Redesign full length-delimited values with explicit configured admission, or a specified streaming sequence/ack/cancel state machine. Delete successful shortened-body paths and general truncate helpers after migrating all consumers. Keep bounded diagnostics explicitly labelled and WS protocol bounds validated before send. Tests/theorems: encode/decode fidelity within admitted bounds, too-large returns typed refusal with unchanged state, no success after partial data, chunk concatenation equals admitted input; test 48000/64000/65000/65536 and adjacent sizes, multi-byte UTF-8/NUL/binary, cancellation/late callback and plugin stream termination on every platform. Runtime tests remain unrun.

### D — native packager stubs: Linux fallback survives (order 0/2)

Exact paths: `packages/lakeport-cli/src/LakeportCli/DesktopPackager.lean:450–510,621–778`, `IosPackager.lean:417,480`, `ApkPackager.lean:244,613` (same CLI prefix).

Confirmed Linux production path: if GTK4 native link fails, plugins with native requirements cause an error, but **without such plugins** !linkedOk generates built_in_linux_runner.c, links it and continues packaging. Its renderer dynamically loads GTK3 and displays a label rather than the full application host. The current Linux fixture deletion is therefore incomplete even though the plan records successful GTK4 builds. This is an obsolete live production fallback, not merely a historical campaign copy. Delete runner generator and fallback, fail with nativeHostFailure before publishing output/receipt. Test missing pkg-config/headers and native link error with zero plugins as well as plugins; assert no successful package, and inspect resulting mode/symbols on positive build.

Android and iOS now explicitly reject missing generatedCDir; inspected source supports the plan's fixture-root removal there. No Apple target build was run, and source checks cannot certify SDK/link/runtime correctness. Do not resurrect strict-flag-only enforcement. Synthetic record field cloning must remain deleted; generated-root equivalence and field reorder tests remain acceptance obligations.

### E — additive adapters versus independent models (order 3)

Exact paths: `packages/lakeport-web/LakeportWeb/Session2/Legacy.lean`, `Session2/Render.lean`, `Session2/Staging.lean`, `Wire2/Model.lean`, `ModelReject.lean`, `ModelRejectLaws.lean`, `MetadataLaws.lean`, `Reply2.lean`, `RejectX.lean`, `Entry2/ConcreteLaws.lean` (all after first use share LakeportWeb prefix); `examples/session2-app/LegacyReference.lean`, `LegacyDifferential.lean`; `packages/lakeport-session/LakeportSession/Supervisor/DriverCopyCore.lean`.

Legacy is a substantive Consumer → ProducerNeutral adapter with checked mapped views and explicit denied/noHandler/noRoute handling. Render reuses reconciliation/emit and supplies source/coherence/frontier proofs; Staging imports it. They are active definitions, not stubs. Refusal families/metadata carry legacy variants into Wire2 models. Consolidation should begin with consumer/import and executable-root reachability, then remove redundant production routes and dead status cases, reprove checked-tree exactness, transaction atomicity, admission/consumption metadata and session render correspondence. A comment saying frozen does not justify deleting these guarantees. Independent LegacyReference/Differential and Signal reference models remain oracle evidence unless equivalence and replacement are demonstrated. Signal model removal necessity is unknown; optimized/refinement models are legitimate architecture. Preserve dynamic-dependency/disposal/refinement tests and differential witnesses. DriverCopyCore describes successful peek/retained-copy admission, not evidence of a fixed byte array or silent loss.

### F — other candidates and honest limits (order 4, unresolved inventory)

Core/View, StyledView/StyledRoot/App and View/Syntax freeze language belongs to the parent's element/event redesign; typed kind/properties/children and disabled/admission/refinement coverage must replace overlays and data-attribute interpretation. Router query/hash preservation belongs to the router child; no competing implementation was made. CSS parser/layout fallbacks must be coordinated with 213 ownership. Unsupported CSS/native rendering remains unknown or explicit unsupported; no parity follows from a render.

DataCodec Prim/Length/Code bounds, Wire.Raw/Wire2 rejection, JSON/XML tape limits and parser truncated errors are not defects merely because search matched a number or take. Exact decodePack padding removal and owned packet slice copies are legitimate encoding/ownership. Transport plugin header/bridge budgets with throws are explicit refusal. Utf8 truncated-prefix-at-EOF is decoder replacement semantics, not proof of dropped transport bytes. Layout ellipsis is requested display behavior. Tests slicing malformed inputs are test fixtures, not production loss. Remaining individual fallback/fuel/cap sites need call-chain and observable-result inspection, particularly transport pull/stream adapters, queued effects, CLI FFI request/path/header arrays, CSS fixed tables and rendering native-view unsupported branches. Appendix marks these unknown rather than treating search results as confirmed defects.

## Evidence and closure requirements

No theorem statements were weakened and no test pass is claimed. Historical 213/214 build results remain historical subject evidence. Long-session retention and native platform parity stay open. Before closure, resolve every unknown appendix entry with an exact source/caller, admission/result classification and test or theorem reference; rerun search after concurrent core/router changes. Hashes bind starting candidate files only; they do not make the evolving worktree immutable.

- `/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/current-candidates.json` SHA-256 `2da42c8745236bcbda200d8726f5f9ed5bb699a9ac1bf88dc6b89083897d3dcc`.
- `/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/audit.txt` SHA-256 `fa25808e81bc0fb3394ce7ed4eb9a16cc99a474bf40d0e780ad0d41835ebf49a`.

## Candidate disposition appendix

Every supplied record is represented by exact path and original line below. Group classifications are conservative: historical is excluded from active defect claims; test/reference is not production defect evidence; documentation needs authority/reachability review; unknown requires inspection. Confirmed findings A–F above supersede unknown only for the specific statements inspected there, not every match in a file. This appendix deliberately does not promote filename heuristics into proof of active runtime behavior.

| Exact candidate path | Original candidate lines | Disposition / work order |
| --- | --- | --- |
| `docs/implementation/01-discovery-pilot.md` | 14, 24, 71 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/03-discovery-review.md` | 26, 46, 48, 56 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/04-view-api.md` | 4, 75 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/07-app-review.md` | 108 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/10-web-abi.md` | 34, 131 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/100-supervisor-stage2-parent-acceptance.md` | 3, 17, 35 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/101-driver-remount-orphan-disposition.md` | 29 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/102-keyed-syntax-shadow-handoff.md` | 3, 20, 27, 29 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/103-named-syntax-editor-remedy.md` | 11, 13 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/104-driver-candidate-accepted-disposition.md` | 7 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/105-session2-pure-review.md` | 3, 9, 11, 25, 33, 35, 37, 39, 71, 75, 77, 79, 89 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/106-keyed-authoring-parent-acceptance.md` | 3, 13, 21, 31 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/107-wire2-boundary-disposition.md` | 9, 27, 31, 33 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/108-session2-pure-parent-acceptance.md` | 9, 11, 30 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/109-wire2-first-checkpoint.md` | 3, 11, 25, 56, 58, 90, 96, 110, 112, 124, 130, 132 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/11-authoring-trial.md` | 1, 4, 22, 44 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/110-keyed-runtime-shadow-handoff.md` | 5, 13 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/111-keyed-runtime-parent-acceptance.md` | 3, 7, 17 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/112-component-domain-parent-checkpoint.md` | 30, 56 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/113-wire2-codec-review.md` | 11, 21, 52 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/114-component-embedding-disposition.md` | 19, 25, 33 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/115-wire2-codecs-acceptance-and-next-gate.md` | 23, 25 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/116-wire2-reply-projection-disposition.md` | 31 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/117-wire2-reply-signature-checkpoint.md` | 3, 13, 15, 25 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/118-component-domain-acceptance-and-schema-gate.md` | 11, 23, 27 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/119-legacy-inbound-wire-extension-disposition.md` | 13, 15, 27 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/120-component-history-frontier-disposition.md` | 13, 27 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/121-component-schema-proof-handoff.md` | 7, 20 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/122-component-checked-productivity-disposition.md` | 7, 40 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/123-wire2-reply-parent-acceptance.md` | 5, 19 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/124-entry2-composition-disposition.md` | 11 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/125-component-schema-parent-acceptance.md` | 5 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/127-entry2-codegen-probe-disposition.md` | 9, 11 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/128-lp2-abi-v4-and-production-root-disposition.md` | 39, 65 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/129-lp2-stage1-verification-and-stage2-3-release.md` | 16, 25, 52 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/130-lp2-stage2-verification-and-stage3-5-wasm-release.md` | 1, 19, 21 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/131-supervisor-driver-model-acceptance-with-qualifications.md` | 23, 32 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/133-lp2-runtime-and-wasm32-acceptance-with-qualifications.md` | 19, 27, 34, 38 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/136-lpcss-v1-and-styled-wire-contract.md` | 12, 18, 36, 199 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/137-unified-lp-tsx-css-and-android-lynx-verification.md` | 12, 29 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/138-ai-native-platform-agnostic-router-design.md` | 132, 655, 657, 659, 661, 662, 663, 669 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/139-css-motion-and-pseudo-elements.md` | 17, 34 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/140-python-to-lean-tooling-migration.md` | 50, 404, 410, 479, 536, 553, 556 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/142-persistent-session-hmr-and-dev-server.md` | 42, 233, 258, 412, 575 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/143-typed-host-effects-and-six-target-matrix.md` | 34, 397, 403, 615 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/145-release-optimization-and-gatsby-ssg.md` | 150, 200 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/146-windows-native-target-and-directwrite-oracle.md` | 43 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/148-proof-driven-performance-and-realtime-effects.md` | 98, 154, 160 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/15-wire-proofs.md` | 120, 123 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/151-media-device-parity.md` | 5, 11, 109, 402, 484, 490, 538, 565, 648, 833, 834, 844 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/152-http-sockets-parity.md` | 128, 197, 259, 411, 428, 435, 582, 670, 720, 730, 731, 782, 784, 786, 814, 840, 866, 885, 914, 978, 992, 1052, 1070, 1088, 1101, 1158, 1242, 1305, 1431 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/153-package-ecosystem-catalog.md` | 148 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/154-native-package-foundations.md` | 12, 134, 165, 272, 285, 356, 399, 412, 425, 460, 472 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/155-wasm-upload-stack-investigation.md` | 22, 62, 68, 96, 133, 189 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/18-codec-package.md` | 51 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/19-host-contracts.md` | 3, 86, 187, 202 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/21-renderer-web.md` | 56, 66, 224, 485, 513, 515, 944 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/214-pre-release-unfreeze-plan.md` | 5, 17, 30, 35, 41, 64, 72 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/22-android-runtime.md` | 48 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/25-windows-runtime-review.md` | 24 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/26-signal-foundation-review.md` | 3, 17 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/27-signal-reference.md` | 102 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/28-discovery-handoff.md` | 23, 60, 66, 69 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/29-android-runtime-review.md` | 37 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/30-discovery-api-probe.md` | 27, 29, 31 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/31-context-tooling.md` | 10, 32, 143, 148, 176, 178, 179, 219 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/32-reactive-transaction-handoff.md` | 3, 68, 87, 105, 113, 119, 243 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/33-signal-reference-review.md` | 5, 17, 53 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/34-reactive-app.md` | 3, 6, 7, 19, 39, 40, 52, 53, 222, 251, 309 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/35-reload-integration-handoff.md` | 6, 161, 166, 213, 229, 231, 277, 279, 289, 386 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/36-wasm-cost-baseline.md` | 146 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/37-session-broker.md` | 35 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/38-session-broker-review.md` | 42, 48 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/39-session-coordinator.md` | 6, 36, 63, 86, 208, 228, 258, 291, 336, 350, 539, 592, 647, 669, 684, 694, 697, 750, 836, 867, 878, 898, 914, 1056, 1130, 1168, 1177, 1624, 1638, 1650, 1656, 1657, 1658 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/40-signal-optimization-handoff.md` | 80, 81, 93, 112, 143, 160, 161, 173, 192, 383, 386, 417, 428 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/41-raw-wire-review.md` | 39 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/42-signal-memo.md` | 61, 64, 73, 78, 104 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/43-app-interface-review.md` | 11 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/44-signal-memo-review.md` | 11 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/45-signal-rebase.md` | 64, 83, 87 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/46-signal-rebase-review.md` | 14 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/47-signal-bounded-cache.md` | 98, 108, 123 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/48-renderer-diff-review.md` | 3, 31, 35 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/49-bounded-cache-review.md` | 7, 12, 74 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/50-memo-app-integration-handoff.md` | 7, 37, 52, 56 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/51-app-final-review.md` | 3, 7, 9, 11, 25, 55, 57 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/52-supervisor-target-review.md` | 7, 9, 11, 25, 61 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/53-memo-app-integration.md` | 3, 52, 74, 76, 79, 81, 110, 113, 121, 147, 157 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/54-context-parent-acceptance.md` | 46 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/55-contract-display-handoff.md` | 11, 29, 33 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/56-contract-display.md` | 6, 16 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/57-renderer-glue-review.md` | 3, 7, 20, 24, 36 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/58-app-presenter-composition-notes.md` | 3, 17, 32, 48 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/59-producer-interface-handoff.md` | 3, 7, 31, 39 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/60-producer-interface.md` | 29, 33, 35 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/62-memo-app-review.md` | 3, 20, 28, 40, 46 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/63-contract-display-parent-acceptance.md` | 15 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/65-app-memo-native.md` | 3, 4, 9, 20, 71, 80 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/66-memo-app-native-parent-acceptance.md` | 5 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/67-display-assisted-authoring-trial.md` | 9 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/68-memo-app-import-trial.md` | 46 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/69-data-codec-handoff.md` | 7, 13, 25, 36 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/70-data-codec.md` | 3, 5, 7, 14, 21, 23, 25, 31, 47, 49, 58 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/71-memo-app-wasm-trial-handoff.md` | 7, 23, 25 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/72-memo-app-wasm-trial.md` | 3 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/73-supervisor-stage1-review.md` | 3, 17, 52 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/74-data-codec-primitive-parent-acceptance.md` | 3, 5, 7, 11, 17, 19 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/75-memo-app-wasm-parent-acceptance.md` | 7 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/76-view-authoring-handoff.md` | 6, 25, 43, 74 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/77-view-authoring-probe.md` | 18, 22, 38 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/79-view-authoring-shadow-migration.md` | 5, 38, 47, 81, 97 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/80-view-authoring-shadow-experiment.md` | 3, 17, 21, 27, 37, 39, 59 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/81-data-codec-full-parent-acceptance.md` | 9, 21, 22, 50, 62 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/82-command-bytes.md` | 7, 17, 21, 33 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/83-command-bytes-design-disposition.md` | 5, 29, 45, 85 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/84-view-authoring-shadow-parent-acceptance.md` | 5, 9, 13 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/85-real-module-chain-shadow-handoff.md` | 17, 19, 25 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/86-real-module-chain-shadow.md` | 5, 39, 47 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/87-command-bytes-parent-acceptance.md` | 13 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/88-session2-pure-integration-handoff.md` | 3, 7, 9, 39, 45, 53 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/89-session2-pure-integration.md` | 13, 37, 76 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/91-session2-signature-parent-checkpoint.md` | 5, 9, 15, 17 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/92-real-module-chain-native-parent-acceptance.md` | 5, 13, 25, 27 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/93-driver-retry-intent-disposition.md` | 17, 46, 52 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/94-real-module-chain-wasm-parent-acceptance.md` | 15 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/95-typed-inputs-shadow-handoff.md` | 21, 29, 31 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/96-typed-inputs-parent-acceptance.md` | 22 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/97-expanded-authoring-shadow-handoff.md` | 17 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/98-supervisor-stage2-review.md` | 5, 16, 32, 38, 81 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/99-expanded-authoring-parent-acceptance.md` | 3 | Documentation/evidence; unknown current authority; F / A where pinned |
| `docs/implementation/README.md` | 7, 17, 51, 58, 61, 63, 90, 99, 101, 111 | Documentation/evidence; unknown current authority; F / A where pinned |
| `examples/context-consumer/TEST-RECEIPT.md` | 37, 41 | Documentation/evidence; unknown current authority; F / A where pinned |
| `examples/context-display-consumer/README.md` | 44, 46 | Documentation/evidence; unknown current authority; F / A where pinned |
| `examples/context-display/README.md` | 7 | Documentation/evidence; unknown current authority; F / A where pinned |
| `examples/css-conformance-gallery/oracle/CompareOracles.lean` | 166 | Test/reference candidate; no production-loss claim; E/F |
| `examples/css-conformance-gallery/src/Views/FlexboxSuite.lp` | 21 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `examples/data-codec/FullVectors.lean` | 390, 392, 394, 396, 398, 400, 402, 404, 406, 408, 410, 412, 414, 416, 418, 420, 422, 424, 426, 428, 438, 440, 442, 444, 446, 448, 450, 452, 454, 456, 458, 460, 462, 464, 474, 476, 484 | Test/reference candidate; no production-loss claim; E/F |
| `examples/data-codec/PrimitiveVectors.lean` | 35, 36, 37, 38, 39, 40, 41, 42, 59, 60, 61, 62 | Test/reference candidate; no production-loss claim; E/F |
| `examples/lakeport-chat/cloudflare-worker/scripts/gen-seed-data.mjs` | 135 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `examples/lakeport-chat/shared/HarborContract/AttachmentsV1.lean` | 5 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `examples/lakeport-chat/shared/HarborContract/V1.lean` | 2 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `examples/lakeport-chat/src/App.lp` | 1690 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `examples/producer-app/expected.md` | 1 | Documentation/evidence; unknown current authority; F / A where pinned |
| `examples/producer-app/lossless-expected.md` | 1 | Documentation/evidence; unknown current authority; F / A where pinned |
| `examples/reactive-app-memo/expected.md` | 1, 3, 41 | Documentation/evidence; unknown current authority; F / A where pinned |
| `examples/session2-app/LegacyDifferential.lean` | 48, 81, 159, 188, 190, 204 | Test/reference candidate; no production-loss claim; E/F |
| `examples/session2-app/LegacyReference.lean` | 15, 16, 17, 18, 25 | Test/reference candidate; no production-loss claim; E/F |
| `examples/signal-memo/bounded-expected.md` | 3 | Documentation/evidence; unknown current authority; F / A where pinned |
| `examples/signal-memo/expected.md` | 4 | Documentation/evidence; unknown current authority; F / A where pinned |
| `examples/signal-memo/rebase-expected.md` | 3, 49 | Documentation/evidence; unknown current authority; F / A where pinned |
| `examples/wire2-app/ByteArrayBridgeWitnesses.lean` | 20, 54, 58, 121 | Test/reference candidate; no production-loss claim; E/F |
| `examples/wire2-app/Entry2FirstPathProbe.lean` | 30 | Test/reference candidate; no production-loss claim; E/F |
| `examples/wire2-app/EntryWitnesses.lean` | 23, 114, 118, 122, 126, 130, 360 | Test/reference candidate; no production-loss claim; E/F |
| `examples/wire2-app/ReplyWitnesses.lean` | 222, 223, 224, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 235, 236, 237, 323, 324, 325, 326, 327, 328, 329, 330, 331, 332, 333, 334, 335, 336, 337, 338, 423, 424, 425, 426, 427, 428, 429, 430, 508, 509, 510, 511, 512, 513, 514, 515, 516, 517, 518, 519, 520, 521, 522, 523, 634, 635, 662, 663, 688, 689, 761, 762, 763, 764, 765, 766, 767, 768, 769, 770, 771, 772, 773, 774, 775, 776, 817, 818, 819, 820, 821, 822, 823, 824, 825, 826, 827, 828, 829, 830, 831, 832, 873, 874, 875, 876, 877, 878, 879, 880, 881, 882, 883, 884, 885, 886, 887, 888, 1070, 1088 | Test/reference candidate; no production-loss claim; E/F |
| `examples/wire2-app/Witnesses.lean` | 42, 322, 324, 378, 380, 430, 432, 1022, 1050 | Test/reference candidate; no production-loss claim; E/F |
| `examples/workspace-board/REPORT.md` | 20, 108, 110 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-android/README.md` | 32 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-android/REPORT.md` | 31, 71, 72, 118 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-android/c/lp2_android_adapter.c` | 5, 9, 12, 14, 20 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-android/c/lp2_android_adapter.h` | 1 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-android/c/lp2_jni.c` | 2 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-android/c/test/lpst_demo_root.c` | 5 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-android/java/dev/lakeport/runtime/Lp2Native.java` | 5, 7 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-android/java/dev/lakeport/runtime/Wire2.java` | 203, 205, 207, 214, 217, 231, 234, 499, 636, 641, 649, 1147, 1150 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-android/java/dev/lakeport/runtime/css/LpCssStylesheet.java` | 284, 321, 451 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-android/java/dev/lakeport/runtime/layout/FlexGridLayoutEngine.java` | 22, 1503, 1509, 1514, 1517, 1523, 1524, 1537, 1549, 1550, 1551, 1552 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-android/java/dev/lakeport/runtime/layout/TextEllipsis.java` | 9, 32 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-android/java/dev/lakeport/runtime/session/HostEffects.java` | 780, 793, 875, 1180, 1191, 1592 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportActivity.java` | 57 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java` | 1680, 1686 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-android/java/dev/lakeport/runtime/ui/LpstDecoder.java` | 18, 197 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-android/test/dev/lakeport/runtime/CascadeSuite.java` | 85, 92, 401 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-android/test/dev/lakeport/runtime/JniRoundtripSuite.java` | 19, 223 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-android/test/dev/lakeport/runtime/LayoutSuite.java` | 191 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-android/test/dev/lakeport/runtime/LpstSuite.java` | 77 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-android/test/dev/lakeport/runtime/MediaEnvironmentSuite.java` | 51 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-android/test/dev/lakeport/runtime/NativeWebSocketTest.java` | 48 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-android/test/dev/lakeport/runtime/ParitySuite.java` | 394, 395, 396, 397, 406 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-android/test/dev/lakeport/runtime/RealLeanSuite.java` | 17 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-app-memo/LakeportAppMemo/Unfold.lean` | 21 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-app/INTERFACE.md` | 23 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-app/tests/FinalRunner.lean` | 5 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-cli/c/cli_ffi.c` | 178, 184, 186, 474, 906 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/src/LakeportCli/ApkPackager.lean` | 25, 624, 993 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/src/LakeportCli/Build.lean` | 398, 495, 1455, 1479 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/src/LakeportCli/CssParser.lean` | 1947, 1948 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/src/LakeportCli/DesktopPackager.lean` | 19, 200, 544, 584, 620, 857 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/src/LakeportCli/DevServer.lean` | 253 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/src/LakeportCli/IosPackager.lean` | 20, 423 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/src/LakeportCli/LpCss.lean` | 242, 257, 261, 265, 273, 277, 291, 304, 313, 328, 332, 375, 379, 390, 398, 417, 440 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/src/LakeportCli/LpTsx.lean` | 1911 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/src/LakeportCli/Mcp/Docs.lean` | 333, 334, 340, 354 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/src/LakeportCli/Mcp/Gateway.lean` | 540, 546 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/src/LakeportCli/Mcp/Inspect.lean` | 789, 800 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/src/LakeportCli/TestCompiler.lean` | 351, 354 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/src/LakeportCli/Toolchain.lean` | 557, 563, 607 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/src/LakeportCli/Types.lean` | 143 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/src/LakeportCli/Utilities.lean` | 595 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/src/LakeportCli/VerifyStage3b.lean` | 341, 353, 554, 555, 588, 592 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/tests/fixtures/ssg-synthetic-app.mjs` | 2, 73 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-cli/tests/hmr_effects.test.mjs` | 42, 43, 44, 45, 937, 940, 942 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-cli/tests/ssg_svg_release.test.mjs` | 10 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-cli/tests/test_web_router_motion.mjs` | 47, 55, 61, 68, 165, 166 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-cli/tests/transports_media_plugins.test.mjs` | 60, 61, 62, 63 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-cli/web-runtime/boot.mjs` | 80, 311, 312, 531 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/web-runtime/dom-renderer.mjs` | 41, 42, 43, 45, 58, 98, 296, 298, 345 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/web-runtime/legacy-websockets.mjs` | 1, 104, 146, 152 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/web-runtime/lp2-abi.mjs` | 6, 9, 21, 26, 30, 31, 33, 39, 42, 43, 45, 46, 110, 115, 148, 155, 203, 208, 215, 229, 265, 295, 303 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/web-runtime/lpst.mjs` | 21, 22, 23, 36, 37, 39, 58, 76, 113, 364, 434, 452 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/web-runtime/ssg-prerender.mjs` | 448, 454 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-cli/web-runtime/wire2.mjs` | 29, 39, 60, 154, 156, 158, 165, 167, 176, 178, 215, 216, 320, 321, 322, 328, 329, 338, 472, 473, 476, 578, 657, 658, 659, 660, 661, 662, 663, 664, 665, 666, 845, 848, 852, 854, 855, 858 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-codec/LakeportCodec/Basic.lean` | 132, 153 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-codec/LakeportCodec/Checked.lean` | 9 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-codec/README.md` | 12, 13, 32 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-codec/tests/Witnesses.lean` | 5, 6, 14, 15 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/Audit.lean` | 30 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/controls/consistent-code-tag-swap/baseline/src/LakeportDataCodec/Code.lean` | 7 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/controls/consistent-code-tag-swap/full/src/LakeportDataCodec/Code.lean` | 7 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/controls/consistent-code-tag-swap/full/src/LakeportDataCodec/Length.lean` | 91, 120 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/controls/consistent-code-tag-swap/full/src/LakeportDataCodec/Prim.lean` | 7, 23, 226 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/controls/consistent-code-tag-swap/mutant/src/LakeportDataCodec/Code.lean` | 7 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/controls/consistent-handle-field-swap/full/src/LakeportDataCodec/Code.lean` | 7 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/controls/consistent-handle-field-swap/full/src/LakeportDataCodec/Length.lean` | 91, 120 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/controls/consistent-handle-field-swap/full/src/LakeportDataCodec/Prim.lean` | 7, 23, 226 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/controls/positive-deployment-depth-ignored-at-public-parser/baseline/src/LakeportDataCodec/Code.lean` | 7 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/controls/positive-deployment-depth-ignored-at-public-parser/full/src/LakeportDataCodec/Code.lean` | 7 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/controls/positive-deployment-depth-ignored-at-public-parser/full/src/LakeportDataCodec/Length.lean` | 91, 120 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/controls/positive-deployment-depth-ignored-at-public-parser/full/src/LakeportDataCodec/Prim.lean` | 7, 23, 226 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/controls/positive-deployment-depth-ignored-at-public-parser/mutant/src/LakeportDataCodec/Code.lean` | 7 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/controls/term-encoder-byte-cap-bypassed/full/src/LakeportDataCodec/Code.lean` | 7 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/controls/term-encoder-byte-cap-bypassed/full/src/LakeportDataCodec/Length.lean` | 91, 120 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/controls/term-encoder-byte-cap-bypassed/full/src/LakeportDataCodec/Prim.lean` | 7, 23, 226 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/sources/examples/data-codec/FullVectors.lean` | 390, 392, 394, 396, 398, 400, 402, 404, 406, 408, 410, 412, 414, 416, 418, 420, 422, 424, 426, 428, 438, 440, 442, 444, 446, 448, 450, 452, 454, 456, 458, 460, 462, 464, 474, 476, 484 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/sources/examples/data-codec/PrimitiveVectors.lean` | 35, 36, 37, 38, 39, 40, 41, 42, 59, 60, 61, 62 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/sources/packages/lakeport-data-codec/LakeportDataCodec/Code.lean` | 7 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/sources/packages/lakeport-data-codec/LakeportDataCodec/Length.lean` | 91, 120 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-owner-attempt/sources/packages/lakeport-data-codec/LakeportDataCodec/Prim.lean` | 7, 23, 226 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/data-codec-parent-review/Audit.lean` | 30 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/producer64-sources/examples/producer-app/expected.md` | 1 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/producer64-sources/examples/producer-app/lossless-expected.md` | 1 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/review-docs/69-data-codec-handoff.md` | 7, 13, 25, 36 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/review-docs/70-data-codec.md` | 3, 5, 7, 14, 21, 23, 25, 31, 47, 49, 58 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-command-bytes/history/accepted-inputs/review-docs/81-data-codec-full-parent-acceptance.md` | 9, 21, 22, 50, 62 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-context/SPEC-import.md` | 27 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-context/SPEC.md` | 3, 206, 332, 359 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-context/prefreeze/README.md` | 1, 32, 42 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-context/receipts/cleanup-20261110/README.md` | 21 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-context/receipts/fable-final5-review.md` | 3, 34 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-context/receipts/final-review-brief.md` | 70, 99, 132, 138, 164 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-context/receipts/final5/frozen-source/packages/lakeport-context/SPEC-import.md` | 16 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-context/receipts/final5/frozen-source/packages/lakeport-context/SPEC.md` | 3, 197, 309, 336 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-context/receipts/final5/frozen-source/packages/lakeport-context/receipts/final-review-brief.md` | 70, 99, 132, 138, 164 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-context/receipts/final7/consumer-test-receipt.md` | 37, 41 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-context/receipts/final7/frozen-source/packages/lakeport-context/SPEC-import.md` | 27 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-context/receipts/final7/frozen-source/packages/lakeport-context/SPEC.md` | 3, 206, 332, 359 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-context/receipts/postreview-disposition.md` | 28, 53, 79 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-context/tests/FINAL-CHECKS.md` | 22, 36 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-data-codec/LakeportDataCodec/Code.lean` | 7 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-data-codec/LakeportDataCodec/Length.lean` | 91, 120 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-data-codec/LakeportDataCodec/Prim.lean` | 7, 23, 226 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-data-codec/history/accepted-prim74/LakeportDataCodec/Prim.lean` | 7, 23, 226 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-data-codec/history/accepted-prim74/examples/PrimitiveVectors.lean` | 35, 36, 37, 38, 39, 40, 41, 42, 59, 60, 61, 62 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-data-codec/history/accepted-prim74/report70.md` | 3, 5, 7, 14, 21, 23, 25, 31 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-desktop/README.md` | 18, 50, 52, 54 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-desktop/linux/lakeport_linux_host.c` | 4, 968, 1183, 1197, 1198, 1213, 1661, 2081, 5176 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-desktop/linux/layout_native.c` | 1772, 1779, 1786, 1791, 1798, 1799, 1811, 1825, 1829, 1835 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-desktop/linux/layout_native.h` | 8 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-desktop/linux/lp2_wire_native.c` | 177, 179, 181, 195, 226, 229, 853, 863, 875, 904, 920, 1093, 1373 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-desktop/linux/lpcss_native.c` | 216, 237, 261, 280, 302, 317, 339, 342, 377, 392, 454 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-desktop/linux/native_http_buffered.h` | 4 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-desktop/linux/native_http_request_codec.h` | 51 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-desktop/linux/native_ws.h` | 126 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-desktop/linux/tests/RUNTIME_TESTS.md` | 17 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-desktop/linux/tests/effect_req_spans_test.c` | 124 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-desktop/linux/tests/media_native_test.c` | 54 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-desktop/linux/tests/registered_properties_test.c` | 45 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-desktop/linux/tests/wave2_features_test.c` | 38, 44, 45, 46 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-desktop/macos/LakeportMacRenderer.swift` | 37, 38, 39, 40, 48, 237, 238, 239, 240, 1418, 2024 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-desktop/tests/http-spans/README.md` | 31, 82 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-desktop/tests/http-spans/header-codec-unit.c` | 34 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-desktop/tests/http-spans/linux-admission-probe.c` | 16, 17, 18 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-desktop/tests/http-spans/linux-body-budget-probe.c` | 18, 19, 20 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-desktop/tests/http-spans/linux-file-budget-probe.c` | 26, 27, 28 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-desktop/tests/http-spans/linux-file-growth-probe.c` | 23, 24, 25 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-desktop/tests/http-spans/linux-flow-probe.c` | 18, 19, 20 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-desktop/tests/http-spans/linux-lean-probe.c` | 16, 17, 18 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-desktop/tests/http-spans/linux-probe.c` | 16, 17, 18 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-desktop/tests/http-spans/linux-redirect-probe.c` | 18, 19, 20 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-desktop/tests/http-spans/linux-request-probe.c` | 18, 19, 20 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-desktop/tests/http-spans/linux-resource-probe.c` | 18, 19, 20 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-desktop/tests/http-spans/linux-stream-probe.c` | 16, 17, 18 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-desktop/tests/http-spans/linux-thread-fault-probe.c` | 23, 24, 25 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-desktop/windows/RUNTIME_TESTS.md` | 22 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-desktop/windows/effects_win.c` | 1112, 1129, 1130, 1145, 1398, 1448, 1465 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-desktop/windows/lakeport_windows_host.cpp` | 4, 754 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-desktop/windows/layout_win.c` | 1485, 1492, 1499, 1504, 1511, 1512, 1524, 1538, 1542, 1548 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-desktop/windows/layout_win.h` | 17 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-desktop/windows/oracle/compare_windows_oracle.c` | 150, 171 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-desktop/windows/oracle_main.c` | 56 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-desktop/windows/runtime/LINK.md` | 16, 94, 226, 233, 276 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-desktop/windows/runtime/crt-min/string.h` | 5 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-desktop/windows/runtime/lp2_link_test.c` | 4 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-desktop/windows/runtime/lp2_win_adapter.c` | 2, 10 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-desktop/windows/text_dwrite.cpp` | 558, 568 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-effects/README.md` | 14 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-effects/src/LakeportEffects/Codec.lean` | 26, 27 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-ios/README.md` | 5, 13, 26 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-ios/Sources/CLakeportLP2/include/lp2_ios_adapter.h` | 4, 22, 52 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-ios/Sources/CLakeportLP2/lp2_ios_adapter.c` | 4, 6 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-ios/Sources/LakeportIOS/CSS/CssColor.swift` | 11, 94, 273, 278 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-ios/Sources/LakeportIOS/CSS/LpCssStylesheet.swift` | 338, 563, 618 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-ios/Sources/LakeportIOS/Layout/FlexGridLayoutEngine.swift` | 4, 2014, 2020, 2026, 2030, 2041, 2042, 2054, 2068, 2070, 2072, 2074 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-ios/Sources/LakeportIOS/Layout/SvgGeometry.swift` | 293 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-ios/Sources/LakeportIOS/Session/HostEffects.swift` | 472, 822, 897, 1084, 1098, 1110, 1134, 1301, 1307, 1346, 1359, 1366, 1373, 1454, 1460, 1513, 1531, 1670, 1740, 1923, 1959, 1998, 2004 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-ios/Sources/LakeportIOS/UI/LakeportIOSRenderer.swift` | 631, 647, 1105, 1147 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-ios/Sources/LakeportIOS/UI/LakeportViewController.swift` | 17 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-ios/Sources/LakeportIOS/Wire/LpstDecoder.swift` | 214, 340, 341, 345, 346, 347, 348, 364, 365, 370, 371, 373, 374 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-ios/Sources/LakeportIOS/Wire/Wire2.swift` | 169, 170, 171, 172, 237, 239, 241, 249, 252, 268, 271, 306, 308, 470, 535, 835, 842, 850, 1144, 1389, 1394 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-ios/Sources/LakeportLayoutOracle/OracleCssCompiler.swift` | 961, 962, 967, 968, 969, 970 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-ios/Tests/LakeportIOSTests/CascadeAndLayoutTests.swift` | 476, 477, 479, 480, 974 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-ios/Tests/LakeportIOSTests/CssModernColorTests.swift` | 23 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-ios/Tests/LakeportIOSTests/MediaEnvironmentTests.swift` | 8 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-ios/Tests/LakeportIOSTests/Wave2AppleParityTests.swift` | 259 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-ios/Tests/LakeportIOSTests/Wave2TransportsPluginsMediaSvgTests.swift` | 744 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-ios/Tests/LakeportIOSTests/Wave3AppleFullParityTests.swift` | 70 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-ios/Tests/LakeportIOSTests/WireSessionAndMotionTests.swift` | 208 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-json/src/LakeportJson/Tape.lean` | 13, 14, 23, 1192, 1193, 1698 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-plugin-media-device/native/android/MediaVideoView.java` | 75 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-plugin-media-device/native/apple/AttachmentStore.swift` | 53, 97 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-plugin-media-device/native/apple/MediaVideoView.swift` | 150 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-plugin-media-device/native/web/video-view.mjs` | 120 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-plugin-media-device/src/LakeportMediaDevice/Video.lean` | 69 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-plugin-media-device/tests/MacRendererLifetimeTests.swift` | 9 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-plugin-media-device/tests/VideoContracts.lean` | 26 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-plugin-transport/README.md` | 28, 75, 174, 204, 208 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-plugin-transport/native/android/TransportHttp.java` | 123, 189, 201 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-plugin-transport/native/android/TransportPullHttp.java` | 169 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-plugin-transport/native/apple/TransportPlugin.swift` | 52, 125 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-plugin-transport/native/linux/transport_http.c` | 162 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-plugin-transport/native/linux/transport_pull.c` | 120 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-plugin-transport/native/linux/vendor/json-c/json_util.h` | 77 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-plugin-transport/native/web/transport.mjs` | 56, 101 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-plugin-transport/native/windows/transport_http.cpp` | 352, 434 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-plugin-transport/src/LakeportTransport/EventSourceClient.lean` | 55, 105 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-plugin-transport/src/LakeportTransport/Utf8.lean` | 48 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-plugin-transport/tests/EventSourceFlowProbe.lean` | 58 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-plugin-transport/tests/TransportBase64Test.java` | 23 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-plugin-transport/tests/bridge-budget.test.mjs` | 9, 11 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-plugin-transport/tests/legacy-ws/web-wire-budget.test.mjs` | 4, 13, 14, 15, 21, 25 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-plugin-transport/tests/pull-stream.test.mjs` | 30 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-producer/history/v1/example/expected.md` | 1 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-producer/history/v1/report60.md` | 13, 15, 17 | Historical copy/evidence; excluded; preserve |
| `packages/lakeport-session/LakeportSession/Fixtures.lean` | 14 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-session/LakeportSession/Ids.lean` | 21 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-session/LakeportSession/Supervisor/BrokerCredits.lean` | 30, 144 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-session/LakeportSession/Supervisor/DriverCopyCore.lean` | 7 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-session/LakeportSession/Supervisor/JournalEmbedding.lean` | 6 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-session/LakeportSession/Supervisor/ReservationAvailability.lean` | 49 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-session/LakeportSession/Supervisor/Types.lean` | 160 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-session/supervisor/DRIVER-CAMPAIGN-PREP.md` | 6, 60, 65, 74, 78, 87, 88, 89, 90, 91, 92, 93, 94, 95, 96, 97, 98, 99, 100, 101, 102, 103, 104, 105, 107, 108, 109, 110, 111, 112, 113, 114, 116, 117, 118, 120, 127 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-session/supervisor/DRIVER-CAMPAIGN-V2.md` | 9, 26, 47, 89, 95, 96, 100 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-session/supervisor/DRIVER-CAMPAIGN-V3.md` | 9, 96 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-session/supervisor/README.md` | 4, 30 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-style/LakeportStyle/App.lean` | 50 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-style/LakeportStyle/LpstWire.lean` | 22 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-style/LakeportStyle/StyledRoot.lean` | 6, 24, 31 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-style/LakeportStyle/StyledView.lean` | 8, 304, 1133 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-style/README.md` | 50, 74 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-view/Lakeport/View/Syntax.lean` | 4 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-view/README.md` | 3 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-web/LakeportWeb/Session2/Legacy.lean` | 21 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/LakeportWeb/Session2/Render.lean` | 4 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/LakeportWeb/SessionCorrectness.lean` | 290 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/LakeportWeb/Wire/Raw.lean` | 61, 256, 257, 333, 334, 536, 537, 541, 542, 669, 670, 674, 675, 950, 952, 954, 955, 963, 965, 967, 968, 981, 983, 985, 986 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/LakeportWeb/Wire/UInt32.lean` | 11, 14 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/LakeportWeb/Wire2/ModelReject.lean` | 20, 64 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/LakeportWeb/Wire2/ModelRejectLaws.lean` | 6 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/LakeportWeb/Wire2/Reject.lean` | 82, 85, 96, 124, 128, 143 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/LakeportWeb/Wire2/Request2.lean` | 90 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/README.md` | 9 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-web/browser/abi.mjs` | 6, 21, 66, 80, 83, 94, 104, 110, 114, 129, 159, 183, 184, 187 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/browser/host.mjs` | 6, 261, 276, 319, 322, 418, 447, 448, 526, 537, 642, 647, 659, 680, 749, 750 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/browser/protocol.mjs` | 7, 12, 14, 15, 16, 17, 19, 20, 24, 26 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/browser/wire.mjs` | 144, 172 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/browser2/HOST2-PREP-REPORT.md` | 6, 31, 37 | Documentation/evidence; unknown current authority; F / A where pinned |
| `packages/lakeport-web/browser2/host2.mjs` | 21, 22, 117, 120, 440, 442 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/browser2/lp2-abi.mjs` | 6, 9, 21, 26, 30, 31, 33, 39, 42, 43, 45, 46, 110, 115, 148, 155, 203, 208, 215, 229, 265, 295, 303 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/browser2/lp2-mock-module.mjs` | 4, 18, 69 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/browser2/trace.mjs` | 18, 22, 36, 38, 40 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/browser2/vector-root.mjs` | 29, 51, 59 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/browser2/wire2.mjs` | 29, 39, 60, 154, 156, 158, 165, 167, 176, 178, 215, 216, 320, 321, 322, 328, 329, 338, 472, 473, 476, 578, 657, 658, 659, 660, 661, 662, 663, 664, 665, 666, 845, 848, 852, 854, 855, 858 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/demo2/app.mjs` | 249 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/examples/web-host/main.mjs` | 26 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/host/lp2.h` | 2, 33, 93 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/host/lp2_shim.c` | 4, 24, 68, 99, 148, 149, 150, 151, 196 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/host/renderer_host.c` | 28 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-web/tests/Wire.lean` | 21, 25, 31 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-web/tests/abi.test.mjs` | 26 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-web/tests/host-dom.test.mjs` | 146, 156 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-web/tests/runtime-oracle-compare.mjs` | 33, 37, 41, 43, 62, 86 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-web/tests/shim-smoke.mjs` | 42 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-web/tests/wire.test.mjs` | 13, 105, 162 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-web/tests2/host2-replay.test.mjs` | 125, 129 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-web/tests2/lp2-abi.test.mjs` | 21, 44 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-web/tests2/wire2-vectors.test.mjs` | 20, 134 | Test/reference candidate; no production-loss claim; E/F |
| `packages/lakeport-xml/src/LakeportXml/Monoid.lean` | 462 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |
| `packages/lakeport-xml/src/LakeportXml/Tape.lean` | 8, 9, 10, 646, 647, 736, 737, 740, 743 | Active-source candidate; unknown except inspected findings A–F; F then dependent group |

## Historical browser retirement — 2026-11-17T1740

Implementation handoff: `/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/final-web-retirement-20261117T1740/REPORT.md`.
38 ABI3/ABI4 historical executable browser/fixture/demo paths relocated with exact bytes and original-path/SHA256 manifest; accepted receipts, artifacts, CSS and live Lean tests retained. No compatibility alias. Workspace unified test now uses typed element properties, per-instance runtime ABI and canonical C codecs with required isolated DIST/manifest/evidence environment inputs; all 12 actual checkpoint Wasm/Chromium cases pass. Nine shipped runtime modules match current source. Accepted Workspace receipt unchanged. Historical assertions retained in a 662-line index; individual equivalence beyond the explicit report remap is not claimed. Current broader JS run selected older fixtures: 85 pass, seven fail (six stale/default real-dist gates, one retired-tag rejection gate); final parent artifact rerun remains required. Historical Stage3b replay paths remain historical and require reconstructed sources from manifest. No full redesign/native/final checked-request build completion claim.

## Transport budget tranche — 2026-11-17T1745

Owned implementation/evidence:
`/home/ubuntu/.cache/lakeport/tasks/unfrozen-transport-budgets-20261117T1745/REPORT.md`.
Live scoped JSON/open ceilings now derive from canonical 1MiB effect admission;
EventSource opens execute the actual encoder before effect emission. Linux,
Android Java, Windows and web removed the frozen 60000/24576 limits and advertise
262144-byte reads, bounded by both wire expansion and four-handle owner queue
policy. Complete binary/NUL/Unicode POST/response tests cross 64000 and 65536 on
all four implementations. Web: 25/25; Linux real HTTP and ASan+UBSan corpus pass;
Android classes pass on JVM (not ART/device); fresh WinHTTP build/corpus passes.
The old 60000 theorem remains an independent restricted-domain reference law;
existing quantified cursor/closed/revoked/lifetime statements are retained and
kernel checked, with a new actual canonical-encoding witness theorem. Axiom
reports contain no sorryAx. Canonical Lean request/response boundary and expansion
refusal tests execute successfully. Obsolete retired-lpst bridge test was removed
with original bytes/hash preserved in the task and replaced by canonical Lean
codec tests. No accepted receipt overwritten; no root imports or commits.

Apple old caps remain deferred and untouched. Full host ABI/app queues, ART,
compiled-Lean Wasm integration, exhaustive allocation/policy boundary checks,
EventSource real-network relay rerun and fresh whole-framework proof closure
remain unknown/incomplete. Unscoped v1 frontend descriptors have no application
caller in the recorded Lean search, but native methods still serve scoped
ownership and probes; their coordinated API retirement is not claimed complete.
See report for exact trusted scopes, policy inventory, commands/source hashes and
preserved failed intermediate attempts. This tranche does not close report214.

### EventSource batch interface root fix — 2026-11-17

Removed both one-byte negotiated-read workarounds. The single parser now returns
completed ordered prefix events together with optional terminal failure, exact
accepted parser state and inspected-byte decoder state (including unaccepted
scalars from the final byte). Actual client notices deliver that prefix before
the fatal error and retire owner/cursor/pending state. Read producer and acceptance
both use the negotiated owner read/buffer minimum (262144 in executed relays).
No second live parser or old parser compatibility path was added.

Fresh emitted-C Lean client and dependencies on selected173 pass codec fixtures,
85,507 independent UTF8 vectors, cut comparisons including failing large batches,
and 1000-event batching. All six real-network relay modes pass through both
production web-fetch and stable freshly built Linux C/curl adapter: live delivery,
EOF/reconnect/Last-Event-ID carry/reset, socket loss, MIME/204 stops, escaped-ID
wire refusal, 1000 messages and prefix-before-LINE_LIMIT terminal disposal. Both
1000-message relays use exactly two host reads, requesting 262144 each. Six named
existing kernel laws retain their statements and standard-only axiom closures.

Exact source/artifact hashes, statements/axioms, commands, preserved intermediate
fixture failures and limitations:
`/home/ubuntu/.cache/lakeport/tasks/eventsource-batch-unfreeze-20261117T1806/REPORT.md`.
This is direct C-compiled Lean / network integration, not a fresh full application,
Wasm-network, Android-device, Apple or whole-framework closure receipt. Parent
application integration and overall unfreeze remain separate scopes.
