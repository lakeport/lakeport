import LakeportCli.ApkPackager
import LakeportCli.NativeInputs
import LakeportCli.LpCss
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.NativeOpt

namespace LakeportCli.IosPackager

structure IosBuildSpec where
  appName : String
  bundleId : String
  title : String
  minIos : String := "17.0"
  archs : Array String := #["arm64", "x86_64"]
  lpcss : System.FilePath
  generatedCDir : Option System.FilePath := none
  rootSymbol : Option String := none
  hostEpoch : Array Nat := #[42, 1, 1]
  nodeCapacity : Nat := 65536
  appAssetsDir : Option System.FilePath := none
  plugins : Array PluginConfig := #[]
  outApp : System.FilePath
  installUdid : Option String := none
  release : Bool := false
  distribute : Bool := false
  signingIdentity : Option String := none
  provisioningProfile : Option System.FilePath := none
  teamId : Option String := none
  projectRoot : Option System.FilePath := none
  allowNetworkResolve : Bool := false
  packageFormat : Option String := none
  deriving Repr, Inhabited

private def isSafeRelApplePath (rel : String) : Bool :=
  !rel.isEmpty && !rel.startsWith "/" &&
  !(rel.splitOn "/").any (fun s => s.isEmpty || s == "." || s == "..") &&
  (rel.splitOn "\\").length == 1

/-- Verify a relocatable `lakeport.apple-runtime/1` slice directory under `<appleRoot>/<slice>/`.
    Returns `(sliceDir, hasPrebuiltFramework, verifiedJson)`. -/
def verifyAppleRuntimeSlice (appleRoot : System.FilePath) (slice : String) (platformSuffix : String) :
    IO (System.FilePath × Bool × Lean.Json) := do
  let sliceDir := appleRoot / slice
  let recPath := sliceDir / "receipt.json"
  if !(← recPath.pathExists) then
    throw <| IO.userError s!"missing Apple runtime receipt: {recPath}"
  let recJson ← Toolchain.loadJson recPath
  let schema := (recJson.getObjValAs? String "schema").toOption.getD ""
  if schema != "lakeport.apple-runtime/1" then
    throw <| IO.userError s!"unsupported Apple runtime receipt schema '{schema}' in {recPath} (expected 'lakeport.apple-runtime/1')"
  if let .ok recSlice := recJson.getObjValAs? String "slice" then
    if recSlice != slice then
      throw <| IO.userError s!"apple-runtime/1 receipt slice mismatch in {recPath}: got '{recSlice}', expected '{slice}'"
  let filesObj ← match recJson.getObjVal? "files" with
    | .ok (.obj kvs) => pure (Lean.Json.obj kvs)
    | _ => throw <| IO.userError s!"invalid apple-runtime/1 receipt {recPath}: missing 'files' object"
  let mut verifiedCount : Nat := 0
  let mut fileNames : Array String := #[]
  for (rel, val) in jsonObjToArray filesObj do
    if !isSafeRelApplePath rel then
      throw <| IO.userError s!"apple-runtime/1 receipt {recPath} contains unsafe path '{rel}'"
    let some wantSha := val.getStr?.toOption
      | throw <| IO.userError s!"apple-runtime/1 receipt {recPath} has non-string sha256 for '{rel}'"
    if !Toolchain.isValidLockSha256 wantSha then
      throw <| IO.userError s!"apple-runtime/1 receipt {recPath} has invalid sha256 for '{rel}'"
    let fp := sliceDir / rel
    if !(← fp.pathExists) then
      throw <| IO.userError s!"missing apple-runtime/1 file: {fp}"
    let actualSha ← Ffi.sha256File fp.toString
    if actualSha.toLower != wantSha.toLower then
      throw <| IO.userError s!"apple-runtime/1 SHA-256 mismatch for {fp}: got {actualSha}, expected {wantSha}"
    verifiedCount := verifiedCount + 1
    fileNames := fileNames.push rel
  for req in #[
    s!"libInit_{platformSuffix}.a",
    s!"libleanrt_{platformSuffix}.a",
    s!"libStd_{platformSuffix}.a",
    "libuv.a",
    "include/lean/lean.h",
    "include/githash.h"
  ] do
    if !fileNames.contains req then
      throw <| IO.userError s!"apple-runtime/1 receipt {recPath} missing required entry '{req}'"
  -- Check optional prebuilt framework archive + its receipt if present
  let fwName := s!"libLakeportFramework_{platformSuffix}.a"
  let fwPath := sliceDir / fwName
  let fwRecPath := sliceDir / (fwName ++ ".receipt.json")
  let mut hasPrebuiltFw := false
  let mut fwShaOpt : Option String := none
  if ← fwPath.pathExists then
    let actualFwSha ← Ffi.sha256File fwPath.toString
    if ← fwRecPath.pathExists then
      let fwRec ← Toolchain.loadJson fwRecPath
      let fwSchema := (fwRec.getObjValAs? String "schema").toOption.getD ""
      if fwSchema != "lakeport.apple-framework/1" then
        throw <| IO.userError s!"unsupported Apple framework receipt schema '{fwSchema}' in {fwRecPath}"
      let some wantFwSha := (fwRec.getObjValAs? String "archive_sha256").toOption
        | throw <| IO.userError s!"apple-framework/1 receipt {fwRecPath} missing archive_sha256"
      if actualFwSha.toLower != wantFwSha.toLower then
        throw <| IO.userError s!"apple-framework/1 SHA-256 mismatch for {fwPath}: got {actualFwSha}, expected {wantFwSha}"
    hasPrebuiltFw := true
    fwShaOpt := some actualFwSha
  let summary := Lean.Json.mkObj [
    ("schema", .str "lakeport.apple-runtime/1"),
    ("slice", .str slice),
    ("dir", .str sliceDir.toString),
    ("verified_files", .num verifiedCount),
    ("prebuilt_framework", .bool hasPrebuiltFw),
    ("prebuilt_framework_sha256", match fwShaOpt with | some s => .str s | none => .null)
  ]
  return (sliceDir, hasPrebuiltFw, summary)


private def sanitizeExecName (s : String) : String :=
  let chars := s.toList.filter fun c => c.toNat < 128 && (c.isAlphanum || c == '_')
  let out := String.ofList chars
  if out.isEmpty then "LakeportApp" else out

private def sanitizeSlug (s : String) : String :=
  let chars := s.toList.filter fun c => c.toNat < 128 && (c.isAlphanum || c == '_' || c == '-')
  let out := String.ofList chars
  if out.isEmpty then "ios-app" else out

private def xmlEscape (s : String) : String :=
  ((((s.replace "&" "&amp;").replace "<" "&lt;").replace ">" "&gt;").replace "\"" "&quot;").replace "'" "&apos;"

private def readU16LE (ba : ByteArray) (off : Nat) : Nat :=
  (ba.get! off).toNat + ((ba.get! (off + 1)).toNat <<< 8)

private def readU32LE (ba : ByteArray) (off : Nat) : Nat :=
  (ba.get! off).toNat +
  ((ba.get! (off + 1)).toNat <<< 8) +
  ((ba.get! (off + 2)).toNat <<< 16) +
  ((ba.get! (off + 3)).toNat <<< 24)

private def verifyLpcss (path : System.FilePath) : IO Unit := do
  if !(← path.pathExists) then
    throw <| IO.userError s!"missing .lpcss bundle: {path}"
  let ba ← IO.FS.readBinFile path
  if ba.size < 24 then
    throw <| IO.userError s!".lpcss bundle too small (< 24 bytes): {path}"
  let magic := readU32LE ba 0
  let ver   := readU16LE ba 4
  let flags := readU16LE ba 6
  let resv  := readU32LE ba 20
  if magic != 0x5343504C || ver != 1 || !LpCss.nativeReaderAccepts flags || ((flags &&& 1) == 0 && resv != 0) then
    throw <| IO.userError s!"invalid .lpcss v1 header: {path}"
  match LpCss.decode ba with
  | .error e => throw <| IO.userError s!"invalid .lpcss bundle {path}: {e}"
  | .ok _ => pure ()

private partial def collectFilesWithExt (root : System.FilePath) (ext : String) : IO (Array System.FilePath) := do
  let rec go (dir : System.FilePath) (acc : Array System.FilePath) : IO (Array System.FilePath) := do
    if !(← dir.pathExists) then return acc
    let entries ← dir.readDir
    let mut cur := acc
    for e in entries do
      let p := e.path
      if ← p.isDir then
        cur ← go p cur
      else if e.fileName.endsWith ext then
        cur := cur.push p
    return cur
  let files ← go root #[]
  return files.qsort fun a b => Toolchain.byteLt a.toString b.toString

private def copyTopLevelMatching (srcDir dstDir : System.FilePath) (exts : Array String) : IO Unit := do
  if !(← srcDir.pathExists) then
    throw <| IO.userError s!"missing native source directory: {srcDir}"
  IO.FS.createDirAll dstDir
  let entries ← srcDir.readDir
  for e in entries do
    let p := e.path
    if !(← p.isDir) then
      if exts.any fun ext => e.fileName.endsWith ext then
        Toolchain.copyFileVerified p (dstDir / e.fileName)

private def findSubstrBool (s pat : String) : Bool :=
  (s.splitOn pat).length >= 2

private def fontMetadata (fileName : String) : (Array String × Nat × Bool) :=
  let stem :=
    if fileName.endsWith ".ttf" then String.ofList (fileName.toList.dropLast.dropLast.dropLast.dropLast)
    else if fileName.endsWith ".otf" then String.ofList (fileName.toList.dropLast.dropLast.dropLast.dropLast)
    else fileName
  let lower := stem.toLower
  let italic := findSubstrBool lower "italic" || findSubstrBool lower "oblique"
  let weight : Nat :=
    if findSubstrBool lower "black" then 900
    else if findSubstrBool lower "extrabold" then 800
    else if findSubstrBool lower "semibold" || findSubstrBool lower "demibold" then 600
    else if findSubstrBool lower "bold" then 700
    else if findSubstrBool lower "medium" then 500
    else if findSubstrBool lower "extralight" then 200
    else if findSubstrBool lower "light" then 300
    else if findSubstrBool lower "thin" then 100
    else 400
  let famPart := (stem.splitOn "-")[0]?.getD stem
  let family := if (strTrim famPart).isEmpty then stem else strTrim famPart
  (#[family], weight, italic)

private def stageGeneratedC
    (stageGenDir : System.FilePath)
    (genDir : System.FilePath)
    (rootSymOpt : Option String) : IO (String × Array String) := do
  if !(← genDir.pathExists) then
    throw <| IO.userError s!"generatedCDir does not exist: {genDir}"
  IO.FS.createDirAll stageGenDir
  let mut cFiles : Array System.FilePath := #[]
  let manifestPath := genDir / "manifest.json"
  if ← manifestPath.pathExists then
    let mj ← Toolchain.loadJson manifestPath
    if let .ok (.arr srcs) := mj.getObjVal? "sources" then
      for s in srcs do
        let isRt := (s.getObjValAs? Bool "runtime").toOption.getD true
        if isRt then
          if let .ok relC := s.getObjValAs? String "c" then
            let p := genDir / relC
            if ← p.pathExists then cFiles := cFiles.push p
  if cFiles.isEmpty then
    let direct ← collectFilesWithExt genDir ".c"
    let nonW32 := direct.filter fun p => !(p.toString.endsWith ".w32.c")
    cFiles := if !nonW32.isEmpty then nonW32 else direct
  if cFiles.isEmpty then
    throw <| IO.userError s!"no .c files found in generatedCDir: {genDir}"

  let mut hasAbi5Exports := false
  let mut initSyms : Array String := #[]
  let mut stagedBaseNames : Array String := #[]
  let mut idx : Nat := 0
  for cf in cFiles do
    let txt ← IO.FS.readFile cf
    if findSubstrBool txt "lakeport_create(" && findSubstrBool txt "lakeport_step(" then
      hasAbi5Exports := true
    for line in txt.splitOn "\n" do
      let t := strTrim line
      if findSubstrBool t "lean_object* initialize_" && findSubstrBool t "(uint8_t" && t.endsWith "{" then
        let afterInit := (t.splitOn "initialize_")[1]!
        let modPart := (afterInit.splitOn "(")[0]!
        let sym := "initialize_" ++ strTrim modPart
        if !initSyms.contains sym then
          initSyms := initSyms.push sym
    let baseName := cf.fileName.getD s!"mod_{idx}.c"
    stagedBaseNames := stagedBaseNames.push baseName
    Toolchain.copyFileVerified cf (stageGenDir / s!"{idx}_{baseName}")
    idx := idx + 1

  if hasAbi5Exports then
    let rawSym := rootSymOpt.getD "initialize_LakeportAppRoot"
    let rootInit :=
      if rawSym.startsWith "initialize_" && initSyms.contains rawSym then rawSym
      else if initSyms.contains ("initialize_" ++ rawSym) then "initialize_" ++ rawSym
      else if initSyms.contains "initialize_LakeportAppRoot" then "initialize_LakeportAppRoot"
      else if rawSym.startsWith "initialize_" then rawSym
      else "initialize_" ++ rawSym
    pure (rootInit, stagedBaseNames)
  else
    throw <| IO.userError "generated C must include the Lean application root exporting lakeport_create and lakeport_step; run lakeport build for this target first"

private def renderInfoPlist
    (displayTitle execName bundleId minIos : String)
    (archs fontNames : Array String) : String :=
  let reqCaps := if archs == #["arm64"] then "    <string>arm64</string>\n" else ""
  let uiFontsBlock :=
    if fontNames.isEmpty then ""
    else
      let items := "\n".intercalate (fontNames.toList.map fun fn => s!"    <string>fonts/{xmlEscape fn}</string>")
      s!"  <key>UIAppFonts</key>\n  <array>\n{items}\n  </array>\n"
  s!"<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">
<plist version=\"1.0\">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>{xmlEscape displayTitle}</string>
  <key>CFBundleExecutable</key>
  <string>{xmlEscape execName}</string>
  <key>CFBundleIdentifier</key>
  <string>{xmlEscape bundleId}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>{xmlEscape displayTitle}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSRequiresIPhoneOS</key>
  <true/>
  <key>MinimumOSVersion</key>
  <string>{xmlEscape minIos}</string>
  <key>UIApplicationSceneManifest</key>
  <dict>
    <key>UIApplicationSupportsMultipleScenes</key>
    <false/>
    <key>UISceneConfigurations</key>
    <dict>
      <key>UIWindowSceneSessionRoleApplication</key>
      <array>
        <dict>
          <key>UISceneConfigurationName</key>
          <string>Default Configuration</string>
          <key>UISceneDelegateClassName</key>
          <string>{xmlEscape execName}.LakeportSceneDelegate</string>
        </dict>
      </array>
    </dict>
  </dict>
  <key>UIDeviceFamily</key>
  <array>
    <integer>1</integer>
    <integer>2</integer>
  </array>
  <key>UILaunchScreen</key>
  <dict/>
  <key>UIRequiredDeviceCapabilities</key>
  <array>
{reqCaps}  </array>
  <key>UISupportedInterfaceOrientations</key>
  <array>
    <string>UIInterfaceOrientationPortrait</string>
    <string>UIInterfaceOrientationLandscapeLeft</string>
    <string>UIInterfaceOrientationLandscapeRight</string>
  </array>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key>
      <string>{xmlEscape bundleId}</string>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>lakeport</string>
      </array>
    </dict>
  </array>
  <key>NSAppTransportSecurity</key>
  <dict>
    <key>NSAllowsArbitraryLoads</key>
    <true/>
  </dict>
{uiFontsBlock}</dict>
</plist>
"

private def renderAppleFrameworkFlags (fws : Array String) : String :=
  let parts := fws.toList.filterMap fun raw =>
    let f := strTrim raw
    if f.isEmpty then none
    else if f.startsWith "weak:" then
      let nm := strTrim (strDrop f 5)
      if nm.isEmpty then none else some s!"-Xlinker -weak_framework -Xlinker {nm}"
    else
      some s!"-framework {f}"
  if parts.isEmpty then "" else " " ++ " ".intercalate parts

private def renderAppleLibFlags (libs : Array String) : String :=
  let parts := libs.toList.filterMap fun raw =>
    let s := strTrim raw
    if s.isEmpty then none
    else if s.startsWith "-" then some s
    else some s!"-l{s}"
  if parts.isEmpty then "" else " " ++ " ".intercalate parts

private def shellSingleQuote (s : String) : String :=
  "'" ++ (s.replace "'" "'\\''") ++ "'"

private def renderXcframeworkSwiftFlags (xcfs : Array NativeDeps.AppleResolver.StagedXcframework)
    (signingIdentity : Option String := none) :
    (String × String × Array String) := Id.run do
  let signArg := match signingIdentity with
    | some id => shellSingleQuote id
    | none => "-"
  let mut compileFlags : Array String := #[]
  let mut linkFlags : Array String := #[]
  let mut embedLines : Array String := #[]
  let mut needsRpath := false
  for x in xcfs do
    if x.libraryKind == "framework" then
      compileFlags := compileFlags.push s!"-F $RDIR/{x.stagedSliceRelDir}"
      linkFlags := linkFlags.push s!"-framework {x.libraryName}"
      let fwSrc := s!"$RDIR/{x.stagedSliceRelDir}/{x.slice.libraryPath}"
      let fwBin := s!"{fwSrc}/{x.libraryName}"
      if x.embed then
        needsRpath := true
        embedLines := embedLines.push s!"mkdir -p \"$OUT_APP/Frameworks\" && rm -rf \"$OUT_APP/Frameworks/{x.libraryName}.framework\" && cp -R \"{fwSrc}\" \"$OUT_APP/Frameworks/{x.libraryName}.framework\" && codesign --force --sign {signArg} \"$OUT_APP/Frameworks/{x.libraryName}.framework\""
      else
        needsRpath := true
        embedLines := embedLines.push s!"if [ -f \"{fwBin}\" ] && file \"{fwBin}\" | grep -q 'dynamically linked shared library'; then mkdir -p \"$OUT_APP/Frameworks\" && rm -rf \"$OUT_APP/Frameworks/{x.libraryName}.framework\" && cp -R \"{fwSrc}\" \"$OUT_APP/Frameworks/{x.libraryName}.framework\" && codesign --force --sign {signArg} \"$OUT_APP/Frameworks/{x.libraryName}.framework\"; fi"
    else
      if let some hRel := x.headersRelDir then
        compileFlags := compileFlags.push s!"-I $RDIR/{hRel}"
      linkFlags := linkFlags.push s!"$RDIR/{x.stagedSliceRelDir}/{x.libraryName}"
  if needsRpath then
    linkFlags := linkFlags.push "-Xlinker -rpath -Xlinker @executable_path/Frameworks"
  let cStr := if compileFlags.isEmpty then "" else " " ++ " ".intercalate compileFlags.toList
  let lStr := if linkFlags.isEmpty then "" else " " ++ " ".intercalate linkFlags.toList
  (cStr, lStr, embedLines)

def renderIosBuildScript
    (remoteDir execName minIos : String)
    (archs : Array String)
    (genRootInit : String)
    (release : Bool)
    (hasPlugins : Bool)
    (extraFrameworkFlags : String := "")
    (extraLibFlags : String := "")
    (xcframeworks : Array NativeDeps.AppleResolver.StagedXcframework := #[])
    (hasSwiftPm : Bool := false)
    (appleWorkers : Nat := Build.LeanScheduler.defaultWorkerBudgetPolicy.defaultMax)
    (signingIdentity : Option String := none)
    (hasProvisioningProfile : Bool := false)
    (appleRuntimeDir : Option String := none)
    (usePrebuiltFramework : Bool := false)
    (iosSdk : String := "iphonesimulator")
    (teamId : Option String := none) : String :=
  let boundedWorkers := Nat.max 1 (Nat.min appleWorkers Build.LeanScheduler.defaultWorkerBudgetPolicy.hardMax)
  let archList := " ".intercalate archs.toList
  let cOpt := NativeOpt.nativeOptFlag release
  let swiftOpt := NativeOpt.appleSwiftOptFlags release
  let deadStrip := NativeOpt.appleDeadStripFlags release
  let releaseStrip := if release then "1" else "0"
  let pluginDefine := if hasPlugins then " -DLAKEPORT_HAS_AUTOLINK_PLUGINS" else ""
  let signArg := match signingIdentity with
    | some id => shellSingleQuote id
    | none => "-"
  let appleRtStr := appleRuntimeDir.getD ""
  let slicePrefix := if iosSdk == "iphoneos" then "ios" else "ios-sim"
  let targetSuffix := if iosSdk == "iphoneos" then "" else "-simulator"
  let teamIdStr := teamId.getD ""
  let (xcfCompileFlags, xcfLinkFlags, xcfEmbedLines) := renderXcframeworkSwiftFlags xcframeworks signingIdentity
  let fwBuildLines : List String :=
    if usePrebuiltFramework then [
      "  # 3. Use verified prebuilt framework archive from runtime bundle",
      "  FW_ARCHIVE=\"$RT_DIR/libLakeportFramework_ios.a\"",
      "  if [ ! -f \"$FW_ARCHIVE\" ]; then",
      "    echo \"missing prebuilt iOS framework archive: $FW_ARCHIVE\" >&2",
      "    exit 1",
      "  fi"
    ] else
      NativeOpt.appleFwCacheShellLines "$ADIR" cOpt "  " boundedWorkers
  let spmBuildBlock : List String :=
    if !hasSwiftPm then []
    else [
      "  # 4b. Build staged SwiftPM dependency graph for this simulator slice",
      "  SPM_SWIFT_FLAGS=\"\"",
      "  SPM_LINK_FLAGS=\"\"",
      "  if [ -f \"$RDIR/swiftpm/Package.swift\" ]; then",
      "    SPM_CFG=\"debug\"",
      "    if [ \"$SWIFT_OPT\" != \"-Onone\" ]; then SPM_CFG=\"release\"; fi",
      "    SPM_SCRATCH=\"$WORK/spm-$ARCH\"",
      s!"    swift build -j {boundedWorkers} --package-path \"$RDIR/swiftpm\" --scratch-path \"$SPM_SCRATCH\" \\",
      "      -c \"$SPM_CFG\" --product LakeportSwiftPMDeps \\",
      "      -Xswiftc -sdk -Xswiftc \"$SDK_PATH\" -Xswiftc -target -Xswiftc \"$TARGET\" \\",
      "      -Xcc -isysroot -Xcc \"$SDK_PATH\" -Xcc -target -Xcc \"$TARGET\"",
      "    SPM_BIN=$(swift build --package-path \"$RDIR/swiftpm\" --scratch-path \"$SPM_SCRATCH\" -c \"$SPM_CFG\" --show-bin-path)",
      "    if [ -d \"$SPM_BIN/Modules\" ]; then SPM_SWIFT_FLAGS=\"$SPM_SWIFT_FLAGS -I $SPM_BIN/Modules\"; fi",
      "    SPM_SWIFT_FLAGS=\"$SPM_SWIFT_FLAGS -I $SPM_BIN\"",
      "    if [ -f \"$SPM_BIN/libLakeportSwiftPMDeps.a\" ]; then",
      "      SPM_LINK_FLAGS=\"$SPM_LINK_FLAGS $SPM_BIN/libLakeportSwiftPMDeps.a\"",
      "    fi",
      "    if [ -f \"$RDIR/swiftpm/Package.resolved\" ]; then",
      "      cp \"$RDIR/swiftpm/Package.resolved\" \"$META_DIR/Package.resolved\"",
      "    fi",
      "    SPM_LAST_BIN=\"$SPM_BIN\"",
      "  fi"
    ]
  let spmSwiftUse := if hasSwiftPm then " $SPM_SWIFT_FLAGS" else ""
  let spmLinkUse := if hasSwiftPm then " $SPM_LINK_FLAGS" else ""
  String.intercalate "\n" ([
    "#!/bin/sh",
    "set -eu",
    s!"RDIR=\"{remoteDir}\"",
    s!"EXEC_NAME=\"{execName}\"",
    s!"MIN_IOS=\"{minIos}\"",
    s!"ARCHS=\"{archList}\"",
    s!"GEN_ROOT_INIT=\"{genRootInit}\"",
    s!"SWIFT_OPT=\"{swiftOpt}\"",
    s!"RELEASE_STRIP=\"{releaseStrip}\"",
    s!"APPLE_RUNTIME_DIR=\"{appleRtStr}\"",
    s!"IOS_SDK=\"{iosSdk}\"",
    s!"SLICE_PREFIX=\"{slicePrefix}\"",
    s!"TARGET_SUFFIX=\"{targetSuffix}\"",
    s!"DEVELOPMENT_TEAM=\"{teamIdStr}\"",
    "export DEVELOPMENT_TEAM",
    "SPM_LAST_BIN=\"\"",
    "",
    "mkdir -p \"$RDIR/tmp\"",
    "export TMPDIR=\"$RDIR/tmp\"",
    "SDK_PATH=$(xcrun --sdk \"$IOS_SDK\" --show-sdk-path)",
    "CLANG=$(xcrun --sdk \"$IOS_SDK\" --find clang)",
    "SWIFTC=$(xcrun --sdk \"$IOS_SDK\" --find swiftc)",
    "LIPO=$(xcrun --sdk \"$IOS_SDK\" --find lipo)",
    "VTOOL=$(xcrun --sdk \"$IOS_SDK\" --find vtool)",
    "AR=$(xcrun --sdk \"$IOS_SDK\" --find ar)",
    "NM=$(xcrun --sdk \"$IOS_SDK\" --find nm)",
    "",
    "WORK=\"$RDIR/work\"",
    "OUT_APP=\"$RDIR/out/$EXEC_NAME.app\"",
    "META_DIR=\"$RDIR/out-meta\"",
    "rm -rf \"$WORK\" \"$RDIR/out\" \"$META_DIR\"",
    "mkdir -p \"$WORK\" \"$OUT_APP\" \"$META_DIR\"",
    "",
    "IOS_PKG=\"$RDIR/packages/lakeport-ios\"",
    "C_DIR=\"$IOS_PKG/Sources/CLakeportLP2\"",
    "HOST_DIR=\"$RDIR/packages/lakeport-web/host\"",
    "DEV_DIR=\"$RDIR/packages/lakeport-host/native/dev\"",
    "if [ ! -f \"$C_DIR/include/module.modulemap\" ]; then",
    "  echo \"missing canonical CLakeportLP2 module.modulemap\" >&2",
    "  exit 1",
    "fi",
    "",
    "find_rt_dir() {",
    "  _arch=\"$1\"",
    "  _bundle_slice=\"\"",
    "  if [ -n \"$APPLE_RUNTIME_DIR\" ]; then",
    "    _bundle_slice=\"$APPLE_RUNTIME_DIR/${SLICE_PREFIX}-${_arch}\"",
    "  fi",
    "  for _base in \"$_bundle_slice\" \"/Users/Shared/lakeport-ios-runtime/$_arch\" \"$HOME/lakeport-ios-runtime/$_arch\"; do",
    "    [ -n \"$_base\" ] || continue",
    "    if [ -d \"$_base\" ]; then",
    "      if [ -f \"$_base/libInit_ios.a\" ] || [ -f \"$_base/libInit.a\" ]; then",
    "        if [ -f \"$_base/libStd_ios.a\" ] || [ -f \"$_base/libStd.a\" ]; then",
    "          if [ -f \"$_base/libleanrt_ios.a\" ] || [ -f \"$_base/libleanrt.a\" ]; then",
    "            if [ -f \"$_base/libuv.a\" ] || [ -f \"$_base/uv/libuv.a\" ]; then",
    "              echo \"$_base\"",
    "              return 0",
    "            fi",
    "          fi",
    "        fi",
    "      fi",
    "    fi",
    "  done",
    "  return 1",
    "}",
    "",
    "for _a in $ARCHS; do",
    "  if ! find_rt_dir \"$_a\" >/dev/null 2>&1; then",
    "    echo \"missing Lakeport iOS Lean runtime archives for ${SLICE_PREFIX}-${_a}; install a darwin runtime bundle or configure LAKEPORT_APPLE_RUNTIME_DIR\" >&2",
    "    exit 1",
    "  fi",
    "done",
    "RUNTIME_MODE=\"lean_ios_native_runtime\"",
    "printf '%s\\n' \"$RUNTIME_MODE\" > \"$META_DIR/runtime_mode.txt\"",
    "",
    "SESS_DIR=\"$IOS_PKG/Sources/LakeportIOS/Session\"",
    "SWIFT_SRCS=\"$SESS_DIR/NativeAppConfiguration.swift\"",
    "SWIFT_SRCS=\"$SWIFT_SRCS $SESS_DIR/NativeRuntimeClient.swift\"",
    "SWIFT_SRCS=\"$SWIFT_SRCS $SESS_DIR/NativeElementEvent.swift\"",
    "SWIFT_SRCS=\"$SWIFT_SRCS $SESS_DIR/NativeFrame.swift\"",
    "SWIFT_SRCS=\"$SWIFT_SRCS $SESS_DIR/NativeRuntimeSession.swift\"",
    "SWIFT_SRCS=\"$SWIFT_SRCS $SESS_DIR/NativeTextProvider.swift\"",
    "SWIFT_SRCS=\"$SWIFT_SRCS $SESS_DIR/NativeFontFamilies.swift\"",
    "SWIFT_SRCS=\"$SWIFT_SRCS $SESS_DIR/NativePaintAssets.swift\"",
    "SWIFT_SRCS=\"$SWIFT_SRCS $SESS_DIR/NativeCoreGraphicsFrame.swift\"",
    "SWIFT_SRCS=\"$SWIFT_SRCS $SESS_DIR/NativeSceneDescriptors.swift\"",
    "SWIFT_SRCS=\"$SWIFT_SRCS $SESS_DIR/NativeDisplayClock.swift\"",
    "SWIFT_SRCS=\"$SWIFT_SRCS $SESS_DIR/NativeBitmapRasterizer.swift\"",
    "SWIFT_SRCS=\"$SWIFT_SRCS $SESS_DIR/NativeHybridOverlayHost.swift\"",
    "SWIFT_SRCS=\"$SWIFT_SRCS $SESS_DIR/NativeGestureCoordinator.swift\"",
    "SWIFT_SRCS=\"$SWIFT_SRCS $SESS_DIR/NativeAccessibilityBridge.swift\"",
    "SWIFT_SRCS=\"$SWIFT_SRCS $SESS_DIR/NativeBitmapSurface.swift\"",
    "SWIFT_SRCS=\"$SWIFT_SRCS $SESS_DIR/NativeAppKitSurface.swift\"",
    "SWIFT_SRCS=\"$SWIFT_SRCS $SESS_DIR/NativeCoreTextBackend.swift\"",
    "SWIFT_SRCS=\"$SWIFT_SRCS $SESS_DIR/NativeCoreTextFonts.swift\"",
    "if [ -d \"$RDIR/plugins-swift\" ]; then",
    "  PLUGIN_SWIFT_SRCS=$(find \"$RDIR/plugins-swift\" -name '*.swift' | LC_ALL=C sort)",
    "  if [ -n \"$PLUGIN_SWIFT_SRCS\" ]; then",
    "    SWIFT_SRCS=\"$SWIFT_SRCS $PLUGIN_SWIFT_SRCS\"",
    "  fi",
    "fi",
    "APP_MAIN=\"$IOS_PKG/AppShell/LakeportNativeSimAppMain.swift\"",
    "",
    "SLICE_BINS=\"\"",
    "for ARCH in $ARCHS; do",
    "  TARGET=\"${ARCH}-apple-ios${MIN_IOS}${TARGET_SUFFIX}\"",
    "  ADIR=\"$WORK/slice-$ARCH\"",
    "  mkdir -p \"$ADIR/fw\" \"$ADIR/gen\" \"$ADIR/core\"",
    "  RT_DIR=$(find_rt_dir \"$ARCH\")",
    "  LEAN_INC_FLAGS=\"\"",
    "  if [ -d \"$RT_DIR/include\" ]; then LEAN_INC_FLAGS=\"$LEAN_INC_FLAGS -I$RT_DIR/include\"; fi",
    "  if [ -d \"$RT_DIR/gen_include\" ]; then LEAN_INC_FLAGS=\"$LEAN_INC_FLAGS -I$RT_DIR/gen_include\"; fi",
    "  if [ -d \"$RT_DIR/../include\" ]; then LEAN_INC_FLAGS=\"$LEAN_INC_FLAGS -I$RT_DIR/../include\"; fi",
    "  if [ -d \"$HOME/lakeport-native-runtime/ios435/include\" ]; then LEAN_INC_FLAGS=\"$LEAN_INC_FLAGS -I$HOME/lakeport-native-runtime/ios435/include\"; fi",
    "  LEAN_INC_FLAGS=\"$LEAN_INC_FLAGS -I$RDIR/lean-include\"",
    "",
    "  # 1. Compile ABI5 Lean instance runtime & module API table",
    "  # shellcheck disable=SC2086",
    s!"  \"$CLANG\" -target \"$TARGET\" -isysroot \"$SDK_PATH\" {cOpt} -ffunction-sections -fdata-sections -std=c11 -D_DARWIN_C_SOURCE=1 \\",
    "    -Wall -Wextra -Wno-unused-function -I\"$HOST_DIR\" $LEAN_INC_FLAGS \"-DLP_ROOT_INIT=$GEN_ROOT_INIT\" \\",
    "    -c \"$HOST_DIR/lakeport_runtime.c\" -o \"$ADIR/core/000_lakeport_runtime.o\"",
    "  # shellcheck disable=SC2086",
    s!"  \"$CLANG\" -target \"$TARGET\" -isysroot \"$SDK_PATH\" {cOpt} -ffunction-sections -fdata-sections -std=c11 -D_DARWIN_C_SOURCE=1 \\",
    "    -Wall -Wextra -Werror $LEAN_INC_FLAGS \\",
    "    -c \"$DEV_DIR/runtime_module.c\" -o \"$ADIR/core/001_runtime_module.o\"",
    "",
    "  # 2. Compile canonical CLakeportLP2 shared C11 engine (strict -Werror)",
    "  CORE_OBJS=\"$ADIR/core/000_lakeport_runtime.o $ADIR/core/001_runtime_module.o\"",
    "  if [ -f \"$DEV_DIR/module_loader.c\" ]; then",
    s!"    \"$CLANG\" -target \"$TARGET\" -isysroot \"$SDK_PATH\" {cOpt} -ffunction-sections -fdata-sections -std=c11 -D_DARWIN_C_SOURCE=1 \\",
    "      -Wall -Wextra -Werror $LEAN_INC_FLAGS -c \"$DEV_DIR/module_loader.c\" -o \"$ADIR/core/001b_module_loader.o\"",
    "    CORE_OBJS=\"$CORE_OBJS $ADIR/core/001b_module_loader.o\"",
    "  fi",
    "  CIDX=2",
    "  for CSRC in \\",
    "      \"$C_DIR/native_instance.c\" \\",
    "      \"$C_DIR/native_model.c\" \\",
    "      \"$C_DIR/shared/layout_native.c\" \\",
    "      \"$C_DIR/shared/lp2_wire_native.c\" \\",
    "      \"$C_DIR/shared/lpcss_native.c\" \\",
    "      \"$C_DIR/shared/lp_native_pure.c\" \\",
    "      \"$C_DIR/shared/native_style_engine.c\" \\",
    "      \"$C_DIR/shared/native_text.c\" \\",
    "      \"$C_DIR/shared/web_host.c\" \\",
    "      \"$C_DIR/shared/web_projection.c\"; do",
    "    COBJ=\"$ADIR/core/core_${CIDX}.o\"",
    s!"    \"$CLANG\" -target \"$TARGET\" -isysroot \"$SDK_PATH\" {cOpt} -ffunction-sections -fdata-sections -std=c11 -D_DARWIN_C_SOURCE=1 \\",
    "      -Wall -Wextra -Werror -I\"$C_DIR/include\" -c \"$CSRC\" -o \"$COBJ\"",
    "    CORE_OBJS=\"$CORE_OBJS $COBJ\"",
    "    CIDX=$((CIDX + 1))",
    "  done",
    ""
  ] ++ fwBuildLines ++ [
    "",
    "  # 4. Compile generated application Lean C files in parallel",
    "  GEN_LIST=\"$ADIR/gen_sources.txt\"",
    "  find \"$RDIR/gen-c\" -maxdepth 1 -name '*.c' | LC_ALL=C sort > \"$GEN_LIST\"",
    "  cat > \"$ADIR/compile_gen.sh\" <<GENEOF",
    "#!/bin/sh",
    "set -eu",
    "SRC=\"\\$1\"",
    "BASE=\\$(basename \"\\$SRC\" .c)",
    s!"\"$CLANG\" -target \"$TARGET\" -isysroot \"$SDK_PATH\" {cOpt} -ffunction-sections -fdata-sections -w $LEAN_INC_FLAGS -c \"\\$SRC\" -o \"$ADIR/gen/\\$\{BASE}.o\"",
    "GENEOF",
    "  chmod 755 \"$ADIR/compile_gen.sh\"",
    s!"  NCPU={boundedWorkers}",
    "  xargs -P \"$NCPU\" -n 1 \"$ADIR/compile_gen.sh\" < \"$GEN_LIST\"",
    "  GEN_OBJS=$(find \"$ADIR/gen\" -maxdepth 1 -name '*.o' | LC_ALL=C sort)",
    ""
  ] ++ spmBuildBlock ++ [
    "  # 5. Link upstream Lean 4.35 runtime archives + verified framework archive + Swift 6 UIKit host",
    "  A_STD=\"$RT_DIR/libStd_ios.a\"",
    "  [ -f \"$A_STD\" ] || A_STD=\"$RT_DIR/libStd.a\"",
    "  A_INIT=\"$RT_DIR/libInit_ios.a\"",
    "  [ -f \"$A_INIT\" ] || A_INIT=\"$RT_DIR/libInit.a\"",
    "  A_LEANRT=\"$RT_DIR/libleanrt_ios.a\"",
    "  [ -f \"$A_LEANRT\" ] || A_LEANRT=\"$RT_DIR/libleanrt.a\"",
    "  A_UV=\"$RT_DIR/libuv.a\"",
    "  [ -f \"$A_UV\" ] || A_UV=\"$RT_DIR/uv/libuv.a\""
  ] ++ NativeOpt.appleInitTreeshakeShellLines "$ADIR" cOpt "  " ++ [
    s!"  LINK_EXTRA=\"$TS_OBJ $FW_ARCHIVE $A_STD $A_INIT $A_LEANRT $A_UV{spmLinkUse}{xcfLinkFlags}{extraLibFlags} -lc++ -lpthread -lm\"",
    "",
    "  SBIN=\"$ADIR/$EXEC_NAME\"",
    "  # shellcheck disable=SC2086",
    "  \"$SWIFTC\" -target \"$TARGET\" -sdk \"$SDK_PATH\" -module-cache-path \"$WORK/module-cache\" \\",
    s!"    -swift-version 6 -strict-concurrency=complete -warnings-as-errors $SWIFT_OPT{deadStrip} -j {boundedWorkers} \\",
    s!"    -module-name \"$EXEC_NAME\" -I \"$C_DIR/include\"{spmSwiftUse}{xcfCompileFlags}{pluginDefine} \\",
    s!"    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework CoreText -framework ImageIO -framework Foundation -framework CryptoKit{extraFrameworkFlags} \\",
    "    $SWIFT_SRCS \"$APP_MAIN\" $CORE_OBJS $GEN_OBJS $LINK_EXTRA -o \"$SBIN\"",
    "",
    "  # 6. Post-link symbol gate: require modern ABI5 native runtime, forbid retired lp2i/legacy symbols",
    "  SYMS=\"$ADIR/symbols.txt\"",
    "  \"$NM\" -gU \"$SBIN\" > \"$SYMS\"",
    "  for REQ in _lp_dev_module_api _lakeport_create _lakeport_step _lp_native_frame_build _lpam_create _lpai_open; do",
    "    if ! grep -Fq \"$REQ\" \"$SYMS\"; then",
    "      echo \"linked iOS binary ($ARCH) missing required modern runtime symbol: $REQ\" >&2",
    "      exit 1",
    "    fi",
    "  done",
    "  for FORBID in _lp2i_ LpstIosDemoRoot CssCascadeResolver LakeportViewController; do",
    "    if grep -Fq \"$FORBID\" \"$SYMS\"; then",
    "      echo \"linked iOS binary ($ARCH) contains retired legacy symbol: $FORBID\" >&2",
    "      exit 1",
    "    fi",
    "  done",
    "  if [ \"$RELEASE_STRIP\" = \"1\" ]; then",
    "    strip -x \"$SBIN\" || true",
    "  fi",
    "  SLICE_BINS=\"$SLICE_BINS $SBIN\"",
    "done",
    "printf 'verified\\n' > \"$META_DIR/symbols_verified.txt\"",
    "",
    "FINAL_BIN=\"$OUT_APP/$EXEC_NAME\"",
    "SLICE_COUNT=$(printf '%s\\n' $SLICE_BINS | wc -w | tr -d ' ')",
    "if [ \"$SLICE_COUNT\" = \"1\" ]; then",
    "  # shellcheck disable=SC2086",
    "  cp $SLICE_BINS \"$FINAL_BIN\"",
    "else",
    "  # shellcheck disable=SC2086",
    "  \"$LIPO\" -create $SLICE_BINS -output \"$FINAL_BIN\"",
    "fi",
    "chmod 755 \"$FINAL_BIN\"",
    "",
    "cp \"$RDIR/bundle.lpcss\" \"$OUT_APP/bundle.lpcss\"",
    "cp \"$RDIR/lakeport-app.json\" \"$OUT_APP/lakeport-app.json\"",
    "cp \"$RDIR/Info.plist\" \"$OUT_APP/Info.plist\"",
    "if [ -f \"$RDIR/PrivacyInfo.xcprivacy\" ]; then",
    "  cp \"$RDIR/PrivacyInfo.xcprivacy\" \"$OUT_APP/PrivacyInfo.xcprivacy\"",
    "  plutil -lint \"$OUT_APP/PrivacyInfo.xcprivacy\" >/dev/null",
    "fi",
    "if [ -d \"$RDIR/resource-bundles\" ]; then",
    "  for RB in \"$RDIR\"/resource-bundles/*; do",
    "    if [ -e \"$RB\" ]; then",
    "      cp -R \"$RB\" \"$OUT_APP/\"",
    "    fi",
    "  done",
    "fi",
    "if [ -n \"$SPM_LAST_BIN\" ] && [ -d \"$SPM_LAST_BIN\" ]; then",
    "  for SB in \"$SPM_LAST_BIN\"/*.bundle; do",
    "    if [ -e \"$SB\" ]; then",
    "      cp -R \"$SB\" \"$OUT_APP/\"",
    "    fi",
    "  done",
    "fi",
    "if [ -d \"$RDIR/fonts\" ]; then",
    "  mkdir -p \"$OUT_APP/fonts\"",
    "  for TF in \"$RDIR\"/fonts/*.ttf \"$RDIR\"/fonts/*.otf; do",
    "    if [ -f \"$TF\" ]; then",
    "      cp \"$TF\" \"$OUT_APP/fonts/\"",
    "    fi",
    "  done",
    "fi",
    "if [ -d \"$RDIR/assets\" ]; then",
    "  cp -R \"$RDIR/assets\" \"$OUT_APP/assets\"",
    "fi"
  ] ++ xcfEmbedLines.toList ++ (if hasProvisioningProfile then [
    "if [ ! -f \"$RDIR/embedded.mobileprovision\" ]; then",
    "  echo \"missing staged embedded.mobileprovision for --distribute iOS build\" >&2",
    "  exit 1",
    "fi",
    "cp \"$RDIR/embedded.mobileprovision\" \"$OUT_APP/embedded.mobileprovision\""
  ] else []) ++ [
    "",
    "plutil -lint \"$OUT_APP/Info.plist\" >/dev/null",
    "if [ -f \"$RDIR/assets/lakeport-signing.entitlements\" ]; then",
    s!"  codesign --force --sign {signArg} --entitlements \"$RDIR/assets/lakeport-signing.entitlements\" \"$OUT_APP\"",
    "else",
    s!"  codesign --force --sign {signArg} \"$OUT_APP\"",
    "fi",
    "\"$LIPO\" -archs \"$FINAL_BIN\" > \"$META_DIR/archs.txt\"",
    "\"$VTOOL\" -show-build \"$FINAL_BIN\" > \"$META_DIR/vtool.txt\" || true",
    ""
  ])

private def runCmdChecked (cmd : String) (args : Array String) (tmpDir : System.FilePath) : IO String := do
  let envVars : Array (String × Option String) := #[
    ("TMPDIR", some tmpDir.toString),
    ("TEMP", some tmpDir.toString),
    ("TMP", some tmpDir.toString),
    ("LC_ALL", some "C")
  ]
  let res ← IO.Process.output { cmd, args, env := envVars }
  if res.exitCode != 0 then
    throw <| IO.userError s!"IosPackager command '{cmd}' failed (exit {res.exitCode}):\n{strTake (res.stdout ++ res.stderr) 4000}"
  pure res.stdout

/-- Fail-closed signing validator for iOS `--release` and `--distribute` builds.
    Refuses ad-hoc `codesign --sign -` and requires a real signing identity and provisioning profile.
    Simulator/dev builds (without `--release`/`--distribute`) may ad-hoc sign. -/
def validateDistribution (spec : IosBuildSpec) : IO (Option (String × System.FilePath)) := do
  let idOpt := spec.signingIdentity.map strTrim |>.filter (fun s => !s.isEmpty)
  let profileOpt := spec.provisioningProfile.filter (fun p => !(strTrim p.toString).isEmpty)
  if !spec.release && !spec.distribute then
    if let some p := profileOpt then
      if !(← p.pathExists) then
        throw <| IO.userError s!"iOS provisioning profile does not exist: {p}"
    return none
  -- Expo-style: --release without an identity is an optimized ad-hoc (simulator/dev) build;
  -- only --distribute requires a real identity and profile.
  if !spec.distribute && idOpt.isNone then
    if let some p := profileOpt then
      if !(← p.pathExists) then
        throw <| IO.userError s!"iOS provisioning profile does not exist: {p}"
    IO.eprintln "lakeport build ios --release: no signing identity; ad-hoc signed (signing=ad-hoc, not distributable). Use --signing-identity/--provisioning-profile or --distribute for device/store builds."
    return none
  let modeLabel := if spec.distribute then "--distribute" else "--release"
  let some identity := idOpt
    | throw <| IO.userError (
        s!"iOS {modeLabel} requires a verified signing identity " ++
        "(pass --signing-identity, configure [ios.signing] in lakefile.toml, " ++
        "set LAKEPORT_IOS_SIGNING_IDENTITY, or set lakeport.json distribution.ios.signingIdentity); " ++
        "refusing silent fallback to ad-hoc codesign --sign -. " ++
        "Omit --release/--distribute for ad-hoc simulator/dev builds.")
  if identity == "-" then
    throw <| IO.userError (
      s!"iOS {modeLabel} refuses ad-hoc signing identity '-'; " ++
      "provide a valid Apple Distribution / Development signing identity. " ++
      "Omit --release/--distribute for ad-hoc simulator/dev builds.")
  let some profilePath := profileOpt
    | throw <| IO.userError (
        s!"iOS {modeLabel} requires a provisioning profile " ++
        "(pass --provisioning-profile, configure [ios.signing] in lakefile.toml, " ++
        "set LAKEPORT_IOS_PROVISIONING_PROFILE, or set lakeport.json distribution.ios.provisioningProfile); " ++
        "refusing silent fallback to ad-hoc codesign --sign -. " ++
        "Omit --release/--distribute for ad-hoc simulator/dev builds.")
  if !(← profilePath.pathExists) then
    throw <| IO.userError s!"iOS {modeLabel} provisioning profile does not exist: {profilePath}; refusing ad-hoc fallback"
  return some (identity, profilePath)

/-- Fail-closed validator for iOS `--package` formats (`app` vs `ipa`).
    Refuses unverified `.ipa` stub emission when Apple `xcodebuild` or verified iOS signing credentials are absent. -/
def validateIosPackageFormat (spec : IosBuildSpec) : IO Unit := do
  match spec.packageFormat with
  | none | some "app" => pure ()
  | some "ipa" =>
    if spec.distribute then
      let _ ← validateDistribution spec
    let osRes ← try IO.Process.output { cmd := "uname", args := #["-s"] }
      catch _ => pure { exitCode := 1, stdout := "", stderr := "" }
    let isDarwin := strTrim osRes.stdout == "Darwin"
    let hasLocalXcodebuild ← if isDarwin then do
      let r ← try IO.Process.output { cmd := "sh", args := #["-c", "command -v xcodebuild >/dev/null 2>&1"] }
        catch _ => pure { exitCode := 1, stdout := "", stderr := "" }
      pure (r.exitCode == 0)
    else pure false
    let remoteOpt := (← IO.getEnv "LAKEPORT_APPLE_REMOTE").map strTrim |>.filter (!·.isEmpty)
    if !hasLocalXcodebuild && remoteOpt.isNone then
      throw <| IO.userError (
        "iOS --package ipa requires Apple 'xcodebuild' on macOS " ++
        "(local 'xcodebuild' not found and LAKEPORT_APPLE_REMOTE is not configured) " ++
        "plus verified iOS signing credentials; refusing unverified IPA stub emission.")
    let _ ← validateDistribution { spec with distribute := true }
    throw <| IO.userError (
      "iOS --package ipa device archive export via 'xcodebuild -exportArchive' is not yet enabled in the simulator packager; " ++
      "refusing unverified IPA output.")
  | some other =>
    throw <| IO.userError s!"iOS packager does not support --package '{other}' (expected app|ipa)"

/-- Pure Lean iOS Simulator `.app` packager targeting the modern ABI5/schema3/NativeFrame Apple runtime (zero Python, zero retired lp2i/legacy UIKit). -/
def packageIosSimApp (spec : IosBuildSpec) : IO Lean.Json := do
  validateIosPackageFormat spec
  if spec.generatedCDir.isNone then
    throw <| IO.userError "application packaging requires generatedCDir from lakeport build; fixture roots are not application builds"
  let verifiedSigning? ← validateDistribution spec
  if spec.archs.isEmpty then
    throw <| IO.userError "IosBuildSpec.archs must not be empty"
  if spec.hostEpoch.size != 3 then
    throw <| IO.userError s!"IosBuildSpec.hostEpoch must have 3 elements, got {spec.hostEpoch.size}"
  if spec.hostEpoch.any (· == 0) then
    throw <| IO.userError "IosBuildSpec.hostEpoch elements must all be > 0"
  if spec.nodeCapacity == 0 || spec.nodeCapacity > 16777216 then
    throw <| IO.userError s!"IosBuildSpec.nodeCapacity out of range: {spec.nodeCapacity}"

  verifyLpcss spec.lpcss

  let taskDir ← Toolchain.getTaskDir
  let slug := sanitizeSlug spec.appName
  let execName := sanitizeExecName spec.appName
  let displayTitle := if (strTrim spec.title).isEmpty then spec.appName else spec.title
  let tmpDir := taskDir / "tmp"
  IO.FS.createDirAll tmpDir

  let stageDir := taskDir / s!"ios-stage-{slug}"
  let _ ← IO.Process.output { cmd := "rm", args := #["-rf", stageDir.toString] }
  IO.FS.createDirAll (stageDir / "packages/lakeport-ios/Sources/LakeportIOS")
  IO.FS.createDirAll (stageDir / "packages/lakeport-ios/AppShell")
  IO.FS.createDirAll (stageDir / "packages/lakeport-web/host")
  IO.FS.createDirAll (stageDir / "packages/lakeport-host/native/dev")
  IO.FS.createDirAll (stageDir / "packages/lakeport-desktop/linux")
  IO.FS.createDirAll (stageDir / "framework-c")
  IO.FS.createDirAll (stageDir / "lean-include")

  -- Stage ONLY the modern Apple C11/Swift 6 runtime sources (no retired lp2i or legacy UIKit)
  let iosPkg := Toolchain.repoDir / "packages/lakeport-ios"
  let _ ← runCmdChecked "cp" #["-a", (iosPkg / "Sources/CLakeportLP2").toString,
    (stageDir / "packages/lakeport-ios/Sources/CLakeportLP2").toString] tmpDir
  let _ ← runCmdChecked "cp" #["-a", (iosPkg / "Sources/LakeportIOS/Session").toString,
    (stageDir / "packages/lakeport-ios/Sources/LakeportIOS/Session").toString] tmpDir
  Toolchain.copyFileVerified
    (iosPkg / "AppShell/LakeportNativeSimAppMain.swift")
    (stageDir / "packages/lakeport-ios/AppShell/LakeportNativeSimAppMain.swift")

  -- Stage canonical ABI5 runtime + shared native C11 sources preserving relative #include paths
  Toolchain.copyFileVerified (Toolchain.hostDir / "lakeport.h") (stageDir / "packages/lakeport-web/host/lakeport.h")
  Toolchain.copyFileVerified (Toolchain.hostDir / "lakeport_runtime.c") (stageDir / "packages/lakeport-web/host/lakeport_runtime.c")

  let hostNativeDir := Toolchain.repoDir / "packages/lakeport-host/native"
  copyTopLevelMatching hostNativeDir (stageDir / "packages/lakeport-host/native") #[".c", ".h"]
  copyTopLevelMatching (hostNativeDir / "dev") (stageDir / "packages/lakeport-host/native/dev") #[".c", ".h"]

  let desktopLinuxDir := Toolchain.repoDir / "packages/lakeport-desktop/linux"
  copyTopLevelMatching desktopLinuxDir (stageDir / "packages/lakeport-desktop/linux") #[".c", ".h", ".inc"]

  Toolchain.copyFileVerified spec.lpcss (stageDir / "bundle.lpcss")
  let stagedLpcssSha ← Ffi.sha256File (stageDir / "bundle.lpcss").toString

  -- Stage Lean headers so `<lean/lean.h>` is always available even if runtime dir omits `include/`
  let leanIncSrc := Toolchain.leanTcDir / "include/lean"
  if ← leanIncSrc.pathExists then
    let _ ← runCmdChecked "cp" #["-a", leanIncSrc.toString, (stageDir / "lean-include/lean").toString] tmpDir

  -- Stage bundled fonts from packages/lakeport-style/fonts/*.ttf and compute byte-bound metadata
  let fontsSrc := Toolchain.repoDir / "packages/lakeport-style/fonts"
  let mut fontNames : Array String := #[]
  let mut fontEntries : Array Lean.Json := #[]
  if ← fontsSrc.pathExists then
    let ttfFiles ← collectFilesWithExt fontsSrc ".ttf"
    if !ttfFiles.isEmpty then
      IO.FS.createDirAll (stageDir / "fonts")
      for tf in ttfFiles do
        if let some fn := tf.fileName then
          let dstFont := stageDir / "fonts" / fn
          Toolchain.copyFileVerified tf dstFont
          let fSha ← Ffi.sha256File dstFont.toString
          let (fams, weight, italic) := fontMetadata fn
          fontNames := fontNames.push fn
          fontEntries := fontEntries.push (Lean.Json.mkObj [
            ("path", .str s!"fonts/{fn}"),
            ("sha256", .str fSha),
            ("families", .arr (fams.map Lean.Json.str)),
            ("weight", .num weight),
            ("italic", .bool italic)
          ])

  if let some srcAssets := spec.appAssetsDir then
    if (← srcAssets.pathExists) && (← srcAssets.isDir) then
      let walked ← Toolchain.walkTree srcAssets
      for (rel, _) in walked do
        let dstFile := stageDir / "assets" / rel
        if let some par := dstFile.parent then
          IO.FS.createDirAll par
        Toolchain.copyFileVerified (srcAssets / rel) dstFile

  let (genRootInit, stagedAppNames) ← match spec.generatedCDir with
    | some genDir =>
      stageGeneratedC (stageDir / "gen-c") genDir spec.rootSymbol
    | none =>
      throw <| IO.userError "iOS packaging requires generatedCDir from lakeport build ios; fixture runtimes are not application builds"

  let remoteOpt := ((← IO.getEnv "LAKEPORT_APPLE_REMOTE").map strTrim).filter (!·.isEmpty)
  let isLocalDarwin := (← Toolchain.detectHostOsKey) == "darwin" && remoteOpt.isNone
  let appleRuntimeRoot? ← Toolchain.resolveAppleRuntimeRoot
  let iosSdk := if spec.distribute then "iphoneos" else "iphonesimulator"
  let effArchs := if iosSdk == "iphoneos" then #["arm64"] else spec.archs
  let slicePrefix := if iosSdk == "iphoneos" then "ios" else "ios-sim"

  let mut verifiedAppleSlices : Array Lean.Json := #[]
  let mut usePrebuiltFramework := false
  if isLocalDarwin then
    if let some appleRoot := appleRuntimeRoot? then
      let mut allHavePrebuilt := true
      for arch in effArchs do
        let sliceName := s!"{slicePrefix}-{arch}"
        let (_, hasFw, sliceJson) ← verifyAppleRuntimeSlice appleRoot sliceName "ios"
        verifiedAppleSlices := verifiedAppleSlices.push sliceJson
        if !hasFw then
          allHavePrebuilt := false
      usePrebuiltFramework := allHavePrebuilt && !effArchs.isEmpty

  let fwInfo : Lean.Json ←
    if usePrebuiltFramework then
      pure (Lean.Json.mkObj [
        ("mode", .str "prebuilt-bundle-apple-framework"),
        ("apple_runtime_dir", .str (appleRuntimeRoot?.map (·.toString) |>.getD "")),
        ("slices", .arr verifiedAppleSlices)
      ])
    else do
      -- Stage verified framework Lean C closure (developer mode without prebuilt framework archive)
      let (fwFiles, info) ← ApkPackager.frameworkSources
      for fwSrc in fwFiles do
        let baseName := fwSrc.fileName.getD "framework.c"
        if !stagedAppNames.contains baseName then
          Toolchain.copyFileVerified fwSrc (stageDir / "framework-c" / baseName)
      pure info

  -- Stage optional iOS Swift plugins and generate `@_cdecl("lakeport_autolink_register_plugins")`
  let mut iosFws : Array String := #[]
  let mut iosRegLines : Array String := #[]
  let mut pIdx : Nat := 0
  let pluginSwiftDir := stageDir / "plugins-swift"
  for pl in spec.plugins do
    for relS in pl.iosSwift do
      let srcS := pl.pkgRoot / relS
      if !(← srcS.pathExists) then
        throw <| IO.userError s!"plugin '{pl.id}' missing iosSwift file: {srcS}"
      IO.FS.createDirAll pluginSwiftDir
      let baseName := srcS.fileName.getD s!"plugin_{pIdx}.swift"
      Toolchain.copyFileVerified srcS (pluginSwiftDir / s!"{pIdx}_{baseName}")
      pIdx := pIdx + 1
    for expr in pl.iosRegisterExprs do
      let e := strTrim expr
      if !e.isEmpty then iosRegLines := iosRegLines.push s!"    {e}"
    for fw in pl.iosFrameworks do
      let f := strTrim fw
      if !f.isEmpty && !iosFws.contains f then iosFws := iosFws.push f
  let hasPlugins := pIdx > 0 || !iosRegLines.isEmpty
  if hasPlugins then
    IO.FS.createDirAll pluginSwiftDir
    let autolinkCode := String.intercalate "\n" ([
      "import Foundation",
      "@_cdecl(\"lakeport_autolink_register_plugins\")",
      "public func _lakeportAutolinkRegisterPluginsEntry() {"
    ] ++ iosRegLines.toList ++ [
      "}",
      ""
    ])
    IO.FS.writeFile (pluginSwiftDir / "9999_LakeportPluginAutolink.swift") autolinkCode

  let infoPlistText := renderInfoPlist displayTitle execName spec.bundleId spec.minIos spec.archs fontNames
  IO.FS.writeFile (stageDir / "Info.plist") infoPlistText
  let effProjectRoot := NativeInputs.inferProjectRoot spec.projectRoot spec.appAssetsDir spec.generatedCDir
  let appleNative ← NativeInputs.stageAppleProject
    effProjectRoot spec.plugins "ios" spec.minIos spec.archs stageDir (stageDir / "Info.plist") spec.allowNetworkResolve
  let nativeReceipts := appleNative.receipts
  for fw in appleNative.extraFrameworks do
    if !iosFws.contains fw then iosFws := iosFws.push fw
  for wfw in appleNative.extraWeakFrameworks do
    let w := s!"weak:{wfw}"
    if !iosFws.contains w then iosFws := iosFws.push w

  -- Emit canonical `lakeport.apple-app/2` bootstrap configuration verified by NativeAppConfiguration.decode
  let appCfgJson := Lean.Json.mkObj [
    ("schema", .str "lakeport.apple-app/2"),
    ("platform", .str "ios"),
    ("name", .str execName),
    ("title", .str displayTitle),
    ("bundleId", .str spec.bundleId),
    ("runtimeAbi", .num 5),
    ("wireSchema", .num 3),
    ("moduleAbi", .num 2),
    ("hostEpoch", .arr (spec.hostEpoch.map fun (n : Nat) => .num n)),
    ("nodeCapacity", .num spec.nodeCapacity),
    ("window", Lean.Json.mkObj [("width", .num 393), ("height", .num 852)]),
    ("stylesheet", Lean.Json.mkObj [("path", .str "bundle.lpcss"), ("sha256", .str stagedLpcssSha)]),
    ("fonts", .arr fontEntries),
    ("fallbackFamily", .str "system-ui"),
    ("systemFonts", .bool true),
    ("bufferLimits", Lean.Json.mkObj [
      ("input", .num 16777216),
      ("public", .num 33554432),
      ("held", .num 33554432)
    ]),
    ("requirements", .arr #[.str "native-runtime/5", .str "wire/3", .str "native-frame/1"])
  ]
  IO.FS.writeFile (stageDir / "lakeport-app.json") (appCfgJson.pretty 2 ++ "\n")

  if let some (_, profilePath) := verifiedSigning? then
    Toolchain.copyFileVerified profilePath (stageDir / "embedded.mobileprovision")
  let effRelease := spec.release || spec.distribute

  let (appleBudget, _) ← match ← WasmCache.resolveCommonWorkerBudgetEnv with
    | .ok r => pure r
    | .error err => throw <| IO.userError err
  let extraFwFlags := renderAppleFrameworkFlags iosFws
  let extraLibFlags := renderAppleLibFlags appleNative.extraLibraries
  let effSignId := (verifiedSigning?.map (·.1)).orElse fun _ =>
    spec.signingIdentity.map strTrim |>.filter (!·.isEmpty)
  let appleRtDirStr := appleRuntimeRoot?.map (·.toString)
  let execMode : String := if isLocalDarwin then "local-darwin" else "remote-ssh"
  let metaLocal := stageDir / "out-meta"
  let mut stageLocation : String := stageDir.toString

  if isLocalDarwin then
    let scriptText := renderIosBuildScript stageDir.toString execName spec.minIos effArchs genRootInit effRelease hasPlugins
      extraFwFlags extraLibFlags appleNative.xcframeworks appleNative.hasSwiftPm appleBudget.workers
      effSignId verifiedSigning?.isSome appleRtDirStr usePrebuiltFramework iosSdk spec.teamId
    IO.FS.writeFile (stageDir / "build_ios_sim.sh") scriptText
    let _ ← runCmdChecked "/bin/sh" #["-eu", (stageDir / "build_ios_sim.sh").toString] tmpDir
    if let some outPar := spec.outApp.parent then
      IO.FS.createDirAll outPar
    if ← spec.outApp.pathExists then
      let _ ← IO.Process.output { cmd := "rm", args := #["-rf", spec.outApp.toString] }
    let builtApp := stageDir / "out" / s!"{execName}.app"
    let _ ← runCmdChecked "cp" #["-R", builtApp.toString, spec.outApp.toString] tmpDir
  else
    let some remote := remoteOpt
      | throw <| IO.userError "Set LAKEPORT_APPLE_REMOTE explicitly for Apple packaging on non-Darwin hosts"
    let remoteHome ← runCmdChecked "ssh" #["-o", "BatchMode=yes", remote, "pwd"] tmpDir
    let buildStamp ← Ffi.nowMs
    let remoteDir := s!"{strTrim remoteHome}/.cache/lakeport/tasks/ios-build-{slug}-{buildStamp}"
    stageLocation := remoteDir
    let scriptText := renderIosBuildScript remoteDir execName spec.minIos effArchs genRootInit effRelease hasPlugins
      extraFwFlags extraLibFlags appleNative.xcframeworks appleNative.hasSwiftPm appleBudget.workers
      effSignId verifiedSigning?.isSome appleRtDirStr false iosSdk spec.teamId
    IO.FS.writeFile (stageDir / "build_ios_sim.sh") scriptText

    -- Sync staged workspace to configured remote & run POSIX /bin/sh build
    let _ ← runCmdChecked "ssh" #["-o", "BatchMode=yes", remote, s!"mkdir -p {remoteDir}"] tmpDir
    let _ ← runCmdChecked "rsync" #["-az", "--delete", stageDir.toString ++ "/", s!"{remote}:{remoteDir}/"] tmpDir
    let _ ← runCmdChecked "ssh" #["-o", "BatchMode=yes", remote, "/bin/sh", "-eu", s!"{remoteDir}/build_ios_sim.sh"] tmpDir

    -- Sync built `<Exec>.app` and metadata back
    if ← spec.outApp.pathExists then
      let _ ← IO.Process.output { cmd := "rm", args := #["-rf", spec.outApp.toString] }
    IO.FS.createDirAll spec.outApp
    IO.FS.createDirAll metaLocal

    let _ ← runCmdChecked "rsync" #["-az", "--delete", s!"{remote}:{remoteDir}/out/{execName}.app/", spec.outApp.toString ++ "/"] tmpDir
    let _ ← runCmdChecked "rsync" #["-az", s!"{remote}:{remoteDir}/out-meta/", metaLocal.toString ++ "/"] tmpDir

  -- If SwiftPM produced Package.resolved, pin exact git commit revisions in lakeport.native.lock
  let mut finalLockDigest := appleNative.lockfileDigest
  let resolvedPath := metaLocal / "Package.resolved"
  if (← resolvedPath.pathExists) then
    if let some lp := appleNative.lockfilePath then
      let resText ← IO.FS.readFile resolvedPath
      let spmSpecs := appleNative.swiftPackages.map (·.spec)
      if let .ok pins := NativeDeps.AppleResolver.parsePackageResolved resText spmSpecs then
        let existing ← NativeDeps.Lockfile.loadLockfile lp
        let mut lf := existing.getD {}
        for p in pins do
          lf := lf.upsertSwiftPackage p
        NativeDeps.Lockfile.saveLockfile lp lf
        finalLockDigest := some (NativeDeps.Lockfile.graphDigest lf)

  if let some udid := spec.installUdid then
    if !(strTrim udid).isEmpty then
      if isLocalDarwin then
        let _ ← runCmdChecked "xcrun" #["simctl", "install", strTrim udid, spec.outApp.toString] tmpDir
      else if let some remote := remoteOpt then
        let _ ← runCmdChecked "ssh" #[
          "-o", "BatchMode=yes", remote,
          "xcrun", "simctl", "install", strTrim udid, s!"{stageLocation}/out/{execName}.app"
        ] tmpDir

  let finalBin := spec.outApp / execName
  let finalLpcss := spec.outApp / "bundle.lpcss"
  if !(← finalBin.pathExists) then
    throw <| IO.userError s!"built iOS executable missing at {finalBin}"

  let binSha ← Ffi.sha256File finalBin.toString
  let binBytes := (← IO.FS.readBinFile finalBin).size
  let lpcssSha ← Ffi.sha256File finalLpcss.toString
  let lpcssBytes := (← IO.FS.readBinFile finalLpcss).size
  let lakeportHSha ← Ffi.sha256File (Toolchain.hostDir / "lakeport.h").toString
  let lakeportRtSha ← Ffi.sha256File (Toolchain.hostDir / "lakeport_runtime.c").toString
  let rtModuleSha ← Ffi.sha256File (hostNativeDir / "dev/runtime_module.c").toString
  let natInstSha ← Ffi.sha256File (iosPkg / "Sources/CLakeportLP2/native_instance.c").toString
  let natModelSha ← Ffi.sha256File (iosPkg / "Sources/CLakeportLP2/native_model.c").toString
  let appShellSha ← Ffi.sha256File (iosPkg / "AppShell/LakeportNativeSimAppMain.swift").toString

  let runtimeMode ← if ← (metaLocal / "runtime_mode.txt").pathExists then
    strTrim <$> IO.FS.readFile (metaLocal / "runtime_mode.txt")
  else throw <| IO.userError "iOS build did not produce runtime_mode.txt"
  if runtimeMode != "lean_ios_native_runtime" then
    throw <| IO.userError s!"iOS build reported unsupported runtime mode: {runtimeMode}"

  let symbolsVerified ← if ← (metaLocal / "symbols_verified.txt").pathExists then
    strTrim <$> IO.FS.readFile (metaLocal / "symbols_verified.txt")
  else pure ""
  if symbolsVerified != "verified" then
    throw <| IO.userError "iOS build did not pass post-link symbol gate"

  let builtArchs : Array String ← if ← (metaLocal / "archs.txt").pathExists then
    let raw ← IO.FS.readFile (metaLocal / "archs.txt")
    pure (((strTrim raw).splitOn " ").filter (fun s => !s.isEmpty)).toArray
  else pure spec.archs

  let vtoolSummary ← if ← (metaLocal / "vtool.txt").pathExists then
    strTake <$> (strTrim <$> IO.FS.readFile (metaLocal / "vtool.txt")) <*> pure 2000
  else pure ""

  let installedJson : Lean.Json := match spec.installUdid with
    | some u => if (strTrim u).isEmpty then .null else .str (strTrim u)
    | none => .null

  let receipt := Lean.Json.mkObj [
    ("schema", .str "lakeport.ios-sim-app-receipt/2"),
    ("app_config_schema", .str "lakeport.apple-app/2"),
    ("runtime_abi", .num 5),
    ("wire_schema", .num 3),
    ("module_abi", .num 2),
    ("native_inputs", .arr nativeReceipts),
    ("native_lockfile_digest", match finalLockDigest with | some d => .str d | none => .null),
    ("privacy_manifest", .bool appleNative.hasPrivacyManifest),
    ("entitlements_signed", .bool appleNative.hasEntitlements),
    ("execution_mode", .str execMode),
    ("remote_stage", .str stageLocation),
    ("apple_runtime_dir", match appleRtDirStr with | some d => .str d | none => .null),
    ("team_id", match spec.teamId with | some t => .str t | none => .null),
    ("app_path", .str spec.outApp.toString),
    ("app_name", .str spec.appName),
    ("title", .str displayTitle),
    ("executable", .str execName),
    ("executable_sha256", .str binSha),
    ("executable_bytes", .num binBytes),
    ("archs", .arr (builtArchs.map Lean.Json.str)),
    ("bundle_id", .str spec.bundleId),
    ("min_ios", .str spec.minIos),
    ("runtime_mode", .str runtimeMode),
    ("symbols_verified", .bool true),
    ("root_init", .str genRootInit),
    ("lpcss_sha256", .str lpcssSha),
    ("lpcss_bytes", .num lpcssBytes),
    ("fonts", .arr (fontNames.map Lean.Json.str)),
    ("framework_closure", fwInfo),
    ("frozen_hashes", Lean.Json.mkObj [
      ("lakeport.h", .str lakeportHSha),
      ("lakeport_runtime.c", .str lakeportRtSha),
      ("runtime_module.c", .str rtModuleSha),
      ("native_instance.c", .str natInstSha),
      ("native_model.c", .str natModelSha),
      ("LakeportNativeSimAppMain.swift", .str appShellSha)
    ]),
    ("installed_udid", installedJson),
    ("release_requested", .bool effRelease),
    ("distribute_requested", .bool spec.distribute),
    ("signingStatus", .str (if verifiedSigning?.isSome then "verified-codesign" else "ad-hoc")),
    ("distributionVerified", .bool verifiedSigning?.isSome),
    ("provisioning_profile_embedded", .bool verifiedSigning?.isSome),
    ("vtool_summary", .str vtoolSummary)
  ]

  let receiptPath : System.FilePath := spec.outApp.toString ++ ".receipt.json"
  Toolchain.saveJson receiptPath receipt
  pure receipt

end LakeportCli.IosPackager
