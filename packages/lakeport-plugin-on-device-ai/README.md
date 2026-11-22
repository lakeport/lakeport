# On-device AI plugin

This package exposes typed Lean RPC/stream descriptors and a native badge. It never substitutes sentence ranking, punctuation changes, fabricated tokens, JavaScript heuristics, or remote inference for a platform model.

| Platform | Current behavior |
| --- | --- |
| Apple | Real `FoundationModels` calls on macOS/iOS 26+. Checks `SystemLanguageModel.default.availability` before inference. Uses `LanguageModelSession.respond` for summarize/rewrite and `streamResponse` for prompts. |
| Android | Native badge only. Availability is false, backend `unavailable`, streaming false. All AI operations reject `UNAVAILABLE` (4). |
| Web | Uses the browser's `LanguageModel` only when `availability()` returns `available`. Creates a session to inspect actual prompt/streaming support; releases it afterward. Missing, downloadable and downloading models report unavailable. |
| Linux/Windows | No native adapter registered: host returns `UNSUPPORTED_PLATFORM` (0). |

Apple SDK imports are conditional and calls are OS availability guarded. Older SDKs/OS versions, unsupported hardware, Apple Intelligence disabled, and unready models do not execute an alternate algorithm. Framework files and AICore packages are never treated as model-readiness evidence. The badge is presentation supplied by the application; its default status is `unverified`, and it does not independently probe availability.

Wire identifiers, tuple layout, Lean descriptors, and existing backend enum cases are preserved. The legacy `apple-nl` backend case remains decodable for compatibility but this adapter does not produce it. Summarize accepts sentence limits 1–8; rewrite accepts the four existing tones. Sentence count is a model instruction, not a proved output property. Apple streaming snapshots are converted to delta chunks; a changed already-emitted prefix fails explicitly rather than duplicating text. Cancellation stops subsequent emissions cooperatively.

## Android integration still required

No ML Kit GenAI artifact, transitive dependency resolver, or device-ready model adapter is included here. Installing `com.google.android.aicore` would not fix that. A future adapter must link the appropriate ML Kit GenAI libraries, check feature status for the requested configuration, handle downloads with an explicit user flow, execute the actual inference API, release its client, and verify both supported-device success and unsupported-device rejection before advertising `android-aicore`. See [Google's ML Kit API guide](https://developers.google.com/ml-kit/genai/summarization/android) and [direct model access guide](https://developers.google.com/ml-kit/genai/prompt/android/get-started).

## Verification

The current implementation was checked with Xcode 26.6 / Swift 6.3.3 on linked `macos-vm`, using the real Lakeport plugin registry source:

- macOS x86_64 deployment target 14: compile and executable capability/rejection tests passed. The VM reported `deviceNotEligible`; inference success and generated streaming deltas remain unverified on eligible Apple hardware.
- iOS arm64 simulator deployment target 17: typecheck passed. Simulator execution/inference was not tested.
- Android SDK 36: `javac` with real Lakeport plugin interfaces/registry passed; JVM rejection tests passed. This proves settlement without generating fake text, not device AI execution.
- Lean CLI `check` on the plugin for target `macos`: passed (20 modules), including existing wire round-trip proofs. Log: `/home/ubuntu/.cache/lakeport/tasks/ai-truth/lean-check.log`.
- Browser behavior and CLI effect host tests: 16 tests passed. These use controlled API doubles; real-browser model inference remains unverified.

Run browser regression coverage from the repository root:

```sh
node --test packages/lakeport-plugin-on-device-ai/tests/web-capabilities.test.mjs packages/lakeport-cli/tests/transports_media_plugins.test.mjs
```

`tests/AvailabilityTests.swift` compiles alongside the Apple adapter and `LakeportPluginRegistry.swift`; `tests/AndroidAvailabilityTest.java` compiles alongside the Java adapter and runtime plugin sources with `android.jar` on the classpath. Build outputs belong under a disk-backed task directory, with `TMPDIR` there too.

Platform references: [Apple model readiness and generation](https://developer.apple.com/documentation/foundationmodels/generating-content-and-performing-tasks-with-foundation-models), [Apple sessions](https://developer.apple.com/documentation/foundationmodels/languagemodelsession), [Chrome Prompt API](https://developer.chrome.com/docs/ai/prompt-api). Lean wire-codec proofs establish round trips; they do not prove platform inference, model quality, or native runtime conformance. Native adapters, OS/model services, compiler/runtime, and browser implementations remain trusted boundaries.
