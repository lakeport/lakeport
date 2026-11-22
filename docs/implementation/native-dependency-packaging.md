# First-Class Native Dependency Packaging & Declarative Manifest Merging

This document describes Lakeport's v2 native dependency pipeline (`lakeport.native-deps/2`), lockfile format (`lakeport.native-lock/1`), deterministic manifest/plist/entitlements/privacy mergers, and target packager integration across Android, iOS, macOS, Linux, and Windows.

## 1. Architecture Overview

The pipeline is implemented in pure Lean 4 under `packages/lakeport-cli/src/LakeportCli/NativeDeps/` and integrated through `NativeInputs.lean` into `ApkPackager.lean`, `IosPackager.lean`, and `DesktopPackager.lean` while preserving 100% backwards compatibility with `lakeport.native-inputs/1`.

| Module | Responsibility |
| --- | --- |
| `NativeDeps/Schema.lean` | Strict parser & validator for `lakeport.native-deps/2` and app `lakeport.json` native declarations (Android, Apple, Linux, Windows), plus declarative `AndroidManifest` fragment synthesizer. |
| `NativeDeps/Lockfile.lean` | Canonical `lakeport.native.lock` (`lakeport.native-lock/1`) serializer/deserializer, deterministic graph SHA-256 digest, and integrity verification helpers. |
| `NativeDeps/XmlMerge.lean` | Pure-Lean XML parser, canonical serializer, placeholder substitution (`${applicationId}` + custom), component name qualification, and deterministic `AndroidManifest.xml` merger with conflict diagnostics and `tools:node="remove"/"replace"`. |
| `NativeDeps/AppleMerge.lean` | Pure-Lean Apple XML plist parser/renderer, deterministic `Info.plist` merger, `.entitlements` merger (typed shortcuts + arbitrary keys), and Apple `PrivacyInfo.xcprivacy` aggregator. |
| `NativeDeps/MavenResolver.lean` | Maven POM XML parser (properties, `<parent>`, `<dependencyManagement>`, exclusions, scope filtering), transitive BFS resolver with highest-version mediation, disk cache under `~/.cache/lakeport/native-deps/maven/`, SHA-256 lockfile pinning, and deterministic `.aar` unpacker (`classes.jar`, `libs/*.jar`, `res/`, `assets/`, ABI-filtered `jni/<abi>/*.so`, `AndroidManifest.xml`, `proguard.txt`). |
| `NativeDeps/AppleResolver.lean` | `.xcframework` `Info.plist` parser, target/arch slice selector (`ios-arm64_x86_64-simulator`, `macos-arm64_x86_64`, etc.), SHA-256 verification (local dir, local `.zip`, or remote URL), dynamic `.framework` embedding metadata, SwiftPM `Package.swift` generator (`LakeportSwiftPMDeps`), `Package.resolved` git revision pin parser, and CocoaPods-style `.bundle` stager. |
| `NativeDeps/DesktopResolver.lean` | Linux/Windows `pkg-config` (`--modversion`, `--cflags`, `--libs`, `minVersion` check), system library flag resolver, and SHA-256-verified bundled shared library (`.so`/`.dll`) stager (`$ORIGIN/lib` RUNPATH on Linux, sidecar `.dll` on Windows). |
| `NativeInputs.lean` | Unified v1+v2 staging entry points (`stageAndroidProject`, `stageAppleProject`, `stageDesktopProject`), automatic `projectRoot` inference, lockfile load/verify/save, and structured receipt generation. |

## 2. Declarative Schema (`lakeport.native-deps/2` & `lakeport.json`)

Plugins declare native dependencies via `nativeInputs` pointing to a JSON manifest with `"schema": "lakeport.native-deps/2"` (or omit `nativeInputs` and provide `<pluginRoot>/lakeport.json`). Apps provide app-level overrides and dependencies in `<projectRoot>/lakeport.json` (either top-level `android`/`ios`/`macos`/`apple`/`linux`/`windows` sections or nested under `"native"`).

### Android Section

```json
{
  "schema": "lakeport.native-deps/2",
  "android": {
    "minSdk": 24,
    "compileSdk": 35,
    "targetSdk": 35,
    "abiFilters": ["arm64-v8a", "x86_64"],
    "repositories": [
      { "name": "google", "url": "https://dl.google.com/dl/android/maven2" },
      { "name": "mavenCentral", "url": "https://repo1.maven.org/maven2" }
    ],
    "maven": [
      {
        "coordinate": "androidx.browser:browser:1.8.0",
        "exclusions": ["com.example:unwanted-transitive"]
      }
    ],
    "artifacts": [
      {
        "coordinate": "com.vendor:local-sdk:1.0.0",
        "kind": "aar",
        "path": "native/android/local-sdk.aar",
        "sha256": "<64-hex>"
      }
    ],
    "proguardRules": ["native/proguard-consumer.pro"],
    "resources": ["native/android/res"],
    "assets": [{ "path": "native/model.bin", "destination": "models/model.bin", "sha256": "<64-hex>" }],
    "manifest": {
      "permissions": ["android.permission.CAMERA"],
      "usesFeatures": [{ "name": "android.hardware.camera", "required": false }],
      "metaData": [{ "name": "com.example.API_KEY", "value": "${demoKey}" }],
      "placeholders": { "demoKey": "prod-token" },
      "activities": [
        {
          "name": "dev.lakeport.runtime.ui.LakeportActivity",
          "exported": true,
          "intentFilters": [
            {
              "actions": ["android.intent.action.VIEW"],
              "categories": ["android.intent.category.DEFAULT", "android.intent.category.BROWSABLE"],
              "data": [{ "scheme": "lakeportdemo", "host": "open" }]
            }
          ]
        }
      ]
    }
  }
}
```

### Apple Section (`apple`, `ios`, `macos`)

Common Apple dependencies can be placed in `"apple"` and platform-specific overrides in `"ios"` or `"macos"`:

```json
{
  "schema": "lakeport.native-deps/2",
  "apple": {
    "frameworks": ["Security"],
    "weakFrameworks": ["StoreKit"],
    "libraries": ["z"],
    "swiftPackages": [
      { "name": "DemoSpmKit", "path": "native/apple/DemoSpmKit", "products": ["DemoSpmKit"] },
      { "name": "RemoteKit", "url": "https://github.com/example/RemoteKit.git", "version": "2.1.0", "products": ["RemoteKit"] }
    ],
    "xcframeworks": [
      {
        "name": "LakeportDemoKit",
        "path": "native/apple/LakeportDemoKit.xcframework",
        "sha256": "<64-hex-dir-or-zip-digest>"
      }
    ],
    "resourceBundles": [{ "path": "native/apple/DemoAssets.bundle" }],
    "infoPlist": {
      "NSCameraUsageDescription": "Capture demo media",
      "CFBundleURLTypes": [
        { "CFBundleURLName": "dev.lakeport.demo", "CFBundleURLSchemes": ["lakeportdemo"] }
      ]
    },
    "entitlements": {
      "associatedDomains": ["applinks:demo.lakeport.dev"]
    },
    "privacyManifest": {
      "tracking": false,
      "accessedApiTypes": [
        { "type": "NSPrivacyAccessedAPICategoryUserDefaults", "reasons": ["CA92.1"] }
      ]
    }
  }
}
```

### Desktop Section (`linux` / `windows`)

```json
{
  "schema": "lakeport.native-deps/2",
  "linux": {
    "pkgConfig": [{ "name": "zlib", "minVersion": "1.2.0" }],
    "systemLibs": ["m"],
    "bundledLibs": [
      { "path": "native/linux/libdemo_native.so", "sha256": "<64-hex>" }
    ]
  }
}
```

## 3. Deterministic Resolution, Lockfile (`lakeport.native.lock`) & Cache

- **Cache directory:** Defaults to `$XDG_CACHE_HOME/lakeport/native-deps` (`~/.cache/lakeport/native-deps`), never `/dev/shm`. Overridable via `LAKEPORT_NATIVE_DEPS_CACHE` or manifest `"cacheDir"`.
- **Lockfile:** Written canonically to `<projectRoot>/lakeport.native.lock` (`"schema": "lakeport.native-lock/1"`) with byte-order-sorted arrays for `android`, `apple.xcframeworks`, `apple.swiftPackages`, and `desktop.bundledLibs`.
- **Integrity enforcement:**
  - Every resolved Maven artifact (`.aar`/`.jar` + `.pom`), `.xcframework`, and bundled `.so`/`.dll` is verified against its pinned SHA-256 digest. Any tampered file in the cache or plugin directory fails closed immediately.
  - When serving Maven artifacts from disk cache, upstream `repository` and `url` fields from an existing lockfile are preserved so offline rebuilds produce byte-identical lockfile digests.
  - Offline builds (`allowNetworkResolve := false`, default unless `LAKEPORT_NATIVE_DEPS_RESOLVE=1` or first lockfile creation) resolve strictly from local cache + lockfile with zero network access.

### 3.1 Pragmatic Ecosystem Delegation (`resolver: "gradle"` / `"swiftpm"` vs `"builtin"`)

Real-world Android and Apple ecosystems evolve continuously: modern AndroidX/Kotlin libraries publish Gradle Module Metadata (`.module` variants, Kotlin Multiplatform targets, BOM platforms, capability conflicts) that go well beyond static Maven POM XML, while SwiftPM packages carry complex package graphs, conditional target traits, and binary target checksums. Reimplementing full Gradle, Maven, and CocoaPods/SwiftPM solvers from scratch inside the CLI would create an unbounded maintenance burden and subtle divergence from upstream SDKs.

Lakeport therefore supports two explicit resolver modes per platform in `lakeport.json`:

- **Android (`android.resolver`):**
  - `"builtin"` *(default)*: Pure-Lean POM XML parser & transitive BFS resolver in `MavenResolver.lean`. Zero external JVM/Gradle prerequisite; works cleanly for standard POM-based Maven/AAR graphs and offline `file://` caches.
  - `"gradle"`: Deterministically synthesizes `settings.gradle.kts` and `build.gradle.kts` (with declared `repositories`, `maven` coordinates, `exclusions`, and `isTransitive` flags) and invokes `gradle --no-daemon --quiet lakeportResolveDeps` (passing `--offline` when offline). Gradle handles `.module` metadata, BOMs, and variant selection natively; Lakeport then copies every resolved `.aar`/`.jar` into the disk cache, verifies/pins exact SHA-256 checksums in `lakeport.native.lock`, and unpacks AARs through the same deterministic `aapt2`/`d8`/manifest-merge pipeline.
- **Apple (`apple.resolver` / `ios.resolver` / `macos.resolver`):**
  - `"builtin"` *(default)*: Generates `Package.swift` and stages local SwiftPM packages/xcframeworks without invoking `swift` on non-Apple hosts.
  - `"swiftpm"`: After generating deterministic `Package.swift`, invokes `swift package resolve` (passing `--skip-update` for offline pinned builds), parses `Package.resolved` (v2/v3), pins exact 40-char git revisions + `Package.resolved` SHA-256 (and deterministic directory SHA-256 for local SwiftPM packages) into `lakeport.native.lock`, and fails closed if resolved revisions drift from the lockfile.

In both delegated modes, `lakeport.native.lock` remains the single cryptographic source of truth: upstream tools resolve the graph, while Lakeport enforces exact SHA-256 / revision pinning before packaging.

## 4. Deterministic Manifest, Plist, Entitlements & Resource Merging

### Android (`XmlMerge.lean` + `ApkPackager.lean`)
- Sources are canonicalized before merging: library/plugin sources sorted by label first, followed by app sources sorted by label, guaranteeing input-order independence.
- Supports `<uses-permission>` / `<uses-permission-sdk-23>` (`maxSdkVersion` dominance), `<uses-feature>` (`required="true"` dominance), `<queries>` deduplication, `<application>` attribute merging (app wins over library defaults; plugin-vs-plugin conflicts fail closed with source attribution), `<meta-data>` conflict detection, component merging (`activity`, `service`, `receiver`, `provider`) with relative `.Name` qualification and `<intent-filter>` union, `${applicationId}` / custom placeholder expansion, `minSdk` floor checking, and `tools:node="remove"` / `tools:node="replace"`.
- AAR `res/` overlays are compiled via `aapt2 compile --dir` and linked in deterministic overlay order with `--auto-add-overlay -R` and `--extra-packages` for each AAR `resourcePackage`.
- Multi-DEX (`classes.dex`, `classes2.dex`, ...) emitted by `d8` are all packaged into the APK.
- Consumer ProGuard rules from AAR `proguard.txt` and plugin `proguardRules` are aggregated deterministically into `<outApk>.proguard-rules.pro`.

### Apple (`AppleMerge.lean` + `IosPackager.lean` + `DesktopPackager.lean`)
- `Info.plist`: deterministic union for `CFBundleURLTypes`, `LSApplicationQueriesSchemes`, `UIBackgroundModes`, `UIAppFonts`; app values override library defaults; conflicting scalar keys across plugins fail closed.
- `.entitlements`: merges typed shortcuts (`appGroups`, `associatedDomains`, `apsEnvironment`, `keychainAccessGroups`, `icloudContainers`, `appSandbox`, `networkClient`, `networkServer`, `filesUserSelectedReadOnly`, `filesUserSelectedReadWrite`) and arbitrary plist keys, then passes `--entitlements` to `codesign`.
- `PrivacyInfo.xcprivacy`: automatically extracts any `PrivacyInfo.xcprivacy` inside staged `.xcframework` slices and merges them with plugin/app `privacyManifest` declarations (`NSPrivacyTracking` OR-union, `NSPrivacyTrackingDomains` union, `NSPrivacyAccessedAPITypes` merged by category with reason union, `NSPrivacyCollectedDataTypes` merged by type).
- SwiftPM: generates `Package.swift` for `LakeportSwiftPMDeps` with both `.iOS` and `.macOS` deployment targets so cross-platform SwiftPM packages validate cleanly on macOS hosts, compiles `libLakeportSwiftPMDeps.a`, links and imports its modules into `swiftc`, and parses `Package.resolved` for 40-hex git revision pinning.
- `.xcframework`: selects matching target/architecture slice, wires `-I`/`-F`/`-L`/`-l`/`-framework`, embeds & codesigns dynamic `.framework` bundles into `Frameworks/` with `@executable_path/Frameworks` (iOS) or `@executable_path/../Frameworks` (macOS) RPATH.

### Desktop (`DesktopResolver.lean` + `DesktopPackager.lean`)
- Linux: runs `pkg-config --modversion/--cflags/--libs`, enforces `minVersion`, appends `systemLibs` (`-l<name>`), stages verified `.so` files under `<outDir>/lib/`, and injects `-Wl,-rpath,$ORIGIN/lib`.
- Windows: stages verified sidecar `.dll` files beside the executable and wires import libraries.

## 5. Verification Evidence

### Proved (Directly Executed & Verified)

1. **Production CLI Build & Lean Unit Test Suite (`TestNativeInputs.lean`):**
   - Full `packages/lakeport-cli/build.sh` compiled all modules (including all 7 new `NativeDeps/*` modules) with zero Lean errors/warnings and built `packages/lakeport-cli/bin/lakeport`.
   - Executed `LAKEPORT_NATIVE_TEST_ANDROID_SDK=/home/ubuntu/Android/Sdk packages/lakeport-cli/bin/lakeport test -k native_inputs` -> `PASS project.native_inputs (967 ms)` (`1/1 passed, 0 failed`), proving:
     - v1 `lakeport.native-inputs/1` compatibility, symlink/traversal/hash rejection, and real `aapt2` linked-manifest permission verification.
     - v2 `Schema` valid parsing + negative rejections (bad schema, invalid Maven coordinate, missing hash).
     - `XmlMerge`: permissions, `uses-feature` `required=true` dominance, `${applicationId}` placeholders, relative component qualification, plugin conflict failure, `tools:node="remove"`, and input-order determinism.
     - `AppleMerge`: `Info.plist` array unions & conflict rejection, `.entitlements` merging, and `PrivacyInfo.xcprivacy` aggregation + XML roundtrip.
     - `Lockfile`: canonical digest stability, JSON roundtrip, and integrity verification.
     - `MavenResolver` + AAR unpacker: local `file://` Maven repository with transitive diamond graph (`sdk-top` -> `sdk-mid` -> `sdk-core:1.0.0` vs direct `sdk-core:1.2.0`), highest-version mediation to `1.2.0`, exclusion of `excluded-lib`, `abiFilters: ["arm64-v8a"]`, `proguard.txt`/`res/`/`assets/`/`AndroidManifest.xml` extraction, offline rebuild with byte-identical lockfile digest, and SHA-256 tamper rejection.
     - `AppleResolver`: multi-slice `.xcframework` `Info.plist` parsing & slice selection, `Package.swift` rendering, and `Package.resolved` git revision pinning.
     - `DesktopResolver`: `pkg-config` version comparison, bundled `.so` staging, `$ORIGIN/lib` RPATH, and SHA-256 tamper rejection.

2. **Real E2E Android APK Build (Online + Offline Rebuild) with Real Maven AAR SDK (`androidx.browser:browser:1.8.0`):**
   - Online build (`e2e_driver android-online`) resolved **15 transitive Maven artifacts** from Google Maven & Maven Central (6 AARs: `androidx.browser:browser:1.8.0`, `androidx.core:core:1.1.0`, `androidx.annotation:annotation-experimental:1.4.0`, `androidx.interpolator:interpolator:1.0.0`, `androidx.lifecycle:lifecycle-runtime:2.0.0`, `androidx.versionedparcelable:versionedparcelable:1.1.0`; 9 JARs including `androidx.annotation`, `androidx.collection`, `androidx.concurrent:concurrent-futures`, `androidx.lifecycle:lifecycle-common`, `com.google.guava:listenablefuture`, `org.jetbrains.kotlin:kotlin-stdlib`, `kotlin-stdlib-common`, `org.jetbrains:annotations`) and pinned all 15 with SHA-256 hashes in `lakeport.native.lock`.
   - Produced `demo-online.apk` (**13,024,971 bytes**, SHA-256 `caebf656634dcb158c27f7eb8f8fd9fa967abb3fff896442d14bf590e9583383`):
     - `zipalign -c -P 16 4` and `apksigner verify --verbose` (v2+v3) passed.
     - `aapt2 dump permissions` confirmed merged `INTERNET`, `CAMERA`, and `ACCESS_NETWORK_STATE`.
     - `aapt2 dump xmltree` confirmed merged deep-link scheme `lakeportdemo://open`, `<uses-feature>`, and `<meta-data>`.
     - `aapt2` compiled and packaged real AndroidX AAR resources (`res/layout/browser_actions_context_menu_page.xml`, `res/xml/image_share_filepaths.xml`, `res/drawable/notification_bg.xml`, etc.).
     - `dexdump -f` confirmed real `Landroidx/browser/customtabs/CustomTabsIntent;` and `Landroidx/core/content/ContextCompat;` classes compiled alongside `DemoSdkPlugin.java`.
     - `demo-online.apk.proguard-rules.pro` aggregated consumer rules from plugin + `androidx.core:core:1.1.0` + `androidx.lifecycle:lifecycle-runtime:2.0.0` + `androidx.versionedparcelable:versionedparcelable:1.1.0`.
   - Offline rebuild (`e2e_driver android-offline`, `allowNetworkResolve := false`) produced `demo-offline.apk` with **bit-for-bit identical SHA-256** (`caebf656634dcb158c27f7eb8f8fd9fa967abb3fff896442d14bf590e9583383`, 13,024,971 bytes).

3. **Real E2E iOS Simulator `.app` Build on `macos-vm`:**
   - Built `DemoNativeApp.app` (`arm64`, executable **31,099,104 bytes**, SHA-256 `35c20e542250dbaca125b3beee6926dbd5162ce856b9ced94ce5b1ec9228c651`) with real local SwiftPM package `DemoSpmKit` (`swift build` -> `libLakeportSwiftPMDeps.a` in 4.00s), real Xcode-built multi-slice `LakeportDemoKit.xcframework` (slice `ios-arm64_x86_64-simulator`), `DemoAssets.bundle`, and `Security` / weak `StoreKit` frameworks.
   - Verified on `macos-vm`:
     - `plutil -lint Info.plist` -> `OK`; `plutil -lint PrivacyInfo.xcprivacy` -> `OK`.
     - `PrivacyInfo.xcprivacy` merged both `NSPrivacyAccessedAPICategoryFileTimestamp` (`C617.1`, extracted from `LakeportDemoKit.xcframework`) and `NSPrivacyAccessedAPICategoryUserDefaults` (`CA92.1`, from plugin manifest).
     - `codesign --verify --deep --strict` -> `valid on disk`, `satisfies its Designated Requirement`.
     - `codesign -d --entitlements :-` -> merged `com.apple.developer.associated-domains` containing both `applinks:demo.lakeport.dev` (plugin) and `applinks:app.lakeport.dev` (app).
     - `nm -gU DemoNativeApp` -> confirmed linked symbols `_$s10DemoSpmKitAAO8greetingSSyFZ` (SwiftPM), `_lakeport_demo_kit_version` (`.xcframework`), and `_lakeport_autolink_register_plugins`.

4. **Real E2E macOS `.app` Build on `macos-vm`:**
   - Built `DemoNativeApp.app` (`x86_64`, executable **34,003,168 bytes**, SHA-256 `d44a9f3a9d119788f01589e3a847a7df570fa8128e00fa4fb8ce4904ce180e38`) using the same multi-slice `LakeportDemoKit.xcframework` (slice `macos-arm64_x86_64`) and `DemoSpmKit` SwiftPM package.
   - Verified on `macos-vm`: `plutil -lint` `OK` for `Contents/Info.plist` & `Contents/Resources/PrivacyInfo.xcprivacy`, `codesign --verify --deep --strict` valid, merged `associated-domains` entitlements signed, `Contents/Resources/DemoAssets.bundle/greeting.txt` staged, and `nm -gU` confirmed `_$s10DemoSpmKitAAO8greetingSSyFZ` and `_lakeport_demo_kit_version`.

5. **Real E2E Linux Desktop Build:**
   - Built `DemoNativeApp` (**13,371,632 bytes**, SHA-256 `a11549f07a3642660be6f0b73e52fbb107865cc2288d374b2b8f11fcd79f4294`) resolving host `pkg-config zlib` (`1.3 >= 1.2.0`) and staging `lib/libdemo_native.so` (`sha256: c4658541e9a0662e2e2415cf5b8dd7954f39cf93265b1c1721dac7550cdc9e84`).
   - Verified `readelf -d DemoNativeApp` contains `RUNPATH: [$ORIGIN/lib]`, `lib/libdemo_native.so` exists beside the binary, and `lakeport.native.lock` pins the `.so` hash.

### Trusted / Not Run in This Environment
- **Windows cross-build (`.dll` sidecar staging):** Covered by `DesktopResolver` unit logic and `DesktopPackager.packageWindows` wiring, but no live Windows runtime execution was performed on this Linux host.
- **Remote HTTPS SwiftPM GitHub fetch & dynamic `.framework` `.xcframework` embedding:** `Package.swift` git revision pinning, `Package.resolved` parsing, and dynamic `.framework` codesign/RPATH shell blocks were unit-tested and code-reviewed; the live `macos-vm` E2E exercised a local SwiftPM package and a static-library multi-slice `.xcframework`.
- **Android Emulator / iOS Simulator runtime launch:** APK/app bundles were verified statically (`apksigner`, `aapt2`, `dexdump`, `plutil`, `codesign`, `nm`, `readelf`), not booted in an interactive device runtime in this thread.
