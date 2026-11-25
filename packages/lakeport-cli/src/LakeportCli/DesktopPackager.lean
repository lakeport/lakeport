import LakeportCli.ApkPackager
import LakeportCli.NativeInputs
import LakeportCli.LpCss
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.NativeOpt

namespace LakeportCli.DesktopPackager

structure DesktopBuildSpec where
  appName : String
  bundleId : String
  title : String
  width : Nat := 1280
  height : Nat := 800
  lpcss : System.FilePath
  generatedCDir : System.FilePath
  rootSymbol : String
  hostEpoch : Array Nat := #[42, 1, 1]
  nodeCapacity : Nat := 65536
  publicCap : Nat := 262144
  heldCap : Nat := 262144
  appAssetsDir : Option System.FilePath := none
  plugins : Array PluginConfig := #[]
  outPath : System.FilePath
  release : Bool := false
  distribute : Bool := false
  signingIdentity : Option String := none
  linuxSigner : Option String := none
  windowsCertificate : Option String := none
  devModule : Bool := false
  projectRoot : Option System.FilePath := none
  allowNetworkResolve : Bool := false
  deriving Repr, Inhabited


private def sanitizeExecName (s : String) : String :=
  let chars := s.toList.filter fun c => c.isAlphanum || c == '_' || c == '-'
  let out := String.ofList chars
  if out.isEmpty then "lakeport-app" else out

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

private def findSubstrBool (s pat : String) : Bool :=
  (s.splitOn pat).length >= 2

/-- Stage generated `.c` files and emit `lp2_app_root_bridge.c` defining `lp2_root_spec` + module initializers. -/
private def stageDesktopGeneratedC
    (stageGenDir : System.FilePath)
    (genDir : System.FilePath)
    (rootSym : String)
    (hostEpoch : Array Nat)
    (nodeCap : Nat) (preserveNames : Bool := false) : IO (Array System.FilePath × String) := do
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

  let mut hasLp2Exports := false
  let mut initSyms : Array String := #[]
  let mut staged : Array System.FilePath := #[]
  let mut idx : Nat := 0
  for cf in cFiles do
    let txt ← IO.FS.readFile cf
    if findSubstrBool txt "lakeport_create(" && findSubstrBool txt "lakeport_step(" then
      hasLp2Exports := true
    for line in txt.splitOn "\n" do
      let t := strTrim line
      if findSubstrBool t "lean_object* initialize_" && findSubstrBool t "(uint8_t" && t.endsWith "{" then
        let afterInit := (t.splitOn "initialize_")[1]!
        let modPart := (afterInit.splitOn "(")[0]!
        let sym := "initialize_" ++ strTrim modPart
        if !initSyms.contains sym then
          initSyms := initSyms.push sym
    let baseName := cf.fileName.getD s!"mod_{idx}.c"
    let dst := stageGenDir / (if preserveNames then baseName else s!"{idx}_{baseName}")
    Toolchain.copyFileVerified cf dst
    staged := staged.push dst
    idx := idx + 1

  let ep0 := hostEpoch[0]?.getD 42
  let ep1 := hostEpoch[1]?.getD 1
  let ep2 := hostEpoch[2]?.getD 1
  let bridgeFile := stageGenDir / "9999_lp_app_root_bridge.c"

  if hasLp2Exports then
    let targetInit :=
      if rootSym.startsWith "initialize_" && initSyms.contains rootSym then rootSym
      else if initSyms.contains ("initialize_" ++ rootSym) then "initialize_" ++ rootSym
      else if initSyms.contains "initialize_LakeportAppRoot" then "initialize_LakeportAppRoot"
      else if rootSym.startsWith "initialize_" then rootSym
      else "initialize_" ++ rootSym
    let wrapperInit := "initialize_LakeportDesktopRootBridge"
    let bridgeLines : Array String := #[
      "#include <lean/lean.h>",
      "#include <stdint.h>",
      "#include <stdbool.h>",
      "void lean_initialize_runtime_module(void);",
      s!"lean_object *{targetInit}(uint8_t builtin);",
      "typedef struct { const char *root_symbol; uint32_t host_epoch[3]; uint32_t node_capacity; } lp2_root_spec_t;",
      s!"static const lp2_root_spec_t g_lp_root_spec = \{ \"{targetInit}\", \{ {ep0}u, {ep1}u, {ep2}u }, {nodeCap}u };",
      "const lp2_root_spec_t *lp2_root_spec(void) { return &g_lp_root_spec; }",
      "static bool g_desktop_bridge_inited = false;",
      s!"LEAN_EXPORT lean_object *{wrapperInit}(uint8_t builtin) \{",
      "    if (g_desktop_bridge_inited) return lean_io_result_mk_ok(lean_box(0));",
      "    g_desktop_bridge_inited = true;",
      "    lean_initialize_runtime_module();",
      s!"    return {targetInit}(builtin);",
      "}",
      ""
    ]
    IO.FS.writeFile bridgeFile ("\n".intercalate bridgeLines.toList)
    pure (staged.push bridgeFile, wrapperInit)
  else
    throw <| IO.userError "generated C must include the Lean application root exporting lakeport_create and lakeport_step; run lakeport build for this target first"

private def runCmdChecked (cmd : String) (args : Array String) (tmpDir : System.FilePath) : IO String := do
  let envVars : Array (String × Option String) := #[
    ("TMPDIR", some tmpDir.toString),
    ("TEMP", some tmpDir.toString),
    ("TMP", some tmpDir.toString),
    ("LC_ALL", some "C")
  ]
  let res ← IO.Process.output { cmd, args, env := envVars }
  if res.exitCode != 0 then
    throw <| IO.userError s!"DesktopPackager command '{cmd}' failed (exit {res.exitCode}):\n{strTake (res.stdout ++ res.stderr) 4000}"
  pure res.stdout

/-! ## macOS `.app` Packager (explicit remote over SSH + POSIX `sh -eu`; zero Python) -/

private def xmlEscapeMac (s : String) : String :=
  ((((s.replace "&" "&amp;").replace "<" "&lt;").replace ">" "&gt;").replace "\"" "&quot;").replace "'" "&apos;"

private def sanitizeMacExecName (s : String) : String :=
  let asciiName := String.ofList (s.toList.map fun c =>
    if c.toNat < 128 && c.isAlphanum then c else ' ')
  let parts := (asciiName.splitOn " ").filter fun p => !p.isEmpty
  if parts.isEmpty then "LakeportApp"
  else "".intercalate (parts.map fun p =>
    match p.toList with
    | c :: rest => String.ofList (c.toUpper :: rest)
    | [] => "")

private def copyTopLevelMatchingMac (srcDir dstDir : System.FilePath) (exts : Array String) : IO Unit := do
  if !(← srcDir.pathExists) then
    throw <| IO.userError s!"missing native source directory: {srcDir}"
  IO.FS.createDirAll dstDir
  let entries ← srcDir.readDir
  for e in entries do
    let p := e.path
    if !(← p.isDir) then
      if exts.any fun ext => e.fileName.endsWith ext then
        Toolchain.copyFileVerified p (dstDir / e.fileName)

private def macFontMetadata (fileName : String) : (Array String × Nat × Bool) :=
  let stem :=
    if fileName.endsWith ".ttf" || fileName.endsWith ".otf" then
      String.ofList (fileName.toList.dropLast.dropLast.dropLast.dropLast)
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

private def stageMacGeneratedC
    (stageGenDir : System.FilePath)
    (genDir : System.FilePath)
    (rootSym : String) : IO (String × Array String) := do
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
    let targetInit :=
      if rootSym.startsWith "initialize_" && initSyms.contains rootSym then rootSym
      else if initSyms.contains ("initialize_" ++ rootSym) then "initialize_" ++ rootSym
      else if initSyms.contains "initialize_LakeportAppRoot" then "initialize_LakeportAppRoot"
      else if rootSym.startsWith "initialize_" then rootSym
      else "initialize_" ++ rootSym
    pure (targetInit, stagedBaseNames)
  else
    throw <| IO.userError "generated C must include the Lean application root exporting lakeport_create and lakeport_step; run lakeport build for this target first"

private def renderMacInfoPlist (displayTitle execName bundleId minMacos : String) (hasFonts : Bool) : String :=
  let fontsBlock := if hasFonts then "  <key>ATSApplicationFontsPath</key>\n  <string>fonts</string>\n" else ""
  s!"<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">
<plist version=\"1.0\">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>{xmlEscapeMac displayTitle}</string>
  <key>CFBundleExecutable</key>
  <string>{xmlEscapeMac execName}</string>
  <key>CFBundleIdentifier</key>
  <string>{xmlEscapeMac bundleId}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>{xmlEscapeMac displayTitle}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>{xmlEscapeMac minMacos}</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
{fontsBlock}</dict>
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

private def renderMacXcframeworkSwiftFlags (xcfs : Array NativeDeps.AppleResolver.StagedXcframework)
    (signingIdentity : Option String := none) :
    (String × String × Array String) := Id.run do
  let signFlags := match signingIdentity with
    | some id => s!"--options runtime --sign {shellSingleQuote id}"
    | none => "--sign -"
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
      let fwVerBin := s!"{fwSrc}/Versions/Current/{x.libraryName}"
      if x.embed then
        needsRpath := true
        embedLines := embedLines.push s!"mkdir -p \"$OUT_APP/Contents/Frameworks\" && rm -rf \"$OUT_APP/Contents/Frameworks/{x.libraryName}.framework\" && cp -R \"{fwSrc}\" \"$OUT_APP/Contents/Frameworks/{x.libraryName}.framework\" && codesign --force {signFlags} \"$OUT_APP/Contents/Frameworks/{x.libraryName}.framework\""
      else
        needsRpath := true
        embedLines := embedLines.push s!"if ([ -f \"{fwBin}\" ] && file \"{fwBin}\" | grep -q 'dynamically linked shared library') || ([ -f \"{fwVerBin}\" ] && file \"{fwVerBin}\" | grep -q 'dynamically linked shared library'); then mkdir -p \"$OUT_APP/Contents/Frameworks\" && rm -rf \"$OUT_APP/Contents/Frameworks/{x.libraryName}.framework\" && cp -R \"{fwSrc}\" \"$OUT_APP/Contents/Frameworks/{x.libraryName}.framework\" && codesign --force {signFlags} \"$OUT_APP/Contents/Frameworks/{x.libraryName}.framework\"; fi"
    else
      if let some hRel := x.headersRelDir then
        compileFlags := compileFlags.push s!"-I $RDIR/{hRel}"
      linkFlags := linkFlags.push s!"$RDIR/{x.stagedSliceRelDir}/{x.libraryName}"
  if needsRpath then
    linkFlags := linkFlags.push "-Xlinker -rpath -Xlinker @executable_path/../Frameworks"
  let cStr := if compileFlags.isEmpty then "" else " " ++ " ".intercalate compileFlags.toList
  let lStr := if linkFlags.isEmpty then "" else " " ++ " ".intercalate linkFlags.toList
  (cStr, lStr, embedLines)

def renderMacosBuildScript
    (remoteDir execName minMacos genRootInit : String)
    (release hasPlugins : Bool)
    (extraFrameworkFlags : String := "")
    (extraLibFlags : String := "")
    (xcframeworks : Array NativeDeps.AppleResolver.StagedXcframework := #[])
    (hasSwiftPm : Bool := false)
    (appleWorkers : Nat := Build.LeanScheduler.defaultWorkerBudgetPolicy.defaultMax)
    (signingIdentity : Option String := none) : String :=
  let boundedWorkers := Nat.max 1 (Nat.min appleWorkers Build.LeanScheduler.defaultWorkerBudgetPolicy.hardMax)
  let cOpt := NativeOpt.nativeOptFlag release
  let swiftOpt := NativeOpt.appleSwiftOptFlags release
  let deadStrip := NativeOpt.appleDeadStripFlags release
  let releaseStrip := if release then "1" else "0"
  let pluginDefine := if hasPlugins then " -DLAKEPORT_HAS_AUTOLINK_PLUGINS" else ""
  let signFlags := match signingIdentity with
    | some id => s!"--options runtime --sign {shellSingleQuote id}"
    | none => "--sign -"
  let (xcfCompileFlags, xcfLinkFlags, xcfEmbedLines) := renderMacXcframeworkSwiftFlags xcframeworks signingIdentity
  let spmBuildBlock : List String :=
    if !hasSwiftPm then []
    else [
      "# 4b. Build staged SwiftPM dependency graph for macOS target",
      "SPM_SWIFT_FLAGS=\"\"",
      "SPM_LINK_FLAGS=\"\"",
      "SPM_BIN=\"\"",
      "if [ -f \"$RDIR/swiftpm/Package.swift\" ]; then",
      "  SPM_CFG=\"debug\"",
      "  if [ \"$SWIFT_OPT\" != \"-Onone\" ]; then SPM_CFG=\"release\"; fi",
      "  SPM_SCRATCH=\"$WORK/spm-$ARCH\"",
      s!"  swift build -j {boundedWorkers} --package-path \"$RDIR/swiftpm\" --scratch-path \"$SPM_SCRATCH\" \\",
      "    -c \"$SPM_CFG\" --product LakeportSwiftPMDeps \\",
      "    -Xswiftc -sdk -Xswiftc \"$SDK_PATH\" -Xswiftc -target -Xswiftc \"$TARGET\" \\",
      "    -Xcc -isysroot -Xcc \"$SDK_PATH\" -Xcc -target -Xcc \"$TARGET\"",
      "  SPM_BIN=$(swift build --package-path \"$RDIR/swiftpm\" --scratch-path \"$SPM_SCRATCH\" -c \"$SPM_CFG\" --show-bin-path)",
      "  if [ -d \"$SPM_BIN/Modules\" ]; then SPM_SWIFT_FLAGS=\"$SPM_SWIFT_FLAGS -I $SPM_BIN/Modules\"; fi",
      "  SPM_SWIFT_FLAGS=\"$SPM_SWIFT_FLAGS -I $SPM_BIN\"",
      "  if [ -f \"$SPM_BIN/libLakeportSwiftPMDeps.a\" ]; then",
      "    SPM_LINK_FLAGS=\"$SPM_LINK_FLAGS $SPM_BIN/libLakeportSwiftPMDeps.a\"",
      "  fi",
      "  if [ -f \"$RDIR/swiftpm/Package.resolved\" ]; then",
      "    cp \"$RDIR/swiftpm/Package.resolved\" \"$META_DIR/Package.resolved\"",
      "  fi",
      "fi",
      ""
    ]
  let spmSwiftUse := if hasSwiftPm then " $SPM_SWIFT_FLAGS" else ""
  let spmLinkUse := if hasSwiftPm then " $SPM_LINK_FLAGS" else ""
  String.intercalate "\n" ([
    "#!/bin/sh",
    "set -eu",
    s!"RDIR=\"{remoteDir}\"",
    s!"EXEC_NAME=\"{execName}\"",
    s!"MIN_MACOS=\"{minMacos}\"",
    s!"GEN_ROOT_INIT=\"{genRootInit}\"",
    s!"SWIFT_OPT=\"{swiftOpt}\"",
    s!"RELEASE_STRIP=\"{releaseStrip}\"",
    "SPM_BIN=\"\"",
    "",
    "mkdir -p \"$RDIR/tmp\"",
    "export TMPDIR=\"$RDIR/tmp\"",
    "SDK_PATH=$(xcrun --sdk macosx --show-sdk-path)",
    "CLANG=$(xcrun --sdk macosx --find clang)",
    "SWIFTC=$(xcrun --sdk macosx --find swiftc)",
    "AR=$(xcrun --sdk macosx --find ar)",
    "NM=$(xcrun --sdk macosx --find nm)",
    "VTOOL=$(xcrun --sdk macosx --find vtool)",
    "HOST_ARCH=$(uname -m)",
    "",
    "find_rt_dir() {",
    "  _arch=\"$1\"",
    "  for _base in \"/Users/Shared/lakeport-macos-runtime/$_arch\" \"$HOME/lakeport-macos-runtime/$_arch\"; do",
    "    if [ -d \"$_base\" ]; then",
    "      if [ -f \"$_base/libInit_macos.a\" ] || [ -f \"$_base/libInit.a\" ]; then",
    "        if [ -f \"$_base/libStd_macos.a\" ] || [ -f \"$_base/libStd.a\" ]; then",
    "          if [ -f \"$_base/libleanrt_macos.a\" ] || [ -f \"$_base/libleanrt.a\" ]; then",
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
    "ARCH=\"$HOST_ARCH\"",
    "RT_DIR=\"\"",
    "if RT_DIR=$(find_rt_dir \"$ARCH\" 2>/dev/null); then",
    "  :",
    "elif RT_DIR=$(find_rt_dir x86_64 2>/dev/null); then",
    "  ARCH=\"x86_64\"",
    "elif RT_DIR=$(find_rt_dir arm64 2>/dev/null); then",
    "  ARCH=\"arm64\"",
    "else",
    "  echo \"missing Lakeport macOS Lean runtime archives under ~/lakeport-macos-runtime/$HOST_ARCH\" >&2",
    "  exit 1",
    "fi",
    "TARGET=\"${ARCH}-apple-macos${MIN_MACOS}\"",
    "",
    "WORK=\"$RDIR/work\"",
    "OUT_APP=\"$RDIR/out/$EXEC_NAME.app\"",
    "META_DIR=\"$RDIR/out-meta\"",
    "rm -rf \"$WORK\" \"$RDIR/out\" \"$META_DIR\"",
    "mkdir -p \"$WORK/fw\" \"$WORK/gen\" \"$WORK/core\" \"$OUT_APP/Contents/MacOS\" \"$OUT_APP/Contents/Resources\" \"$META_DIR\"",
    "",
    "IOS_PKG=\"$RDIR/packages/lakeport-ios\"",
    "C_DIR=\"$IOS_PKG/Sources/CLakeportLP2\"",
    "HOST_DIR=\"$RDIR/packages/lakeport-web/host\"",
    "DEV_DIR=\"$RDIR/packages/lakeport-host/native/dev\"",
    "MAC_DIR=\"$RDIR/packages/lakeport-desktop/macos\"",
    "if [ ! -f \"$C_DIR/include/module.modulemap\" ]; then",
    "  echo \"missing canonical CLakeportLP2 module.modulemap\" >&2",
    "  exit 1",
    "fi",
    "",
    "RUNTIME_MODE=\"lean_macos_native_runtime\"",
    "printf '%s\\n' \"$RUNTIME_MODE\" > \"$META_DIR/runtime_mode.txt\"",
    "printf '%s\\n' \"$ARCH\" > \"$META_DIR/arch.txt\"",
    "",
    "LEAN_INC_FLAGS=\"\"",
    "if [ -d \"$RT_DIR/include\" ]; then LEAN_INC_FLAGS=\"$LEAN_INC_FLAGS -I$RT_DIR/include\"; fi",
    "if [ -d \"$RT_DIR/../include\" ]; then LEAN_INC_FLAGS=\"$LEAN_INC_FLAGS -I$RT_DIR/../include\"; fi",
    "LEAN_INC_FLAGS=\"$LEAN_INC_FLAGS -I$RDIR/lean-include\"",
    "",
    "# 1. Compile ABI5 Lean instance runtime & module API table",
    "# shellcheck disable=SC2086",
    s!"\"$CLANG\" -target \"$TARGET\" -isysroot \"$SDK_PATH\" {cOpt} -ffunction-sections -fdata-sections -std=c11 -D_DARWIN_C_SOURCE=1 \\",
    "  -Wall -Wextra -Wno-unused-function -I\"$HOST_DIR\" $LEAN_INC_FLAGS \"-DLP_ROOT_INIT=$GEN_ROOT_INIT\" \\",
    "  -c \"$HOST_DIR/lakeport_runtime.c\" -o \"$WORK/core/000_lakeport_runtime.o\"",
    "# shellcheck disable=SC2086",
    s!"\"$CLANG\" -target \"$TARGET\" -isysroot \"$SDK_PATH\" {cOpt} -ffunction-sections -fdata-sections -std=c11 -D_DARWIN_C_SOURCE=1 \\",
    "  -Wall -Wextra -Werror $LEAN_INC_FLAGS \\",
    "  -c \"$DEV_DIR/runtime_module.c\" -o \"$WORK/core/001_runtime_module.o\"",
    "",
    "# 2. Compile canonical CLakeportLP2 shared C11 engine (strict -Werror)",
    "CORE_OBJS=\"$WORK/core/000_lakeport_runtime.o $WORK/core/001_runtime_module.o\"",
    "if [ -f \"$DEV_DIR/module_loader.c\" ]; then",
    s!"  \"$CLANG\" -target \"$TARGET\" -isysroot \"$SDK_PATH\" {cOpt} -ffunction-sections -fdata-sections -std=c11 -D_DARWIN_C_SOURCE=1 \\",
    "    -Wall -Wextra -Werror $LEAN_INC_FLAGS -c \"$DEV_DIR/module_loader.c\" -o \"$WORK/core/001b_module_loader.o\"",
    "  CORE_OBJS=\"$CORE_OBJS $WORK/core/001b_module_loader.o\"",
    "fi",
    "CIDX=2",
    "for CSRC in \\",
    "    \"$C_DIR/native_instance.c\" \\",
    "    \"$C_DIR/native_model.c\" \\",
    "    \"$C_DIR/shared/layout_native.c\" \\",
    "    \"$C_DIR/shared/lp2_wire_native.c\" \\",
    "    \"$C_DIR/shared/lpcss_native.c\" \\",
    "    \"$C_DIR/shared/lp_native_pure.c\" \\",
    "    \"$C_DIR/shared/native_style_engine.c\" \\",
    "    \"$C_DIR/shared/native_text.c\" \\",
    "    \"$C_DIR/shared/web_host.c\" \\",
    "    \"$C_DIR/shared/web_projection.c\"; do",
    "  COBJ=\"$WORK/core/core_${CIDX}.o\"",
    s!"  \"$CLANG\" -target \"$TARGET\" -isysroot \"$SDK_PATH\" {cOpt} -ffunction-sections -fdata-sections -std=c11 -D_DARWIN_C_SOURCE=1 \\",
    "    -Wall -Wextra -Werror -I\"$C_DIR/include\" -c \"$CSRC\" -o \"$COBJ\"",
    "  CORE_OBJS=\"$CORE_OBJS $COBJ\"",
    "  CIDX=$((CIDX + 1))",
    "done",
    ""
  ] ++ NativeOpt.appleFwCacheShellLines "$WORK" cOpt "" boundedWorkers ++ [
    "",
    "# 4. Compile generated application Lean C files in parallel",
    "GEN_LIST=\"$WORK/gen_sources.txt\"",
    "find \"$RDIR/gen-c\" -maxdepth 1 -name '*.c' | LC_ALL=C sort > \"$GEN_LIST\"",
    "cat > \"$WORK/compile_gen.sh\" <<GENEOF",
    "#!/bin/sh",
    "set -eu",
    "SRC=\"\\$1\"",
    "BASE=\\$(basename \"\\$SRC\" .c)",
    s!"\"$CLANG\" -target \"$TARGET\" -isysroot \"$SDK_PATH\" {cOpt} -ffunction-sections -fdata-sections -w $LEAN_INC_FLAGS -c \"\\$SRC\" -o \"$WORK/gen/\\$\{BASE}.o\"",
    "GENEOF",
    "chmod 755 \"$WORK/compile_gen.sh\"",
    s!"NCPU={boundedWorkers}",
    "xargs -P \"$NCPU\" -n 1 \"$WORK/compile_gen.sh\" < \"$GEN_LIST\"",
    "GEN_OBJS=$(find \"$WORK/gen\" -maxdepth 1 -name '*.o' | LC_ALL=C sort)",
    ""
  ] ++ spmBuildBlock ++ [
    "# 5. Compile 19 modern Swift 6 LakeportIOS Session files + LakeportNativeMacAppMain.swift",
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
    "APP_MAIN=\"$MAC_DIR/LakeportNativeMacAppMain.swift\"",
    "",
    "A_STD=\"$RT_DIR/libStd_macos.a\"",
    "[ -f \"$A_STD\" ] || A_STD=\"$RT_DIR/libStd.a\"",
    "A_INIT=\"$RT_DIR/libInit_macos.a\"",
    "[ -f \"$A_INIT\" ] || A_INIT=\"$RT_DIR/libInit.a\"",
    "A_LEANRT=\"$RT_DIR/libleanrt_macos.a\"",
    "[ -f \"$A_LEANRT\" ] || A_LEANRT=\"$RT_DIR/libleanrt.a\"",
    "A_UV=\"$RT_DIR/libuv.a\"",
    "[ -f \"$A_UV\" ] || A_UV=\"$RT_DIR/uv/libuv.a\"",
    "A_GMP=\"\"",
    "if [ -f \"$RT_DIR/libgmp.a\" ]; then A_GMP=\"$RT_DIR/libgmp.a\"; fi"
  ] ++ NativeOpt.appleInitTreeshakeShellLines "$WORK" cOpt "" ++ [
    s!"LINK_EXTRA=\"$TS_OBJ $FW_ARCHIVE $A_STD $A_INIT $A_LEANRT $A_UV $A_GMP{spmLinkUse}{xcfLinkFlags}{extraLibFlags} -lc++ -lpthread -lm\"",
    "",
    "FINAL_BIN=\"$OUT_APP/Contents/MacOS/$EXEC_NAME\"",
    "# shellcheck disable=SC2086",
    "\"$SWIFTC\" -target \"$TARGET\" -sdk \"$SDK_PATH\" -module-cache-path \"$WORK/module-cache\" \\",
    s!"  -swift-version 6 -strict-concurrency=complete -warnings-as-errors $SWIFT_OPT{deadStrip} -j {boundedWorkers} \\",
    s!"  -module-name \"$EXEC_NAME\" -I \"$C_DIR/include\"{spmSwiftUse}{xcfCompileFlags}{pluginDefine} \\",
    s!"  -framework AppKit -framework QuartzCore -framework CoreGraphics -framework CoreText -framework ImageIO -framework Foundation -framework CryptoKit -framework UniformTypeIdentifiers{extraFrameworkFlags} \\",
    "  $SWIFT_SRCS \"$APP_MAIN\" $CORE_OBJS $GEN_OBJS $LINK_EXTRA -o \"$FINAL_BIN\"",
    "chmod 755 \"$FINAL_BIN\"",
    "",
    "# 6. Post-link symbol gate: require modern ABI5 native runtime, forbid retired legacy symbols",
    "SYMS=\"$WORK/symbols.txt\"",
    "\"$NM\" -gU \"$FINAL_BIN\" > \"$SYMS\"",
    "for REQ in _lp_dev_module_api _lakeport_create _lakeport_step _lp_native_frame_build _lpam_create _lpai_open; do",
    "  if ! grep -Fq \"$REQ\" \"$SYMS\"; then",
    "    echo \"linked macOS binary ($ARCH) missing required modern runtime symbol: $REQ\" >&2",
    "    exit 1",
    "  fi",
    "done",
    "for FORBID in _lp2i_ CssCascadeResolver FlexGridLayoutEngine LakeportMacRenderer; do",
    "  if grep -Fq \"$FORBID\" \"$SYMS\"; then",
    "    echo \"linked macOS binary ($ARCH) contains retired legacy symbol: $FORBID\" >&2",
    "    exit 1",
    "  fi",
    "done",
    "printf 'verified\\n' > \"$META_DIR/symbols_verified.txt\"",
    "if [ \"$RELEASE_STRIP\" = \"1\" ]; then",
    "  strip -x \"$FINAL_BIN\" || true",
    "fi",
    "",
    "cp \"$RDIR/bundle.lpcss\" \"$OUT_APP/Contents/Resources/bundle.lpcss\"",
    "cp \"$RDIR/lakeport-app.json\" \"$OUT_APP/Contents/Resources/lakeport-app.json\"",
    "cp \"$RDIR/Info.plist\" \"$OUT_APP/Contents/Info.plist\"",
    "if [ -f \"$RDIR/PrivacyInfo.xcprivacy\" ]; then",
    "  cp \"$RDIR/PrivacyInfo.xcprivacy\" \"$OUT_APP/Contents/Resources/PrivacyInfo.xcprivacy\"",
    "  plutil -lint \"$OUT_APP/Contents/Resources/PrivacyInfo.xcprivacy\" >/dev/null",
    "fi",
    "if [ -d \"$RDIR/resource-bundles\" ]; then",
    "  for RB in \"$RDIR\"/resource-bundles/*; do",
    "    if [ -e \"$RB\" ]; then",
    "      cp -R \"$RB\" \"$OUT_APP/Contents/Resources/\"",
    "    fi",
    "  done",
    "fi",
    "if [ -n \"$SPM_BIN\" ] && [ -d \"$SPM_BIN\" ]; then",
    "  for SB in \"$SPM_BIN\"/*.bundle; do",
    "    if [ -e \"$SB\" ]; then",
    "      cp -R \"$SB\" \"$OUT_APP/Contents/Resources/\"",
    "    fi",
    "  done",
    "fi",
    "if [ -d \"$RDIR/fonts\" ]; then",
    "  mkdir -p \"$OUT_APP/Contents/Resources/fonts\"",
    "  for TF in \"$RDIR\"/fonts/*.ttf \"$RDIR\"/fonts/*.otf; do",
    "    if [ -f \"$TF\" ]; then",
    "      cp \"$TF\" \"$OUT_APP/Contents/Resources/fonts/\"",
    "    fi",
    "  done",
    "fi",
    "if [ -d \"$RDIR/assets\" ]; then",
    "  cp -R \"$RDIR/assets\" \"$OUT_APP/Contents/Resources/assets\"",
    "fi"
  ] ++ xcfEmbedLines.toList ++ [
    "",
    "plutil -lint \"$OUT_APP/Contents/Info.plist\" >/dev/null",
    "if [ -f \"$RDIR/assets/lakeport-signing.entitlements\" ]; then",
    s!"  codesign --force {signFlags} --entitlements \"$RDIR/assets/lakeport-signing.entitlements\" \"$OUT_APP\"",
    "else",
    s!"  codesign --force {signFlags} \"$OUT_APP\"",
    "fi",
    "\"$VTOOL\" -show-build \"$FINAL_BIN\" > \"$META_DIR/vtool.txt\" || true",
    ""
  ])

/-- Fail-closed distribution signing validator for macOS `--distribute` builds.
    Refuses ad-hoc `codesign --sign -` and requires a real signing identity. -/
def validateMacosDistribution (spec : DesktopBuildSpec) : IO (Option String) := do
  if !spec.distribute then
    return none
  if spec.devModule then
    throw <| IO.userError "macOS --distribute cannot be combined with development hot-reload modules"
  let idOpt := spec.signingIdentity.map strTrim |>.filter (fun s => !s.isEmpty)
  let some identity := idOpt
    | throw <| IO.userError (
        "macOS --distribute requires a verified Developer ID / Apple Distribution signing identity " ++
        "(set LAKEPORT_MACOS_SIGNING_IDENTITY or lakeport.json distribution.macos.signingIdentity); " ++
        "refusing silent fallback to ad-hoc codesign --sign -. " ++
        "Use --release without --distribute for optimized local ad-hoc builds.")
  if identity == "-" then
    throw <| IO.userError (
      "macOS --distribute refuses ad-hoc signing identity '-'; " ++
      "provide a real Developer ID / Apple Distribution signing identity. " ++
      "Use --release without --distribute for local ad-hoc builds.")
  return some identity

/-- Pure Lean macOS `.app` packager targeting the modern ABI5/schema3/NativeFrame/NativeAppKitSurface Apple runtime (zero Python, zero retired lp2i/legacy AppKit). -/
def packageMacos (spec : DesktopBuildSpec) : IO Lean.Json := do
  let verifiedIdentity? ← validateMacosDistribution spec
  let effRelease := spec.release || spec.distribute
  if spec.hostEpoch.size != 3 then
    throw <| IO.userError "DesktopBuildSpec.hostEpoch must have 3 elements"
  if spec.hostEpoch.any (· == 0) then
    throw <| IO.userError "DesktopBuildSpec.hostEpoch elements must all be > 0"
  if spec.nodeCapacity == 0 || spec.nodeCapacity > 16777216 then
    throw <| IO.userError s!"DesktopBuildSpec.nodeCapacity out of range: {spec.nodeCapacity}"
  if spec.width == 0 || spec.width > 8192 || spec.height == 0 || spec.height > 8192 then
    throw <| IO.userError s!"DesktopBuildSpec window dimensions out of range: {spec.width}x{spec.height}"

  verifyLpcss spec.lpcss

  let taskDir ← Toolchain.getTaskDir
  let nowVal ← Ffi.nowMs
  let execName := sanitizeMacExecName spec.appName
  let title := if (strTrim spec.title).isEmpty then spec.appName else spec.title
  let minMacos := "14.0"
  let work := taskDir / s!"macos-package-{nowVal}"
  let stageDir := work / "stage"
  let tmp := work / "tmp"
  IO.FS.createDirAll tmp

  try
    IO.FS.createDirAll (stageDir / "packages/lakeport-ios/Sources/LakeportIOS")
    IO.FS.createDirAll (stageDir / "packages/lakeport-desktop/macos")
    IO.FS.createDirAll (stageDir / "packages/lakeport-web/host")
    IO.FS.createDirAll (stageDir / "packages/lakeport-host/native/dev")
    IO.FS.createDirAll (stageDir / "packages/lakeport-desktop/linux")
    IO.FS.createDirAll (stageDir / "framework-c")
    IO.FS.createDirAll (stageDir / "lean-include")

    -- Stage ONLY the modern Apple C11/Swift 6 runtime sources (no retired lp2i or legacy AppKit)
    let iosPkg := Toolchain.repoDir / "packages/lakeport-ios"
    let macPkg := Toolchain.repoDir / "packages/lakeport-desktop/macos"
    let _ ← runCmdChecked "cp" #["-a", (iosPkg / "Sources/CLakeportLP2").toString,
      (stageDir / "packages/lakeport-ios/Sources/CLakeportLP2").toString] tmp
    let _ ← runCmdChecked "cp" #["-a", (iosPkg / "Sources/LakeportIOS/Session").toString,
      (stageDir / "packages/lakeport-ios/Sources/LakeportIOS/Session").toString] tmp
    Toolchain.copyFileVerified
      (macPkg / "LakeportNativeMacAppMain.swift")
      (stageDir / "packages/lakeport-desktop/macos/LakeportNativeMacAppMain.swift")

    -- Stage canonical ABI5 runtime + shared native C11 sources preserving relative #include paths
    Toolchain.copyFileVerified (Toolchain.hostDir / "lakeport.h") (stageDir / "packages/lakeport-web/host/lakeport.h")
    Toolchain.copyFileVerified (Toolchain.hostDir / "lakeport_runtime.c") (stageDir / "packages/lakeport-web/host/lakeport_runtime.c")

    let hostNativeDir := Toolchain.repoDir / "packages/lakeport-host/native"
    copyTopLevelMatchingMac hostNativeDir (stageDir / "packages/lakeport-host/native") #[".c", ".h"]
    copyTopLevelMatchingMac (hostNativeDir / "dev") (stageDir / "packages/lakeport-host/native/dev") #[".c", ".h"]

    let desktopLinuxDir := Toolchain.repoDir / "packages/lakeport-desktop/linux"
    copyTopLevelMatchingMac desktopLinuxDir (stageDir / "packages/lakeport-desktop/linux") #[".c", ".h", ".inc"]

    Toolchain.copyFileVerified spec.lpcss (stageDir / "bundle.lpcss")
    let stagedLpcssSha ← Ffi.sha256File (stageDir / "bundle.lpcss").toString

    let leanIncSrc := Toolchain.leanTcDir / "include/lean"
    if ← leanIncSrc.pathExists then
      let _ ← runCmdChecked "cp" #["-a", leanIncSrc.toString, (stageDir / "lean-include/lean").toString] tmp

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
            let (fams, weight, italic) := macFontMetadata fn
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
        for (rel, _) in (← Toolchain.walkTree srcAssets) do
          let dst := stageDir / "assets" / rel
          if let some par := dst.parent then IO.FS.createDirAll par
          Toolchain.copyFileVerified (srcAssets / rel) dst

    let (genRootInit, stagedAppNames) ← stageMacGeneratedC (stageDir / "gen-c") spec.generatedCDir spec.rootSymbol

    -- Stage verified framework Lean C closure (never link stale prebuilt framework archives)
    let (fwFiles, fwInfo) ← ApkPackager.frameworkSources
    for fwSrc in fwFiles do
      let baseName := fwSrc.fileName.getD "framework.c"
      if !stagedAppNames.contains baseName then
        Toolchain.copyFileVerified fwSrc (stageDir / "framework-c" / baseName)

    let pluginDir := stageDir / "plugins-swift"
    let mut registerLines : Array String := #[]
    let mut frameworks : Array String := #[]
    let mut idx : Nat := 0
    for pl in spec.plugins do
      for rel in pl.macosSwift do
        let src := pl.pkgRoot / rel
        if !(← src.pathExists) then
          throw <| IO.userError s!"plugin '{pl.id}' missing macosSwift file: {src}"
        IO.FS.createDirAll pluginDir
        Toolchain.copyFileVerified src (pluginDir / s!"{idx}_{src.fileName.getD "Plugin.swift"}")
        idx := idx + 1
      for expr in pl.macosRegisterExprs do
        if !(strTrim expr).isEmpty then registerLines := registerLines.push s!"    {strTrim expr}"
      for fw in pl.macosFrameworks do
        let f := strTrim fw
        if !f.isEmpty && !frameworks.contains f then frameworks := frameworks.push f
    let hasPlugins := idx > 0 || !registerLines.isEmpty
    if hasPlugins then
      IO.FS.createDirAll pluginDir
      IO.FS.writeFile (pluginDir / "9999_LakeportPluginAutolink.swift")
        ("\n".intercalate (["import Foundation", "@_cdecl(\"lakeport_autolink_register_plugins\")",
          "public func _lakeportAutolinkRegisterPluginsEntry() {"] ++ registerLines.toList ++ ["}", ""]))

    IO.FS.writeFile (stageDir / "Info.plist") (renderMacInfoPlist title execName spec.bundleId minMacos (!fontNames.isEmpty))
    let effProjectRoot := NativeInputs.inferProjectRoot spec.projectRoot spec.appAssetsDir (some spec.generatedCDir)
    let appleNative ← NativeInputs.stageAppleProject
      effProjectRoot spec.plugins "macos" minMacos #["x86_64", "arm64"] stageDir (stageDir / "Info.plist") spec.allowNetworkResolve
    let nativeReceipts := appleNative.receipts
    for fw in appleNative.extraFrameworks do
      if !frameworks.contains fw then frameworks := frameworks.push fw
    for wfw in appleNative.extraWeakFrameworks do
      let w := s!"weak:{wfw}"
      if !frameworks.contains w then frameworks := frameworks.push w

    -- Emit canonical `lakeport.apple-app/2` bootstrap configuration verified by NativeAppConfiguration.decode
    let appCfgJson := Lean.Json.mkObj [
      ("schema", .str "lakeport.apple-app/2"),
      ("platform", .str "macos"),
      ("name", .str execName),
      ("title", .str title),
      ("bundleId", .str spec.bundleId),
      ("runtimeAbi", .num 5),
      ("wireSchema", .num 3),
      ("moduleAbi", .num 2),
      ("hostEpoch", .arr (spec.hostEpoch.map fun (n : Nat) => .num n)),
      ("nodeCapacity", .num spec.nodeCapacity),
      ("window", Lean.Json.mkObj [("width", .num spec.width), ("height", .num spec.height)]),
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

    let (appleBudget, _) ← match ← WasmCache.resolveCommonWorkerBudgetEnv with
      | .ok r => pure r
      | .error err => throw <| IO.userError err
    let some remote ← IO.getEnv "LAKEPORT_APPLE_REMOTE"
      | throw <| IO.userError "Set LAKEPORT_APPLE_REMOTE explicitly for Apple packaging"
    if (strTrim remote).isEmpty then throw <| IO.userError "LAKEPORT_APPLE_REMOTE must not be empty"
    let remoteHome ← runCmdChecked "ssh" #["-o", "BatchMode=yes", remote, "pwd"] tmp
    let remoteDir := s!"{strTrim remoteHome}/.cache/lakeport/tasks/macos-build-{execName}-{nowVal}"
    let scriptText := renderMacosBuildScript remoteDir execName minMacos genRootInit effRelease hasPlugins
      (renderAppleFrameworkFlags frameworks) (renderAppleLibFlags appleNative.extraLibraries)
      appleNative.xcframeworks appleNative.hasSwiftPm appleBudget.workers verifiedIdentity?
    IO.FS.writeFile (stageDir / "build_macos_app.sh") scriptText

    let _ ← runCmdChecked "ssh" #["-o", "BatchMode=yes", remote, s!"mkdir -p {remoteDir}"] tmp
    let _ ← runCmdChecked "rsync" #["-az", "--delete", stageDir.toString ++ "/", s!"{remote}:{remoteDir}/"] tmp
    let _ ← runCmdChecked "ssh" #["-o", "BatchMode=yes", remote, "/bin/sh", "-eu", s!"{remoteDir}/build_macos_app.sh"] tmp

    if let some par := spec.outPath.parent then IO.FS.createDirAll par
    if ← spec.outPath.pathExists then
      let _ ← runCmdChecked "rm" #["-rf", spec.outPath.toString] tmp
    IO.FS.createDirAll spec.outPath
    let metaLocal := work / "out-meta"
    IO.FS.createDirAll metaLocal

    let _ ← runCmdChecked "rsync" #["-az", "--delete", s!"{remote}:{remoteDir}/out/{execName}.app/", spec.outPath.toString ++ "/"] tmp
    let _ ← runCmdChecked "rsync" #["-az", s!"{remote}:{remoteDir}/out-meta/", metaLocal.toString ++ "/"] tmp

    -- If SwiftPM produced Package.resolved on macos-vm, pin exact git commit revisions in lakeport.native.lock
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

    let finalBin := spec.outPath / "Contents/MacOS" / execName
    if !(← finalBin.pathExists) then
      throw <| IO.userError s!"macOS native app executable missing: {finalBin}"

    let runtimeMode ← if ← (metaLocal / "runtime_mode.txt").pathExists then
      strTrim <$> IO.FS.readFile (metaLocal / "runtime_mode.txt")
    else throw <| IO.userError "macOS build did not produce runtime_mode.txt"
    if runtimeMode != "lean_macos_native_runtime" then
      throw <| IO.userError s!"macOS build reported unsupported runtime mode: {runtimeMode}"

    let symbolsVerified ← if ← (metaLocal / "symbols_verified.txt").pathExists then
      strTrim <$> IO.FS.readFile (metaLocal / "symbols_verified.txt")
    else pure ""
    if symbolsVerified != "verified" then
      throw <| IO.userError "macOS build did not pass post-link symbol gate"

    let builtArch ← if ← (metaLocal / "arch.txt").pathExists then
      strTrim <$> IO.FS.readFile (metaLocal / "arch.txt")
    else pure "x86_64"
    let vtoolSummary ← if ← (metaLocal / "vtool.txt").pathExists then
      strTake <$> (strTrim <$> IO.FS.readFile (metaLocal / "vtool.txt")) <*> pure 2000
    else pure ""

    let lakeportHSha ← Ffi.sha256File (Toolchain.hostDir / "lakeport.h").toString
    let lakeportRtSha ← Ffi.sha256File (Toolchain.hostDir / "lakeport_runtime.c").toString
    let rtModuleSha ← Ffi.sha256File (hostNativeDir / "dev/runtime_module.c").toString
    let natInstSha ← Ffi.sha256File (iosPkg / "Sources/CLakeportLP2/native_instance.c").toString
    let natModelSha ← Ffi.sha256File (iosPkg / "Sources/CLakeportLP2/native_model.c").toString
    let appShellSha ← Ffi.sha256File (macPkg / "LakeportNativeMacAppMain.swift").toString

    let receipt := Lean.Json.mkObj [
      ("schema", .str "lakeport.macos-app-receipt/2"),
      ("app_config_schema", .str "lakeport.apple-app/2"),
      ("runtime_abi", .num 5),
      ("wire_schema", .num 3),
      ("module_abi", .num 2),
      ("native_inputs", .arr nativeReceipts),
      ("native_lockfile_digest", match finalLockDigest with | some d => .str d | none => .null),
      ("privacy_manifest", .bool appleNative.hasPrivacyManifest),
      ("entitlements_signed", .bool appleNative.hasEntitlements),
      ("remote_stage", .str remoteDir),
      ("app_path", .str spec.outPath.toString),
      ("executable", .str finalBin.toString),
      ("executable_name", .str execName),
      ("executable_sha256", .str (← Ffi.sha256File finalBin.toString)),
      ("executable_bytes", .num (← IO.FS.readBinFile finalBin).size),
      ("arch", .str builtArch),
      ("min_macos", .str minMacos),
      ("bundle_id", .str spec.bundleId), ("title", .str title),
      ("width", .num spec.width), ("height", .num spec.height),
      ("runtime_mode", .str runtimeMode),
      ("symbols_verified", .bool true),
      ("root_init", .str genRootInit),
      ("plugins", .arr (spec.plugins.map fun pl => .str pl.id)),
      ("release_requested", .bool effRelease),
      ("distribute_requested", .bool spec.distribute),
      ("signingStatus", .str (if verifiedIdentity?.isSome then "verified-codesign" else "ad-hoc")),
      ("distributionVerified", .bool verifiedIdentity?.isSome),
      ("swift_optimization", .str (if effRelease then "O-wmo" else "Onone")),
      ("lpcss_sha256", .str stagedLpcssSha),
      ("fonts", .arr (fontNames.map Lean.Json.str)),
      ("framework_closure", fwInfo),
      ("frozen_hashes", Lean.Json.mkObj [
        ("lakeport.h", .str lakeportHSha),
        ("lakeport_runtime.c", .str lakeportRtSha),
        ("runtime_module.c", .str rtModuleSha),
        ("native_instance.c", .str natInstSha),
        ("native_model.c", .str natModelSha),
        ("LakeportNativeMacAppMain.swift", .str appShellSha)
      ]),
      ("vtool_summary", .str vtoolSummary)
    ]
    Toolchain.saveJson (System.FilePath.mk (spec.outPath.toString ++ ".receipt.json")) receipt
    let _ ← IO.Process.output { cmd := "rm", args := #["-rf", work.toString] }
    pure receipt
  catch e =>
    let _ ← IO.Process.output { cmd := "rm", args := #["-rf", work.toString] }
    throw e

/-! ## Linux x86_64 Native Desktop Packager -/

private def isClosureIdentChar (c : Char) : Bool :=
  c.isAlphanum || c == '_' || c == '\''

private def isClosureUpstreamMod (dep : String) : Bool :=
  dep == "Init" || dep.startsWith "Init." ||
  dep == "Std" || dep.startsWith "Std." ||
  dep == "Lean" || dep.startsWith "Lean."

private def lookupClosureArtifactSha (artifacts : Lean.Json) (exactKey : String)
    (expectedPath : System.FilePath) : IO (Option String) := do
  if let .ok sha := artifacts.getObjValAs? String exactKey then
    return some sha
  let targetReal? ← try some <$> IO.FS.realPath expectedPath catch _ => pure none
  match targetReal?, artifacts with
  | some targetReal, .obj kvs =>
    for (k, v) in kvs.toArray do
      if let some sha := v.getStr?.toOption then
        let kReal? ← try some <$> IO.FS.realPath k catch _ => pure none
        if kReal? == some targetReal then
          return some sha
    return none
  | _, _ => return none

/-- Build `libComponentEntry2Closure_linux.a` from `closureDir / "native/obj/plain"` ONLY after
    verifying `closureDir / "receipt.json"` (schema, roots, module import closure, exact `.o`
    existence & SHA-256 for every receipt module, and absence of any stale/untracked `.o` files
    on disk). Never falls back to historical `s3TaskCache` by path. -/
def buildValidatedLinuxClosureArchive (closureDir tmpDir : System.FilePath)
    (excludeModStems : Array String) : IO (System.FilePath × Lean.Json) := do
  let receiptPath := closureDir / "receipt.json"
  if !(← receiptPath.pathExists) then
    throw <| IO.userError s!"Linux native closure receipt missing: {receiptPath}"
  let receipt ← Toolchain.loadJson receiptPath
  if (receipt.getObjValAs? String "schema").toOption != some "lakeport.current-runtime-closure/1" then
    throw <| IO.userError s!"Linux native closure receipt has invalid schema at {receiptPath}"
  let .ok modules := receipt.getObjValAs? (Array Lean.Json) "modules"
    | throw <| IO.userError s!"Linux native closure receipt missing modules: {receiptPath}"
  if modules.isEmpty then
    throw <| IO.userError s!"Linux native closure receipt has no modules: {receiptPath}"
  let objSrcDir := closureDir / "native/obj/plain"
  if !(← objSrcDir.pathExists) then
    throw <| IO.userError s!"Linux native closure objects not found at {objSrcDir}"

  let mut modNames : Array String := #[]
  let mut expectedObjFiles : Std.HashMap String Bool := {}
  let mut includedObjs : Array String := #[]
  let mut excludedUsed : Array String := #[]
  for m in modules do
    let .ok name := m.getObjValAs? String "module"
      | throw <| IO.userError s!"Linux closure receipt entry missing module name: {receiptPath}"
    if name.isEmpty || modNames.contains name ||
        !(name.splitOn ".").all (fun part => !part.isEmpty && part.toList.all isClosureIdentChar) then
      throw <| IO.userError s!"invalid or duplicate Linux closure module name: {name}"
    modNames := modNames.push name
    let .ok artifacts := m.getObjVal? "artifacts"
      | throw <| IO.userError s!"Linux closure receipt entry '{name}' missing artifacts"
    let objFile := s!"{name}.o"
    let objPath := objSrcDir / objFile
    let some wantSha ← lookupClosureArtifactSha artifacts objPath.toString objPath
      | throw <| IO.userError s!"Linux closure receipt does not bind plain object {objPath}"
    if wantSha.length != 64 then
      throw <| IO.userError s!"Linux closure receipt has invalid sha256 for {objPath}"
    if !(← objPath.pathExists) then
      throw <| IO.userError s!"Linux closure expected object missing: {objPath}"
    let actualSha ← Ffi.sha256File objPath.toString
    if actualSha != wantSha then
      throw <| IO.userError s!"Linux closure object sha256 mismatch for {objPath}: got {actualSha}, expected {wantSha}"
    expectedObjFiles := expectedObjFiles.insert objFile true
    if excludeModStems.contains name then
      excludedUsed := excludedUsed.push name
    else
      includedObjs := includedObjs.push objPath.toString

  let .ok roots := receipt.getObjValAs? (Array String) "roots"
    | throw <| IO.userError s!"Linux closure receipt missing roots: {receiptPath}"
  if roots.isEmpty || !roots.all modNames.contains then
    throw <| IO.userError s!"Linux closure receipt roots missing from modules: {receiptPath}"
  for m in modules do
    let .ok imports := m.getObjValAs? (Array String) "imports"
      | throw <| IO.userError s!"Linux closure receipt entry missing imports: {receiptPath}"
    for dep in imports do
      if !isClosureUpstreamMod dep && !modNames.contains dep then
        throw <| IO.userError s!"Linux closure receipt missing transitive dependency '{dep}'"

  -- Refuse any stale/untracked `.o` member sitting in `native/obj/plain`.
  let skipFixed := #["ce2_harness_mallinfo.o", "ce2_harness.o", "ComponentEntry2Root.o", "shim-prod.o"]
  let entries ← objSrcDir.readDir
  let mut unexpectedObjs : Array String := #[]
  for e in entries do
    let fn := e.fileName
    if fn.endsWith ".o" && !skipFixed.contains fn then
      if !(expectedObjFiles.getD fn false) then
        unexpectedObjs := unexpectedObjs.push fn
  if !unexpectedObjs.isEmpty then
    let sortedUnexpected := Toolchain.sortByteOrder unexpectedObjs
    throw <| IO.userError s!"Linux closure object directory {objSrcDir} contains untracked/stale object(s) not in receipt: {", ".intercalate sortedUnexpected.toList}"

  if includedObjs.isEmpty then
    throw <| IO.userError s!"Linux closure archive has 0 remaining objects after exclusions from {objSrcDir}"
  let sortedObjs := Toolchain.sortByteOrder includedObjs
  let archiveOut := tmpDir / "libComponentEntry2Closure_linux.a"
  if let some par := archiveOut.parent then IO.FS.createDirAll par
  if ← archiveOut.pathExists then try IO.FS.removeFile archiveOut catch _ => pure ()
  let _ ← runCmdChecked "ar" (#["rcs", archiveOut.toString] ++ sortedObjs) tmpDir
  let archiveSha ← Ffi.sha256File archiveOut.toString
  let receiptSha ← Ffi.sha256File receiptPath.toString
  let provenance := Lean.Json.mkObj [
    ("closure_dir", .str closureDir.toString),
    ("receipt", .str receiptPath.toString),
    ("receipt_sha256", .str receiptSha),
    ("receipt_module_count", .num modNames.size),
    ("included_object_count", .num sortedObjs.size),
    ("excluded_modules", .arr ((Toolchain.sortByteOrder excludedUsed).map Lean.Json.str)),
    ("archive_sha256", .str archiveSha)
  ]
  pure (archiveOut, provenance)

private def ensureLinuxClosureArchive (_taskDir tmpDir : System.FilePath) (excludeModStems : Array String) :
    IO (System.FilePath × Lean.Json) :=
  buildValidatedLinuxClosureArchive Toolchain.closureReleaseDir tmpDir excludeModStems

/-- Fail-closed distribution signing validator for Linux `--distribute` builds.
    Refuses to emit an unsigned ELF binary under `--distribute`. -/
def validateLinuxDistribution (spec : DesktopBuildSpec) : IO Unit := do
  if !spec.distribute then
    return ()
  if spec.devModule then
    throw <| IO.userError "Linux --distribute cannot be combined with development hot-reload modules"
  let signerOpt := spec.linuxSigner.map strTrim |>.filter (fun s => !s.isEmpty)
  match signerOpt with
  | none =>
    throw <| IO.userError (
      "Linux --distribute requires verified package/binary signing credentials " ++
      "(set LAKEPORT_LINUX_SIGNER or lakeport.json distribution.desktop.linuxSigner); " ++
      "refusing to emit an unsigned ELF binary as a verified distribution artifact. " ++
      "Use --release without --distribute for optimized unsigned local builds.")
  | some signer =>
    throw <| IO.userError (
      s!"Linux --distribute cannot verify signature with '{signer}' inside the Linux ELF packager " ++
      "(verified Linux package signing execution is not yet integrated); " ++
      "refusing to claim distributionVerified on an unsigned ELF binary. " ++
      "Use --release without --distribute and sign the output artifact externally.")

/-- Compile and link a native Linux x86_64 LP2 desktop executable at `spec.outPath` using the full GTK4 native host. -/
def packageLinux (spec : DesktopBuildSpec) : IO Lean.Json := do
  validateLinuxDistribution spec
  if spec.hostEpoch.size != 3 then
    throw <| IO.userError s!"DesktopBuildSpec.hostEpoch must have 3 elements, got {spec.hostEpoch.size}"
  if spec.hostEpoch.any (fun n => n > 4294967295) || spec.nodeCapacity > 4294967295 then
    throw <| IO.userError "Linux epoch/node capacity exceeds the uint32 runtime representation"
  if spec.width < 64 || spec.height < 64 || spec.width > 2147483647 || spec.height > 2147483647 then
    throw <| IO.userError "Linux viewport dimensions must be in 64..2147483647"
  -- lakeport.h / Wire.Raw capacities: checked before producing an unusable artifact.
  if spec.publicCap < 56 || spec.publicCap > 2147483647 || spec.heldCap > 2147483647 then
    throw <| IO.userError "Linux public/held capacity is outside the wire representation"
  let _ ← Toolchain.checkPins Toolchain.toolchainPins "Lean 4.35 toolchain"
  verifyLpcss spec.lpcss

  let taskDir ← Toolchain.getTaskDir
  let nowVal ← Ffi.nowMs
  let slug := sanitizeExecName spec.appName
  let displayTitle := if (strTrim spec.title).isEmpty then spec.appName else spec.title
  let pid ← IO.Process.getPID
  let workDir := taskDir / s!"linux-build-{slug}-{pid}-{nowVal}"
  let tmpDir  := workDir / "tmp"
  let objDir  := workDir / "obj"
  IO.FS.createDirAll tmpDir
  IO.FS.createDirAll objDir

  -- Pin native SDK sources before any compilation. A concurrent SDK edit
  -- invalidates this build, and later publications recheck the resident pins.
  let mut hostSourcePins : Array (String × Lean.Json) := #[]
  if spec.devModule then
    let roots := #[Toolchain.hostDir,
      Toolchain.repoDir / "packages/lakeport-desktop/linux",
      Toolchain.repoDir / "packages/lakeport-host/native"] ++ spec.plugins.map (·.pkgRoot)
    for directory in roots do
      for extension in #[".c", ".h", ".inc"] do
        for source in (← collectFilesWithExt directory extension) do
          hostSourcePins := hostSourcePins.push (source.toString, .str (← Ffi.sha256File source.toString))
    hostSourcePins := hostSourcePins.qsort (fun a b => Toolchain.byteLt a.1 b.1)

  try
    let (stagedC, rootInit) ← stageDesktopGeneratedC (workDir / "gen-c") spec.generatedCDir spec.rootSymbol spec.hostEpoch spec.nodeCapacity
    let effProjectRoot := NativeInputs.inferProjectRoot spec.projectRoot spec.appAssetsDir (some spec.generatedCDir)
    let desktopDeps ← NativeInputs.stageDesktopProject effProjectRoot spec.plugins "linux" (workDir / "desktop-deps")

    -- Collect stems of app/SDK modules so we don't duplicate any symbol in libComponentEntry2Closure_linux.a
    let mut appModStems : Array String := #[]
    let origC ← collectFilesWithExt spec.generatedCDir ".c"
    for oc in origC do
      if let some st := oc.fileStem then
        if !(st.endsWith ".w32") then
          appModStems := appModStems.push st
    let (closureArchive, closureProvenance) ← ensureLinuxClosureArchive taskDir tmpDir appModStems

    -- Compile generated C + bridge objects (parallel + content-addressed persistent cache)
    let cOpt := NativeOpt.nativeOptFlag spec.release
    let linuxProfile := if spec.release then "release" else "debug"
    let genFlags := #[
      cOpt, "-fPIC", "-DNDEBUG", "-ffunction-sections", "-fdata-sections", "-w",
      "-I", (Toolchain.leanTcDir / "include").toString
    ]
    let mut genJobs : Array NativeOpt.NativeCompileJob := #[]
    let mut genObjs : Array String := #[]
    let mut idx : Nat := 0
    for sc in stagedC do
      let oPath := objDir / s!"gen_{idx}.o"
      genJobs := genJobs.push { src := sc, outObj := oPath, flags := genFlags }
      genObjs := genObjs.push oPath.toString
      idx := idx + 1
    match ← NativeOpt.compileNativeCachedBatch s!"linux-gen-{linuxProfile}" "/usr/bin/cc" genJobs tmpDir none with
    | .ok _ => pure ()
    | .error err => throw <| IO.userError s!"Linux generated C compile failed: {err}"

    let linkedBinary := workDir / "lakeport-native"

    let linuxDesktopDir := Toolchain.repoDir / "packages/lakeport-desktop/linux"
    let extHostC := linuxDesktopDir / "lakeport_linux_host.c"
    let mut linkedOk := false
    let mut nativeHostFailure := "GTK4/PangoCairo development packages or native host sources are unavailable"

    if ← extHostC.pathExists then
      -- Link the GTK4 native host with the per-instance runtime and native-width pointers.
      let pkgOut ← IO.Process.output { cmd := "pkg-config", args := #["--cflags", "--libs", "gtk4", "pangocairo", "pangoft2", "cairo", "fontconfig"] }
      if pkgOut.exitCode == 0 then
        let gtkFlags := ((strTrim pkgOut.stdout).splitOn " ").filter (fun s => !s.isEmpty) |>.toArray
        let gtkCflags := gtkFlags.filter fun f => f.startsWith "-I" || f.startsWith "-D" || f == "-pthread"
        let gtkLibs   := gtkFlags.filter fun f => f.startsWith "-l" || f.startsWith "-L" || f == "-pthread"
        let shimObj := objDir / "lakeport_runtime.o"
        let shimFlags := #[
          cOpt, "-fPIC", "-ffunction-sections", "-fdata-sections", "-std=c11",
          "-I", (Toolchain.leanTcDir / "include").toString,
          "-I", Toolchain.hostDir.toString,
          s!"-DLP_ROOT_INIT={rootInit}"
        ]
        let hostCFiles : Array System.FilePath := #[
          linuxDesktopDir / "lp2_wire_native.c",
          Toolchain.repoDir / "packages/lakeport-host/native/dev/module_loader.c",
          linuxDesktopDir / "lp_native_pure.c",
          linuxDesktopDir / "lpcss_native.c",
          linuxDesktopDir / "layout_native.c",
          linuxDesktopDir / "text_pango_native.c",
          Toolchain.repoDir / "packages/lakeport-host/native/native_text.c",
          Toolchain.repoDir / "packages/lakeport-host/native/native_style_engine.c",
          Toolchain.repoDir / "packages/lakeport-host/native/json_mini.c",
          linuxDesktopDir / "lakeport_linux_host.c"
        ]
        let hostFlags := #[
          cOpt, "-fPIC", "-ffunction-sections", "-fdata-sections", "-std=c11",
          "-I", Toolchain.hostDir.toString,
          "-I", linuxDesktopDir.toString
        ] ++ (if spec.devModule && !spec.release then #["-DLP_NATIVE_DEV=1"] else #[]) ++
          gtkCflags ++ desktopDeps.cflags
        let mut hostJobs : Array NativeOpt.NativeCompileJob := #[
          { src := Toolchain.hostDir / "lakeport_runtime.c", outObj := shimObj, flags := shimFlags }
        ]
        let mut hostObjs : Array String := #[]
        let mut hIdx : Nat := 0
        for hc in hostCFiles do
          let ho := objDir / s!"host_{hIdx}.o"
          hostJobs := hostJobs.push { src := hc, outObj := ho, flags := hostFlags }
          hostObjs := hostObjs.push ho.toString
          hIdx := hIdx + 1
        let mut hostCompileOk := true
        match ← NativeOpt.compileNativeCachedBatch s!"linux-host-{linuxProfile}" "/usr/bin/cc" hostJobs tmpDir none with
        | .ok _ => pure ()
        | .error err =>
          nativeHostFailure := err
          hostCompileOk := false
        let mut pluginObjs : Array String := #[]
        let mut pluginLibs : Array String := #[]
        let mut pluginInitCalls : Array String := #[]
        let mut pluginDecls : Array String := #[]
        let mut pIdx : Nat := 0
        for pl in spec.plugins do
          for relC in pl.linuxC do
            if hostCompileOk then
              let srcP := pl.pkgRoot / relC
              if !(← srcP.pathExists) then
                throw <| IO.userError s!"plugin '{pl.id}' missing linuxC file: {srcP}"
              let po := objDir / s!"plugin_{pIdx}.o"
              let pRes ← IO.Process.output {
                cmd := "/usr/bin/cc"
                args := #[
                  cOpt, "-fPIC", "-ffunction-sections", "-fdata-sections", "-std=c11",
                  "-I", Toolchain.hostDir.toString,
                  "-I", linuxDesktopDir.toString,
                  "-I", pl.pkgRoot.toString
                ] ++ gtkCflags ++ desktopDeps.cflags ++ #["-c", srcP.toString, "-o", po.toString]
                env := #[("TMPDIR", some tmpDir.toString), ("LC_ALL", some "C")]
              }
              if pRes.exitCode != 0 then
                nativeHostFailure := pRes.stdout ++ pRes.stderr
                hostCompileOk := false
              else
                pluginObjs := pluginObjs.push po.toString
              pIdx := pIdx + 1
          for sym in pl.linuxInitSymbols do
            let s := strTrim sym
            if !s.isEmpty then
              pluginDecls := pluginDecls.push s!"void {s}(void);"
              pluginInitCalls := pluginInitCalls.push s!"    {s}();"
          for lb in pl.linuxLibs do
            let l := strTrim lb
            if !l.isEmpty && !pluginLibs.contains l then
              pluginLibs := pluginLibs.push l
        if hostCompileOk && (!pluginObjs.isEmpty || !pluginInitCalls.isEmpty) then
          let autolinkSrc := workDir / "lakeport_plugin_autolink.c"
          let autolinkCode := String.intercalate "\n" (
            pluginDecls.toList ++ [
              "void lakeport_autolink_register_plugins(void) {"
            ] ++ pluginInitCalls.toList ++ [
              "}",
              ""
            ])
          IO.FS.writeFile autolinkSrc autolinkCode
          let autolinkObj := objDir / "lakeport_plugin_autolink.o"
          let aRes ← IO.Process.output {
            cmd := "/usr/bin/cc"
            args := #[cOpt, "-fPIC", "-ffunction-sections", "-fdata-sections", "-std=c11", "-c", autolinkSrc.toString, "-o", autolinkObj.toString]
            env := #[("TMPDIR", some tmpDir.toString), ("LC_ALL", some "C")]
          }
          if aRes.exitCode != 0 then
            nativeHostFailure := aRes.stdout ++ aRes.stderr
            hostCompileOk := false
          else
            pluginObjs := pluginObjs.push autolinkObj.toString
        if hostCompileOk && spec.devModule then
          let devDir := Toolchain.repoDir / "packages/lakeport-host/native/dev"
          let apiObj := objDir / "runtime_module.o"
          let _ ← runCmdChecked "/usr/bin/cc" #[cOpt, "-fPIC", "-std=c11", "-c",
            (devDir / "runtime_module.c").toString, "-o", apiObj.toString] tmpDir
          let modulePath := System.FilePath.mk (spec.outPath.toString ++ ".lpdev.so")
          if let some par := modulePath.parent then IO.FS.createDirAll par
          let moduleTemp := workDir / "generation.so"
          -- The stock static leanrt uses local-exec TLS and cannot be put in a
          -- shared library. Use the pinned distribution's PIC shared runtime for
          -- dev modules; application/root/shim symbols are localized per module.
          let moduleArgs := #["-shared", "-Wl,--no-undefined", "-Wl,-Bsymbolic",
            "-Wl,--version-script=" ++ (devDir / "module.exports").toString,
            apiObj.toString, shimObj.toString] ++ genObjs ++ #[
            closureArchive.toString, "-L", Toolchain.libLeanDir.toString,
            "-Wl,-rpath," ++ Toolchain.libLeanDir.toString, "-lleanshared",
            "-lpthread", "-ldl", "-lrt", "-lm", "-o", moduleTemp.toString]
          let _ ← runCmdChecked "/usr/bin/cc" moduleArgs tmpDir
          Toolchain.copyFileVerified moduleTemp modulePath
          Toolchain.saveJson (System.FilePath.mk (modulePath.toString ++ ".json")) (Lean.Json.mkObj [
            ("schema", .str "lakeport.dev-native-module/1"), ("platform", .str "linux"),
            ("path", .str modulePath.toString), ("sha256", .str (← Ffi.sha256File modulePath.toString)),
            ("isolation", .str "localized application/root/instance symbols; shared pinned Lean runtime; byte-only host API"),
            ("shared_runtime", .str (Toolchain.libLeanDir / "libleanshared.so").toString),
            ("shared_runtime_sha256", .str (← Ffi.sha256File (Toolchain.libLeanDir / "libleanshared.so").toString)),
            ("reclamation", .str "initialized libraries retained until host exit")])
        if hostCompileOk then
          let appObjPaths := (#[shimObj.toString] ++ genObjs ++ hostObjs ++ pluginObjs).map System.FilePath.mk
          let linuxArchives : Array (String × System.FilePath) := #[
            ("closure", closureArchive),
            ("Std", Toolchain.libLeanDir / "libStd.a"),
            ("Init", Toolchain.libLeanDir / "libInit.a"),
            ("leanrt", Toolchain.libLeanDir / "libleanrt.a")
          ]
          let (tsObjs, tsInputPins) ← match ← NativeOpt.buildNativeInitTreeshakeDetailed
              s!"linux-{linuxProfile}" (System.FilePath.mk "nm") "/usr/bin/cc" genFlags
              appObjPaths linuxArchives workDir tmpDir with
            | .ok outcome =>
              match outcome.stubObj with
              | some p => pure (#[p.toString], outcome.inputPins)
              | none => pure (#[], [])
            | .error err =>
              IO.eprintln s!"initializer optimization skipped: {err}"
              pure (#[], [])
          let gccLinkArgs := #["-pie", "-Wl,--gc-sections"] ++
            hostObjs ++ pluginObjs ++ #[shimObj.toString] ++ genObjs ++ tsObjs ++ #[
              closureArchive.toString,
              "-L", Toolchain.libLeanDir.toString,
              "-lStd", "-Wl,--start-group", "-lInit", "-lleanrt", "-Wl,--end-group",
              "-L", (Toolchain.leanTcDir / "lib").toString,
              "-Wl,-Bstatic", "-luv", "-lgmp", "-lc++", "-lc++abi", "-Wl,-Bdynamic"
            ] ++ gtkLibs ++ pluginLibs ++ desktopDeps.ldflags ++ desktopDeps.rpaths ++
            #["-lpthread", "-ldl", "-lrt", "-lm", "-o", linkedBinary.toString]
          WasmCache.verifyInputPins tsInputPins
          let lRes ← IO.Process.output {
            cmd := "/usr/bin/cc"
            args := gccLinkArgs
            env := #[("TMPDIR", some tmpDir.toString), ("LC_ALL", some "C")]
          }
          WasmCache.verifyInputPins tsInputPins
          if lRes.exitCode == 0 then
            linkedOk := true
          else
            nativeHostFailure := lRes.stdout ++ lRes.stderr
      else
        nativeHostFailure := s!"pkg-config GTK4/PangoCairo dependencies failed (exit {pkgOut.exitCode}):\n{pkgOut.stdout}{pkgOut.stderr}"
    else
      nativeHostFailure := s!"missing Linux native host source: {extHostC}"

    if !linkedOk then
      throw <| IO.userError s!"Linux native host build failed: {strTake nativeHostFailure 6000}"

    if spec.release then
      let _ ← runCmdChecked "strip" #["--strip-all", linkedBinary.toString] tmpDir
    if let some outPar := spec.outPath.parent then
      IO.FS.createDirAll outPar
    Toolchain.copyFileVerified linkedBinary spec.outPath
    let _ ← runCmdChecked "chmod" #["755", spec.outPath.toString] tmpDir

    -- Stage bundle.lpcss, <outPath>.lpcss, lakeport-app.json, fonts, and bundled `.so` libs next to spec.outPath
    let outDir := spec.outPath.parent.getD (System.FilePath.mk ".")
    for (relDest, stagedPath, _) in desktopDeps.bundledLibs do
      let dst := outDir / relDest
      if let some par := dst.parent then IO.FS.createDirAll par
      Toolchain.copyFileVerified stagedPath dst
    for (destRel, stagedPath) in desktopDeps.stagedResources do
      let dst := outDir / "assets" / destRel
      if let some par := dst.parent then IO.FS.createDirAll par
      Toolchain.copyFileVerified stagedPath dst
    let sidecarLpcss : System.FilePath := spec.outPath.toString ++ ".lpcss"
    let dirBundleLpcss := outDir / "bundle.lpcss"
    Toolchain.copyFileVerified spec.lpcss sidecarLpcss
    if dirBundleLpcss.toString != spec.lpcss.toString then
      Toolchain.copyFileVerified spec.lpcss dirBundleLpcss

    let fontsSrc := Toolchain.repoDir / "packages/lakeport-style/fonts"
    let mut fontNames : Array String := #[]
    if ← fontsSrc.pathExists then
      let ttfFiles ← collectFilesWithExt fontsSrc ".ttf"
      if !ttfFiles.isEmpty then
        let fontsDst := outDir / "fonts"
        IO.FS.createDirAll fontsDst
        for tf in ttfFiles do
          if let some fn := tf.fileName then
            if (fontsDst / fn).toString != tf.toString then
              Toolchain.copyFileVerified tf (fontsDst / fn)
            fontNames := fontNames.push fn

    if let some srcAssets := spec.appAssetsDir then
      if (← srcAssets.pathExists) && (← srcAssets.isDir) then
        let dstAssets := outDir / "assets"
        if dstAssets.toString != srcAssets.toString then
          let _ ← IO.Process.output { cmd := "rm", args := #["-rf", dstAssets.toString] }
          let walked ← Toolchain.walkTree srcAssets
          for (rel, _) in walked do
            let dstFile := dstAssets / rel
            if let some par := dstFile.parent then
              IO.FS.createDirAll par
            Toolchain.copyFileVerified (srcAssets / rel) dstFile

    let mut appCfgPairs : Array (String × Lean.Json) := #[
      ("schema", .str "lakeport.linux-app/2"),
      ("name", .str slug),
      ("title", .str displayTitle),
      ("bundleId", .str spec.bundleId),
      ("width", .num spec.width),
      ("height", .num spec.height),
      ("stylesheet", .str "bundle.lpcss"),
      ("hostEpoch", .arr (spec.hostEpoch.map fun (n : Nat) => .num n)),
      ("nodeCapacity", .num spec.nodeCapacity),
      ("publicCap", .num spec.publicCap),
      ("heldCap", .num spec.heldCap)
    ]
    if !spec.plugins.isEmpty then
      appCfgPairs := appCfgPairs.push ("plugins", .arr (spec.plugins.map fun pl => Lean.Json.str pl.id))
    let appCfg := Lean.Json.mkObj appCfgPairs.toList
    Toolchain.saveJson (outDir / "lakeport-app.json") appCfg

    let binSha ← Ffi.sha256File spec.outPath.toString
    let binBytes := (← IO.FS.readBinFile spec.outPath).size
    let lpcssSha ← Ffi.sha256File spec.lpcss.toString

    for (path, value) in hostSourcePins do
      let .str hash := value | throw <| IO.userError "invalid Linux source pin"
      if (← Ffi.sha256File path) != hash then
        throw <| IO.userError s!"native SDK changed during Linux build: {path}"
    let receipt := Lean.Json.mkObj [
      ("host_source_pins", Lean.Json.mkObj hostSourcePins.toList),
      ("schema", .str "lakeport.linux-desktop-receipt/1"),
      ("out_path", .str spec.outPath.toString),
      ("executable_sha256", .str binSha),
      ("executable_bytes", .num binBytes),
      ("app_name", .str spec.appName),
      ("bundle_id", .str spec.bundleId),
      ("title", .str displayTitle),
      ("width", .num spec.width),
      ("height", .num spec.height),
      ("host_mode", .str "lakeport_linux_host_gtk4"),
      ("root_init", .str rootInit),
      ("lpcss_sha256", .str lpcssSha),
      ("fonts", .arr (fontNames.map Lean.Json.str)),
      ("closure_provenance", closureProvenance),
      ("native_dependencies", .arr desktopDeps.receipts),
      ("release_requested", .bool spec.release),
      ("distribute_requested", .bool spec.distribute),
      ("signingStatus", .str "unsigned"),
      ("distributionVerified", .bool false)
    ]
    Toolchain.saveJson (System.FilePath.mk (spec.outPath.toString ++ ".receipt.json")) receipt
    let _ ← IO.Process.output { cmd := "rm", args := #["-rf", workDir.toString] }
    pure receipt
  catch e =>
    let _ ← IO.Process.output { cmd := "rm", args := #["-rf", workDir.toString] }
    throw e

/-- Fail-closed distribution signing validator for Windows `--distribute` builds.
    Refuses to emit an unsigned PE executable under `--distribute`. -/
def validateWindowsDistribution (spec : DesktopBuildSpec) : IO Unit := do
  if !spec.distribute then
    return ()
  if spec.devModule then
    throw <| IO.userError "Windows --distribute cannot be combined with development hot-reload modules"
  let certOpt := spec.windowsCertificate.map strTrim |>.filter (fun s => !s.isEmpty)
  match certOpt with
  | none =>
    throw <| IO.userError (
      "Windows --distribute requires a verified Authenticode signing certificate " ++
      "(set LAKEPORT_WINDOWS_CERT or lakeport.json distribution.desktop.windowsCertificate); " ++
      "refusing to emit an unsigned PE executable as a verified distribution artifact. " ++
      "Use --release without --distribute for optimized unsigned local builds.")
  | some cert =>
    throw <| IO.userError (
      s!"Windows --distribute cannot execute Authenticode signing with '{cert}' inside the Linux-hosted Windows packager " ++
      "(verified Authenticode signing execution is not yet integrated); " ++
      "refusing to claim distributionVerified on an unsigned PE executable. " ++
      "Use --release without --distribute and sign the output .exe with signtool/osslsigncode.")

def packageWindows (spec : DesktopBuildSpec) : IO Lean.Json := do
  validateWindowsDistribution spec
  if spec.devModule && spec.release then
    throw <| IO.userError "native development modules cannot be enabled in a release Windows host"
  if spec.hostEpoch.size != 3 then
    throw <| IO.userError "Windows hostEpoch must have 3 elements"
  if spec.hostEpoch.any (fun n => n > 4294967295) || spec.nodeCapacity > 4294967295 then
    throw <| IO.userError "Windows epoch/node capacity exceeds the uint32 runtime representation"
  if spec.width < 64 || spec.height < 64 || spec.width > 2147483647 || spec.height > 2147483647 then
    throw <| IO.userError "Windows viewport dimensions must be in 64..2147483647"
  if spec.publicCap < 56 || spec.publicCap > 2147483647 || spec.heldCap > 2147483647 then
    throw <| IO.userError "Windows public/held capacity is outside the wire representation"
  verifyLpcss spec.lpcss
  let taskDir ← Toolchain.getTaskDir
  let nowVal ← Ffi.nowMs
  let owner ← IO.Process.getPID
  let work := taskDir / s!"windows-package-{owner}-{nowVal}"
  let tmp := work / "tmp"
  IO.FS.createDirAll tmp
  try
    let project := work / "project"
    let native := project / ".lakeport/native/windows"
    let (_, rootInit) ← stageDesktopGeneratedC (native / "c") spec.generatedCDir spec.rootSymbol spec.hostEpoch spec.nodeCapacity
    let effProjectRoot := NativeInputs.inferProjectRoot spec.projectRoot spec.appAssetsDir (some spec.generatedCDir)
    let desktopDeps ← NativeInputs.stageDesktopProject effProjectRoot spec.plugins "windows" (work / "desktop-deps")
    Toolchain.copyFileVerified spec.lpcss (native / "bundle.lpcss")
    if let some srcAssets := spec.appAssetsDir then
      if (← srcAssets.pathExists) && (← srcAssets.isDir) then
        let walked ← Toolchain.walkTree srcAssets
        for (rel, _) in walked do
          let dstFile := project / "assets" / rel
          if let some par := dstFile.parent then
            IO.FS.createDirAll par
          Toolchain.copyFileVerified (srcAssets / rel) dstFile
    for (destRel, stagedPath) in desktopDeps.stagedResources do
      let dstFile := project / "assets" / destRel
      if let some par := dstFile.parent then IO.FS.createDirAll par
      Toolchain.copyFileVerified stagedPath dstFile
    -- Stage optional Windows C/C++ plugin sources + autolink registration hook
    let winPluginDir := work / "plugins-win"
    let mut winLibs : Array String := #[]
    for lb in desktopDeps.ldflags do
      let l := strTrim lb
      if !l.isEmpty && !winLibs.contains l then
        winLibs := winLibs.push l
    let mut winDecls : Array String := #[]
    let mut winCalls : Array String := #[]
    let mut wpIdx : Nat := 0
    for pl in spec.plugins do
      for relCpp in pl.windowsCpp do
        let srcP := pl.pkgRoot / relCpp
        if !(← srcP.pathExists) then
          throw <| IO.userError s!"plugin '{pl.id}' missing windowsCpp file: {srcP}"
        IO.FS.createDirAll winPluginDir
        let baseName := srcP.fileName.getD s!"plugin_{wpIdx}.cpp"
        Toolchain.copyFileVerified srcP (winPluginDir / s!"{wpIdx}_{baseName}")
        wpIdx := wpIdx + 1
      for sym in pl.windowsInitSymbols do
        let s := strTrim sym
        if !s.isEmpty then
          winDecls := winDecls.push s!"extern \"C\" void {s}(void);"
          winCalls := winCalls.push s!"    {s}();"
      for lb in pl.windowsLibs do
        let l := strTrim lb
        if !l.isEmpty && !winLibs.contains l then
          winLibs := winLibs.push l
    if wpIdx > 0 || !winCalls.isEmpty then
      IO.FS.createDirAll winPluginDir
      let autolinkCpp := String.intercalate "\n" (
        winDecls.toList ++ [
          "extern \"C\" void lakeport_autolink_register_plugins(void) {"
        ] ++ winCalls.toList ++ [
          "}",
          ""
        ])
      IO.FS.writeFile (winPluginDir / "9999_lakeport_plugin_autolink.cpp") autolinkCpp
    let slug := sanitizeExecName (String.ofList (spec.appName.toList.filter fun c => c.toNat < 128))
    let title := if (strTrim spec.title).isEmpty then spec.appName else spec.title
    let quote := fun (v : String) => (Lean.Json.str v).compress
    IO.FS.writeFile (project / "lakefile.toml")
      s!"name = {quote slug}\ntitle = {quote title}\nbundleId = {quote spec.bundleId}\nhostEpoch = [{spec.hostEpoch[0]!}, {spec.hostEpoch[1]!}, {spec.hostEpoch[2]!}]\n"
    let metadata := project / "windows-metadata.json"
    Toolchain.saveJson metadata (Lean.Json.mkObj [
      ("schema", .str "lakeport.windows-app/2"),
      ("name", .str slug), ("title", .str title), ("bundleId", .str spec.bundleId),
      ("hostEpoch", .arr (spec.hostEpoch.map fun (n : Nat) => .num n)),
      ("publicCap", .num spec.publicCap), ("heldCap", .num spec.heldCap),
      ("width", .num spec.width), ("height", .num spec.height),
      ("stylesheet", .str "bundle.lpcss")])
    let out := work / "out"
    let script := Toolchain.repoDir / "packages/lakeport-desktop/windows/build_windows_app.sh"
    let args := #[script.toString, project.toString, "--out-dir", out.toString, "--root-init", rootInit] ++
      (if spec.release then #["--release"] else #[]) ++ (if spec.devModule then #["--dev-module"] else #[])
    let mut winEnv : Array (String × Option String) := #[
      ("TMPDIR", some tmp.toString),
      ("LAKEPORT_WIN_APP_TMP", some (work / "scratch").toString),
      ("LAKEPORT_WIN_METADATA", some metadata.toString),
      ("LAKEPORT_WIN_WIDTH", some (toString spec.width)),
      ("LAKEPORT_WIN_HEIGHT", some (toString spec.height))
    ]
    if ← winPluginDir.pathExists then
      winEnv := winEnv.push ("LAKEPORT_WIN_PLUGIN_DIR", some winPluginDir.toString)
    if !winLibs.isEmpty then
      winEnv := winEnv.push ("LAKEPORT_WIN_PLUGIN_LIBS", some (" ".intercalate winLibs.toList))
    let res ← IO.Process.output {
      cmd := "bash"
      args := args
      env := winEnv }
    if res.exitCode != 0 then
      throw <| IO.userError s!"Windows build failed: {strTake (res.stdout ++ res.stderr) 6000}"
    let built := out / (slug ++ ".exe")
    if let some parent := spec.outPath.parent then IO.FS.createDirAll parent
    Toolchain.copyFileVerified built spec.outPath
    let dest := spec.outPath.parent.getD (System.FilePath.mk ".")
    for (relDest, stagedPath, _) in desktopDeps.bundledLibs do
      let dst := dest / relDest
      if let some par := dst.parent then IO.FS.createDirAll par
      Toolchain.copyFileVerified stagedPath dst
    for name in #["bundle.lpcss", "lakeport-app.json"] do
      Toolchain.copyFileVerified (out / name) (dest / name)
    let _ ← runCmdChecked "cp" #["-a", (out / "fonts").toString, dest.toString] tmp
    if ← (out / "assets").pathExists then
      let _ ← IO.Process.output { cmd := "rm", args := #["-rf", (dest / "assets").toString] }
      let _ ← runCmdChecked "cp" #["-a", (out / "assets").toString, (dest / "assets").toString] tmp
    let receipt ← Toolchain.loadJson (System.FilePath.mk (built.toString ++ ".receipt.json"))
    -- VC runtime DLLs are application-local build outputs, never an implicit PATH
    -- dependency. Carry exactly the audited receipt entries to the final app dir.
    if let .ok (.arr dlls) := receipt.getObjVal? "runtime_dlls" then
      for dll in dlls do
        let name ← match dll.getObjValAs? String "file" with
          | .ok n => pure n
          | .error e => throw <| IO.userError e
        let expected ← match dll.getObjValAs? String "sha256" with
          | .ok h => pure h
          | .error e => throw <| IO.userError e
        if name.isEmpty || name.contains '/' || name.contains '\\' || !(name.endsWith ".dll") then
          throw <| IO.userError "unsafe runtime DLL receipt entry"
        let source := out / name
        if (← Ffi.sha256File source.toString) != expected then
          throw <| IO.userError s!"Windows runtime DLL hash mismatch: {name}"
        Toolchain.copyFileVerified source (dest / name)
    let receipt ← if spec.devModule then do
      let module := System.FilePath.mk (built.toString.replace ".exe" ".lpdev.dll")
      let target := System.FilePath.mk (spec.outPath.toString ++ ".lpdev.dll")
      let info ← match receipt.getObjVal? "dev_module" with
        | .ok value => pure value
        | .error error => throw <| IO.userError s!"Windows module receipt missing: {error}"
      let hash ← match info.getObjValAs? String "sha256" with
        | .ok value => pure value
        | .error error => throw <| IO.userError error
      if (← Ffi.sha256File module.toString) != hash then throw <| IO.userError "Windows module artifact/receipt mismatch"
      Toolchain.copyFileVerified module target
      pure (receipt.setObjVal! "dev_module" (info.setObjVal! "path" (.str target.toString)))
    else pure receipt
    let receipt := ((((((receipt.setObjVal! "out_path" (.str spec.outPath.toString)).setObjVal!
      "native_dependencies" (.arr desktopDeps.receipts)).setObjVal!
      "release_requested" (.bool spec.release)).setObjVal!
      "distribute_requested" (.bool spec.distribute)).setObjVal!
      "signingStatus" (.str "unsigned")).setObjVal!
      "distributionVerified" (.bool false))
    Toolchain.saveJson (System.FilePath.mk (spec.outPath.toString ++ ".receipt.json")) receipt
    pure receipt
  finally
    if !spec.devModule then
      let _ ← IO.Process.output { cmd := "rm", args := #["-rf", work.toString] }
      pure ()

end LakeportCli.DesktopPackager
