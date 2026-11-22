import LakeportCli.NativeInputs

namespace LakeportCli.TestNativeInputs
open LakeportCli
open LakeportCli.NativeDeps.XmlMerge
open LakeportCli.NativeDeps.AppleMerge
open LakeportCli.NativeDeps.Schema
open LakeportCli.NativeDeps.Lockfile
open LakeportCli.NativeDeps.MavenResolver
open LakeportCli.NativeDeps.AppleResolver
open LakeportCli.NativeDeps.DesktopResolver

private def expectFailure (label : String) (action : IO α) : IO Unit := do
  let failed ← try let _ ← action; pure false catch _ => pure true
  if !failed then throw <| IO.userError s!"negative native input fixture accepted: {label}"

private def expectErr (label : String) (res : Except String α) : IO Unit := do
  match res with
  | .ok _ => throw <| IO.userError s!"expected error but got ok: {label}"
  | .error _ => pure ()

private def expectOk (label : String) (res : Except String α) : IO α := do
  match res with
  | .ok v => pure v
  | .error e => throw <| IO.userError s!"expected ok ({label}) but got error: {e}"

private def assertTrue (label : String) (cond : Bool) : IO Unit := do
  if !cond then throw <| IO.userError s!"assertion failed: {label}"

private def hasSubstr (s sub : String) : Bool :=
  (s.splitOn sub).length > 1

private def run (cmd : String) (args : Array String) : IO Unit := do
  let r ← IO.Process.output {cmd, args}
  if r.exitCode != 0 then throw <| IO.userError s!"{cmd}: {r.stdout}{r.stderr}"

private def testSchema : IO Unit := do
  let validJson ← expectOk "parse valid schema json" <| Lean.Json.parse "{
    \"nativeDependencies\": {
      \"schema\": \"lakeport.native-deps/2\",
      \"android\": {
        \"minSdk\": 24,
        \"compileSdk\": 35,
        \"targetSdk\": 35,
        \"abiFilters\": [\"arm64-v8a\", \"x86_64\"],
        \"repositories\": [{ \"name\": \"custom\", \"url\": \"https://maven.example.com/repo\" }],
        \"maven\": [
          \"com.example:lib-a:1.2.3\",
          { \"coordinate\": \"com.example:lib-b:2.0.0\", \"packaging\": \"aar\", \"exclusions\": [\"com.bad:noise\"] }
        ],
        \"proguardRules\": [\"proguard.pro\"],
        \"manifest\": {
          \"permissions\": [\"android.permission.CAMERA\"],
          \"usesFeatures\": [{ \"name\": \"android.hardware.camera\", \"required\": false }],
          \"metadata\": { \"com.example.KEY\": \"VAL\" },
          \"activities\": [{
            \"name\": \".DeepActivity\",
            \"exported\": true,
            \"intentFilters\": [{
              \"actions\": [\"android.intent.action.VIEW\"],
              \"categories\": [\"android.intent.category.DEFAULT\", \"android.intent.category.BROWSABLE\"],
              \"schemes\": [\"myapp\"],
              \"hosts\": [\"open\"]
            }]
          }]
        }
      },
      \"apple\": {
        \"swiftPackages\": [{
          \"name\": \"MyKit\",
          \"url\": \"https://github.com/example/MyKit.git\",
          \"version\": \"1.0.0\",
          \"products\": [\"MyKit\"]
        }],
        \"xcframeworks\": [{
          \"name\": \"BinarySdk\",
          \"path\": \"vendor/BinarySdk.xcframework\",
          \"embed\": true
        }],
        \"frameworks\": [\"Security\"],
        \"weakFrameworks\": [\"StoreKit\"],
        \"infoPlist\": { \"NSCameraUsageDescription\": \"Camera access\" },
        \"entitlements\": { \"associatedDomains\": [\"applinks:example.com\"] },
        \"privacyManifest\": {
          \"tracking\": false,
          \"accessedApiTypes\": [{ \"type\": \"NSPrivacyAccessedAPICategoryUserDefaults\", \"reasons\": [\"CA92.1\"] }]
        }
      },
      \"linux\": {
        \"pkgConfig\": [{ \"name\": \"zlib\", \"minVersion\": \"1.2.0\" }],
        \"systemLibs\": [\"m\"]
      }
    }
  }"
  let parsed ← expectOk "Schema.parseManifest valid" (parseManifest "lakeport.json" validJson)
  assertTrue "android minSdk" (parsed.android.minSdk == some 24)
  assertTrue "android maven count" (parsed.android.maven.size == 2)
  assertTrue "apple swiftPackages count" (parsed.apple.swiftPackages.size == 1)
  assertTrue "apple xcframeworks count" (parsed.apple.xcframeworks.size == 1)
  assertTrue "linux pkgConfig count" (parsed.linux.pkgConfig.size == 1)

  -- Negative schema tests
  let badSnapshot ← expectOk "parse snapshot" <| Lean.Json.parse "{\"schema\":\"lakeport.native-deps/2\",\"android\":{\"maven\":[\"com.ex:foo:1.0-SNAPSHOT\"]}}"
  expectErr "reject SNAPSHOT coordinate" (parseManifest "bad" badSnapshot)

  let badAbi ← expectOk "parse bad abi" <| Lean.Json.parse "{\"schema\":\"lakeport.native-deps/2\",\"android\":{\"abiFilters\":[\"mips64\"]}}"
  expectErr "reject unsupported ABI" (parseManifest "bad" badAbi)

  let badXcf ← expectOk "parse bad remote xcf" <| Lean.Json.parse "{\"schema\":\"lakeport.native-deps/2\",\"apple\":{\"xcframeworks\":[{\"name\":\"X\",\"url\":\"https://example.com/X.zip\"}]}}"
  expectErr "reject remote xcframework without sha256" (parseManifest "bad" badXcf)

  let badSpm ← expectOk "parse bad spm" <| Lean.Json.parse "{\"schema\":\"lakeport.native-deps/2\",\"apple\":{\"swiftPackages\":[{\"name\":\"P\",\"path\":\"local/P\",\"products\":[]}]}}"
  expectErr "reject swiftPackage without products" (parseManifest "bad" badSpm)

  let badPath ← expectOk "parse bad path" <| Lean.Json.parse "{\"schema\":\"lakeport.native-deps/2\",\"android\":{\"proguardRules\":[\"../escape.pro\"]}}"
  expectErr "reject parent traversal path" (parseManifest "bad" badPath)

  IO.println "native deps schema: valid v2 parsing & negative schema rejections passed"

private def testXmlMerge : IO Unit := do
  let baseXml := "<?xml version=\"1.0\" encoding=\"utf-8\"?>
<manifest xmlns:android=\"http://schemas.android.com/apk/res/android\" package=\"dev.lakeport.app\">
  <uses-sdk android:minSdkVersion=\"24\" android:targetSdkVersion=\"35\"/>
  <uses-permission android:name=\"android.permission.INTERNET\"/>
  <uses-feature android:name=\"android.hardware.camera\" android:required=\"false\"/>
  <application android:label=\"App\">
    <meta-data android:name=\"dev.lakeport.tier\" android:value=\"app-wins\"/>
    <activity android:name=\".MainActivity\" android:exported=\"true\"/>
  </application>
</manifest>"
  let libXml := "<manifest xmlns:android=\"http://schemas.android.com/apk/res/android\" package=\"com.vendor.sdk\">
  <uses-permission android:name=\"android.permission.CAMERA\"/>
  <uses-permission android:name=\"android.permission.INTERNET\"/>
  <uses-feature android:name=\"android.hardware.camera\" android:required=\"true\"/>
  <application>
    <meta-data android:name=\"dev.lakeport.tier\" android:value=\"lib-loses\"/>
    <meta-data android:name=\"com.vendor.init\" android:value=\"${applicationId}.init\"/>
    <service android:name=\".SyncService\" android:exported=\"false\"/>
    <provider android:name=\".DataProvider\" android:authorities=\"${applicationId}.vendor.provider\" android:exported=\"false\"/>
  </application>
</manifest>"
  let baseNode ← expectOk "parse base manifest" (parseXml baseXml)
  let libNode ← expectOk "parse lib manifest" (parseXml libXml)
  let cfg : AndroidMergeConfig := { applicationId := "dev.lakeport.app", minSdk := 24, targetSdk := 35 }
  let res ← expectOk "merge manifests" (mergeAndroidManifests cfg #[
    { label := "app", isApp := true, xml := baseNode },
    { label := "aar:vendor", isApp := false, xml := libNode }
  ])
  assertTrue "CAMERA permission merged" (res.permissions.contains "android.permission.CAMERA")
  assertTrue "INTERNET permission deduplicated" ((res.permissions.filter (· == "android.permission.INTERNET")).size == 1)
  assertTrue "camera feature upgraded to required=true" (hasSubstr res.manifestXml "android:required=\"true\"")
  assertTrue "app meta-data priority wins" (hasSubstr res.manifestXml "android:value=\"app-wins\"")
  assertTrue "placeholder substituted" (hasSubstr res.manifestXml "dev.lakeport.app.vendor.provider")
  assertTrue "relative service qualified" (hasSubstr res.manifestXml "com.vendor.sdk.SyncService")
  -- Determinism check
  let res2 ← expectOk "merge manifests deterministic" (mergeAndroidManifests cfg #[
    { label := "aar:vendor", isApp := false, xml := libNode },
    { label := "app", isApp := true, xml := baseNode }
  ])
  assertTrue "manifest merge deterministic" (res.manifestXml == res2.manifestXml)

  -- Conflict at equal priority must fail
  let p1Xml ← expectOk "p1" (parseXml "<manifest xmlns:android=\"http://schemas.android.com/apk/res/android\" package=\"p1\"><application><meta-data android:name=\"shared.key\" android:value=\"A\"/></application></manifest>")
  let p2Xml ← expectOk "p2" (parseXml "<manifest xmlns:android=\"http://schemas.android.com/apk/res/android\" package=\"p2\"><application><meta-data android:name=\"shared.key\" android:value=\"B\"/></application></manifest>")
  expectErr "equal-priority meta-data conflict" (mergeAndroidManifests cfg #[
    { label := "base", isApp := true, xml := baseNode },
    { label := "plugin1", isApp := false, xml := p1Xml },
    { label := "plugin2", isApp := false, xml := p2Xml }
  ])

  -- tools:node="remove" drops library component
  let rmXml ← expectOk "rm" (parseXml "<manifest xmlns:android=\"http://schemas.android.com/apk/res/android\" xmlns:tools=\"http://schemas.android.com/tools\" package=\"dev.lakeport.app\"><application><service android:name=\"com.vendor.sdk.SyncService\" tools:node=\"remove\"/></application></manifest>")
  let resRm ← expectOk "merge with tools:node=remove" (mergeAndroidManifests cfg #[
    { label := "app", isApp := true, xml := baseNode },
    { label := "app-remove", isApp := true, xml := rmXml },
    { label := "aar:vendor", isApp := false, xml := libNode }
  ])
  assertTrue "tools:node=remove dropped SyncService" (!(hasSubstr resRm.manifestXml "com.vendor.sdk.SyncService"))
  IO.println "android XML merger: permissions, features, placeholders, qualification, conflicts & tools:node=remove passed"

private def testAppleMerge : IO Unit := do
  let basePlist := "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<plist version=\"1.0\"><dict>
  <key>CFBundleIdentifier</key><string>dev.lakeport.demo</string>
  <key>UIBackgroundModes</key><array><string>fetch</string></array>
</dict></plist>"
  let baseDict ← expectOk "parse base plist" (parsePlistDict basePlist)
  let ov1 : PlistOverlay := {
    source := "plugin-a", isAppOverride := false,
    entries := #[
      ("UIBackgroundModes", .arr #[.str "audio", .str "fetch"]),
      ("NSCameraUsageDescription", .str "Take photos"),
      ("CFBundleURLTypes", .arr #[.dict #[("CFBundleURLSchemes", .arr #[.str "appA"])]])
    ]
  }
  let ov2 : PlistOverlay := {
    source := "plugin-b", isAppOverride := false,
    entries := #[
      ("UIBackgroundModes", .arr #[.str "remote-notification"]),
      ("CFBundleURLTypes", .arr #[.dict #[("CFBundleURLSchemes", .arr #[.str "appB"])]])
    ]
  }
  let merged ← expectOk "mergeInfoPlist" (mergeInfoPlist baseDict #[ov1, ov2])
  let modes := match PlistValue.getKey? (.dict merged) "UIBackgroundModes" with
    | some (.arr xs) => xs.filterMap PlistValue.getStr?
    | _ => #[]
  assertTrue "UIBackgroundModes union size 3" (modes.size == 3 && modes.contains "fetch" && modes.contains "audio" && modes.contains "remote-notification")
  let urlTypes := match PlistValue.getKey? (.dict merged) "CFBundleURLTypes" with
    | some (.arr xs) => xs
    | _ => #[]
  assertTrue "CFBundleURLTypes union size 2" (urlTypes.size == 2)

  -- Equal-priority scalar conflict fails
  let conflictOv : PlistOverlay := {
    source := "plugin-conflict", isAppOverride := false,
    entries := #[("NSCameraUsageDescription", .str "Different reason")]
  }
  expectErr "Info.plist equal-priority scalar conflict" (mergeInfoPlist baseDict #[ov1, conflictOv])

  -- Entitlements union & conflict
  let ent1 : PlistOverlay := {
    source := "plugin-a", isAppOverride := false,
    entries := #[
      ("com.apple.developer.associated-domains", .arr #[.str "applinks:a.example.com"]),
      ("aps-environment", .str "development")
    ]
  }
  let ent2 : PlistOverlay := {
    source := "plugin-b", isAppOverride := false,
    entries := #[
      ("com.apple.developer.associated-domains", .arr #[.str "applinks:b.example.com", .str "applinks:a.example.com"])
    ]
  }
  let mergedEnt ← expectOk "mergeEntitlements" (mergeEntitlements #[ent1, ent2])
  let doms := match PlistValue.getKey? (.dict mergedEnt) "com.apple.developer.associated-domains" with
    | some (.arr xs) => xs.filterMap PlistValue.getStr?
    | _ => #[]
  assertTrue "associated-domains union size 2" (doms.size == 2)
  let entConflict : PlistOverlay := {
    source := "plugin-prod", isAppOverride := false,
    entries := #[("aps-environment", .str "production")]
  }
  expectErr "entitlements aps-environment conflict" (mergeEntitlements #[ent1, entConflict])

  -- PrivacyInfo.xcprivacy aggregation & roundtrip
  let pm1 : PrivacyManifest := {
    tracking := false,
    trackingDomains := #[],
    accessedApiTypes := #[{ apiType := "NSPrivacyAccessedAPICategoryFileTimestamp", reasons := #["C617.1"] }]
  }
  let pm2 : PrivacyManifest := {
    tracking := true,
    trackingDomains := #["analytics.example.com"],
    accessedApiTypes := #[
      { apiType := "NSPrivacyAccessedAPICategoryFileTimestamp", reasons := #["DDA9.1", "C617.1"] },
      { apiType := "NSPrivacyAccessedAPICategoryUserDefaults", reasons := #["CA92.1"] }
    ]
  }
  let agg := aggregatePrivacyManifests #[pm1, pm2]
  assertTrue "privacy tracking OR" (agg.tracking == true)
  assertTrue "privacy accessedApiTypes merged to 2" (agg.accessedApiTypes.size == 2)
  let renderedPriv := renderPrivacyManifest agg
  let reparsedPlist ← expectOk "reparse PrivacyInfo.xcprivacy" (parsePlist renderedPriv)
  let reparsedPm ← expectOk "reparse PrivacyManifest" (parsePrivacyManifestPlist reparsedPlist)
  assertTrue "privacy roundtrip tracking" (reparsedPm.tracking == true)
  assertTrue "privacy roundtrip api count" (reparsedPm.accessedApiTypes.size == 2)
  IO.println "apple plist/entitlements/privacy merger: unions, conflicts & PrivacyInfo roundtrip passed"

private def testLockfile (work : System.FilePath) : IO Unit := do
  let h1 := String.ofList (List.replicate 64 'a')
  let h2 := String.ofList (List.replicate 64 'b')
  let a1 : LockedAndroidArtifact := {
    coordinate := "com.ex:z-lib:1.0.0", packaging := "jar", repository := "file://repo",
    url := "file://repo/z.jar", sha256 := h1, requires := #["com.ex:a-lib:1.0.0"]
  }
  let a2 : LockedAndroidArtifact := {
    coordinate := "com.ex:a-lib:1.0.0", packaging := "jar", repository := "file://repo",
    url := "file://repo/a.jar", sha256 := h2, requires := #[]
  }
  let lf1 : NativeLockfile := { android := #[a1, a2] }
  let lf2 : NativeLockfile := { android := #[a2, a1] }
  assertTrue "canonical lockfile digest order-independent" (graphDigest lf1 == graphDigest lf2)
  let lfPath := work / "test.native.lock"
  saveLockfile lfPath lf1
  let loadedOpt ← loadLockfile lfPath
  let loaded := loadedOpt.getD {}
  assertTrue "lockfile roundtrip equality" (graphDigest loaded == graphDigest lf1)
  -- Broken closure must fail verifyIntegrity
  expectErr "lockfile broken requires closure" (verifyIntegrity { android := #[a1] })
  -- Version conflict must fail verifyIntegrity
  let a2Conflict := { a2 with coordinate := "com.ex:a-lib:2.0.0" }
  expectErr "lockfile duplicate group:artifact conflict" (verifyIntegrity { android := #[a2, a2Conflict] })
  IO.println "native lockfile: canonical digest, roundtrip & integrity rejection passed"

private def testLocalMavenAndAar (work : System.FilePath) : IO Unit := do
  let mRoot := work / "maven-local-test"
  let repo := mRoot / "repo"
  let cacheDir := mRoot / "cache"
  let projDir := mRoot / "proj"
  let plgDir := projDir / "plugin"
  IO.FS.createDirAll repo
  IO.FS.createDirAll cacheDir
  IO.FS.createDirAll plgDir

  -- Helper to publish a JAR into local file:// Maven repo
  let publishJar (g a v : String) (pomDepsXml : String) (classFileName : String) : IO Unit := do
    let gPath := "/".intercalate (g.splitOn ".")
    let dir := repo / gPath / a / v
    IO.FS.createDirAll dir
    let jarStage := mRoot / s!"jar-stage-{a}-{v}"
    IO.FS.createDirAll jarStage
    IO.FS.writeFile (jarStage / classFileName) s!"stub:{g}:{a}:{v}"
    run "jar" #["cf", (dir / s!"{a}-{v}.jar").toString, "-C", jarStage.toString, "."]
    let pom := s!"<?xml version=\"1.0\"?>
<project><modelVersion>4.0.0</modelVersion>
  <groupId>{g}</groupId><artifactId>{a}</artifactId><version>{v}</version>
  <packaging>jar</packaging>
  <dependencies>{pomDepsXml}</dependencies>
</project>"
    IO.FS.writeFile (dir / s!"{a}-{v}.pom") pom

  publishJar "com.example" "sdk-core" "1.0.0" "" "core10.txt"
  publishJar "com.example" "sdk-core" "1.2.0" "" "core12.txt"
  publishJar "com.example" "excluded-lib" "1.0.0" "" "excluded.txt"
  publishJar "com.example" "sdk-mid" "1.0.0" "
    <dependency><groupId>com.example</groupId><artifactId>sdk-core</artifactId><version>1.0.0</version></dependency>
    <dependency><groupId>com.example</groupId><artifactId>excluded-lib</artifactId><version>1.0.0</version></dependency>" "mid.txt"

  -- Publish AAR com.example:sdk-top:1.0.0 containing classes.jar, res/, assets/, jni/<abi>, AndroidManifest.xml, proguard.txt
  let topDir := repo / "com/example/sdk-top/1.0.0"
  IO.FS.createDirAll topDir
  let aarStage := mRoot / "aar-stage-top"
  IO.FS.createDirAll (aarStage / "res/values")
  IO.FS.createDirAll (aarStage / "assets")
  IO.FS.createDirAll (aarStage / "jni/arm64-v8a")
  IO.FS.createDirAll (aarStage / "jni/x86_64")
  let clsStage := mRoot / "aar-classes-top"
  IO.FS.createDirAll (clsStage / "com/example/top")
  IO.FS.writeFile (clsStage / "com/example/top/TopSdk.class") "CAFEBABE-STUB"
  run "jar" #["cf", (aarStage / "classes.jar").toString, "-C", clsStage.toString, "."]
  IO.FS.writeFile (aarStage / "res/values/strings.xml") "<resources><string name=\"sdk_top_label\">TopSDK</string></resources>"
  IO.FS.writeFile (aarStage / "assets/model.bin") "model-weights-v1"
  IO.FS.writeFile (aarStage / "jni/arm64-v8a/libtop.so") "ELF-ARM64"
  IO.FS.writeFile (aarStage / "jni/x86_64/libtop.so") "ELF-X86_64"
  IO.FS.writeFile (aarStage / "proguard.txt") "-keep class com.example.top.** { *; }\n"
  IO.FS.writeFile (aarStage / "AndroidManifest.xml") "<manifest xmlns:android=\"http://schemas.android.com/apk/res/android\" package=\"com.example.top\"><uses-permission android:name=\"android.permission.VIBRATE\"/><application/></manifest>"
  run "jar" #["cf", (topDir / "sdk-top-1.0.0.aar").toString, "-C", aarStage.toString, "."]
  let topPom := "<?xml version=\"1.0\"?>
<project><modelVersion>4.0.0</modelVersion>
  <groupId>com.example</groupId><artifactId>sdk-top</artifactId><version>1.0.0</version>
  <packaging>aar</packaging>
  <dependencies>
    <dependency><groupId>com.example</groupId><artifactId>sdk-mid</artifactId><version>1.0.0</version></dependency>
    <dependency><groupId>com.example</groupId><artifactId>sdk-core</artifactId><version>1.2.0</version></dependency>
  </dependencies>
</project>"
  IO.FS.writeFile (topDir / "sdk-top-1.0.0.pom") topPom

  -- Declare plugin manifest using local file:// repo, exclusion, and abiFilters: ["arm64-v8a"]
  let plgManifest := Lean.Json.mkObj [
    ("schema", .str "lakeport.native-deps/2"),
    ("cacheDir", .str cacheDir.toString),
    ("android", Lean.Json.mkObj [
      ("abiFilters", .arr #[.str "arm64-v8a"]),
      ("repositories", .arr #[Lean.Json.mkObj [("name", .str "local-test"), ("url", .str s!"file://{repo}")]]),
      ("maven", .arr #[Lean.Json.mkObj [
        ("coordinate", .str "com.example:sdk-top:1.0.0"),
        ("exclusions", .arr #[.str "com.example:excluded-lib"])
      ]])
    ])
  ]
  Toolchain.saveJson (plgDir / "deps.json") plgManifest
  let plg : PluginConfig := { id := "dev.test.maven", pkgRoot := plgDir, nativeInputs := some "deps.json" }

  let staged ← NativeInputs.stageAndroidProject (some projDir) #[plg] "dev.test.app" #["arm64-v8a", "x86_64"] (mRoot / "stage1") true
  assertTrue "3 jars staged (top classes.jar + mid + core 1.2.0)" (staged.jars.size == 3)
  assertTrue "1 AAR res dir unpacked" (staged.resources.size == 1)
  assertTrue "1 AAR manifest extracted" (staged.mergeManifestSources.size == 1)
  assertTrue "1 proguard file extracted" (staged.proguardRules.size == 1)
  assertTrue "only arm64-v8a JNI staged via abiFilters" (staged.jni.size == 1 && staged.jni[0]!.1 == "lib/arm64-v8a/libtop.so")
  assertTrue "lockfile written" (← (projDir / "lakeport.native.lock").pathExists)
  let lockOpt ← loadLockfile (projDir / "lakeport.native.lock")
  let lock := lockOpt.getD {}
  assertTrue "highest-version mediation picked sdk-core:1.2.0" ((lock.findAndroid? "com.example:sdk-core:1.2.0").isSome)
  assertTrue "sdk-core:1.0.0 mediated away" ((lock.findAndroid? "com.example:sdk-core:1.0.0").isNone)
  assertTrue "excluded-lib excluded" ((lock.findAndroid? "com.example:excluded-lib:1.0.0").isNone)

  -- Offline rebuild against lockfile succeeds
  let stagedOffline ← NativeInputs.stageAndroidProject (some projDir) #[plg] "dev.test.app" #["arm64-v8a", "x86_64"] (mRoot / "stage2") false
  assertTrue "offline lockfile digest matches" (stagedOffline.lockfileDigest == staged.lockfileDigest)

  -- Tampering with cached artifact MUST be rejected by SHA-256 lockfile check!
  let cachedCore := cacheDir / "maven/com/example/sdk-core/1.2.0/sdk-core-1.2.0.jar"
  IO.FS.writeFile cachedCore "TAMPERED-BYTES"
  expectFailure "tampered cached maven artifact rejected"
    (NativeInputs.stageAndroidProject (some projDir) #[plg] "dev.test.app" #["arm64-v8a", "x86_64"] (mRoot / "stage3") false)
  IO.println "maven resolver & AAR unpacker: transitive mediation, exclusions, abiFilters, lockfile & tamper rejection passed"

private def testAppleResolver : IO Unit := do
  let xcfPlist := "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<plist version=\"1.0\"><dict>
  <key>AvailableLibraries</key>
  <array>
    <dict>
      <key>LibraryIdentifier</key><string>ios-arm64</string>
      <key>LibraryPath</key><string>Demo.framework</string>
      <key>SupportedArchitectures</key><array><string>arm64</string></array>
      <key>SupportedPlatform</key><string>ios</string>
    </dict>
    <dict>
      <key>LibraryIdentifier</key><string>ios-arm64_x86_64-simulator</string>
      <key>LibraryPath</key><string>Demo.framework</string>
      <key>SupportedArchitectures</key><array><string>arm64</string><string>x86_64</string></array>
      <key>SupportedPlatform</key><string>ios</string>
      <key>SupportedPlatformVariant</key><string>simulator</string>
    </dict>
    <dict>
      <key>LibraryIdentifier</key><string>macos-arm64_x86_64</string>
      <key>LibraryPath</key><string>Demo.framework</string>
      <key>SupportedArchitectures</key><array><string>arm64</string><string>x86_64</string></array>
      <key>SupportedPlatform</key><string>macos</string>
    </dict>
  </array>
</dict></plist>"
  let slices ← expectOk "parseXcframeworkInfoPlist" (parseXcframeworkInfoPlist xcfPlist)
  assertTrue "3 slices parsed" (slices.size == 3)
  let simSlice ← expectOk "select ios-sim" (selectXcframeworkSlice "Demo" slices "ios" #["arm64", "x86_64"])
  assertTrue "picked simulator slice" (simSlice.libraryIdentifier == "ios-arm64_x86_64-simulator")
  let macSlice ← expectOk "select macos" (selectXcframeworkSlice "Demo" slices "macos" #["arm64"])
  assertTrue "picked macos slice" (macSlice.libraryIdentifier == "macos-arm64_x86_64")
  expectErr "reject missing arch slice" (selectXcframeworkSlice "Demo" slices "macos" #["riscv64"])

  let spmManifest := renderSwiftPmPackageManifest "ios" "17.0" #[
    { spec := { name := "LocalKit", path := some "local/LocalKit", products := #["LocalKit"] },
      stagedLocalRelPath := some "swiftpm-local/LocalKit" },
    { spec := { name := "RemoteKit", url := some "https://github.com/ex/RemoteKit.git", version := some "2.1.0", products := #["RemoteKit"] },
      pinnedRevision := some "0123456789abcdef0123456789abcdef01234567" }
  ]
  assertTrue "Package.swift contains local path" (hasSubstr spmManifest ".package(path: \"../swiftpm-local/LocalKit\")")
  assertTrue "Package.swift pins 40-hex git revision" (hasSubstr spmManifest "revision: \"0123456789abcdef0123456789abcdef01234567\"")

  let pkgResolved := "{
    \"pins\": [{
      \"identity\": \"remotekit\",
      \"location\": \"https://github.com/ex/RemoteKit.git\",
      \"state\": { \"revision\": \"abcdef0123456789abcdef0123456789abcdef01\", \"version\": \"2.1.3\" }
    }],
    \"version\": 2
  }"
  let lockedSpm ← expectOk "parsePackageResolved" (parsePackageResolved pkgResolved #[
    { name := "RemoteKit", url := some "https://github.com/ex/RemoteKit.git", version := some "2.1.0", products := #["RemoteKit"] }
  ])
  assertTrue "Package.resolved parsed pin" (lockedSpm.size == 1 && lockedSpm[0]!.revision == "abcdef0123456789abcdef0123456789abcdef01")
  IO.println "apple resolver: XCFramework slice selection, Package.swift & Package.resolved pinning passed"

private def testDesktopResolver (work : System.FilePath) : IO Unit := do
  assertTrue "versionGe equal" (versionGe "1.3" "1.3")
  assertTrue "versionGe greater" (versionGe "1.3.1" "1.2.9")
  assertTrue "versionGe lesser" (!(versionGe "1.1.0" "1.2.0"))
  let dWork := work / "desktop-test"
  let plgDir := dWork / "plugin"
  IO.FS.createDirAll plgDir
  let fakeSo := plgDir / "libprobe.so"
  IO.FS.writeFile fakeSo "ELF-FAKE-SO-BYTES"
  let soSha ← Ffi.sha256File fakeSo.toString
  let decl : DesktopDepsDecl := {
    systemLibs := #["m"],
    bundledLibs := #[{ path := "libprobe.so", sha256 := soSha }]
  }
  let res ← resolveDesktopDeps "linux" #[("plugin:probe", plgDir, decl)] (dWork / "stage") none
  assertTrue "systemLib -lm added" (res.ldflags.contains "-lm")
  assertTrue "bundled .so staged" (res.bundledLibs.size == 1)
  assertTrue "$ORIGIN/lib RPATH added" (res.rpaths.contains "-Wl,-rpath,$ORIGIN/lib")
  -- Tamper hash rejected
  let badDecl : DesktopDepsDecl := {
    bundledLibs := #[{ path := "libprobe.so", sha256 := String.ofList (List.replicate 64 '0') }]
  }
  expectFailure "bundled .so sha256 mismatch rejected"
    (resolveDesktopDeps "linux" #[("plugin:probe", plgDir, badDecl)] (dWork / "stage-bad") none)
  IO.println "desktop resolver: version comparison, bundled .so staging, RPATH & tamper rejection passed"

private def testGradleAndSwiftPmDelegation (workRoot : System.FilePath) : IO Unit := do
  -- 1. Schema parsing for resolver = "gradle" and resolver = "swiftpm" + invalid rejection
  let okJson ← expectOk "parse resolver json" <| Lean.Json.parse "{
    \"schema\": \"lakeport.native-deps/2\",
    \"android\": { \"resolver\": \"gradle\", \"maven\": [\"androidx.browser:browser:1.8.0\"] },
    \"apple\": { \"resolver\": \"swiftpm\", \"swiftPackages\": [{ \"name\": \"MyKit\", \"url\": \"https://github.com/example/MyKit.git\", \"version\": \"1.0.0\", \"products\": [\"MyKit\"] }] }
  }"
  let parsed ← expectOk "Schema.parseManifest resolvers" (parseManifest "resolver.json" okJson)
  assertTrue "android.resolver == gradle" (parsed.android.resolver == "gradle")
  assertTrue "apple.resolver == swiftpm" (parsed.apple.resolver == "swiftpm")

  let badAndroidRes ← expectOk "bad android res json" <| Lean.Json.parse "{\"schema\":\"lakeport.native-deps/2\",\"android\":{\"resolver\":\"cocoapods\"}}"
  expectErr "reject invalid android resolver" (parseManifest "bad" badAndroidRes)
  let badAppleRes ← expectOk "bad apple res json" <| Lean.Json.parse "{\"schema\":\"lakeport.native-deps/2\",\"apple\":{\"resolver\":\"gradle\"}}"
  expectErr "reject invalid apple resolver" (parseManifest "bad" badAppleRes)

  -- 2. Deterministic build.gradle.kts generation & Gradle delegation with SHA-256 lockfile verification
  let gWork := workRoot / "gradle-delegation"
  let gCache := gWork / "cache"
  IO.FS.createDirAll gWork
  let sampleJar := gWork / "sample-1.2.3.jar"
  IO.FS.writeBinFile sampleJar (ByteArray.mk #[0x50, 0x4B, 0x05, 0x06, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
  let expectedJarSha ← Ffi.sha256File sampleJar.toString
  let mockGradle := gWork / "mock-gradle.sh"
  IO.FS.writeFile mockGradle s!"#!/bin/sh\necho \"LAKEPORT_DEP\tcom.example:sample:1.2.3\tjar\t{sampleJar}\"\n"
  run "chmod" #["+x", mockGradle.toString]

  let mavenDeps : Array MavenDepSpec := #[{
    coordinate := "com.example:sample:1.2.3"
    exclusions := #["com.bad:noise"]
  }]
  let (gGraph, scriptPath) ← resolveMavenGraphViaGradle
    mavenDeps #[] gWork gCache none true (some mockGradle.toString)
  assertTrue "build.gradle.kts created" (← scriptPath.pathExists)
  let scriptText ← IO.FS.readFile scriptPath
  assertTrue "build.gradle.kts has google()" (hasSubstr scriptText "google()")
  assertTrue "build.gradle.kts has exclusion" (hasSubstr scriptText "exclude(group = \"com.bad\", module = \"noise\")")
  assertTrue "gradle graph has 1 artifact" (gGraph.lockedArtifacts.size == 1)
  assertTrue "gradle artifact pinned exact sha256" (gGraph.lockedArtifacts[0]!.sha256 == expectedJarSha)
  assertTrue "gradle artifact repository == gradle" (gGraph.lockedArtifacts[0]!.repository == "gradle")

  -- Tampered lockfile SHA-256 must fail closed
  let badLock : NativeLockfile := {
    android := #[{ gGraph.lockedArtifacts[0]! with sha256 := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" }]
  }
  expectFailure "gradle sha256 mismatch against lockfile" <|
    resolveMavenGraphViaGradle mavenDeps #[] gWork gCache (some badLock) false (some mockGradle.toString)

  -- 3. SwiftPM delegation (`swift package resolve`) with Package.resolved revision pinning
  let sWork := workRoot / "swiftpm-delegation"
  let spmStage := sWork / "stage"
  IO.FS.createDirAll spmStage
  let spmSpec : SwiftPackageSpec := {
    name := "MyKit"
    url := some "https://github.com/example/MyKit.git"
    version := some "1.0.0"
    products := #["MyKit"]
  }
  let (stagedSpm, manifestOpt) ← stageSwiftPmWorkspace #[(sWork, spmSpec)] "ios" "17.0" spmStage none
  assertTrue "Package.swift staged" manifestOpt.isSome
  let mockSwift := sWork / "mock-swift.sh"
  let pinRev := "0123456789abcdef0123456789abcdef01234567"
  let mockResolved := "{\"pins\":[{\"identity\":\"mykit\",\"kind\":\"remoteSourceControl\",\"location\":\"https://github.com/example/MyKit.git\",\"state\":{\"revision\":\"" ++ pinRev ++ "\",\"version\":\"1.0.0\"}}],\"version\":2}"
  IO.FS.writeFile mockSwift ("#!/bin/sh\ncat <<'EOF' > Package.resolved\n" ++ mockResolved ++ "\nEOF\n")
  run "chmod" #["+x", mockSwift.toString]

  let (lockedSpm, resolvedOpt) ← resolveSwiftPmPackages
    (spmStage / "swiftpm") stagedSpm none true (some mockSwift.toString)
  assertTrue "Package.resolved produced" resolvedOpt.isSome
  assertTrue "SwiftPM pinned 1 package" (lockedSpm.size == 1)
  assertTrue "SwiftPM pinned exact git revision" (lockedSpm[0]!.revision == pinRev)
  assertTrue "SwiftPM pinned Package.resolved sha256" lockedSpm[0]!.packageResolvedSha256.isSome

  -- Revision drift against lockfile must fail closed
  let badSpmLock : NativeLockfile := {
    swiftPackages := #[{ lockedSpm[0]! with revision := "ffffffffffffffffffffffffffffffffffffffff" }]
  }
  expectFailure "swiftpm revision drift against lockfile" <|
    resolveSwiftPmPackages (spmStage / "swiftpm") stagedSpm (some badSpmLock) false (some mockSwift.toString)

  IO.println "native deps delegation: Gradle build.gradle.kts & SwiftPM resolve + lockfile pinning passed"

/-- Exercises the production stager (v1 & v2), real jar/javac/java/aapt2, XML/plist mergers,
    Maven POM/AAR resolver, Apple XCFramework/SwiftPM resolver, and Desktop resolver. -/
def test (root : System.FilePath) : IO Unit := do
  let work := root / "native-inputs"
  IO.FS.createDirAll work
  let payload := work / "payload.txt"
  IO.FS.writeFile payload "native resource bytes"
  let hash ← Ffi.sha256File payload.toString
  let locked := Lean.Json.mkObj [("path", .str "payload.txt"), ("sha256", .str hash)]
  let _ ← NativeInputs.lockedFile work locked
  expectFailure "hash" (NativeInputs.lockedFile work (Lean.Json.mkObj [("path", .str "payload.txt"), ("sha256", .str (String.ofList (List.replicate 64 '0')))]))
  expectFailure "path" (NativeInputs.checkedPath work "../outside")
  let _ ← IO.Process.output {cmd := "ln", args := #["-s", "/etc/hosts", (work / "escape").toString]}
  expectFailure "symlink" (NativeInputs.checkedPath work "escape")
  let config := work / "inputs.json"
  let plugin : PluginConfig := { id := "dev.test.native", pkgRoot := work, nativeInputs := some "inputs.json" }
  let writeConfig (platform : String) (body : Lean.Json) := Toolchain.saveJson config (Lean.Json.mkObj [
    ("schema", .str "lakeport.native-inputs/1"), (platform, body)])
  let info := Lean.Json.mkObj [("NSCameraUsageDescription", .str "Capture an avatar")]
  writeConfig "ios" (Lean.Json.mkObj [("infoPlist", info), ("resources", .arr #[Lean.Json.mkObj [
    ("path", .str "payload.txt"), ("sha256", .str hash), ("destination", .str "sdk/payload.txt")]])])
  let plist := work / "Info.plist"
  IO.FS.writeFile plist "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>CFBundleName</key><string>Test</string></dict></plist>"
  let _ ← NativeInputs.stageApple #[plugin] "ios" (work / "assets") plist
  if !(← IO.FS.readFile plist).contains 'C' || !(← (work / "assets/sdk/payload.txt").pathExists) then
    throw <| IO.userError "Apple native inputs not staged"
  IO.FS.writeFile plist "<plist><dict></dict></plist>"
  writeConfig "ios" (Lean.Json.mkObj [
    ("infoPlist", Lean.Json.mkObj [("NSCameraUsageDescription", .str "Capture an avatar"),
      ("UIBackgroundModes", .arr #[.str "audio"])]),
    ("requiredInfoPlistKeys", .arr #[.str "NSCameraUsageDescription"]),
    ("requiredBackgroundModes", .arr #[.str "audio"])])
  let _ ← NativeInputs.stageApple #[plugin] "ios" (work / "required-assets") plist
  IO.FS.writeFile plist "<plist><dict></dict></plist>"
  writeConfig "ios" (Lean.Json.mkObj [("requiredInfoPlistKeys", .arr #[.str "NSCameraUsageDescription"])])
  expectFailure "missing required usage" (NativeInputs.stageApple #[plugin] "ios" (work / "required-assets") plist)
  writeConfig "ios" (Lean.Json.mkObj [("requiredBackgroundModes", .arr #[.str "audio"])])
  expectFailure "missing required background mode" (NativeInputs.stageApple #[plugin] "ios" (work / "required-assets") plist)
  writeConfig "ios" (Lean.Json.mkObj [("infoPlist", Lean.Json.mkObj [("NSCameraUsageDescription", .str " ")])])
  expectFailure "empty usage" (NativeInputs.stageApple #[plugin] "ios" (work / "bad-assets") plist)
  writeConfig "ios" (Lean.Json.mkObj [("swiftPackages", .arr #[])])
  expectFailure "unsupported required input" (NativeInputs.stageApple #[plugin] "ios" (work / "bad-assets") plist)
  if let some sdk := ← IO.getEnv "LAKEPORT_NATIVE_TEST_ANDROID_SDK" then
    let manifest := work / "AndroidManifest.xml"
    let apk := work / "permissions.apk"
    IO.FS.writeFile manifest "<manifest xmlns:android=\"http://schemas.android.com/apk/res/android\" package=\"dev.lakeport.permissionsprobe\"><uses-sdk android:minSdkVersion=\"24\"/><uses-permission android:name=\"android.permission.INTERNET\"/><application/></manifest>"
    let aapt := sdk ++ "/build-tools/35.0.0/aapt2"
    run aapt #["link", "-I", sdk ++ "/platforms/android-35/android.jar", "--manifest", manifest.toString, "-o", apk.toString]
    let dump ← IO.Process.output {cmd := aapt, args := #["dump", "permissions", apk.toString]}
    if dump.exitCode != 0 then throw <| IO.userError dump.stderr
    NativeInputs.requireAndroidPermissions #["android.permission.INTERNET"] dump.stdout
    expectFailure "linked manifest dropped CAMERA" (NativeInputs.requireAndroidPermissions #["android.permission.CAMERA"] dump.stdout)
    IO.println "actual aapt2 linked-manifest permissions: positive INTERNET and missing CAMERA rejection passed"
  -- A real, exact upstream library is optional for offline unit runs; online acceptance sets this path.
  if let some sdk := ← IO.getEnv "LAKEPORT_NATIVE_TEST_GSON" then
    Toolchain.copyFileVerified sdk (work / "gson.jar")
    let sdkHash ← Ffi.sha256File (work / "gson.jar").toString
    let artifact := Lean.Json.mkObj [("coordinate", .str "com.google.code.gson:gson:2.11.0"),
      ("origin", .str "https://repo.maven.apache.org/maven2/com/google/code/gson/gson/2.11.0/gson-2.11.0.jar"),
      ("kind", .str "jar"), ("path", .str "gson.jar"), ("sha256", .str sdkHash)]
    writeConfig "android" (Lean.Json.mkObj [("artifacts", .arr #[artifact])])
    let staged ← NativeInputs.stageAndroid #[plugin] (work / "staged")
    if staged.jars.size != 1 then throw <| IO.userError "SDK jar not staged"
    IO.FS.writeFile (work / "SdkConsumer.java") "import com.google.gson.JsonParser; public final class SdkConsumer { public static void main(String[] args) { if (JsonParser.parseString(\"{\\\"value\\\":42}\").getAsJsonObject().get(\"value\").getAsInt() != 42) throw new AssertionError(); System.out.println(\"Gson SDK executed: 42\"); } }"
    run "javac" #["--release", "11", "-cp", staged.jars[0]!.toString, "-d", work.toString, (work / "SdkConsumer.java").toString]
    run "java" #["-cp", work.toString ++ ":" ++ staged.jars[0]!.toString, "SdkConsumer"]
    let bad := Lean.Json.mkObj [("coordinate", .str "com.google.code.gson:gson:2.10.0"),
      ("origin", .str "fixture"), ("kind", .str "jar"), ("path", .str "gson.jar"), ("sha256", .str sdkHash)]
    writeConfig "android" (Lean.Json.mkObj [("artifacts", .arr #[artifact, bad])])
    expectFailure "version conflict" (NativeInputs.stageAndroid #[plugin] (work / "bad-staged"))
    let missing := Lean.Json.mkObj [("coordinate", .str "test:missing:1"),
      ("origin", .str "fixture"), ("kind", .str "jar"), ("path", .str "gson.jar"), ("sha256", .str sdkHash),
      ("requires", .arr #[.str "test:absent:1"]) ]
    writeConfig "android" (Lean.Json.mkObj [("artifacts", .arr #[missing])])
    expectFailure "transitive missing" (NativeInputs.stageAndroid #[plugin] (work / "bad-transitive"))

  -- v2 Native Dependencies Pipeline Unit Tests
  testSchema
  testXmlMerge
  testAppleMerge
  testLockfile work
  testLocalMavenAndAar work
  testAppleResolver
  testDesktopResolver work
  testGradleAndSwiftPmDelegation work

  IO.println "native inputs: v1 compatibility + v2 schema, XML/plist/privacy mergers, Maven/AAR, Gradle/SwiftPM delegation, Apple XCFramework/SwiftPM & Desktop checks passed"

end LakeportCli.TestNativeInputs
