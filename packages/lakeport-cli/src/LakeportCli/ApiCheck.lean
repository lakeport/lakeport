import Std.Data.HashMap
import Std.Data.HashSet
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain

namespace LakeportCli.ApiCheck

private def xmlUnescape (s : String) : String :=
  if !(s.contains '&') then s
  else
    ((((s.replace "&lt;" "<").replace "&gt;" ">").replace "&quot;" "\"").replace "&apos;" "'").replace "&amp;" "&"

private def sliceUtf8 (ba : ByteArray) (lo hi : Nat) : String :=
  String.fromUTF8! (ba.extract lo hi)

private def isSpaceByte (b : UInt8) : Bool :=
  b == 0x20 || b == 0x09 || b == 0x0d || b == 0x0a

private def findSubBytes (ba : ByteArray) (lo hi : Nat) (pat : ByteArray) : Option Nat := Id.run do
  let psz := pat.size
  if psz == 0 then return some lo
  if hi < lo || hi - lo < psz then return none
  let limit := hi - psz
  let b0 := pat.get! 0
  let mut i := lo
  while i <= limit do
    if ba.get! i == b0 then
      let mut ok := true
      let mut j := 1
      while j < psz do
        if ba.get! (i + j) != pat.get! j then
          ok := false
          break
        j := j + 1
      if ok then return some i
    i := i + 1
  return none

private def extractXmlAttr (ba : ByteArray) (lo hi : Nat) (attrPrefix : ByteArray) : Option String := Id.run do
  match findSubBytes ba lo hi attrPrefix with
  | none => return none
  | some idx =>
    let vStart := idx + attrPrefix.size
    let mut vEnd := vStart
    while vEnd < hi && ba.get! vEnd != 0x22 do
      vEnd := vEnd + 1
    if vEnd >= hi then return none
    return some (xmlUnescape (sliceUtf8 ba vStart vEnd))

private structure ApiDb where
  clsSince : Std.HashMap String Nat
  memSince : Std.HashMap (String × String) Nat
  supers   : Std.HashMap String (Array String)

private def parseApiVersionsXml (xmlPath : System.FilePath) : IO ApiDb := do
  let ba ← IO.FS.readBinFile xmlPath
  let n := ba.size
  let pClass      := "<class ".toUTF8
  let pEndClass   := "</class>".toUTF8
  let pExtends    := "<extends ".toUTF8
  let pImplements := "<implements ".toUTF8
  let pMethod     := "<method ".toUTF8
  let pField      := "<field ".toUTF8
  let pNameAttr   := "name=\"".toUTF8
  let pSinceAttr  := "since=\"".toUTF8
  let hasPrefix (lo hi : Nat) (pat : ByteArray) : Bool := Id.run do
    if hi - lo < pat.size then return false
    for j in [0:pat.size] do
      if ba.get! (lo + j) != pat.get! j then return false
    return true
  return Id.run do
    let mut clsSince : Std.HashMap String Nat := Std.HashMap.emptyWithCapacity 16384
    let mut memSince : Std.HashMap (String × String) Nat := Std.HashMap.emptyWithCapacity 131072
    let mut supers   : Std.HashMap String (Array String) := Std.HashMap.emptyWithCapacity 16384
    let mut curCls := ""
    let mut curClsSince : Nat := 1
    let mut i : Nat := 0
    while i < n do
      let mut lineEnd := i
      while lineEnd < n && ba.get! lineEnd != 0x0a do
        lineEnd := lineEnd + 1
      let mut s := i
      while s < lineEnd && isSpaceByte (ba.get! s) do
        s := s + 1
      if s < lineEnd && ba.get! s == 0x3c then -- '<'
        if hasPrefix s lineEnd pMethod || hasPrefix s lineEnd pField then
          if !curCls.isEmpty then
            if let some mname := extractXmlAttr ba s lineEnd pNameAttr then
              let ms := match extractXmlAttr ba s lineEnd pSinceAttr with
                | some sv => sv.toNat?.getD curClsSince
                | none => curClsSince
              memSince := memSince.insert (curCls, mname) ms
        else if hasPrefix s lineEnd pClass then
          if let some cname := extractXmlAttr ba s lineEnd pNameAttr then
            let cs := match extractXmlAttr ba s lineEnd pSinceAttr with
              | some sv => sv.toNat?.getD 1
              | none => 1
            curCls := cname
            curClsSince := cs
            clsSince := clsSince.insert cname cs
            if !supers.contains cname then
              supers := supers.insert cname #[]
        else if hasPrefix s lineEnd pExtends || hasPrefix s lineEnd pImplements then
          if !curCls.isEmpty then
            if let some supName := extractXmlAttr ba s lineEnd pNameAttr then
              let prev := supers.getD curCls #[]
              supers := supers.insert curCls (prev.push supName)
        else if hasPrefix s lineEnd pEndClass then
          curCls := ""
          curClsSince := 1
      i := lineEnd + 1
    { clsSince, memSince, supers }

private partial def resolveMemberSince (db : ApiDb) (cn : String) (member : String)
    (seen : Array String := #[]) : Option Nat :=
  if seen.contains cn then none
  else
    match db.memSince.get? (cn, member) with
    | some s => some s
    | none =>
      let seen' := seen.push cn
      let sups := db.supers.getD cn #[]
      sups.foldl (init := none) fun best sup =>
        match resolveMemberSince db sup member seen' with
        | none => best
        | some s =>
          match best with
          | none => some s
          | some b => if s < b then some s else some b

private def isTrackedFrameworkClass (cn : String) : Bool :=
  cn.startsWith "android/" ||
  cn.startsWith "java/" ||
  cn.startsWith "javax/" ||
  cn.startsWith "dalvik/" ||
  cn.startsWith "org/"

private def isRefOpcode (op : String) : Bool :=
  op.startsWith "invoke-" ||
  op.startsWith "iget" ||
  op.startsWith "iput" ||
  op.startsWith "sget" ||
  op.startsWith "sput" ||
  op == "new-instance" ||
  op == "const-class" ||
  op == "check-cast" ||
  op == "instance-of"

private def findSubstr (s : String) (pat : String) : Option Nat :=
  let parts := s.splitOn pat
  match parts with
  | [] => none
  | [_] => none
  | h :: _ => some h.length

private def extractSingleQuoted (s : String) : Option String :=
  let parts := s.splitOn "'"
  match parts with
  | _ :: val :: _ => some val
  | _ => none

/-- Parse a disassembly line for an opcode + `, L<cls>;(.<name>:<sig>)?` reference. -/
private def parseDexRefLine (line : String) : Option (String × Option String) := Id.run do
  -- Disassembly lines contain `|XXXX: <opcode> ...`
  let afterPipe := match line.splitOn "|" with
    | _ :: rhs :: _ => rhs
    | _ => line
  let afterColon := match afterPipe.splitOn ": " with
    | _ :: rest => ": ".intercalate rest
    | _ => ""
  if afterColon.isEmpty then return none
  let trimmed := strTrimStart afterColon
  let op := match trimmed.splitOn " " with
    | tok :: _ => tok
    | [] => ""
  if !isRefOpcode op then return none
  -- Strip trailing ` // ...` comment
  let codePart := match trimmed.splitOn " //" with
    | main :: _ => strTrimEnd main
    | [] => trimmed
  -- Match `, L<cn>;`
  let segs := codePart.splitOn ", L"
  if segs.length < 2 then return none
  let target := segs.getLast!
  let semiParts := target.splitOn ";"
  match semiParts with
  | [] => return none
  | [_] => return none
  | cn :: rest =>
    let tail := ";".intercalate rest
    if tail.startsWith "." then
      let memSpec := strDrop tail 1
      match memSpec.splitOn ":" with
      | mname :: sigParts =>
        if sigParts.isEmpty || mname.isEmpty then
          return some (cn, none)
        else
          let sig := ":".intercalate sigParts
          let key := if sig.startsWith "(" then mname ++ sig else mname
          return some (cn, some key)
      | [] => return some (cn, none)
    else
      return some (cn, none)

private structure OrderingCheck where
  json : Lean.Json
  ok   : Bool
  msg  : String

private def extractOnCreateBody (src : String) : Option String := Id.run do
  let markers := #["protected void onCreate(Bundle ", "public void onCreate(Bundle "]
  let mut startIdxOpt : Option Nat := none
  for mk in markers do
    if startIdxOpt.isNone then
      startIdxOpt := findSubstr src mk
  let some startIdx := startIdxOpt | return none
  let tail := strDrop src startIdx
  let some openRel := findSubstr tail "{" | return none
  let bodyWithBrace := strDrop tail openRel
  let chars := bodyWithBrace.toList.toArray
  let mut depth : Nat := 0
  let mut i : Nat := 0
  let mut endPos : Option Nat := none
  while i < chars.size do
    let c := chars[i]!
    if c == '{' then
      depth := depth + 1
    else if c == '}' then
      depth := depth - 1
      if depth == 0 then
        endPos := some i
        break
    i := i + 1
  match endPos with
  | none => none
  | some ep =>
    if ep <= 1 then some ""
    else some (String.ofList (chars.extract 1 ep).toList)

private def checkActivityJava (activityPath : System.FilePath) : IO OrderingCheck := do
  let src ← IO.FS.readFile activityPath
  match extractOnCreateBody src with
  | none =>
    let j := Lean.Json.mkObj [
      ("checked", .bool true),
      ("onCreate_found", .bool false)
    ]
    pure { json := j, ok := false, msg := "onCreate(Bundle) not found in Activity source" }
  | some body =>
    let posOf (needle : String) : Int :=
      match findSubstr body needle with
      | some idx => Int.ofNat idx
      | none => -1
    let pSuper := posOf "super.onCreate("
    let pSetCV := posOf "setContentView("
    let pApply := posOf "applyInsets("
    let pGetIC := posOf "getInsetsController("
    let pNewR  := posOf "new LakeportAndroidRenderer("
    let pLoadL := posOf "System.loadLibrary("
    let pLoad  := posOf "System.load("
    let pLp2N  := posOf "Lp2Native."
    let pLp2C  := posOf "new Lp2Client("
    let pStart := posOf "startSession("

    let superBefore (other : Int) : Bool :=
      pSuper >= 0 && (other < 0 || pSuper < other)
    let superFirst :=
      pSuper >= 0 &&
      superBefore pSetCV &&
      superBefore pApply &&
      superBefore pLoadL &&
      superBefore pLoad &&
      superBefore pLp2N &&
      superBefore pLp2C &&
      superBefore pStart

    let setCvBefore (other : Int) : Bool :=
      pSetCV >= 0 && (other < 0 || other > pSetCV)
    let setCvFirst :=
      pSetCV >= 0 &&
      setCvBefore pApply &&
      setCvBefore pGetIC &&
      setCvBefore pNewR

    let noGetIcInOnCreate := pGetIC < 0

    -- Every `getInsetsController()` in `src` must sit inside a `private void ` method checking `Build.VERSION.SDK_INT >= 30`
    let chunks := src.splitOn "getInsetsController()"
    let icGuarded := Id.run do
      match chunks with
      | [] => return true
      | [_] => return true
      | _ =>
        let prefixes := chunks.dropLast
        let mut accPrefix := ""
        let mut allGuarded := true
        for seg in prefixes do
          accPrefix := if accPrefix.isEmpty then seg else accPrefix ++ "getInsetsController()" ++ seg
          let privParts := accPrefix.splitOn "private void "
          if privParts.length < 2 then
            allGuarded := false
          else
            let methodSlice := privParts.getLast!
            if (findSubstr methodSlice "Build.VERSION.SDK_INT >= 30").isNone then
              allGuarded := false
        return allGuarded

    let posJson := Lean.Json.mkObj [
      ("super.onCreate(", .num pSuper),
      ("setContentView(", .num pSetCV),
      ("applyInsets(", .num pApply),
      ("getInsetsController(", .num pGetIC),
      ("new LakeportAndroidRenderer(", .num pNewR)
    ]
    let ordJson := Lean.Json.mkObj [
      ("checked", .bool true),
      ("onCreate_found", .bool true),
      ("positions", posJson),
      ("super_onCreate_first", .bool superFirst),
      ("setContentView_first", .bool setCvFirst),
      ("no_getInsetsController_in_onCreate", .bool noGetIcInOnCreate),
      ("getInsetsController_guarded", .bool icGuarded)
    ]
    let allOk := superFirst && setCvFirst && noGetIcInOnCreate && icGuarded
    let errMsg :=
      if !superFirst then "super.onCreate must precede JNI / System.loadLibrary / setContentView in onCreate"
      else "setContentView must precede insets / getInsetsController and getInsetsController must be SDK_INT >= 30 guarded"
    pure { json := ordJson, ok := allOk, msg := errMsg }

/-- Static Android framework API-level & `LakeportActivity.onCreate` verifier.
    Throws `IO.userError` on any unguarded framework API > `minSdk` or `onCreate` ordering violation. -/
def checkApkDexApi
    (dexdumpBin : System.FilePath)
    (apiVersionsXml : System.FilePath)
    (apkPath : System.FilePath)
    (minSdk : Nat)
    (activityJavaOpt : Option System.FilePath := none) : IO Lean.Json := do
  if !(← dexdumpBin.pathExists) then
    throw <| IO.userError s!"dexdump binary not found: {dexdumpBin}"
  if !(← apiVersionsXml.pathExists) then
    throw <| IO.userError s!"api-versions.xml not found: {apiVersionsXml}"
  if !(← apkPath.pathExists) then
    throw <| IO.userError s!"APK/DEX not found: {apkPath}"

  let db ← parseApiVersionsXml apiVersionsXml
  let mut tmpDexDir? : Option System.FilePath := none
  let dexdumpTargets : Array String ← do
    if System.Platform.isWindows && apkPath.toString.toLower.endsWith ".apk" then
      -- Android build-tools 35.0.0 dexdump.exe fails anonymous mmap when extracting DEX
      -- directly from a ZIP/APK on Windows; extract verified classes*.dex entries first.
      let entries ← Ffi.zipReadEntries apkPath
      let dexNames := Toolchain.sortByteOrder <|
        (entries.filter fun e => e.name.endsWith ".dex" && !(e.name.contains '/')).map (·.name)
      if dexNames.isEmpty then
        throw <| IO.userError s!"no top-level .dex entries found in APK: {apkPath}"
      let taskDir ← Toolchain.getTaskDir
      let pid ← IO.Process.getPID
      let now ← Ffi.nowMs
      let d := taskDir / s!"dexdump-{pid}-{now}"
      IO.FS.createDirAll d
      tmpDexDir? := some d
      let mut out : Array String := #[]
      for dn in dexNames do
        let bytes ← Ffi.zipExtractEntry apkPath.toString dn
        let dst := d / dn
        IO.FS.writeBinFile dst bytes
        out := out.push dst.toString
      pure out
    else
      pure #[apkPath.toString]

  let (exitCode, dumpStr) ← try
    let child ← IO.Process.spawn {
      cmd := dexdumpBin.toString
      args := #["-d"] ++ dexdumpTargets
      stdin := .null
      stdout := .piped
      stderr := .piped
    }
    let readAllBytes (h : IO.FS.Handle) : IO ByteArray := do
      let mut acc := ByteArray.empty
      repeat
        let chunk ← h.read 65536
        if chunk.isEmpty then break
        acc := acc ++ chunk
      return acc
    let outTask ← IO.asTask (readAllBytes child.stdout)
    let errBytes ← readAllBytes child.stderr
    let outBytes ← IO.ofExcept outTask.get
    let ec ← child.wait
    let rawBytes := outBytes ++ errBytes
    let mut asciiBytes := ByteArray.emptyWithCapacity rawBytes.size
    for i in [0:rawBytes.size] do
      let b := rawBytes.get! i
      asciiBytes := asciiBytes.push (if b < 0x80 then b else 0x3f)
    pure (ec, (String.fromUTF8! asciiBytes).replace "\r" "")
  finally
    if let some d := tmpDexDir? then
      Toolchain.removeDirRecursiveSafe d
  if exitCode != 0 then
    throw <| IO.userError s!"dexdump -d failed (exit {exitCode}): {strTake dumpStr 1000}"

  let mut curCls := ""
  let mut curMethod := ""
  let mut inLakeportCls := false
  let mut guarded : Std.HashSet (String × String) := {}
  let mut uses : Std.HashMap (String × String) (Array (String × String)) := {}

  for line in dumpStr.splitOn "\n" do
    let trimmed := strTrimStart line
    if trimmed.startsWith "Class descriptor" then
      if let some desc := extractSingleQuoted trimmed then
        curCls := desc
        curMethod := ""
        inLakeportCls := desc.startsWith "Ldev/lakeport/"
    else if inLakeportCls && trimmed.startsWith "name" && trimmed.contains ':' then
      if let some mname := extractSingleQuoted trimmed then
        curMethod := mname
    else if inLakeportCls && !curMethod.isEmpty then
      let site := (curCls, curMethod)
      if (findSubstr line "Landroid/os/Build$VERSION;.SDK_INT").isSome then
        guarded := guarded.insert site
      if let some (cn, memOpt) := parseDexRefLine line then
        if isTrackedFrameworkClass cn then
          let memStr := memOpt.getD ""
          let key := (cn, memStr)
          let prev := uses.getD key #[]
          let next := if prev.contains site then prev else prev.push site
          uses := uses.insert key next

  -- Sort keys in deterministic byte order `(cn, member)`
  let mut keys : Array (String × String) := #[]
  for (k, _) in uses.toArray do
    keys := keys.push k
  keys := keys.qsort fun a b =>
    if a.1 == b.1 then Toolchain.byteLt a.2 b.2 else Toolchain.byteLt a.1 b.1

  let mut total : Nat := 0
  let mut aboveMinSdk : Array Lean.Json := #[]
  let mut problems : Array Lean.Json := #[]

  for k in keys do
    let (cn, memStr) := k
    let sites := uses.getD k #[]
    total := total + 1
    let refLabel := if memStr.isEmpty then cn else s!"{cn} {memStr}"
    let clsSOpt := db.clsSince.get? cn
    if !memStr.isEmpty then
      match resolveMemberSince db cn memStr with
      | none =>
        problems := problems.push <| Lean.Json.mkObj [
          ("ref", .str refLabel),
          ("issue", .str "member not in api-versions.xml")
        ]
      | some mSince =>
        let since := max mSince (clsSOpt.getD 1)
        if since > minSdk then
          let allGuarded := sites.all fun s => guarded.contains s
          let siteStrs := Toolchain.sortByteOrder (sites.map fun (c, m) => s!"{c}.{m}")
          aboveMinSdk := aboveMinSdk.push <| Lean.Json.mkObj [
            ("ref", .str refLabel),
            ("since", .num since),
            ("guarded", .bool allGuarded),
            ("sites", .arr (siteStrs.map Lean.Json.str))
          ]
          if !allGuarded then
            problems := problems.push <| Lean.Json.mkObj [
              ("ref", .str refLabel),
              ("issue", .str s!"since {since} > minSdk {minSdk} without SDK_INT guard")
            ]
    else
      match clsSOpt with
      | none =>
        problems := problems.push <| Lean.Json.mkObj [
          ("ref", .str refLabel),
          ("issue", .str "not in api-versions.xml")
        ]
      | some since =>
        if since > minSdk then
          let allGuarded := sites.all fun s => guarded.contains s
          let siteStrs := Toolchain.sortByteOrder (sites.map fun (c, m) => s!"{c}.{m}")
          aboveMinSdk := aboveMinSdk.push <| Lean.Json.mkObj [
            ("ref", .str refLabel),
            ("since", .num since),
            ("guarded", .bool allGuarded),
            ("sites", .arr (siteStrs.map Lean.Json.str))
          ]
          if !allGuarded then
            problems := problems.push <| Lean.Json.mkObj [
              ("ref", .str refLabel),
              ("issue", .str s!"since {since} > minSdk {minSdk} without SDK_INT guard")
            ]

  let mut orderingJson := Lean.Json.mkObj [("checked", .bool false)]
  if let some actPath := activityJavaOpt then
    if !(← actPath.pathExists) then
      throw <| IO.userError s!"Activity Java source not found: {actPath}"
    let ord ← checkActivityJava actPath
    orderingJson := ord.json
    if !ord.ok then
      problems := problems.push <| Lean.Json.mkObj [
        ("ref", .str actPath.toString),
        ("issue", .str ord.msg),
        ("ordering", ord.json)
      ]

  let report := Lean.Json.mkObj [
    ("framework_refs", .num total),
    ("above_min_sdk", .arr aboveMinSdk),
    ("problems", .arr problems),
    ("ordering", orderingJson),
    ("pass", .bool problems.isEmpty)
  ]
  if !problems.isEmpty then
    throw <| IO.userError s!"Android API check failed ({problems.size} problem(s)): {report.compress}"
  pure report

end LakeportCli.ApiCheck
