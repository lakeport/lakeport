# Package ecosystem catalogue and extension groundwork

## Current direction — app-driven capabilities

Russell's subsequent correction on 2026-11-15 applies to the new package effort,
not to the existing media/device or HTTP/sockets parity scopes. For new packages,
implement common system capabilities that our real apps use
and test them there. The catalogue is reference material, not a package-production
backlog. Package count is not a success metric.

Immediate priorities are **IAP, camera, filesystem, push notifications,
animations and secure storage**, supported by reliable app networking. Prefer
existing Harbor Chat and workspace-board flows over isolated capability demos.
Build general extension infrastructure only when these consumers require it.

| Capability | Required app-level evidence | Owner |
| --- | --- | --- |
| Camera | Capture media, preview/attach it; denied permission and cancellation | Media/device |
| Filesystem | Persist and reopen real app drafts/attachments; deletion and IO errors | Media/device, coordinating transport |
| Push notifications | Receive a real platform push and open the relevant app item on tap; foreground/background/cold start and permission handling | Media/device |
| Animations | Actual navigation/list/composer interactions; interruption, disposal and reduced-motion behavior | Media/device |
| Secure storage | Actual app credential storage/retrieval/deletion with platform secure storage; restart and failure cases, no secret logging | Foundations |
| IAP | App-consumed sandbox purchase/cancel/restore and entitlement behavior; reconciliation and unavailable/error cases | Foundations |
| HTTP/sockets | Real app requests, messaging, attachment upload/download, cancellation and reconnect | Transport |

Compilation and mock tests remain useful but do not satisfy these acceptance
criteria alone. Record the app, target/runtime, exercised flow and evidence.
Missing hardware, store configuration or push credentials leaves the relevant
gate explicitly unverified. Do not substitute synthetic success or make live
purchases. Coordinate shared app files before editing. No production monetization
policy is implied by an IAP verification flow.

The media/device and HTTP/sockets workstreams retain their original full parity
scopes, including their broader APIs and transports. The parent's earlier
instruction narrowing those two efforts was mistaken and has been withdrawn.
The app flows above provide integration evidence and require coordination with
those owners; they do not replace or limit the parity work. In the new package
effort, broad package rollout and speculative scaffolding are deferred until a
concrete app requirement justifies them. The original research below remains
reference material.

2026-11-15. Russell requested separate Sol 6.1 High media/device and transport
implementation threads, a catalogue of popular React Native and Capacitor
packages, and implementation of the framework groundwork those packages need.
The catalogue is a prioritization input, not a claim that these packages already
run on Lakeport or that their JavaScript wrappers can be installed unchanged.

## Evidence and selection

The [machine-readable catalogue](../../evidence/package-catalog-20261115/catalog.json)
contains 350 candidates with versions, links and source-reported weekly download
counts. [Complete rankings](../../evidence/package-catalog-20261115/rankings.md)
and original responses are retained beside it. The repeatable collector is
[`tools/catalog-package-ecosystems.py`](../../tools/catalog-package-ecosystems.py).
Responses were fetched on 2026-11-15; normalization time is recorded separately.

React Native selection is the first 100 native-code entries in the
[React Native Directory API](https://github.com/react-native-community/directory/blob/main/API.md),
ordered by its downloads field. Capacitor selection is the first 250 results from
the [npm registry keyword search](https://registry.npmjs.org/-/v1/search?text=keywords:capacitor&size=250).
The latter is a relevance-selected sample of 5,650 matching entries, not the
globally most downloaded 250. The directory reported 1,448 native-code entries.
Rankings within each captured set use reported weekly downloads. Source windows
may differ; counts include CI and transitive installations, not unique apps or
users. Missing candidates are not evidence of low popularity. General JS-only
libraries and framework tooling should not drive native adapter priorities.

This first catalogue includes Expo because it is a major part of the RN native
package ecosystem. Native-code filtering can omit useful pure-JS packages; UI,
routing and state libraries require a separate Lakeport semantic comparison.
The [Capacitor official plugin index](https://capacitorjs.com/docs/apis) supplies
a complementary capability checklist beyond the sampled popularity ranking.

## Initial priorities by capability

These are proposed Lakeport package families, not published package names.
Examples name upstream candidates; groupings and priorities are engineering
judgment. Equivalent functionality is the goal, not copying upstream internals.
SDK-specific licenses and redistribution requirements need checking before reuse.

| Priority / family | Representative RN / Expo candidates | Representative Capacitor candidates | Lakeport work and ownership |
| --- | --- | --- | --- |
| P0 app and device | expo-constants, expo-application, expo-device, react-native-device-info | @capacitor/app, @capacitor/device | Device thread: lifecycle, device facts, versioned capability queries |
| P0 UI integration | react-native-safe-area-context, react-native-screens, react-native-gesture-handler, react-native-reanimated, react-native-keyboard-controller | @capacitor/keyboard, @capacitor/status-bar, @capacitor/splash-screen | Device thread coordinates core UI: focus, safe areas, keyboard, gestures, animation and native-view ownership; not merely module wrappers |
| P0 files and preferences | expo-file-system, @react-native-async-storage/async-storage, react-native-mmkv | @capacitor/filesystem, @capacitor/preferences | Foundations: binary/resource handles and transactions; later storage packages; transport owns transfer |
| P0 secure storage and auth | expo-secure-store, expo-local-authentication, expo-apple-authentication, @react-native-google-signin/google-signin | @aparajita/capacitor-secure-storage, @aparajita/capacitor-biometric-auth, @capgo/capacitor-social-login | Foundations: credential-safe contracts and callback/lifecycle routing; later auth adapters |
| P0 camera and picking | expo-image-picker, expo-camera, react-native-vision-camera, expo-document-picker | @capacitor/camera, @capawesome/capacitor-file-picker | Device thread: permission, activity result, media handles, native preview views |
| P0 notifications | expo-notifications, @react-native-firebase/messaging | @capacitor/push-notifications, @capacitor/local-notifications, @capacitor-firebase/messaging | Device thread: permission/token lifecycle, cold-start events, action routing; foundations supplies SDK/entitlement packaging |
| P0 networking and files | react-native-blob-util, @react-native-community/netinfo, expo-network | @capacitor/network, @capacitor/file-transfer | Transport thread: HTTP/binary/streaming/WS/background transfer; device thread owns reachability events |
| P0 links, browser and sharing | expo-linking, expo-web-browser, react-native-webview, expo-sharing, react-native-share | @capacitor/browser, @capacitor/app-launcher, @capacitor/share | Device thread: URL intents, browser/native view, share sheets and lifecycle |
| P1 media playback/capture | expo-audio, expo-video, expo-media-library, react-native-view-shot | @capacitor-community/media | Device thread: real codec paths, recording/playback sessions and background audio |
| P1 images and drawing | react-native-svg, expo-image, expo-image-manipulator, lottie-react-native | Native custom-view extension surface | Device/core UI: image pipeline and actual drawing/animation behavior; no JSON-only pixel/frame transport |
| P1 location and sensors | expo-location, expo-sensors, expo-task-manager | @capacitor/geolocation, @capacitor/motion | Device thread: foreground/background permissions, subscriptions and cancellation |
| P1 haptics and clipboard | expo-haptics, expo-clipboard, @react-native-clipboard/clipboard | @capacitor/haptics, @capacitor/clipboard | Device thread: availability, thread affinity and supported content types |
| P1 orientation and display | expo-screen-orientation, expo-keep-awake, expo-screen-capture | @capacitor/screen-orientation, @capacitor-community/keep-awake | Device thread: reversible owner-scoped state and OS-specific restrictions |
| P1 local database | expo-sqlite, react-native-mmkv | @capacitor-community/sqlite | Foundations: native libraries, worker execution, binary data and typed transaction errors; later database package |
| P1 maps | react-native-maps | @capacitor/google-maps | Foundations: SDK dependency/assets/configuration; later native map view package |
| P1 purchases | react-native-purchases | @revenuecat/purchases-capacitor, @capgo/native-purchases | Foundations: SDK integration and lifecycle; later billing package with reconciliation/unknown-outcome semantics |
| P1 observability | @sentry/react-native, @react-native-firebase/analytics | @sentry/capacitor, @capacitor-firebase/analytics | Foundations: early startup, release metadata, native symbol/resource packaging; later adapters |
| P1 BLE | Further RN candidates require a wider catalogue query | @capacitor-community/bluetooth-le | Device thread: binary handles, permission and connection lifecycle; transport thread does not own GATT |
| P1 barcode and local AI | Camera integration; existing Lakeport on-device-ai consumer | @capacitor/barcode-scanner, @capacitor-mlkit/barcode-scanning | Foundations: Maven/AAR/Apple SDK support; device thread owns scanning; AI remains truthful about hardware/model availability |
| P2 contacts and calendar | expo-contacts, expo-calendar | @capacitor-community/contacts; official contacts/calendar API checklist | Device thread: permission scopes and CRUD behavior |
| P2 speech | expo-speech, expo-speech-recognition | @capacitor-community/text-to-speech, @capacitor-community/speech-recognition | Device thread: voice availability, partial results, audio session conflicts |
| P2 reviews and application updates | expo-store-review, expo-updates | @capacitor-community/in-app-review, @capgo/capacitor-updater | Reviews are device APIs; code updates need separate signed-artifact/contract compatibility design, not a silent JS fallback |
| P2 widgets, extensions and settings | expo-widgets, @bacons/apple-targets, expo-intent-launcher | capacitor-native-settings, @capawesome/capacitor-badge | Foundations: additional native targets and configuration; device thread owns settings/badges |

P0 means prerequisite or widely reused functionality, not that every P0 package
must precede all P1 work. Framework-internal packages such as expo-modules-jsi,
react-native-worklets and react-native-nitro-modules inform extension design;
they are not libraries to transplant into the Lean runtime. Likewise React
Navigation and Expo Router motivate native navigation behavior, not hosting a
React tree inside Lakeport by default.

## Groundwork to implement

The current source-autolinking manifest is documented in [150](150-native-plugins-and-transport-coverage.md).
The following are concrete missing requirements derived from the package
families. Their implementation belongs to the package-foundations workstream;
this document does not mark them delivered.

1. **Native dependency graph and reproducible packaging.** Android Java/Kotlin,
   pinned Maven/JAR/AAR dependencies, transitive conflict detection, resources,
   manifest components, JNI libraries and shrinker rules. Apple Swift/ObjC/C/C++,
   pinned Swift packages and binary frameworks, resources, deployment targets,
   signing/entitlements, privacy declarations and extra targets. Desktop native
   dependencies and runtime assets. Preserve existing lightweight source-only
   builds; reject unsupported required inputs instead of dropping them. Record
   resolved versions, origins, checksums and toolchains in receipts.
2. **Declarative app configuration merging.** Permission descriptions, Android
   activities/services/providers, URL schemes, background modes and associated
   domains need deterministic merging with conflict diagnostics and application
   ownership. Native build hooks are trusted code; avoid arbitrary scripts when
   a typed declaration suffices. SDK keys are app inputs, not package literals.
3. **A stable plugin contract.** Versioned method/event/view descriptors, host
   capability negotiation and required-feature checks, generated cross-language
   codecs, structured errors and explicit unsupported versions. New plugins
   must not require expanding the central effect algebra for every operation.
   Reject incompatible packages at build/admission, not after enabling controls.
4. **Host context and lifecycle.** Main-thread dispatch, owner-scoped resources,
   cancellation and destruction, activity results, permission requests,
   foreground/background/launch callbacks, URL and notification routing. Model
   concurrent requests, repeated delivery and process restoration explicitly.
   Device thread owns adapters; agree a narrow general context API before edits.
5. **Binary and long-lived resources.** Owned opaque handles, buffers/files,
   streaming with bounds/backpressure and native view/surface interop are needed
   for camera, media, database, BLE and AI. Do not move frames/audio or large files
   through repeated JSON/base64 messages. Define release/thread/epoch rules and
   verify actual hosts; the frozen LP2 ABI can carry versioned payloads.
6. **Package author tooling and conformance.** Scaffolding, a documented native
   extension API, code generation where justified, negative manifest/dependency
   tests, real host registration plus success/error/lifecycle fixtures, and a
   per-platform support ledger. Use real SDK consumers, not only echo plugins,
   to validate that dependency/resource/configuration support works.

Sources for these extension patterns include the
[Capacitor iOS guide](https://capacitorjs.com/docs/plugins/ios),
[Android guide](https://capacitorjs.com/docs/plugins/android) and
[Expo module API](https://docs.expo.dev/modules/module-api/).
Lakeport's architecture remains authoritative: native glue is trusted,
logical proofs do not establish native runtime conformance, and cancellation
does not undo a remote write. Package installation is not a sandbox guarantee.

## Parallel ownership and acceptance

- Media/device: [151](151-media-device-parity.md); native adapters and media views.
- HTTP/sockets: [152](152-http-sockets-parity.md); modular versioned transport
  plugin, binary HTTP/streams/WS/background transfer and advanced transports.
- Package foundations: general manifest/build integration, native dependency
  packaging, shared extension contract/context and author tooling. Coordinate
  narrow host edits with the above owners before changing shared files.
- This catalogue: preserve the dated evidence; refresh into a new snapshot rather
  than silently changing the original popularity counts.

The first package-foundation acceptance consumer should exercise an actual
external SDK with dependencies and resources, plus negative version/hash/
configuration conflicts. Android on-device AI is an existing motivating case;
the native backend must not report success until the real SDK runs. This does
not authorize publishing packages or claim a completed package ecosystem.
