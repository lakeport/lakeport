import Std.Data.HashMap
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Config

/-!
# `LakeportCli.Assets` — First-Class Asset, Font, SVG & `.env` Pipeline

Provides:
- Vite-precedence `.env` / `.env.local` / `.env.<mode>` / `.env.<mode>.local` parsing and loading
  with strict `LAKEPORT_PUBLIC_*` public/private isolation (never leaking private secrets into client bundles).
- Content-hashing, MIME/kind classification, Base64 / SVG data-URI encoding (`?url`, `?raw`, `?inline`).
- Cross-target asset staging (`assets/`, `public/`, custom `.woff2`/`.ttf`/`.otf` fonts) for Web and all 5 native targets.
- Automatic `@font-face` generation for discovered custom fonts and `url(...)` rewriting for hashed assets.
- Deterministic `asset-manifest.json` emission.
-/

namespace LakeportCli.Assets

/-! ## 1. `.env` Loading & Strict Public Prefix Isolation -/

private def unescapeDoubleQuoted (s : String) : String := Id.run do
  let cs := s.toList.toArray
  let mut out : Array Char := #[]
  let mut i : Nat := 0
  while i < cs.size do
    let c := cs[i]!
    if c == '\\' && i + 1 < cs.size then
      let nxt := cs[i + 1]!
      let rep := match nxt with
        | 'n' => '\n'
        | 'r' => '\r'
        | 't' => '\t'
        | '"' => '"'
        | '\\' => '\\'
        | _ => nxt
      out := out.push rep
      i := i + 2
    else
      out := out.push c
      i := i + 1
  return String.ofList out.toList

private def stripUnquotedInlineComment (s : String) : String := Id.run do
  let cs := s.toList.toArray
  let mut i : Nat := 0
  while i < cs.size do
    if cs[i]! == '#' && (i == 0 || cs[i - 1]! == ' ' || cs[i - 1]! == '\t') then
      return strTrimEnd (String.ofList (cs.extract 0 i).toList)
    i := i + 1
  return strTrimEnd s

private def isValidEnvKey (k : String) : Bool :=
  match k.toList with
  | [] => false
  | c0 :: rest =>
    (c0.isAlpha || c0 == '_') && rest.all (fun c => c.isAlphanum || c == '_')

/-- Parse dotenv file contents into ordered `(KEY, VALUE)` pairs. -/
def parseDotEnv (text : String) : Array (String × String) := Id.run do
  let mut out : Array (String × String) := #[]
  for rawLine in text.splitOn "\n" do
    let line := strTrim (rawLine.replace "\r" "")
    if line.isEmpty || line.startsWith "#" then
      continue
    let body :=
      if line.startsWith "export " then strTrimStart (strDrop line 7)
      else if line.startsWith "export\t" then strTrimStart (strDrop line 7)
      else line
    let parts := body.splitOn "="
    if parts.length < 2 then
      continue
    let key := strTrim parts[0]!
    if !isValidEnvKey key then
      continue
    let rawVal := strTrimStart ("=".intercalate (parts.drop 1))
    let val : String :=
      if rawVal.startsWith "\"" && rawVal.length >= 2 then Id.run do
        -- Extract up to closing unescaped `"`
        let cs := (strDrop rawVal 1).toList.toArray
        let mut i := 0
        let mut endIdx := cs.size
        while i < cs.size do
          if cs[i]! == '\\' && i + 1 < cs.size then
            i := i + 2
          else if cs[i]! == '"' then
            endIdx := i
            break
          else
            i := i + 1
        return unescapeDoubleQuoted (String.ofList (cs.extract 0 endIdx).toList)
      else if rawVal.startsWith "'" && rawVal.length >= 2 then
        let inner := strDrop rawVal 1
        match inner.splitOn "'" with
        | first :: _ => first
        | [] => ""
      else
        stripUnquotedInlineComment rawVal
    out := out.push (key, val)
  return out

private def upsertPair (arr : Array (String × String)) (k v : String) : Array (String × String) := Id.run do
  let mut out : Array (String × String) := #[]
  let mut replaced := false
  for (ek, ev) in arr do
    if ek == k then
      out := out.push (k, v)
      replaced := true
    else
      out := out.push (ek, ev)
  if !replaced then
    out := out.push (k, v)
  return out

/-- Load `.env`, `.env.local`, `.env.<mode>`, `.env.<mode>.local` in Vite precedence order.
    `publicVars` contains STRICTLY keys starting with `envCfg.publicPrefix` (default `LAKEPORT_PUBLIC_`). -/
def loadEnvFiles (projectRoot : System.FilePath) (envCfg : Config.EnvConfig) : IO Config.EnvConfig := do
  let dir := if envCfg.envDir == "." || envCfg.envDir.isEmpty then projectRoot else projectRoot / envCfg.envDir
  let mode := if envCfg.mode.isEmpty then "development" else envCfg.mode
  let candidates : Array String := #[
    ".env",
    ".env.local",
    s!".env.{mode}",
    s!".env.{mode}.local"
  ]
  let mut loadedFiles : Array String := #[]
  let mut merged : Array (String × String) := #[]
  for fname in candidates do
    let fp := dir / fname
    if (← fp.pathExists) && !(← fp.isDir) then
      let txt ← IO.FS.readFile fp
      loadedFiles := loadedFiles.push fname
      for (k, v) in parseDotEnv txt do
        merged := upsertPair merged k v

  -- Allow explicit process env overrides for already-declared public keys (without dumping unrelated OS env)
  let mut finalLoaded : Array (String × String) := #[]
  for (k, v) in merged do
    match ← IO.getEnv k with
    | some osVal => finalLoaded := finalLoaded.push (k, osVal)
    | none => finalLoaded := finalLoaded.push (k, v)

  let pfx := envCfg.publicPrefix
  let publicVars := finalLoaded.filter fun (k, _) => !pfx.isEmpty && k.startsWith pfx
  return {
    envCfg with
    mode
    loadedFiles
    loaded := finalLoaded
    publicVars
  }

/-- Merge ONLY `publicVars` (`LAKEPORT_PUBLIC_*`) into compile-time `define` replacements
    (both `import.meta.env.<KEY>` and `process.env.<KEY>` forms plus raw `<KEY>` if not already defined). -/
def publicEnvDefines (envCfg : Config.EnvConfig) : Array (String × String) := Id.run do
  let mut defs : Array (String × String) := #[
    ("import.meta.env.MODE", envCfg.mode),
    ("import.meta.env.DEV", if envCfg.mode == "development" then "true" else "false"),
    ("import.meta.env.PROD", if envCfg.mode == "production" then "true" else "false")
  ]
  for (k, v) in envCfg.publicVars do
    defs := defs.push (s!"import.meta.env.{k}", v)
    defs := defs.push (s!"process.env.{k}", v)
  return defs

/-! ## 2. Pure-Lean Base64 & Asset Classification -/

private def b64Table : Array Char :=
  "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".toList.toArray

/-- Standard RFC 4648 Base64 encoding in pure Lean. -/
def base64Encode (bytes : ByteArray) : String := Id.run do
  let n := bytes.size
  let mut out : Array Char := Array.mkEmpty (((n + 2) / 3) * 4)
  let mut i : Nat := 0
  while i < n do
    let b0 := (bytes.get! i).toNat
    let has1 := i + 1 < n
    let has2 := i + 2 < n
    let b1 := if has1 then (bytes.get! (i + 1)).toNat else 0
    let b2 := if has2 then (bytes.get! (i + 2)).toNat else 0
    let triple := (b0 <<< 16) ||| (b1 <<< 8) ||| b2
    out := out.push b64Table[(triple >>> 18) &&& 0x3F]!
    out := out.push b64Table[(triple >>> 12) &&& 0x3F]!
    out := out.push (if has1 then b64Table[(triple >>> 6) &&& 0x3F]! else '=')
    out := out.push (if has2 then b64Table[triple &&& 0x3F]! else '=')
    i := i + 3
  return String.ofList out.toList

def fileExtLower (path : String) : String :=
  let base := (path.splitOn "/").getLast?.getD path
  let parts := base.splitOn "."
  if parts.length <= 1 then "" else ("." ++ parts.getLast!).toLower

def assetMimeType (path : String) : String :=
  match fileExtLower path with
  | ".png" => "image/png"
  | ".jpg" | ".jpeg" => "image/jpeg"
  | ".webp" => "image/webp"
  | ".avif" => "image/avif"
  | ".gif" => "image/gif"
  | ".ico" => "image/x-icon"
  | ".svg" => "image/svg+xml"
  | ".woff2" => "font/woff2"
  | ".woff" => "font/woff"
  | ".ttf" => "font/ttf"
  | ".otf" => "font/otf"
  | ".json" => "application/json"
  | ".toml" => "application/toml"
  | ".css" => "text/css"
  | ".js" | ".mjs" => "text/javascript"
  | ".wasm" => "application/wasm"
  | ".txt" => "text/plain"
  | ".xml" => "application/xml"
  | _ => "application/octet-stream"

def assetKind (path : String) : String :=
  match fileExtLower path with
  | ".png" | ".jpg" | ".jpeg" | ".webp" | ".avif" | ".gif" | ".ico" => "image"
  | ".svg" => "svg"
  | ".woff2" | ".woff" | ".ttf" | ".otf" => "font"
  | ".json" | ".toml" | ".xml" => "data"
  | _ => "other"

def isFontExt (path : String) : Bool :=
  assetKind path == "font"

def fontFormatName (path : String) : String :=
  match fileExtLower path with
  | ".woff2" => "woff2"
  | ".woff" => "woff"
  | ".ttf" => "truetype"
  | ".otf" => "opentype"
  | _ => "truetype"

/-- Encode raw bytes as a `data:<mime>;base64,...` URI (or percent-encoded UTF-8 SVG URI when small). -/
def encodeDataUri (path : String) (bytes : ByteArray) : String :=
  let mime := assetMimeType path
  s!"data:{mime};base64,{base64Encode bytes}"

/-- Insert an 8-character content hash before the file extension:
    `images/logo.png` + `a1b2c3d4...` -> `images/logo-a1b2c3d4.png`. -/
def hashedRelPath (rel : String) (sha256 : String) : String :=
  let h8 := strTake sha256 8
  let segs := rel.splitOn "/"
  let base := segs.getLast?.getD rel
  let dirSegs := segs.take (segs.length - 1)
  let dotParts := base.splitOn "."
  let hashedBase :=
    if dotParts.length <= 1 then s!"{base}-{h8}"
    else
      let ext := dotParts.getLast!
      let stem := ".".intercalate (dotParts.take (dotParts.length - 1))
      s!"{stem}-{h8}.{ext}"
  if dirSegs.isEmpty then hashedBase else "/".intercalate (dirSegs ++ [hashedBase])

/-! ## 3. Font Metadata & Automatic `@font-face` Registration -/

structure FontRecord where
  family : String
  weight : String := "400"
  style : String := "normal"
  format : String
  sourceRel : String
  outputRel : String
  publicUrl : String
  sha256 : String
  bytes : Nat
  deriving Repr, Inhabited, BEq

namespace FontRecord

def toJson (f : FontRecord) : Lean.Json :=
  Lean.Json.mkObj [
    ("family", .str f.family),
    ("weight", .str f.weight),
    ("style", .str f.style),
    ("format", .str f.format),
    ("source", .str f.sourceRel),
    ("file", .str f.outputRel),
    ("url", .str f.publicUrl),
    ("sha256", .str f.sha256),
    ("bytes", .num f.bytes)
  ]

end FontRecord

/-- Infer `(family, weight, style)` from a font file name such as `Inter-BoldItalic.woff2` or `Geist-Variable.woff2`. -/
def inferFontMetadata (fileName : String) : String × String × String := Id.run do
  let base := (fileName.splitOn "/").getLast?.getD fileName
  let dotParts := base.splitOn "."
  let stem := if dotParts.length <= 1 then base else ".".intercalate (dotParts.take (dotParts.length - 1))
  let hyParts := stem.splitOn "-"
  let family := hyParts[0]?.getD stem
  let suffix := ("-".intercalate (hyParts.drop 1)).toLower
  let style := if (suffix.splitOn "italic").length > 1 || (suffix.splitOn "oblique").length > 1 then "italic" else "normal"
  let weight :=
    if (suffix.splitOn "variable").length > 1 || (suffix.splitOn "vf").length > 1 then "100 900"
    else if (suffix.splitOn "thin").length > 1 || (suffix.splitOn "hairline").length > 1 then "100"
    else if (suffix.splitOn "extralight").length > 1 || (suffix.splitOn "ultralight").length > 1 then "200"
    else if (suffix.splitOn "light").length > 1 then "300"
    else if (suffix.splitOn "medium").length > 1 then "500"
    else if (suffix.splitOn "semibold").length > 1 || (suffix.splitOn "demibold").length > 1 then "600"
    else if (suffix.splitOn "extrabold").length > 1 || (suffix.splitOn "ultrabold").length > 1 then "800"
    else if (suffix.splitOn "black").length > 1 || (suffix.splitOn "heavy").length > 1 then "900"
    else if (suffix.splitOn "bold").length > 1 then "700"
    else "400"
  return (family, weight, style)

/-- Generate `@font-face` CSS rules for discovered fonts whose URL or family+weight is not already declared in `existingCss`. -/
def generateFontFaceCss (fonts : Array FontRecord) (existingCss : String := "") : String := Id.run do
  let mut blocks : Array String := #[]
  let existingLower := existingCss.toLower
  for f in fonts do
    let fileBase := (f.sourceRel.splitOn "/").getLast?.getD f.sourceRel
    let alreadyDeclared :=
      (existingLower.splitOn fileBase.toLower).length > 1 ||
      (existingLower.splitOn f.outputRel.toLower).length > 1
    if !alreadyDeclared then
      blocks := blocks.push (
        s!"@font-face \{\n" ++
        s!"  font-family: \"{f.family}\";\n" ++
        s!"  src: url(\"{f.publicUrl}\") format(\"{f.format}\");\n" ++
        s!"  font-weight: {f.weight};\n" ++
        s!"  font-style: {f.style};\n" ++
        s!"  font-display: swap;\n" ++
        "}"
      )
  return "\n\n".intercalate blocks.toList

/-! ## 4. Asset Manifest & Cross-Target Staging -/

structure AssetEntry where
  sourceRel : String     -- e.g. "assets/logo.png" or "public/favicon.ico"
  outputRel : String     -- e.g. "assets/logo-a1b2c3d4.png" or "favicon.ico"
  publicUrl : String     -- e.g. "/assets/logo-a1b2c3d4.png"
  kind : String          -- "image" | "svg" | "font" | "data" | "other"
  mime : String
  sha256 : String
  bytes : Nat
  hashed : Bool
  fromPublic : Bool := false
  deriving Repr, Inhabited, BEq

namespace AssetEntry

def toJson (a : AssetEntry) : Lean.Json :=
  Lean.Json.mkObj [
    ("source", .str a.sourceRel),
    ("file", .str a.outputRel),
    ("url", .str a.publicUrl),
    ("kind", .str a.kind),
    ("mime", .str a.mime),
    ("sha256", .str a.sha256),
    ("bytes", .num a.bytes),
    ("hashed", .bool a.hashed),
    ("public", .bool a.fromPublic)
  ]

end AssetEntry

structure AssetStageResult where
  assets : Array AssetEntry := #[]
  fonts : Array FontRecord := #[]
  publicFiles : Array AssetEntry := #[]
  /-- Map from logical path (e.g. `"assets/logo.png"`, `"./assets/logo.png"`, `"/assets/logo.png"`) to hashed URL. -/
  urlMap : Array (String × String) := #[]
  manifestPath : Option System.FilePath := none
  deriving Inhabited

def AssetStageResult.toManifestJson (r : AssetStageResult) (target : String) : Lean.Json :=
  let bySource := (r.assets ++ r.publicFiles).toList.map fun e => (e.sourceRel, e.toJson)
  Lean.Json.mkObj [
    ("schema", .str "lakeport.asset-manifest/1"),
    ("target", .str target),
    ("assets", Lean.Json.mkObj bySource),
    ("fonts", .arr (r.fonts.map FontRecord.toJson)),
    ("publicCount", .num r.publicFiles.size),
    ("assetCount", .num r.assets.size),
    ("fontCount", .num r.fonts.size)
  ]

/-- Rewrite CSS `url(...)` references matching staged hashed assets (handles `./assets/...`, `assets/...`, `/assets/...`). -/
def rewriteCssAssetUrls (css : String) (urlMap : Array (String × String)) : String := Id.run do
  let mut out := css
  -- Sort longest source keys first so prefixes do not collide
  let sorted := urlMap.qsort fun a b => a.1.length > b.1.length
  for (orig, repl) in sorted do
    if orig != repl then
      out := out.replace s!"url(\"{orig}\")" s!"url(\"{repl}\")"
      out := out.replace s!"url('{orig}')" s!"url('{repl}')"
      out := out.replace s!"url({orig})" s!"url({repl})"
  return out

private def copyChecked (src dst : System.FilePath) (rootGuard : System.FilePath) : IO (String × Nat) := do
  if ← Ffi.isSymlink src.toString then
    let realSrc ← IO.FS.realPath src
    let realRoot ← IO.FS.realPath rootGuard
    let rCmp := Toolchain.normPathForCompare realRoot.toString
    let sCmp := Toolchain.normPathForCompare realSrc.toString
    let pfx := if rCmp.endsWith "/" then rCmp else rCmp ++ "/"
    if sCmp != rCmp && !sCmp.startsWith pfx then
      throw <| IO.userError s!"asset symlink escapes project root: {src} -> {realSrc}"
  if let some par := dst.parent then
    IO.FS.createDirAll par
  Toolchain.copyFileVerified src dst
  let bytes ← IO.FS.readBinFile dst
  let sha := Ffi.sha256Bytes bytes
  return (sha, bytes.size)

/-- Discover project custom fonts (prior to staging) so Web `@font-face` rules can be generated cleanly. -/
def discoverProjectFonts (projectRoot : System.FilePath) (cfg : Config.AssetsConfig) : IO (Array FontRecord) := do
  let outRef ← IO.mkRef (#[] : Array FontRecord)
  let seenRef ← IO.mkRef (#[] : Array String)
  let scanDir (dir : System.FilePath) (prefixRel : String) (hashOut : Bool) : IO Unit := do
    if !(← dir.pathExists) || !(← dir.isDir) then return ()
    let walked ← Toolchain.walkTree dir #[".git", ".lake", ".lakeport", "node_modules", "dist"]
    for (rel, _) in walked do
      if isFontExt rel then
        let fp := dir / rel
        let bytes ← IO.FS.readBinFile fp
        let sha := Ffi.sha256Bytes bytes
        let logicalRel := if prefixRel.isEmpty then rel else s!"{prefixRel}/{rel}"
        let outRel := if hashOut then hashedRelPath logicalRel sha else logicalRel
        let key := s!"{logicalRel}:{sha}"
        let seen ← seenRef.get
        if !seen.contains key then
          seenRef.set (seen.push key)
          let (family, weight, style) := inferFontMetadata rel
          outRef.modify fun arr => arr.push {
            family, weight, style
            format := fontFormatName rel
            sourceRel := logicalRel
            outputRel := outRel
            publicUrl := "/" ++ outRel
            sha256 := sha
            bytes := bytes.size
          }
  let assetsDir := projectRoot / cfg.assetsDir
  scanDir assetsDir cfg.outAssetsSubdir cfg.hash
  if let some fdir := cfg.fontsDir then
    if !fdir.isEmpty then
      scanDir (projectRoot / fdir) "fonts" cfg.hash
  outRef.get

/-- Stage project `assets/`, custom fonts (SDK + project), and `public/` static files into `distDir`
    (and optional `nativeDir` for Android/iOS/macOS/Linux/Windows). -/
def stageProjectAssets (projectRoot : System.FilePath) (cfg : Config.AssetsConfig)
    (distDir : System.FilePath) (target : String)
    (nativeDir : Option System.FilePath := none) : IO AssetStageResult := do
  let mut assets : Array AssetEntry := #[]
  let mut fonts : Array FontRecord := #[]
  let mut publicFiles : Array AssetEntry := #[]
  let mut urlMap : Array (String × String) := #[]

  -- 1. Stage SDK bundled fonts (`packages/lakeport-style/fonts/`) into `dist/<target>/fonts/`
  let styleFontsDir := Toolchain.repoDir / "packages/lakeport-style/fonts"
  if (← styleFontsDir.pathExists) && (← styleFontsDir.isDir) then
    let walked ← Toolchain.walkTree styleFontsDir
    for (rel, _) in walked do
      if isFontExt rel then
        let src := styleFontsDir / rel
        let outRel := s!"fonts/{rel}"
        let (sha, sz) ← copyChecked src (distDir / outRel) Toolchain.repoDir
        if let some nd := nativeDir then
          let _ ← copyChecked src (nd / "fonts" / rel) Toolchain.repoDir
        let (family, weight, style) := inferFontMetadata rel
        fonts := fonts.push {
          family, weight, style
          format := fontFormatName rel
          sourceRel := s!"sdk/fonts/{rel}"
          outputRel := outRel
          publicUrl := "/" ++ outRel
          sha256 := sha
          bytes := sz
        }

  -- 2. Stage project `assets/` (images, SVGs, fonts, data) with optional content hashing
  let appAssetsDir := projectRoot / cfg.assetsDir
  if (← appAssetsDir.pathExists) && (← appAssetsDir.isDir) then
    let walked ← Toolchain.walkTree appAssetsDir #[".git", ".lake", ".lakeport", "node_modules", "dist"]
    for (rel, _) in walked do
      let src := appAssetsDir / rel
      let rawBytes ← IO.FS.readBinFile src
      let sha := Ffi.sha256Bytes rawBytes
      let logicalRel := s!"{cfg.outAssetsSubdir}/{rel}"
      let outRel := if cfg.hash then hashedRelPath logicalRel sha else logicalRel
      let (_, sz) ← copyChecked src (distDir / outRel) projectRoot
      -- For native targets, stage both logical path (for native packager compatibility) and hashed path if enabled
      if let some nd := nativeDir then
        let _ ← copyChecked src (nd / logicalRel) projectRoot
        if outRel != logicalRel then
          let _ ← copyChecked src (nd / outRel) projectRoot
      let pubUrl := "/" ++ outRel
      let kind := assetKind rel
      let mime := assetMimeType rel
      assets := assets.push {
        sourceRel := logicalRel
        outputRel := outRel
        publicUrl := pubUrl
        kind, mime, sha256 := sha, bytes := sz
        hashed := cfg.hash
      }
      if cfg.hash then
        urlMap := urlMap.push (s!"./{logicalRel}", pubUrl)
        urlMap := urlMap.push (logicalRel, pubUrl)
        urlMap := urlMap.push (s!"/{logicalRel}", pubUrl)
      if kind == "font" then
        let (family, weight, style) := inferFontMetadata rel
        fonts := fonts.push {
          family, weight, style
          format := fontFormatName rel
          sourceRel := logicalRel
          outputRel := outRel
          publicUrl := pubUrl
          sha256 := sha
          bytes := sz
        }

  -- 3. Stage optional extra `fontsDir`
  if let some fdir := cfg.fontsDir then
    if !fdir.isEmpty then
      let extraFonts := projectRoot / fdir
      if (← extraFonts.pathExists) && (← extraFonts.isDir) then
        let walked ← Toolchain.walkTree extraFonts #[".git", ".lake", ".lakeport", "node_modules", "dist"]
        for (rel, _) in walked do
          if isFontExt rel then
            let src := extraFonts / rel
            let rawBytes ← IO.FS.readBinFile src
            let sha := Ffi.sha256Bytes rawBytes
            let logicalRel := s!"fonts/{rel}"
            let outRel := if cfg.hash then hashedRelPath logicalRel sha else logicalRel
            let (_, sz) ← copyChecked src (distDir / outRel) projectRoot
            if let some nd := nativeDir then
              let _ ← copyChecked src (nd / logicalRel) projectRoot
            let pubUrl := "/" ++ outRel
            let (family, weight, style) := inferFontMetadata rel
            fonts := fonts.push {
              family, weight, style
              format := fontFormatName rel
              sourceRel := logicalRel
              outputRel := outRel
              publicUrl := pubUrl
              sha256 := sha
              bytes := sz
            }

  -- 4. Stage `public/` static files verbatim into `distDir` root (never hashed)
  let pubDir := projectRoot / cfg.publicDir
  if (← pubDir.pathExists) && (← pubDir.isDir) then
    let walked ← Toolchain.walkTree pubDir #[".git", ".lake", ".lakeport", "node_modules", "dist"]
    for (rel, _) in walked do
      let src := pubDir / rel
      let (sha, sz) ← copyChecked src (distDir / rel) projectRoot
      if let some nd := nativeDir then
        let _ ← copyChecked src (nd / "public" / rel) projectRoot
      publicFiles := publicFiles.push {
        sourceRel := s!"{cfg.publicDir}/{rel}"
        outputRel := rel
        publicUrl := "/" ++ rel
        kind := assetKind rel
        mime := assetMimeType rel
        sha256 := sha
        bytes := sz
        hashed := false
        fromPublic := true
      }

  let mut res : AssetStageResult := { assets, fonts, publicFiles, urlMap }
  if cfg.manifest then
    let manifestFp := distDir / "asset-manifest.json"
    Toolchain.saveJson manifestFp (res.toManifestJson target)
    if let some nd := nativeDir then
      Toolchain.saveJson (nd / "asset-manifest.json") (res.toManifestJson target)
    res := { res with manifestPath := some manifestFp }
  return res

/-- Split a module/asset specifier into `(cleanPath, queryOpt)` for `?url`, `?raw`, `?inline`. -/
def splitAssetQuery (spec : String) : String × Option String :=
  match spec.splitOn "?" with
  | [p] => (p, none)
  | p :: rest => (p, some ("?".intercalate rest))
  | [] => (spec, none)

/-- Load an asset file honoring Vite-style `?url`, `?raw`, `?inline` query suffixes. -/
def loadAssetWithQuery (projectRoot : System.FilePath) (cfg : Config.AssetsConfig)
    (filePath : System.FilePath) (query : String) : IO (Except CliError (String × String)) := do
  if !(← filePath.pathExists) || (← filePath.isDir) then
    return .error (.projectError s!"asset not found: {filePath}")
  match query with
  | "raw" =>
    let txt ← IO.FS.readFile filePath
    return .ok (txt, "text/plain; charset=utf-8")
  | "inline" =>
    let bytes ← IO.FS.readBinFile filePath
    return .ok (encodeDataUri filePath.toString bytes, "text/plain; charset=utf-8")
  | "url" =>
    let bytes ← IO.FS.readBinFile filePath
    let sha := Ffi.sha256Bytes bytes
    let realRoot ← try IO.FS.realPath projectRoot catch _ => pure projectRoot
    let realFile ← try IO.FS.realPath filePath catch _ => pure filePath
    let rNorm := Toolchain.normSlashes realRoot.toString
    let fNorm := Toolchain.normSlashes realFile.toString
    let pfx := if rNorm.endsWith "/" then rNorm else rNorm ++ "/"
    let rel := if (Toolchain.normPathForCompare fNorm).startsWith (Toolchain.normPathForCompare pfx) then strDrop fNorm pfx.length else filePath.fileName.getD "asset"
    let outRel := if cfg.hash then hashedRelPath rel sha else rel
    return .ok ("/" ++ outRel, "text/plain; charset=utf-8")
  | other =>
    return .error (.projectError s!"unsupported asset query '?{other}' for {filePath} (expected ?url, ?raw, or ?inline)")

end LakeportCli.Assets
