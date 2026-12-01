import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Toml

namespace LakeportCli.Project

/-! ## Target Constants & Normalization -/

def variantTargets : Array String := #["web", "android", "ios", "desktop"]

def allBuildTargets : Array String := #["web", "android", "ios", "macos", "linux", "windows"]

/-- Native (non-web) targets accepted by `prepare-native` and `build`. -/
def nativeTargets : Array String := #["android", "ios", "macos", "linux", "windows"]

def excludedDirs : Array String := #[
  ".lake", ".lakeport", "dist", "tests", "node_modules", ".git", "evidence"
]

def normalizeVariantTarget (target : String) : String :=
  match target with
  | "macos" | "linux" | "windows" => "desktop"
  | _ => target

/-! ## Canonical Path Resolution -/

/-- Lexically normalize an absolute or relative path against `cwd`, resolving `.` and `..`.
    Preserves Windows drive prefixes (e.g. `C:/...`) and normalizes backslashes. -/
private def normalizePathLexical (cwd : System.FilePath) (p : System.FilePath) : System.FilePath := Id.run do
  let raw := Toolchain.normSlashes (if p.isRelative then (cwd / p).toString else p.toString)
  let (drivePrefix, rest) : String × String :=
    if raw.length >= 2 && (raw.toList[0]!).isAlpha && raw.toList[1]! == ':' then
      (strTake raw 2, strDrop raw 2)
    else
      ("", raw)
  let parts := rest.splitOn "/"
  let mut stack : Array String := #[]
  for seg in parts do
    if seg.isEmpty || seg == "." then
      continue
    else if seg == ".." then
      if !stack.isEmpty then
        stack := stack.pop
    else
      stack := stack.push seg
  if !drivePrefix.isEmpty then
    if stack.isEmpty then
      return System.FilePath.mk (drivePrefix ++ "/")
    else
      return System.FilePath.mk (drivePrefix ++ "/" ++ "/".intercalate stack.toList)
  else if stack.isEmpty then
    return System.FilePath.mk "/"
  else
    return System.FilePath.mk ("/" ++ "/".intercalate stack.toList)

/-- Resolve `p` to a canonical absolute `System.FilePath` (`realPath` when existing on disk,
    falling back cleanly to lexically normalized path when not yet created). -/
def resolvePath (p : System.FilePath) : IO System.FilePath := do
  let cwd ← IO.currentDir
  let norm := normalizePathLexical cwd p
  if ← norm.pathExists then
    try
      IO.FS.realPath norm
    catch _ =>
      pure norm
  else
    match norm.parent, norm.fileName with
    | some par, some fname =>
      if ← par.pathExists then
        try
          let realPar ← IO.FS.realPath par
          pure (realPar / fname)
        catch _ =>
          pure norm
      else
        pure norm
    | _, _ => pure norm

/-! ## JSON Extraction Helpers for `[lakeport]` Configuration

Consumer inventory (configuration admission, not a restriction of kernel Nat domains):
* Build's generated app epoch uses UInt32; ApkPackager's lp2_root_spec_t stores
  epoch and node capacity as uint32_t. Node capacity remains Nat in the app model.
* web caps reach lakeport.h lp_dispatch: public minimum 56, frame maximum
  2147483647 (Wire.Raw.maxBytes); held may be zero.
* web commandAck.messageId reaches wire2.mjs u32; delayMs reaches boot.mjs
  setTimeout, whose signed 32-bit delay overflows above 2147483647.
* Desktop width/height reach Linux int/GTK default size; its config admission
  requires 64..INT_MAX. Windows also consumes signed dimensions.
* Android minSdk/targetSdk/versionCode reach aapt2 integer options/manifest and
  minSdk additionally reaches d8 --min-api/NDK tool selection: positive Int32.
  This is representation admission, not a claim that every SDK exists locally.
No separate project nodeBudget field exists; naturally unbounded app models are
unchanged. Explicit null is provided invalid input, never an absent default.
-/

private def getOptField? (j : Lean.Json) (key : String) : Option Lean.Json :=
  match j with
  | .obj _ =>
    match j.getObjVal? key with
    | .ok v => some v
    | .error _ => none
  | _ => none

private def expectString (cfgPath : System.FilePath) (ctx : String) (j : Lean.Json) :
    Except CliError String :=
  match j with
  | .str s => .ok s
  | _ => .error (.projectError s!"{cfgPath}: expected string for {ctx}")

private def expectNat (cfgPath : System.FilePath) (ctx : String) (j : Lean.Json) :
    Except CliError Nat :=
  match j.getNat? with
  | .ok n => .ok n
  | .error _ => .error (.projectError s!"{cfgPath}: expected non-negative integer for {ctx}")

/-- Admission at the configuration boundary, before bounded literals are emitted.
    Keep the stored Nat model; these limits come from executed host consumers. -/
private def expectNatRange (cfgPath : System.FilePath) (ctx : String)
    (lo hi : Nat) (j : Lean.Json) : Except CliError Nat := do
  let n ← expectNat cfgPath ctx j
  if n < lo || n > hi then
    throw (.projectError s!"{cfgPath}: {ctx} must be in {lo}..{hi} (got {n})")
  return n

private def expectObj (cfgPath : System.FilePath) (ctx : String) (j : Lean.Json) :
    Except CliError Lean.Json :=
  match j with
  | .obj _ => .ok j
  | _ => .error (.projectError s!"{cfgPath}: expected table for {ctx}")

private def getOptStr (cfgPath : System.FilePath) (ctx : String) (j : Lean.Json) (key : String) :
    Except CliError (Option String) := do
  match getOptField? j key with
  | none => return none
  | some v => return some (← expectString cfgPath s!"{ctx}.{key}" v)

private def getStrD (cfgPath : System.FilePath) (ctx : String) (j : Lean.Json) (key : String) (dflt : String) :
    Except CliError String := do
  match ← getOptStr cfgPath ctx j key with
  | some s => return s
  | none => return dflt

private def getNatRangeD (cfgPath : System.FilePath) (ctx : String) (j : Lean.Json)
    (key : String) (dflt lo hi : Nat) : Except CliError Nat := do
  match getOptField? j key with
  | none => return dflt
  | some v => expectNatRange cfgPath s!"{ctx}.{key}" lo hi v

private def parseCapsConfig (cfgPath : System.FilePath) (j : Lean.Json) : Except CliError CapsConfig := do
  let obj ← expectObj cfgPath "[lakeport.web.caps]" j
  let publicCap ← getNatRangeD cfgPath "[lakeport.web.caps]" obj "publicCap" 262144 56 2147483647
  let heldCap ← getNatRangeD cfgPath "[lakeport.web.caps]" obj "heldCap" 262144 0 2147483647
  return { publicCap, heldCap }

private def parseCommandAckConfig (cfgPath : System.FilePath) (j : Lean.Json) :
    Except CliError CommandAckConfig := do
  let obj ← expectObj cfgPath "[lakeport.web.commandAck]" j
  let messageId ← match getOptField? obj "messageId" with
    | some v => expectNatRange cfgPath "[lakeport.web.commandAck].messageId" 0 4294967295 v
    | none => .error (.projectError s!"{cfgPath}: [lakeport.web.commandAck] missing messageId")
  let delayMs ← getNatRangeD cfgPath "[lakeport.web.commandAck]" obj "delayMs" 120 0 2147483647
  return { messageId, delayMs }

/-- Validate and normalize one SSG route: it must start with `/`, contain no `..`, `//`, `\`,
    query/fragment or NUL, and use only `[A-Za-z0-9._~-]` path segments. Trailing `/` is dropped
    (except for the root `/`). -/
def validateSsgRoute (r : String) : Except String String := do
  if !r.startsWith "/" then
    throw s!"route '{r}' must start with '/'"
  if (r.splitOn "..").length > 1 then
    throw s!"route '{r}' must not contain '..'"
  if (r.splitOn "//").length > 1 then
    throw s!"route '{r}' must not contain '//'"
  for c in r.toList do
    let ok := c.isAlphanum || c == '/' || c == '-' || c == '_' || c == '.' || c == '~'
    if !ok then
      throw s!"route '{r}' contains unsupported character '{c}' (allowed: A-Z a-z 0-9 / - _ . ~)"
  let norm := if r != "/" && r.endsWith "/" then String.ofList r.toList.dropLast else r
  for seg in norm.splitOn "/" do
    if seg == "." then
      throw s!"route '{r}' must not contain '.' segments"
  return norm

/-- Validate a route list, normalizing and de-duplicating (first occurrence wins). -/
def validateSsgRoutes (ctx : String) (rs : Array String) : Except String (Array String) := do
  let mut out : Array String := #[]
  for r in rs do
    let n ← match validateSsgRoute r with
      | .ok n => pure n
      | .error e => throw s!"{ctx}: {e}"
    if !out.contains n then
      out := out.push n
  return out

private def getStrArrayD (cfgPath : System.FilePath) (ctx : String) (j : Lean.Json) (key : String) :
    Except CliError (Array String) := do
  match getOptField? j key with
  | none => return #[]
  | some (.arr xs) =>
    let mut out : Array String := #[]
    for x in xs do
      out := out.push (← expectString cfgPath s!"{ctx}.{key}[]" x)
    return out
  | some _ => .error (.projectError s!"{cfgPath}: expected array of strings for {ctx}.{key}")

private def parseWebConfig (cfgPath : System.FilePath) (j : Lean.Json) : Except CliError WebConfig := do
  let obj ← expectObj cfgPath "[lakeport.web]" j
  let dflt : WebConfig := {}
  let title ← getOptStr cfgPath "[lakeport.web]" obj "title"
  let description ← getOptStr cfgPath "[lakeport.web]" obj "description"
  let themeColor ← getStrD cfgPath "[lakeport.web]" obj "themeColor" dflt.themeColor
  let loading ← getStrD cfgPath "[lakeport.web]" obj "loading" dflt.loading
  let failure ← getStrD cfgPath "[lakeport.web]" obj "failure" dflt.failure
  let caps ← match getOptField? obj "caps" with
    | some v => parseCapsConfig cfgPath v
    | none => pure {}
  let commandAck ← match getOptField? obj "commandAck" with
    | some v => some <$> parseCommandAckConfig cfgPath v
    | none => pure none
  let mode ← getStrD cfgPath "[lakeport.web]" obj "mode" dflt.mode
  if mode != "spa" && mode != "ssg" then
    throw (.projectError s!"{cfgPath}: [lakeport.web].mode must be \"spa\" or \"ssg\" (got \"{mode}\")")
  let rawRoutes ← getStrArrayD cfgPath "[lakeport.web]" obj "ssgRoutes"
  let rawStatic ← getStrArrayD cfgPath "[lakeport.web]" obj "staticOnlyRoutes"
  let ssgRoutes ← match validateSsgRoutes "[lakeport.web].ssgRoutes" rawRoutes with
    | .ok v => pure v
    | .error e => .error (.projectError s!"{cfgPath}: {e}")
  let staticOnlyRoutes ← match validateSsgRoutes "[lakeport.web].staticOnlyRoutes" rawStatic with
    | .ok v => pure v
    | .error e => .error (.projectError s!"{cfgPath}: {e}")
  let siteOrigin ← getOptStr cfgPath "[lakeport.web]" obj "siteOrigin"
  let favicon ← getOptStr cfgPath "[lakeport.web]" obj "favicon"
  let ogImage ← getOptStr cfgPath "[lakeport.web]" obj "ogImage"
  let entry ← getOptStr cfgPath "[lakeport.web]" obj "entry"
  let mut routes : Array WebRouteMeta := #[]
  if let some rv := getOptField? obj "routes" then
    match rv with
    | .arr items =>
      for it in items do
        let robj ← expectObj cfgPath "[[lakeport.web.routes]]" it
        let some rRaw ← getOptStr cfgPath "[[lakeport.web.routes]]" robj "route"
          | throw (.projectError s!"{cfgPath}: [[lakeport.web.routes]] entry requires a 'route' string")
        let rNorm ← match validateSsgRoutes "[[lakeport.web.routes]].route" #[rRaw] with
          | .ok arr => pure (arr[0]?.getD rRaw)
          | .error e => .error (.projectError s!"{cfgPath}: {e}")
        let rTitle ← getOptStr cfgPath "[[lakeport.web.routes]]" robj "title"
        let rDesc ← getOptStr cfgPath "[[lakeport.web.routes]]" robj "description"
        routes := routes.push { route := rNorm, title := rTitle, description := rDesc }
    | _ =>
      throw (.projectError s!"{cfgPath}: [lakeport.web].routes must be an array of tables")
  let split ← match getOptField? obj "split" with
    | none => pure none
    | some (.bool b) => pure (some b)
    | some _ => throw (.projectError s!"{cfgPath}: [lakeport.web].split must be a boolean")
  let deferredModules ← getStrArrayD cfgPath "[lakeport.web]" obj "deferredModules"
  let rawDeferredRoutes ← getStrArrayD cfgPath "[lakeport.web]" obj "deferredRoutes"
  let deferredRoutes ← match validateSsgRoutes "[lakeport.web].deferredRoutes" rawDeferredRoutes with
    | .ok v => pure v
    | .error e => .error (.projectError s!"{cfgPath}: {e}")
  return {
    title, description, themeColor, loading, failure, caps, commandAck,
    mode, ssgRoutes, staticOnlyRoutes, siteOrigin, favicon, ogImage, entry, routes, split, deferredModules, deferredRoutes
  }

/-- Effective SSG route set (documented policy): explicit `ssgRoutes` (or `#["/"]` when none are given),
    followed by any `staticOnlyRoutes` not already listed — static-only routes are implicitly added. -/
def effectiveSsgRoutes (w : WebConfig) : Array String :=
  let base := if w.ssgRoutes.isEmpty then #["/"] else w.ssgRoutes
  w.staticOnlyRoutes.foldl (init := base) fun acc r => if acc.contains r then acc else acc.push r

private def parseAndroidSigningToml (cfgPath : System.FilePath) (ctx : String) (j : Lean.Json) :
    Except CliError AndroidSigningToml := do
  let obj ← expectObj cfgPath ctx j
  let ks1 ← getOptStr cfgPath ctx obj "keystore"
  let ks2 ← getOptStr cfgPath ctx obj "keystorePath"
  let al1 ← getOptStr cfgPath ctx obj "keyAlias"
  let al2 ← getOptStr cfgPath ctx obj "key_alias"
  let sp1 ← getOptStr cfgPath ctx obj "keystorePasswordEnv"
  let sp2 ← getOptStr cfgPath ctx obj "storePasswordEnv"
  let sp3 ← getOptStr cfgPath ctx obj "keystore_password_env"
  let kp1 ← getOptStr cfgPath ctx obj "keyPasswordEnv"
  let kp2 ← getOptStr cfgPath ctx obj "key_password_env"
  return {
    keystore := ks1.orElse fun _ => ks2
    keyAlias := al1.orElse fun _ => al2
    keystorePasswordEnv := sp1.orElse fun _ => sp2.orElse fun _ => sp3
    keyPasswordEnv := kp1.orElse fun _ => kp2
  }

private def mergeAndroidSigningToml (primary fallback : AndroidSigningToml) : AndroidSigningToml := {
  keystore := primary.keystore.orElse fun _ => fallback.keystore
  keyAlias := primary.keyAlias.orElse fun _ => fallback.keyAlias
  keystorePasswordEnv := primary.keystorePasswordEnv.orElse fun _ => fallback.keystorePasswordEnv
  keyPasswordEnv := primary.keyPasswordEnv.orElse fun _ => fallback.keyPasswordEnv
}

private def parseAndroidConfig (cfgPath : System.FilePath) (j : Lean.Json) :
    Except CliError AndroidConfig := do
  let obj ← expectObj cfgPath "[lakeport.android]" j
  let dflt : AndroidConfig := {}
  let applicationId ← getOptStr cfgPath "[lakeport.android]" obj "applicationId"
  let title ← getOptStr cfgPath "[lakeport.android]" obj "title"
  let minSdk ← getNatRangeD cfgPath "[lakeport.android]" obj "minSdk" dflt.minSdk 1 2147483647
  let targetSdk ← getNatRangeD cfgPath "[lakeport.android]" obj "targetSdk" dflt.targetSdk 1 2147483647
  let versionCode ← getNatRangeD cfgPath "[lakeport.android]" obj "versionCode" dflt.versionCode 1 2147483647
  let versionName ← getStrD cfgPath "[lakeport.android]" obj "versionName" dflt.versionName
  let signing ← match getOptField? obj "signing" with
    | some sv => parseAndroidSigningToml cfgPath "[lakeport.android.signing]" sv
    | none => pure {}
  return { applicationId, title, minSdk, targetSdk, versionCode, versionName, signing }

private def parseAppleSigningToml (cfgPath : System.FilePath) (ctx : String) (j : Lean.Json) :
    Except CliError AppleSigningToml := do
  let obj ← expectObj cfgPath ctx j
  let id1 ← getOptStr cfgPath ctx obj "signingIdentity"
  let id2 ← getOptStr cfgPath ctx obj "signing_identity"
  let id3 ← getOptStr cfgPath ctx obj "identity"
  let prof1 ← getOptStr cfgPath ctx obj "provisioningProfile"
  let prof2 ← getOptStr cfgPath ctx obj "provisioning_profile"
  let team1 ← getOptStr cfgPath ctx obj "teamId"
  let team2 ← getOptStr cfgPath ctx obj "team_id"
  return {
    signingIdentity := id1.orElse fun _ => id2.orElse fun _ => id3
    provisioningProfile := prof1.orElse fun _ => prof2
    teamId := team1.orElse fun _ => team2
  }

private def mergeAppleSigningToml (primary fallback : AppleSigningToml) : AppleSigningToml := {
  signingIdentity := primary.signingIdentity.orElse fun _ => fallback.signingIdentity
  provisioningProfile := primary.provisioningProfile.orElse fun _ => fallback.provisioningProfile
  teamId := primary.teamId.orElse fun _ => fallback.teamId
}

private def parseWindowsSigningToml (cfgPath : System.FilePath) (ctx : String) (j : Lean.Json) :
    Except CliError WindowsSigningToml := do
  let obj ← expectObj cfgPath ctx j
  let c1 ← getOptStr cfgPath ctx obj "cert"
  let c2 ← getOptStr cfgPath ctx obj "certificate"
  let c3 ← getOptStr cfgPath ctx obj "windowsCertificate"
  let p1 ← getOptStr cfgPath ctx obj "certPasswordEnv"
  let p2 ← getOptStr cfgPath ctx obj "cert_password_env"
  let p3 ← getOptStr cfgPath ctx obj "passwordEnv"
  let p4 ← getOptStr cfgPath ctx obj "password_env"
  return {
    cert := c1.orElse fun _ => c2.orElse fun _ => c3
    certPasswordEnv := p1.orElse fun _ => p2.orElse fun _ => p3.orElse fun _ => p4
  }

private def mergeWindowsSigningToml (primary fallback : WindowsSigningToml) : WindowsSigningToml := {
  cert := primary.cert.orElse fun _ => fallback.cert
  certPasswordEnv := primary.certPasswordEnv.orElse fun _ => fallback.certPasswordEnv
}

private def parseIosConfig (cfgPath : System.FilePath) (j : Lean.Json) : Except CliError IosConfig := do
  let obj ← expectObj cfgPath "[lakeport.ios]" j
  let dflt : IosConfig := {}
  let bundleId ← getOptStr cfgPath "[lakeport.ios]" obj "bundleId"
  let title ← getOptStr cfgPath "[lakeport.ios]" obj "title"
  let minIos ← getStrD cfgPath "[lakeport.ios]" obj "minIos" dflt.minIos
  let archs ← getStrD cfgPath "[lakeport.ios]" obj "archs" dflt.archs
  let signing ← match getOptField? obj "signing" with
    | some sv => parseAppleSigningToml cfgPath "[lakeport.ios.signing]" sv
    | none => pure {}
  return { bundleId, title, minIos, archs, signing }

private def validateRelPathField (cfgPath : System.FilePath) (ctx : String) (rel : String) :
    Except CliError String := do
  if rel.isEmpty then
    throw (.projectError s!"{cfgPath}: {ctx} must not be empty")
  if rel.startsWith "/" || (rel.splitOn "/").contains ".." ||
      (rel.splitOn "\\").length > 1 || (rel.splitOn ":").length > 1 then
    throw (.projectError s!"{cfgPath}: {ctx} '{rel}' must be a relative path inside the plugin package")
  return rel

private def parseDesktopConfig (cfgPath : System.FilePath) (j : Lean.Json) :
    Except CliError DesktopConfig := do
  let obj ← expectObj cfgPath "[lakeport.desktop]" j
  let dflt : DesktopConfig := {}
  let bundleId ← getOptStr cfgPath "[lakeport.desktop]" obj "bundleId"
  let title ← getOptStr cfgPath "[lakeport.desktop]" obj "title"
  let width ← getNatRangeD cfgPath "[lakeport.desktop]" obj "width" dflt.width 64 2147483647
  let height ← getNatRangeD cfgPath "[lakeport.desktop]" obj "height" dflt.height 64 2147483647
  let version ← getOptStr cfgPath "[lakeport.desktop]" obj "version"
  let description ← getOptStr cfgPath "[lakeport.desktop]" obj "description"
  let maintainer ← getOptStr cfgPath "[lakeport.desktop]" obj "maintainer"
  let iconRaw ← getOptStr cfgPath "[lakeport.desktop]" obj "icon"
  let icon ← match iconRaw with
    | some p => some <$> validateRelPathField cfgPath "[lakeport.desktop].icon" p
    | none => pure none
  let categories ← getOptStr cfgPath "[lakeport.desktop]" obj "categories"
  let signing ← match getOptField? obj "signing" with
    | some sv => parseAppleSigningToml cfgPath "[lakeport.desktop.signing]" sv
    | none => pure {}
  return { bundleId, title, width, height, version, description, maintainer, icon, categories, signing }

private def validateRelPathArray (cfgPath : System.FilePath) (ctx : String) (xs : Array String) :
    Except CliError (Array String) := do
  let mut out : Array String := #[]
  for x in xs do
    out := out.push (← validateRelPathField cfgPath ctx x)
  return out

private def parsePluginConfig (cfgPath : System.FilePath) (j : Lean.Json) :
    Except CliError PluginConfig := do
  let obj ← expectObj cfgPath "[lakeport.plugin]" j
  let id ← match ← getOptStr cfgPath "[lakeport.plugin]" obj "id" with
    | some s =>
      if s.isEmpty then
        throw (.projectError s!"{cfgPath}: [lakeport.plugin].id must not be empty")
      else
        pure s
    | none => throw (.projectError s!"{cfgPath}: [lakeport.plugin] missing required string field 'id'")
  let webModuleRaw ← getOptStr cfgPath "[lakeport.plugin]" obj "webModule"
  let webModule ← match webModuleRaw with
    | some m => some <$> validateRelPathField cfgPath "[lakeport.plugin].webModule" m
    | none => pure none
  let nativeInputs ← match ← getOptStr cfgPath "[lakeport.plugin]" obj "nativeInputs" with
    | some r => some <$> validateRelPathField cfgPath "nativeInputs" r
    | none => pure none
  let androidManifest ← match ← getOptStr cfgPath "[lakeport.plugin]" obj "androidManifest" with
    | some r => some <$> validateRelPathField cfgPath "androidManifest" r
    | none => pure none
  let androidApplicationClass ← getOptStr cfgPath "[lakeport.plugin]" obj "androidApplicationClass"
  if let some cls := androidApplicationClass then
    if cls.isEmpty || !(cls.splitOn ".").all (fun part =>
        !part.isEmpty && (part.toList.head!).isAlpha && part.toList.all (fun c => c.isAlphanum || c == '_')) then
      throw (.projectError s!"{cfgPath}: invalid androidApplicationClass")
  let androidJava ← validateRelPathArray cfgPath "[lakeport.plugin].androidJava"
    (← getStrArrayD cfgPath "[lakeport.plugin]" obj "androidJava")
  let androidClasses ← getStrArrayD cfgPath "[lakeport.plugin]" obj "androidClasses"
  let androidPermissions ← getStrArrayD cfgPath "[lakeport.plugin]" obj "androidPermissions"
  let iosSwift ← validateRelPathArray cfgPath "[lakeport.plugin].iosSwift"
    (← getStrArrayD cfgPath "[lakeport.plugin]" obj "iosSwift")
  let iosRegisterExprs ← getStrArrayD cfgPath "[lakeport.plugin]" obj "iosRegisterExprs"
  let iosFrameworks ← getStrArrayD cfgPath "[lakeport.plugin]" obj "iosFrameworks"
  let macosSwift ← validateRelPathArray cfgPath "[lakeport.plugin].macosSwift"
    (← getStrArrayD cfgPath "[lakeport.plugin]" obj "macosSwift")
  let macosRegisterExprs ← getStrArrayD cfgPath "[lakeport.plugin]" obj "macosRegisterExprs"
  let macosFrameworks ← getStrArrayD cfgPath "[lakeport.plugin]" obj "macosFrameworks"
  let linuxC ← validateRelPathArray cfgPath "[lakeport.plugin].linuxC"
    (← getStrArrayD cfgPath "[lakeport.plugin]" obj "linuxC")
  let linuxInitSymbols ← getStrArrayD cfgPath "[lakeport.plugin]" obj "linuxInitSymbols"
  let linuxLibs ← getStrArrayD cfgPath "[lakeport.plugin]" obj "linuxLibs"
  let windowsCpp ← validateRelPathArray cfgPath "[lakeport.plugin].windowsCpp"
    (← getStrArrayD cfgPath "[lakeport.plugin]" obj "windowsCpp")
  let windowsInitSymbols ← getStrArrayD cfgPath "[lakeport.plugin]" obj "windowsInitSymbols"
  let windowsLibs ← getStrArrayD cfgPath "[lakeport.plugin]" obj "windowsLibs"
  return {
    id, webModule, nativeInputs, androidManifest, androidApplicationClass,
    androidJava, androidClasses, androidPermissions,
    iosSwift, iosRegisterExprs, iosFrameworks,
    macosSwift, macosRegisterExprs, macosFrameworks,
    linuxC, linuxInitSymbols, linuxLibs,
    windowsCpp, windowsInitSymbols, windowsLibs
  }

def parseLakeportConfig (cfgPath : System.FilePath) (cfgJson : Lean.Json) :
    Except CliError LakeportConfig := do
  let topAndroidSigning : AndroidSigningToml ← match getOptField? cfgJson "android" with
    | some aVal =>
      match aVal with
      | .obj _ =>
        match getOptField? aVal "signing" with
        | some sVal => parseAndroidSigningToml cfgPath "[android.signing]" sVal
        | none => pure {}
      | _ => pure {}
    | none => pure {}
  let topIosSigning : AppleSigningToml ← match getOptField? cfgJson "ios" with
    | some iVal =>
      match iVal with
      | .obj _ =>
        match getOptField? iVal "signing" with
        | some sVal => parseAppleSigningToml cfgPath "[ios.signing]" sVal
        | none => pure {}
      | _ => pure {}
    | none => pure {}
  let topMacosSigning : AppleSigningToml ← match getOptField? cfgJson "macos" with
    | some mVal =>
      match mVal with
      | .obj _ =>
        match getOptField? mVal "signing" with
        | some sVal => parseAppleSigningToml cfgPath "[macos.signing]" sVal
        | none => pure {}
      | _ => pure {}
    | none => pure {}
  let topWindowsSigning : WindowsSigningToml ← match getOptField? cfgJson "windows" with
    | some wVal =>
      match wVal with
      | .obj _ =>
        match getOptField? wVal "signing" with
        | some sVal => parseWindowsSigningToml cfgPath "[windows.signing]" sVal
        | none => pure {}
      | _ => pure {}
    | none => pure {}
  match getOptField? cfgJson "lakeport" with
  | none =>
    if topAndroidSigning != {} || topIosSigning != {} || topMacosSigning != {} || topWindowsSigning != {} then
      return {
        android := { signing := topAndroidSigning }
        ios := { signing := topIosSigning }
        desktop := { signing := topMacosSigning, windowsSigning := topWindowsSigning }
      }
    return {}
  | some lkVal =>
    let lk ← expectObj cfgPath "[lakeport]" lkVal
    let dflt : LakeportConfig := {}
    let entry ← getOptStr cfgPath "[lakeport]" lk "entry"
    let app ← getOptStr cfgPath "[lakeport]" lk "app"
    let hmrSave ← getOptStr cfgPath "[lakeport]" lk "hmrSave"
    let hmrLoad ← getOptStr cfgPath "[lakeport]" lk "hmrLoad"
    let hmrLaw ← getOptStr cfgPath "[lakeport]" lk "hmrLaw"
    if hmrSave.isSome != hmrLoad.isSome || hmrSave.isSome != hmrLaw.isSome then
      throw (.projectError s!"{cfgPath}: hmrSave, hmrLoad and hmrLaw must be supplied together")
    let css ← getOptStr cfgPath "[lakeport]" lk "css"
    let outDir ← getStrD cfgPath "[lakeport]" lk "outDir" dflt.outDir
    let bundleId ← getStrD cfgPath "[lakeport]" lk "bundleId" dflt.bundleId
    let hostEpoch ← match getOptField? lk "hostEpoch" with
      | none => pure dflt.hostEpoch
      | some (.arr xs) =>
        if xs.size != 3 then
          .error (.projectError s!"{cfgPath}: [lakeport].hostEpoch must have exactly 3 non-negative integers")
        else
          let e0 ← expectNatRange cfgPath "[lakeport].hostEpoch[0]" 0 4294967295 xs[0]!
          let e1 ← expectNatRange cfgPath "[lakeport].hostEpoch[1]" 0 4294967295 xs[1]!
          let e2 ← expectNatRange cfgPath "[lakeport].hostEpoch[2]" 0 4294967295 xs[2]!
          pure #[e0, e1, e2]
      | some _ => .error (.projectError s!"{cfgPath}: [lakeport].hostEpoch must be an array of 3 integers")
    let nodeCapacity ← getNatRangeD cfgPath "[lakeport]" lk "nodeCapacity" dflt.nodeCapacity 0 4294967295
    let web ← match getOptField? lk "web" with
      | some v => parseWebConfig cfgPath v
      | none => pure {}
    let androidBase ← match getOptField? lk "android" with
      | some v => parseAndroidConfig cfgPath v
      | none => pure {}
    let android : AndroidConfig := { androidBase with signing := mergeAndroidSigningToml androidBase.signing topAndroidSigning }
    let iosBase ← match getOptField? lk "ios" with
      | some v => parseIosConfig cfgPath v
      | none => pure {}
    let ios : IosConfig := { iosBase with signing := mergeAppleSigningToml iosBase.signing topIosSigning }
    let lkMacosSigning : AppleSigningToml ← match getOptField? lk "macos" with
      | some mVal =>
        match mVal with
        | .obj _ =>
          match getOptField? mVal "signing" with
          | some sVal => parseAppleSigningToml cfgPath "[lakeport.macos.signing]" sVal
          | none => pure {}
        | _ => pure {}
      | none => pure {}
    let lkWindowsSigning : WindowsSigningToml ← match getOptField? lk "windows" with
      | some wVal =>
        match wVal with
        | .obj _ =>
          match getOptField? wVal "signing" with
          | some sVal => parseWindowsSigningToml cfgPath "[lakeport.windows.signing]" sVal
          | none => pure {}
        | _ => pure {}
      | none => pure {}
    let desktopBase ← match getOptField? lk "desktop" with
      | some v => parseDesktopConfig cfgPath v
      | none => pure {}
    let desktop : DesktopConfig := {
      desktopBase with
      signing := mergeAppleSigningToml lkMacosSigning (mergeAppleSigningToml desktopBase.signing topMacosSigning)
      windowsSigning := mergeWindowsSigningToml lkWindowsSigning (mergeWindowsSigningToml desktopBase.windowsSigning topWindowsSigning)
    }
    let plugin ← match getOptField? lk "plugin" with
      | some v => some <$> parsePluginConfig cfgPath v
      | none => pure none
    return {
      entry, app, hmrSave, hmrLoad, hmrLaw, css, outDir, bundleId, hostEpoch, nodeCapacity,
      web, android, ios, desktop, plugin, rawJson := lk
    }

/-! ## Package Loading & Dependency Graph -/

private def discoverSdkRoots : IO (Array System.FilePath) := do
  let mut out : Array System.FilePath := #[]
  for sdkDir in Toolchain.sdkPackages do
    let cfgPath := sdkDir / "lakefile.toml"
    if ← cfgPath.pathExists then
      let resolved ← resolvePath sdkDir
      out := out.push resolved
  return out

private def isValidPluginSlug (slug : String) : Bool :=
  !slug.isEmpty && slug.toList.all (fun c => c.isAlphanum || c == '-' || c == '_')

private def resolveScopedPackageDir (absRoot : System.FilePath) (scopedName : String) :
    IO (Option (String × System.FilePath)) := do
  if !scopedName.startsWith "@lakeport/" then
    return none
  let slug := strDrop scopedName "@lakeport/".length
  if !isValidPluginSlug slug then
    return none
  let candidates : Array System.FilePath := #[
    absRoot / "lakeport_modules" / "@lakeport" / slug,
    Toolchain.repoDir / s!"packages/lakeport-plugin-{slug}",
    Toolchain.repoDir / s!"packages/{slug}"
  ]
  for cand in candidates do
    if ← (cand / "lakefile.toml").pathExists then
      return some (slug, cand)
  return none

private partial def loadPackageRec (dir : System.FilePath) (forceSdk : Bool)
    (sdkRoots : Array System.FilePath)
    (stack : Array String) (seen : Array (String × Package)) :
    IO (Except CliError (Package × Array (String × Package))) := do
  let absRoot ← resolvePath dir
  let key := absRoot.toString
  if stack.contains key then
    return .error (.projectError s!"{absRoot}: cyclic [[require]] dependency: {" -> ".intercalate (stack.push key).toList}")
  if let some (_, cached) := seen.find? (fun (k, _) => k == key) then
    return .ok (cached, seen)
  let cfgPath := absRoot / "lakefile.toml"
  if !(← cfgPath.pathExists) then
    return .error (.projectError s!"{absRoot}: no lakefile.toml")
  let cfgJson ← match ← Toml.parseTomlFile cfgPath with
    | .ok j => pure j
    | .error e => return .error (.projectError e)
  let pkgName ← match getOptField? cfgJson "name" with
    | some (.str s) =>
      if s.isEmpty then
        return .error (.projectError s!"{cfgPath}: missing package name")
      else
        pure s
    | _ => return .error (.projectError s!"{cfgPath}: missing package name")

  -- Parse `[[lean_lib]]`
  let libEntries : Array Lean.Json ← match getOptField? cfgJson "lean_lib" with
    | none => pure #[]
    | some (.arr xs) => pure xs
    | some _ => return .error (.projectError s!"{cfgPath}: [[lean_lib]] must be an array of tables")
  let mut libNames : Array String := #[]
  for entry in libEntries do
    match entry with
    | .obj _ =>
      if let some (.str nm) := getOptField? entry "name" then
        libNames := libNames.push nm
    | _ => return .error (.projectError s!"{cfgPath}: [[lean_lib]] entry must be a table")
  let srcRel : String ←
    if h : 0 < libEntries.size then
      match getOptField? libEntries[0] "srcDir" with
      | none => pure "."
      | some (.str s) => pure s
      | some _ => return .error (.projectError s!"{cfgPath}: [[lean_lib]].srcDir must be a string")
    else
      pure "."
  let absSrcDir ← resolvePath (absRoot / srcRel)

  let lkCfg0 ← match parseLakeportConfig cfgPath cfgJson with
    | .ok c => pure c
    | .error e => return .error e
  let lkCfg : LakeportConfig := {
    lkCfg0 with
    plugin := lkCfg0.plugin.map fun pl => { pl with pkgName := pkgName, pkgRoot := absRoot }
  }

  let isKindSdk := match getOptField? lkCfg.rawJson "kind" with
    | some (.str "sdk") => true
    | _ => false
  let isSdk := forceSdk || isKindSdk || sdkRoots.any (fun r => r.toString == key)

  -- Parse `[[require]]`
  let reqEntries : Array Lean.Json ← match getOptField? cfgJson "require" with
    | none => pure #[]
    | some (.arr xs) => pure xs
    | some _ => return .error (.projectError s!"{cfgPath}: [[require]] must be an array of tables")

  let mut curSeen := seen
  let mut reqs : Array Package := #[]
  for req in reqEntries do
    match req with
    | .obj _ => pure ()
    | _ => return .error (.projectError s!"{cfgPath}: [[require]] entry must be a table")
    let reqNameOpt : Option String ← match getOptField? req "name" with
      | none => pure none
      | some (.str s) => pure (some s)
      | some _ => return .error (.projectError s!"{cfgPath}: [[require]].name must be a string")
    let (depDir, scopedSlugOpt) ← match getOptField? req "path" with
      | some (.str p) =>
        if p.isEmpty then
          return .error (.projectError s!"{cfgPath}: [[require]] {reqNameOpt.getD "<unnamed>"}: empty path")
        pure (absRoot / p, (none : Option String))
      | none =>
        match reqNameOpt with
        | some nm =>
          match ← resolveScopedPackageDir absRoot nm with
          | some (slug, resolvedDir) => pure (resolvedDir, some slug)
          | none =>
            return .error (.projectError s!"{cfgPath}: [[require]] {nm}: package not found in lakeport_modules/{nm} or toolchain packages/ (only path or @lakeport/<slug> dependencies are resolved offline)")
        | none =>
          return .error (.projectError s!"{cfgPath}: [[require]] <unnamed>: missing 'path' or '@lakeport/<slug>' name")
      | some _ =>
        return .error (.projectError s!"{cfgPath}: [[require]] {reqNameOpt.getD "<unnamed>"}.path must be a string")
    match ← loadPackageRec depDir false sdkRoots (stack.push key) curSeen with
    | .error e => return .error e
    | .ok (depPkg, seenNext) =>
      curSeen := seenNext
      if let some reqName := reqNameOpt then
        if !reqName.isEmpty then
          let nameMatches :=
            reqName == depPkg.name ||
            (match scopedSlugOpt with
             | some slug => depPkg.name == s!"lakeport-plugin-{slug}" || depPkg.name == slug
             | none =>
               if reqName.startsWith "@lakeport/" then
                 let slug := strDrop reqName "@lakeport/".length
                 depPkg.name == s!"lakeport-plugin-{slug}" || depPkg.name == slug
               else false)
          if !nameMatches then
            return .error (.projectError s!"{cfgPath}: [[require]] name '{reqName}' does not match {depPkg.root} name '{depPkg.name}'")
      reqs := reqs.push depPkg

  -- A shared dependency is already cached by canonical root; distinct packages must not
  -- silently win registration by traversal order when they declare the same plugin ID.
  if let some pl := lkCfg.plugin then
    for (_, other) in curSeen do
      if let some previous := other.lakeport.plugin then
        if previous.id == pl.id then
          return .error (.projectError s!"duplicate plugin id '{pl.id}' in {previous.pkgRoot / "lakefile.toml"} and {cfgPath}")

  let pkgVersion : Option String := match getOptField? cfgJson "version" with
    | some (.str v) => let t := strTrim v; if t.isEmpty then none else some t
    | _ => none

  let pkg : Package := {
    name := pkgName
    version := pkgVersion
    root := absRoot
    srcDir := absSrcDir
    libs := libNames
    lakeport := lkCfg
    requires := reqs
    isSdk := isSdk
    configJson := cfgJson
  }
  curSeen := curSeen.push (key, pkg)
  return .ok (pkg, curSeen)

/-- Load a Lakeport `lakefile.toml` package and auto-discover available SDK packages
    (`lakeport-style`, `lakeport-router`, `lakeport-effects`). -/
def loadPackage (root : System.FilePath) : IO (Except CliError Package) := do
  let sdkRoots ← discoverSdkRoots
  match ← loadPackageRec root false sdkRoots #[] #[] with
  | .error e => return .error e
  | .ok (appPkg, seen0) =>
    let mut curSeen := seen0
    let mut sdkDeps : Array Package := #[]
    for sdkRoot in sdkRoots do
      if sdkRoot.toString != appPkg.root.toString then
        match ← loadPackageRec sdkRoot true sdkRoots #[] curSeen with
        | .error e => return .error e
        | .ok (sdkPkg, seenNext) =>
          curSeen := seenNext
          if !appPkg.requires.any (fun d => d.root.toString == sdkPkg.root.toString) then
            sdkDeps := sdkDeps.push sdkPkg
    return .ok { appPkg with requires := sdkDeps ++ appPkg.requires }

/-- Post-order dependency list (SDKs first, dependencies before dependents), deduplicated by resolved path. -/
partial def allPackages (pkg : Package) : Array Package := Id.run do
  let rec visit (p : Package) (state : Array Package × Array String) : Array Package × Array String :=
    let (acc, seen) := state
    let k := p.root.toString
    if seen.contains k then
      (acc, seen)
    else
      let seen1 := seen.push k
      let (acc2, seen2) := p.requires.foldl (fun st d => visit d st) (acc, seen1)
      (acc2.push p, seen2)
  return (visit pkg (#[], #[])).1

/-- Discover `[lakeport.plugin]` declarations across `pkg` and all its dependencies in deterministic post-order. -/
def discoverPlugins (pkg : Package) : Array PluginConfig := Id.run do
  let pkgs := allPackages pkg
  let mut out : Array PluginConfig := #[]
  let mut seenIds : Array String := #[]
  for p in pkgs do
    if let some pl := p.lakeport.plugin then
      if !seenIds.contains pl.id then
        seenIds := seenIds.push pl.id
        out := out.push pl
  return out

/-- Stage each web module's directory as an isolated public resource tree, preserving
    relative sibling/subdirectory imports and assets. Symlinks are rejected rather than
    copying files outside that declared web directory into the published application. -/
def stageWebPlugins (plugins : Array PluginConfig) (dist : System.FilePath) : IO (Array Lean.Json) := do
  let pluginsDir := dist / "plugins"
  if ← pluginsDir.pathExists then
    IO.FS.removeDirAll pluginsDir
  let mut out : Array Lean.Json := #[]
  let mut idx : Nat := 0
  for pl in plugins do
    if let some relMod := pl.webModule then
      let src := pl.pkgRoot / relMod
      if !(← src.pathExists) || (← src.isDir) then
        throw <| IO.userError s!"plugin '{pl.id}' missing webModule file: {src}"
      let srcDir := src.parent.getD pl.pkgRoot
      let realDir ← IO.FS.realPath srcDir
      let realRoot ← IO.FS.realPath pl.pkgRoot
      let rdCmp := Toolchain.normPathForCompare realDir.toString
      let rrCmp := Toolchain.normPathForCompare realRoot.toString
      let rrPfx := if rrCmp.endsWith "/" then rrCmp else rrCmp ++ "/"
      if rdCmp != rrCmp && !rdCmp.startsWith rrPfx then
        throw <| IO.userError s!"plugin '{pl.id}' webModule directory escapes its package: {srcDir}"
      let safeId := String.ofList (pl.id.toList.map fun c =>
        if c.isAlphanum || c == '-' || c == '_' then c else '_')
      let dirName := s!"{idx}_{safeId}"
      for (rel, hash) in (← Toolchain.walkTree srcDir #[".git", ".lake", ".lakeport", "node_modules", "dist"]) do
        if hash.startsWith "symlink:" then
          throw <| IO.userError s!"plugin '{pl.id}' web resource symlink is unsupported: {srcDir / rel}"
        let dst := pluginsDir / dirName / rel
        if let some par := dst.parent then IO.FS.createDirAll par
        Toolchain.copyFileVerified (srcDir / rel) dst
      let moduleName := src.fileName.getD "plugin.mjs"
      out := out.push <| Lean.Json.mkObj [
        ("id", .str pl.id), ("module", .str s!"/plugins/{dirName}/{moduleName}")
      ]
      idx := idx + 1
  return out

/-! ## Module Discovery & Target Variant Resolution -/

private def isValidIdentSegment (s : String) : Bool :=
  let cs := s.toList
  match cs with
  | [] => false
  | c0 :: rest =>
    let isAlphaOrUnder (c : Char) := ('A' <= c && c <= 'Z') || ('a' <= c && c <= 'z') || c == '_'
    let isAlnumOrUnder (c : Char) := isAlphaOrUnder c || ('0' <= c && c <= '9')
    isAlphaOrUnder c0 && rest.all isAlnumOrUnder

private def isValidModuleStem (stem : String) : Bool :=
  let parts := stem.splitOn "/"
  !parts.isEmpty && parts.all isValidIdentSegment

private def splitVariantStem (stem : String) : String × Option String := Id.run do
  for vt in variantTargets do
    let sfx := "." ++ vt
    if stem.endsWith sfx && stem.length > sfx.length then
      let base := strTake stem (stem.length - sfx.length)
      return (base, some vt)
  return (stem, none)

private partial def collectFilesSorted (base : System.FilePath) : IO (Array System.FilePath) := do
  let rec walk (dir : System.FilePath) (acc : Array System.FilePath) : IO (Array System.FilePath) := do
    if !(← dir.pathExists) then return acc
    let entries ← dir.readDir
    let mut cur := acc
    for e in entries do
      let p := e.path
      if ← p.isDir then
        if !excludedDirs.contains e.fileName then
          cur ← walk p cur
      else
        cur := cur.push p
    return cur
  let files ← walk base #[]
  return files.qsort (fun a b => Toolchain.byteLt a.toString b.toString)

private structure ModCandidate where
  name : String
  leanPath : Option System.FilePath := none
  lpPath : Option System.FilePath := none
  variants : Array (String × System.FilePath) := #[]
  deriving Inhabited

/-- Discover modules inside a single `Package` for `target` (after `normalizeVariantTarget`). -/
def discoverPackageModules (pkg : Package) (target : String := "web") :
    IO (Except CliError (Array Module)) := do
  let normTarget := normalizeVariantTarget target
  let base := pkg.srcDir
  let baseNorm := Toolchain.normSlashes base.toString
  let basePrefix := if baseNorm.endsWith "/" then baseNorm else baseNorm ++ "/"
  let basePrefixCmp := Toolchain.normPathForCompare basePrefix
  let files ← collectFilesSorted base
  let mut cands : Array ModCandidate := #[]
  for path in files do
    let pStr := Toolchain.normSlashes path.toString
    let pCmp := Toolchain.normPathForCompare pStr
    let isLean := pStr.endsWith ".lean"
    let isLp := pStr.endsWith ".lp"
    if !isLean && !isLp then
      continue
    if !pCmp.startsWith basePrefixCmp then
      continue
    let relStr := strDrop pStr basePrefix.length
    let relParts := relStr.splitOn "/"
    let dirParts := relParts.take (relParts.length - 1)
    if dirParts.any (fun part => excludedDirs.contains part) then
      continue
    if path.fileName == some "lakefile.lean" then
      continue
    let extLen := if isLean then 5 else 3
    let rawStem := strTake relStr (relStr.length - extLen)
    let (stem, variantOpt) :=
      if isLp then splitVariantStem rawStem else (rawStem, none)
    if !isValidModuleStem stem then
      return .error (.projectError s!"{path}: not a Lean module path")
    let modName := stem.replace "/" "."
    let idx ← match cands.findIdx? (fun c => c.name == modName) with
      | some i => pure i
      | none =>
        let i := cands.size
        cands := cands.push { name := modName }
        pure i
    let cur := cands[idx]!
    if isLean then
      cands := cands.set! idx { cur with leanPath := some path }
    else
      match variantOpt with
      | some vt =>
        cands := cands.set! idx { cur with variants := cur.variants.push (vt, path) }
      | none =>
        cands := cands.set! idx { cur with lpPath := some path }

  let mut out : Array Module := #[]
  for c in cands do
    if c.leanPath.isSome && (c.lpPath.isSome || !c.variants.isEmpty) then
      return .error (.projectError s!"module {c.name} has both a .lean and a .lp source")
    match c.leanPath with
    | some lp =>
      out := out.push {
        name := c.name
        pkgName := pkg.name
        pkgRoot := pkg.root
        pkgSrcDir := pkg.srcDir
        kind := "lean"
        source := lp
        baseSource := lp
        variants := #[]
      }
    | none =>
      match c.lpPath with
      | none =>
        let vnames := (c.variants.map (·.1)).qsort Toolchain.byteLt
        return .error (.projectError s!"module {c.name} has platform variants {vnames.toList} but no base {c.name}.lp")
      | some baseLp =>
        let chosen := match c.variants.find? (fun (vt, _) => vt == normTarget) with
          | some (_, vp) => vp
          | none => baseLp
        out := out.push {
          name := c.name
          pkgName := pkg.name
          pkgRoot := pkg.root
          pkgSrcDir := pkg.srcDir
          kind := "lp"
          source := chosen
          baseSource := baseLp
          variants := c.variants
        }
  return .ok out

/-- Discover all modules across `allPackages pkg` for `target`, normalizing `macos`/`linux` -> `desktop`
    and detecting intra-package and cross-package collisions. -/
def discoverModules (pkg : Package) (target : String := "web") :
    IO (Except CliError (Array Module)) := do
  let pkgs := allPackages pkg
  let mut allMods : Array Module := #[]
  for p in pkgs do
    match ← discoverPackageModules p target with
    | .error e => return .error e
    | .ok pMods =>
      for m in pMods do
        if let some prev := allMods.find? (fun em => em.name == m.name) then
          return .error (.projectError s!"{m.source}: module {m.name} is defined by both {prev.pkgName} and {p.name}")
        allMods := allMods.push m
  return .ok allMods

/-! ## Production Runtime Closure Base Modules -/

/-- Scan `Toolchain.oleanBaseSource` for `*.olean` files and return sorted module names. -/
partial def baseModules : IO (Array String) := do
  let root := Toolchain.oleanBaseSource
  let rootNorm := Toolchain.normSlashes root.toString
  let rootPrefix := if rootNorm.endsWith "/" then rootNorm else rootNorm ++ "/"
  let rootPrefixCmp := Toolchain.normPathForCompare rootPrefix
  let rec walk (dir : System.FilePath) (acc : Array String) : IO (Array String) := do
    if !(← dir.pathExists) then return acc
    let entries ← dir.readDir
    let mut cur := acc
    for e in entries do
      let p := e.path
      if ← p.isDir then
        cur ← walk p cur
      else
        let pStr := Toolchain.normSlashes p.toString
        if pStr.endsWith ".olean" && (Toolchain.normPathForCompare pStr).startsWith rootPrefixCmp then
          let rel := strDrop pStr rootPrefix.length
          let stem := strTake rel (rel.length - 6)
          cur := cur.push (stem.replace "/" ".")
    return cur
  let raw ← walk root #[]
  let sorted := Toolchain.sortByteOrder raw
  let mut dedup : Array String := #[]
  for m in sorted do
    if dedup.isEmpty || dedup[dedup.size - 1]! != m then
      dedup := dedup.push m
  return dedup

/-! ## Stock Lean Header Import Scanner -/

/-- Extract `(moduleName, line1, col1)` pairs from a stock Lean file header,
    skipping `--` line comments, nested `/- ... -/` block comments, and `prelude`,
    stopping at the first non-import declaration/token. -/
def leanHeaderImports (src : String) : Array (String × Nat × Nat) := Id.run do
  let chars := src.toList.toArray
  let n := chars.size
  let mut i : Nat := 0
  let mut line : Nat := 1
  let mut col : Nat := 1
  let mut out : Array (String × Nat × Nat) := #[]

  let isWs (c : Char) : Bool := c == ' ' || c == '\t' || c == '\r' || c == '\n'
  let isTokStop (c : Char) : Bool := isWs c

  while i < n do
    let c := chars[i]!
    -- Whitespace
    if c == '\n' then
      i := i + 1; line := line + 1; col := 1
      continue
    if c == ' ' || c == '\t' || c == '\r' then
      i := i + 1; col := col + 1
      continue
    -- Line comment `--`
    if c == '-' && i + 1 < n && chars[i + 1]! == '-' then
      while i < n && chars[i]! != '\n' do
        i := i + 1; col := col + 1
      continue
    -- Block comment `/- ... -/` (stop on doc comments `/-!` or `/--` which end the header)
    if c == '/' && i + 1 < n && chars[i + 1]! == '-' then
      if i + 2 < n && (chars[i + 2]! == '!' || chars[i + 2]! == '-') &&
          !(i + 2 < n && chars[i + 2]! == '-' && i + 3 < n && chars[i + 3]! == '/') then
        break
      let mut depth : Nat := 1
      i := i + 2; col := col + 2
      while i < n && depth > 0 do
        if chars[i]! == '/' && i + 1 < n && chars[i + 1]! == '-' then
          depth := depth + 1; i := i + 2; col := col + 2
        else if chars[i]! == '-' && i + 1 < n && chars[i + 1]! == '/' then
          depth := depth - 1; i := i + 2; col := col + 2
        else if chars[i]! == '\n' then
          i := i + 1; line := line + 1; col := 1
        else
          i := i + 1; col := col + 1
      continue

    -- Read a header keyword at `(line, col)`
    let kwStart := i
    while i < n && !isTokStop chars[i]! do
      if chars[i]! == '/' && i + 1 < n && chars[i + 1]! == '-' then break
      if chars[i]! == '-' && i + 1 < n && chars[i + 1]! == '-' then break
      i := i + 1; col := col + 1
    let kw := String.ofList (chars.extract kwStart i).toList
    if kw == "prelude" then
      continue
    if kw == "public" || kw == "meta" then
      -- Only continue if followed by `import` on the header!
      let mut k := i
      while k < n && (chars[k]! == ' ' || chars[k]! == '\t') do
        k := k + 1
      let impEnd := k + 6
      if impEnd <= n && String.ofList (chars.extract k impEnd).toList == "import" &&
          (impEnd == n || isTokStop chars[impEnd]!) then
        col := col + (impEnd - i)
        i := impEnd
      else
        break
    else if kw != "import" then
      break

    -- Parse module name(s) on the rest of this `import` line (matching `project.py` line-scoped `import ...`)
    while i < n && chars[i]! != '\n' do
      let ch := chars[i]!
      if ch == ' ' || ch == '\t' || ch == '\r' then
        i := i + 1; col := col + 1
      else if ch == '-' && i + 1 < n && chars[i + 1]! == '-' then
        while i < n && chars[i]! != '\n' do
          i := i + 1; col := col + 1
      else if ch == '/' && i + 1 < n && chars[i + 1]! == '-' then
        let mut depth : Nat := 1
        i := i + 2; col := col + 2
        while i < n && depth > 0 do
          if chars[i]! == '/' && i + 1 < n && chars[i + 1]! == '-' then
            depth := depth + 1; i := i + 2; col := col + 2
          else if chars[i]! == '-' && i + 1 < n && chars[i + 1]! == '/' then
            depth := depth - 1; i := i + 2; col := col + 2
          else if chars[i]! == '\n' then
            i := i + 1; line := line + 1; col := 1
          else
            i := i + 1; col := col + 1
      else
        let modLine := line
        let modCol := col
        let mut inGuillemet := false
        let mStart := i
        while i < n do
          let mc := chars[i]!
          if inGuillemet then
            i := i + 1; col := col + 1
            if mc == '»' then inGuillemet := false
          else if mc == '«' then
            inGuillemet := true; i := i + 1; col := col + 1
          else if isTokStop mc then
            break
          else if mc == '-' && i + 1 < n && chars[i + 1]! == '-' then
            break
          else if mc == '/' && i + 1 < n && chars[i + 1]! == '-' then
            break
          else
            i := i + 1; col := col + 1
        let modTok := String.ofList (chars.extract mStart i).toList
        if modTok != "all" && modTok != "public" && modTok != "meta" && !modTok.isEmpty then
          out := out.push (modTok, modLine, modCol)

  return out

end LakeportCli.Project
