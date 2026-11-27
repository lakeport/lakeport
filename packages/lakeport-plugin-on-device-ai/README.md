# On-device AI plugin

This package exposes typed Lean RPC/stream descriptors and a native badge. It never substitutes sentence ranking, punctuation changes, fabricated tokens, JavaScript heuristics, or remote inference for a platform model.

| Platform | Current behavior |
| --- | --- |
| Apple | Real `FoundationModels` calls on macOS/iOS 26+. Checks `SystemLanguageModel.default.availability` before inference. Uses `LanguageModelSession.respond` for summarize/rewrite and `streamResponse` for prompts. |
| Android | Fail-closed ML Kit GenAI / Google AICore adapter (`MlKitGenAiAdapter` + `OnDeviceAiPlugin`) plus native badge. Probes Android 14+ (`SDK_INT >= 34`), enabled `com.google.android.aicore`, linked `com.google.mlkit.genai.*` classes, and `FeatureStatus == AVAILABLE` before advertising `android-aicore`. Pre-Android-14 devices reject `UNSUPPORTED_PLATFORM` (0); absent/unready/downloadable runtimes report `available = false` and reject `UNAVAILABLE` (4). |
| Web | Uses the browser's `LanguageModel` only when `availability()` returns `available`. Creates a session to inspect actual prompt/streaming support; releases it afterward. Missing, downloadable and downloading models report unavailable. |
| Linux/Windows | No native adapter registered: host returns `UNSUPPORTED_PLATFORM` (0). |

Apple SDK imports are conditional and calls are OS availability guarded. On Android, `MlKitGenAiAdapter` compiles against the standard Android SDK (`android.jar`, API 24+ DEX) with zero unverified Maven downloads and reflectively binds `com.google.mlkit.genai.*` only when linked by the host application. Older SDKs/OS versions, unsupported hardware, disabled Apple Intelligence or Google AICore, and unready (`DOWNLOADABLE` / `DOWNLOADING`) models never trigger silent background model downloads and never execute an alternate algorithm. Framework files and `com.google.android.aicore` package presence alone are never treated as model-readiness evidence. The badge is presentation supplied by the application; its default status is `unverified`, and it does not independently probe availability.

Wire identifiers, tuple layout, Lean descriptors, and existing backend enum cases are preserved. The legacy `apple-nl` backend case remains decodable for compatibility but this adapter does not produce it. Summarize accepts sentence limits 1–8; rewrite accepts the four existing tones (`concise`, `friendly`, `professional`, `proofread`). Sentence count is a model instruction, not a proved output property. Cumulative streaming snapshots are converted to delta chunks; a changed already-emitted prefix fails explicitly (`RUNTIME_ERROR`) rather than duplicating text. Cancellation stops subsequent emissions cooperatively and closes active native client handles.

## Android hardware & Maven artifact boundary

`MlKitGenAiAdapter` and `OnDeviceAiPlugin` are compile-, JVM-, and API-24-DEX-verified locally without fetching external Google Maven artifacts. An Android application targeting real Gemini Nano inference must explicitly supply pinned, checksum-verified `com.google.mlkit:genai-*` AARs in its native dependency lockfile, handle any user-initiated model download flow outside silent plugin probes, and run on supported Android 14+ AICore hardware. Physical Android 14+ AICore hardware inference execution remains **unrun**. See [Google's ML Kit API guide](https://developers.google.com/ml-kit/genai/summarization/android) and [direct model access guide](https://developers.google.com/ml-kit/genai/prompt/android/get-started).

## Verification

- macOS x86_64 deployment target 14 (Xcode 26.6 / Swift 6.3.3 on linked `macos-vm`): compile and executable capability/rejection tests passed. The VM reported `deviceNotEligible`; inference success and generated streaming deltas remain unverified on eligible Apple hardware.
- iOS arm64 simulator deployment target 17: typecheck passed. Simulator execution/inference was not tested.
- Android SDK 35/36 + Build-Tools 35.0.0: `javac --release 11 -Xlint:all -Werror` with real Lakeport plugin interfaces/registry, `d8 --release --min-api 24` DEX compilation, `dexdump` API-24 check, and JVM unit tests (`AndroidAvailabilityTest`) passed — covering both fail-closed absent/pre-34/downloadable rejection and injected mock GenAI `summarize`/`rewrite`/`streamPrompt`/cancellation framing. Physical Android 14+ AICore device inference remains **unrun**.
- Lean CLI `check` on the plugin: wire round-trip proofs checked.
- Browser behavior and CLI effect host tests: 16 tests passed using controlled API doubles; real-browser model inference remains unverified.

Run browser regression coverage from the repository root:

```sh
node --test packages/lakeport-plugin-on-device-ai/tests/web-capabilities.test.mjs
```

`tests/AvailabilityTests.swift` compiles alongside the Apple adapter and `LakeportPluginRegistry.swift`; `tests/AndroidAvailabilityTest.java` compiles alongside `MlKitGenAiAdapter.java`, `OnDeviceAiPlugin.java`, and runtime plugin sources with `android.jar` on the classpath. Build outputs belong under a disk-backed task directory, with `TMPDIR` there too.

Platform references: [Apple model readiness and generation](https://developer.apple.com/documentation/foundationmodels/generating-content-and-performing-tasks-with-foundation-models), [Apple sessions](https://developer.apple.com/documentation/foundationmodels/languagemodelsession), [Chrome Prompt API](https://developer.chrome.com/docs/ai/prompt-api). Lean wire-codec proofs establish round trips; they do not prove platform inference, model quality, or native runtime conformance. Native adapters, OS/model services, compiler/runtime, and browser implementations remain trusted boundaries.
