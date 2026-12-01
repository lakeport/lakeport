import LakeportCli.TestNativeInputs
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Init
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Setup
import LakeportCli.ApkPackager
import LakeportCli.CssParser
import LakeportCli.LpCss
import LakeportCli.Utilities
import LakeportCli.Toml
import LakeportCli.Project
import LakeportCli.LpTsx
import LakeportCli.WasmNatLit
import LakeportCli.WasmSplit
import LakeportCli.Progress
import LakeportCli.Build
import LakeportCli.CheckDaemon
import LakeportCli.VerifyStage3b
import LakeportCli.TestMcp
import LakeportCli.TestPipeline

namespace LakeportCli.TestCompiler

private def assertCond (cond : Bool) (msg : String) : IO Unit := do
  if !cond then
    throw <| IO.userError s!"ASSERTION FAILED: {msg}"

private def assertEq [BEq α] [Repr α] (got want : α) (label : String := "") : IO Unit := do
  if !(got == want) then
    throw <| IO.userError s!"ASSERT_EQ FAILED ({label}):\n  got:  {reprStr got}\n  want: {reprStr want}"

private def containsSub (s sub : String) : Bool :=
  (s.splitOn sub).length > 1

private def indexOfSub? (s sub : String) : Option Nat :=
  let parts := s.splitOn sub
  if parts.length <= 1 then none else some parts[0]!.length

private def pushU8 (b : ByteArray) (v : UInt8) : ByteArray := b.push v
private def pushU16LE (b : ByteArray) (v : UInt16) : ByteArray :=
  (b.push v.toUInt8).push (v >>> 8).toUInt8
private def pushU32LE (b : ByteArray) (v : UInt32) : ByteArray :=
  (((b.push v.toUInt8).push (v >>> 8).toUInt8).push (v >>> 16).toUInt8).push (v >>> 24).toUInt8
private def pushF32LE (b : ByteArray) (v : Float) : ByteArray :=
  pushU32LE b (Ffi.f32ToBits v)

private partial def removeDirIfExists (dir : System.FilePath) : IO Unit := do
  if ← Ffi.isSymlink dir.toString then
    IO.FS.removeFile dir
  else if ← dir.pathExists then
    if ← dir.isDir then
      for e in (← dir.readDir) do
        removeDirIfExists e.path
      IO.FS.removeDir dir
    else
      IO.FS.removeFile dir

private partial def copyExampleTree (src dst : System.FilePath) : IO Unit := do
  IO.FS.createDirAll dst
  for e in (← src.readDir) do
    let fn := e.fileName
    if fn == ".lakeport" || fn == "dist" || fn == "node_modules" || fn == "tests" then
      continue
    if ← e.path.isDir then
      copyExampleTree e.path (dst / fn)
    else
      let bytes ← IO.FS.readBinFile e.path
      IO.FS.writeBinFile (dst / fn) bytes

private def makeTestProject (workRoot : System.FilePath) (caseName : String) : IO System.FilePath := do
  let root := workRoot / caseName
  removeDirIfExists root
  for name in #["workspace-board", "ui-kit"] do
    copyExampleTree (Toolchain.repoDir / "examples" / name) (root / name)
  pure (root / "workspace-board")

private def editOnce (path : System.FilePath) (oldStr newStr : String) : IO (Nat × Nat) := do
  let text ← IO.FS.readFile path
  let parts := text.splitOn oldStr
  assertCond (parts.length == 2) s!"expected exactly 1 occurrence of '{oldStr}' in {path}, got {parts.length - 1}"
  let before := parts[0]!
  IO.FS.writeFile path (before ++ newStr ++ parts[1]!)
  let linesBefore := before.splitOn "\n"
  let line1 := linesBefore.length
  let lastLine := linesBefore.getLast!
  let col1 := lastLine.toList.length + 1
  pure (line1, col1)

/-! ## 1. CSS & `.lpcss` Unit Tests -/

private def testSpecificityW3c : IO Unit := do
  let cases : Array (String × (Nat × Nat × Nat)) := #[
    ("*", (0, 0, 0)),
    ("li", (0, 0, 1)),
    ("ul li", (0, 0, 2)),
    ("ul ol+li", (0, 0, 3)),
    ("h1 + *[rel=up]", (0, 1, 1)),
    ("ul ol li.red", (0, 1, 3)),
    ("li.red.level", (0, 2, 1)),
    ("#x34y", (1, 0, 0)),
    (":root", (0, 1, 0)),
    (".card[data-priority=\"high\"]:hover", (0, 3, 0)),
    (":where(.a) .b", (0, 1, 0)),
    (":is(#a, .b) p", (1, 0, 1)),
    ("div::before", (0, 0, 2)),
    (".a > .b .c", (0, 3, 0))
  ]
  for (sel, want) in cases do
    assertEq (CssParser.specificity sel) want s!"specificity({sel})"
  assertEq (CssParser.packSpecificity 1 2 3) (((1 : UInt32) <<< 16) ||| ((2 : UInt32) <<< 8) ||| (3 : UInt32)) "packSpecificity"

private def testLayersCascade5 : IO Unit := do
  let css := "@layer theme, base, components, utilities;\n" ++
    ".u { color: red; }\n" ++
    "@layer components { .c { color: blue; } @layer inner { .i { color: green; } } }\n" ++
    "@layer base { .b { color: black; } }\n" ++
    "@layer utilities { .x { color: white; } }\n" ++
    "@layer { .anon { color: gray; } }"
  let sh ← match CssParser.parseGlobal css "t.css" with
    | .ok s => pure s
    | .error e => throw <| IO.userError e.toString
  let flat := CssParser.flattenAll #[sh]
  let findLo (cls : String) : IO UInt16 := do
    match flat.rules.find? (fun r => r.chain[0]!.classes[0]? == some cls) with
    | some r => pure r.layerOrder
    | none => throw <| IO.userError s!"missing rule .{cls}"
  let uLo ← findLo "u"
  let bLo ← findLo "b"
  let iLo ← findLo "i"
  let cLo ← findLo "c"
  let xLo ← findLo "x"
  let aLo ← findLo "anon"
  assertEq uLo (0xFFFF : UInt16) "unlayered == 0xFFFF"
  assertCond (bLo < iLo) "base < components.inner"
  assertCond (iLo < cLo) "components.inner < components"
  assertCond (cLo < xLo) "components < utilities"
  assertCond (xLo < aLo) "utilities < anonymous"
  for idx in [0:flat.rules.size] do
    assertEq flat.rules[idx]!.sourceOrder (UInt32.ofNat idx) "sourceOrder"

private def testMedia : IO Unit := do
  assertEq (CssParser.parseMediaAlts "(min-width: 768px)") #[some { min := some 768.0 }] "min-width"
  assertEq (CssParser.parseMediaAlts "screen and (max-width: 639.98px) and (prefers-color-scheme: dark)")
    #[some { max := some 639.98, dark := true, requirements := MediaRequirements.screen }] "screen max+dark"
  assertEq (CssParser.parseMediaAlts "(width >= 48rem)") #[some { min := some 768.0 }] "range >= 48rem"
  assertEq (CssParser.parseMediaAlts "print") #[some { requirements := MediaRequirements.print }] "print"
  assertEq (CssParser.parseMediaAlts "(hover: hover)") #[some { hover := true }] "hover"
  let two := CssParser.parseMediaAlts "(max-width: 100px), (min-width: 900px)"
  assertEq (two.map (fun o => o.bind (·.max))) #[some 100.0, none] "comma media alts"

private def testLocalScopingAndHash : IO Unit := do
  let css := ".card { color: red; } .card .title:hover { color: blue; } :global(.dark) .card { color: white; }"
  let sh ← match CssParser.parseLocal css "TaskCard.css" "Components/TaskCard.css" "" "workspace-board" with
    | .ok s => pure s
    | .error e => throw <| IO.userError e.toString
  let h6 := strTake (Ffi.sha256Str "workspace-board/Components/TaskCard.css") 6
  assertEq sh.exports #[("card", s!"Components_TaskCard_card_{h6}"), ("title", s!"Components_TaskCard_title_{h6}")] "exports"
  match sh.nodes[2]! with
  | .style sel _ _ _ => assertEq sel s!".dark .Components_TaskCard_card_{h6}" "global(.dark) scoping"
  | _ => throw <| IO.userError "expected style node at index 2"
  let again ← match CssParser.parseLocal css "TaskCard.css" "Components/TaskCard.css" "" "workspace-board" with
    | .ok s => pure s
    | .error e => throw <| IO.userError e.toString
  assertEq again.exports sh.exports "deterministic local hash"
  let other ← match CssParser.parseLocal ".card{color:red}" "Card.css" "Components/TaskCard.css" "" "ui-kit" with
    | .ok s => pure s
    | .error e => throw <| IO.userError e.toString
  assertCond (other.exports != sh.exports) "package-qualified canonical path differs"

private def testNativeChain : IO Unit := do
  let c ← match CssParser.nativeChain "section.column[data-drag-over] > .card:hover .title" with
    | some ch => pure ch
    | none => throw <| IO.userError "expected valid nativeChain"
  assertEq (c.map (·.combinator)) #[0, 1, 2] "combinators"
  assertEq c[0]!.classes #["title"] "subject class"
  assertEq c[1]!.pseudo 1 "hover pseudo flag"
  assertEq c[2]!.tag 3 "section tag index"
  assertEq c[2]!.attrs #[{ name := "drag-over", op := 0, val := none }] "data-drag-over attr"
  assertEq ((CssParser.nativeChain ":root").get!)[0]!.tag CssParser.tagRoot ":root"
  assertEq ((CssParser.nativeChain "*").get!)[0]!.tag CssParser.tagAny "*"
  assertEq ((CssParser.nativeChain ".a::before").get!)[0]!.pseudo 0x10 "::before"
  assertEq ((CssParser.nativeChain ".a:hover::after").get!)[0]!.pseudo (0x20 ||| 1) ":hover::after"
  assertEq ((CssParser.nativeChain ".a::marker").get!)[0]!.pseudo 0x30 "::marker"
  assertEq ((CssParser.nativeChain ".a::first-line").get!)[0]!.pseudo 0x70 "::first-line escape"
  assertEq ((CssParser.nativeChain ".a::first-line").get!)[0]!.extPseudo 1 "::first-line ext code"
  assertEq ((CssParser.nativeChain "input::file-selector-button").get!)[0]!.pseudo 0x70 "::file-selector-button escape"
  assertEq ((CssParser.nativeChain "input::file-selector-button").get!)[0]!.extPseudo 3 "::file-selector-button ext code"
  assertEq ((CssParser.nativeChain ".f:hover::file-selector-button").get!)[0]!.pseudo (0x70 ||| 1) ":hover::file-selector-button"
  assertEq ((CssParser.nativeChain ".f:hover::file-selector-button").get!)[0]!.extPseudo 3 ":hover::file-selector-button ext code"
  assertEq ((CssParser.nativeChain "a:hover").get!)[0]!.tag 15 "a tag index (LP_TAG_KIND_A)"
  assertEq ((CssParser.nativeChain "a:hover").get!)[0]!.pseudo 1 "a:hover pseudo flag"
  for bad in #["marquee:hover", ".a::part(x)", ".a::before .b", ".a:nth-child(2 of .b)", ".a:file-selector-button"] do
    assertCond (CssParser.nativeChain bad).isNone s!"expected none for {bad}"

private def testImportantAndCustomProps : IO Unit := do
  let sh ← match CssParser.parseGlobal ":root { --Brand-X: #fff; } .a { COLOR: var(--Brand-X, red) !important; }" "t.css" with
    | .ok s => pure s
    | .error e => throw <| IO.userError e.toString
  let flat := CssParser.flattenAll #[sh]
  assertEq flat.rules[0]!.decls #[{ prop := "--Brand-X", value := "#fff", important := false }] "custom prop case"
  assertEq flat.rules[1]!.decls #[{ prop := "color", value := "var(--Brand-X, red)", important := true }] "!important"

private def testDeclarationCommentTrivia : IO Unit := do
  let cases : Array (String × String) := #[
    ("calc(10px/*a*/ + /*b*/2px)", "calc(10px/**/ + /**/2px)"),
    ("calc(10px/*a*/+ 2px)", "calc(10px/**/+ 2px)"),
    ("calc(10px +/*a*/2px)", "calc(10px +/**/2px)"),
    ("calc(10px /*a*/+/*b*/ 2px)", "calc(10px /**/+/**/ 2px)"),
    ("calc(2/*a*/ * /*b*/5px)", "calc(2/**/ * /**/5px)"),
    ("10/*a*/px", "10/**/px"),
    ("calc(.2/*a*/ + /*b*/.3)", "calc(.2/**/ + /**/.3)"),
    (".5/*a*/ .5", ".5/**/ .5"),
    ("  foo\t \nbar  ", "foo bar"),
    ("'/* keep */  var(--missing)'", "'/* keep */  var(--missing)'"),
    ("foo\\\"bar", "foo\\\"bar"),
    ("foo\\!important", "foo\\!important"),
    ("foo\\/*not-comment*/", "foo\\/*not-comment*/"),
    ("\\31  0", "\\31  0"),
    ("\\31\r\n 0", "\\31\r\n 0"),
    ("foo\\  bar", "foo\\  bar"),
    ("/*empty*/", "/**/")]
  for (raw, want) in cases do
    let sh ← match CssParser.parseGlobal (".x { --tokens: " ++ raw ++ "; }") "trivia.css" with
      | .ok s => pure s
      | .error e => throw <| IO.userError e.toString
    let flat := CssParser.flattenAll #[sh]
    assertEq flat.rules[0]!.decls[0]!.value want s!"value token trivia {reprStr raw}"
    assertEq flat.rules[0]!.decls[0]!.important false "escaped bang is not priority"
    let blob ← match LpCss.encode flat.rules with
      | .ok b => pure b
      | .error e => throw <| IO.userError e.toString
    let decoded ← match LpCss.decode blob with
      | .ok s => pure s
      | .error e => throw <| IO.userError e.toString
    assertEq decoded.rules[0]!.decls[0]!.value want "LPCS preserves comment/escape trivia"
  for (raw, want) in #[("red !/**/IMPORTANT/**/", "red"),
      ("red/*value*/!important/*tail*/", "red/**/"),
      ("foo\\ !important", "foo\\ ")] do
    let sh ← match CssParser.parseGlobal (".x { --tokens: " ++ raw ++ "; }") "priority.css" with
      | .ok s => pure s
      | .error e => throw <| IO.userError e.toString
    let decl := (CssParser.flattenAll #[sh]).rules[0]!.decls[0]!
    assertEq (decl.value, decl.important) (want, true) "important surrounding trivia"
  match CssParser.parseGlobal ".x { color:red !im/**/portant; }" "priority.css" with
  | .error _ => pure ()
  | .ok _ => throw <| IO.userError "comment cannot synthesize important identifier"
  let metadata ← match CssParser.parseGlobal
      "@property --distance { syntax: \"<length>\"/*a*/; inherits: false/*b*/; initial-value: calc(10px/*c*/ + /*d*/2px); } @keyframes pulse { to { width: 10/*e*/px; } }"
      "metadata.css" with
    | .ok sh => pure (CssParser.flattenAll #[sh])
    | .error e => throw <| IO.userError e.toString
  assertEq metadata.registrations.size 1 "property scalar descriptor trivia remains accepted"
  assertEq metadata.registrations[0]!.initialValue (some "calc(10px/**/ + /**/2px)") "registered initial-value token trivia"
  assertEq metadata.keyframes[0]!.stops[0]!.decls[0]!.value "10/**/px" "keyframe value token trivia"
  let bytes ← match LpCss.encode metadata.rules metadata.keyframes metadata.registrations with
    | .ok b => pure b
    | .error e => throw <| IO.userError e.toString
  let decoded ← match LpCss.decode bytes with
    | .ok d => pure d
    | .error e => throw <| IO.userError e.toString
  assertEq decoded.registrations metadata.registrations "registered initial-value LPCS trivia roundtrip"
  assertEq (decoded.keyframes.map fun k => (k.name, k.stops)) (metadata.keyframes.map fun k => (k.name, k.stops)) "keyframe LPCS trivia roundtrip (origin remains sidecar-only)"

private def testParseErrorsHavePositions : IO Unit := do
  match CssParser.parseCss ".a { color: red; }\n.b { broken; }" "bad.css" with
  | .ok _ => throw <| IO.userError "expected CssError"
  | .error (.cssError _ l c _) => assertEq (l, c) (2, 6) "css error line/col"
  | .error e => throw <| IO.userError s!"unexpected error variant: {e}"

private def testTailwindNestingAndRegistrations : IO Unit := do
  let css := r##"@property --tw-x { syntax: "*"; inherits: false; initial-value: 0; } .a, .b:hover { color: red; & > .child { width: calc(var(--spacing) * 4); } color: blue; @media (hover: hover) { &:hover { color: green; } } } .escaped\:content-\[\"x\"\] { color: red; } .zero:where(.one, .two) { opacity: 0.5; }"##
  let sh ← match CssParser.parseGlobal css "tailwind.css" with
    | .ok sh => pure sh
    | .error e => throw <| IO.userError e.toString
  let flat := CssParser.flattenAll #[sh]
  assertEq flat.registrations.size 1 "registered custom property"
  assertEq flat.registrations[0]!.inherits false "noninheriting registration"
  assertEq flat.registrations[0]!.initialValue (some "0") "registration initial value"
  assertEq flat.rules.size 8 "nested and logical selectors retained without expansion"
  assertEq flat.rules[0]!.decls[0]!.value "red" "declarations before nesting"
  assertEq flat.rules[3]!.decls[0]!.value "blue" "declarations after nesting"
  assertEq flat.rules[2]!.specificity (CssParser.packSpecificity 0 3 0) "max parent specificity"
  assertCond (flat.rules.any (·.media.hover)) "nested hover capability"
  let zeroRules := flat.rules.filter (fun r => r.chain[0]!.classes.contains "zero")
  assertEq zeroRules.size 1 "where remains one guarded selector"
  assertEq zeroRules[0]!.chain[0]!.predicates[0]!.branches.size 2 "where alternatives retained"
  assertCond (zeroRules.all (·.specificity == 256)) "where zero specificity"
  assertCond ((CssParser.globalClasses #[sh]).any (fun (name, _) => name == "one")) "functional class inventory"
  assertCond ((CssParser.globalClasses #[sh]).any (fun (name, _) => name == "escaped:content-[\"x\"]")) "escaped quote inventory"
  let blob ← match LpCss.encode flat.rules flat.keyframes flat.registrations with
    | .ok b => pure b
    | .error e => throw <| IO.userError e.toString
  let decoded ← match LpCss.verify blob flat.rules flat.keyframes flat.registrations with
    | .ok d => pure d
    | .error e => throw <| IO.userError e.toString
  assertEq decoded.flags 161 "registration and selector predicate flags"
  assertEq decoded.registrations flat.registrations "registration round trip"
  for malformed in #[blob.extract 0 (blob.size - 1), blob.set! 6 2, blob.set! 20 255] do
    assertCond (match LpCss.decode malformed with | .error _ => true | .ok _ => false) "registration corruption rejected"

private def testMediaEnvironmentVector : IO Unit := do
  let css := "@property --tone { syntax: '*'; inherits: false; initial-value: red; } " ++
    "@media screen and (prefers-reduced-motion: reduce) { .a { animation: none; } } " ++
    "@media print { .a { display: none; } } " ++
    "@media (pointer: coarse) and (any-pointer: fine) and (hover: none) { .a { padding: 2px; } } " ++
    "@media not (prefers-reduced-motion: reduce) { .a { opacity: 1; } } " ++
    "@media (prefers-reduced-motion: reduce) { @media (prefers-reduced-motion: no-preference) { .a { color: red; } } }"
  let sh ← match CssParser.parseGlobal css "media.css" with
    | .ok s => pure s
    | .error e => throw <| IO.userError e.toString
  let flat := CssParser.flattenAll #[sh]
  assertEq flat.skipped.size 0 "all media environment rules retained"
  assertEq flat.rules.size 5 "including contradictory media conjunction"
  let masks := flat.rules.map (·.media.requirements)
  assertEq masks #[5, 2, 8352, 8, 12] "screen/motion/print/hybrid/negation/conjunction masks"
  let blob ← match LpCss.encode flat.rules flat.keyframes flat.registrations with
    | .ok b => pure b
    | .error e => throw <| IO.userError e.toString
  let decoded ← match LpCss.verify blob flat.rules flat.keyframes flat.registrations with
    | .ok d => pure d
    | .error e => throw <| IO.userError e.toString
  assertEq decoded.flags 131 "both optional tables present"
  assertEq (decoded.rules.map (·.media.requirements)) masks "media vector follows registrations"
  let noRegs ← match LpCss.encode flat.rules with
    | .ok b => pure b
    | .error e => throw <| IO.userError e.toString
  let plain ← match LpCss.decode noRegs with
    | .ok d => pure d
    | .error e => throw <| IO.userError e.toString
  assertEq plain.flags 2 "media vector without registrations"
  for malformed in #[blob.extract 0 (blob.size - 1), blob.set! (blob.size - 1) 128, blob.set! 6 1, blob.set! 6 16] do
    assertCond (match LpCss.decode malformed with | .error _ => true | .ok _ => false) "media vector corruption rejected"
  let unknownRule := { flat.rules[0]! with media := { requirements := 0x80000000 } }
  assertCond (match LpCss.encode #[unknownRule] with | .error _ => true | .ok _ => false) "encoder rejects unknown requirement bits"
  assertEq (CssParser.parseMediaAlts "not (hover: hover)") #[some { requirements := MediaRequirements.noHover }] "negated hover"
  assertEq (CssParser.parseMediaAlts "not (pointer: fine)") #[none] "three-state negation must not be weakened"

private def testOptimizedMediaQueryNegation : IO Unit := do
  let noHover : MediaCond := { requirements := MediaRequirements.noHover }
  for query in #["not (hover: hover)", "not all and (hover: hover)",
      "NOT\nALL\tAND (HOVER: HOVER)", "not/**/all and/**/(hover: hover)"] do
    assertEq (CssParser.parseMedia query) (some noHover) s!"exact unary media complement: {query}"
  assertEq (CssParser.parseMedia "not all and (hover: none)") (some {hover:=true}) "inverse no-hover"
  assertEq (CssParser.parseMedia "not all and (prefers-reduced-motion: reduce)")
    (some {requirements:=MediaRequirements.normalMotion}) "motion binary complement"
  assertEq (CssParser.parseMedia "not all and (any-hover: hover)")
    (some {requirements:=MediaRequirements.noAnyHover}) "any-hover binary complement"
  assertEq (CssParser.parseMedia "(hover: hover)and (min-width:640px)") (some {hover:=true,min:=some 640.0}) "closing parenthesis provides keyword token boundary"
  let outer : MediaCond := {min:=some 640.0,max:=some 1200.0,requirements:=MediaRequirements.screen}
  let joined := {outer with requirements:=MediaRequirements.screen ||| MediaRequirements.noHover}
  assertEq (CssParser.parseMedia "not all and (hover: hover)" outer) (some joined) "query negation combines with outer width and screen context"
  -- Independent environment truth witnesses: the complement's requirement is
  -- true exactly when the primary input cannot hover; outer guards remain AND.
  let environmentMatches := fun (c : MediaCond) (hover print : Bool) (width : Float) =>
    (!c.hover || hover) &&
    ((c.requirements &&& MediaRequirements.noHover) == 0 || !hover) &&
    ((c.requirements &&& MediaRequirements.screen) == 0 || !print) &&
    (c.min.isNone || width >= c.min.getD 0) && (c.max.isNone || width <= c.max.getD 0)
  for hover in #[false,true] do
    assertEq (environmentMatches noHover hover false 800) (!hover) "hover environment complement"
    assertEq (environmentMatches joined hover false 800) (!hover) "nested width environment complement"
    assertEq (environmentMatches joined hover false 500) false "outer minimum width retained"
    assertEq (environmentMatches joined hover false 1300) false "outer maximum width retained"
    assertEq (environmentMatches joined hover true 800) false "outer screen guard retained"
  for query in #["not all and (hover: hover) and (width >= 640px)",
      "not screen and (hover: hover)", "not ((hover: hover) and (prefers-reduced-motion: reduce))",
      "not all and (pointer: fine)", "not all and (any-pointer: fine)",
      "not all and (hover: maybe)", "not all and (unknown-feature: yes)",
      "not all and (hover: hover) or (hover: none)", "not all and screen", "not(hover: hover)", "not all and(hover: hover)", "screen and(hover: hover)"] do
    assertCond (CssParser.parseMedia query).isNone s!"unrepresentable/unknown/invalid negation stays gated: {query}"
  let css := "@media screen and (min-width:640px) and (max-width:1200px) { " ++
    "@media not all and (hover:hover) { .touch {color:red;} } " ++
    "@media (hover:hover) { @media not all and (hover:hover) { .never {color:blue;} } } } " ++
    "@media not all and (pointer:fine) { .unknown {color:green;} }"
  let sheet ← match CssParser.parseGlobal css "optimized-media.css" with
    | .ok sh => pure sh | .error e => throw <| IO.userError e.toString
  let flat := CssParser.flattenAll #[sheet]
  assertEq flat.rules.size 2 "valid and known-false media rules retained"
  assertEq flat.rules[0]!.media joined "flatten preserves complete outer context"
  assertCond (flat.rules[1]!.media.hover && (flat.rules[1]!.media.requirements &&& MediaRequirements.noHover) != 0) "contradictory known query remains false, not unknown"
  assertCond (flat.skipped.any (fun d => containsSub d.what "pointer")) "three-state negation remains an explicit source diagnostic"

private def testStructuralSelectors : IO Unit := do
  let css := "@property --x {syntax:'*';inherits:false;initial-value:0;} " ++
    ".a:first-child {color:red;} .a:last-child {color:blue;} .a:nth-child(odd) {color:green;} " ++
    ":where(.space > :not(:last-child)) {margin-right:1rem;} " ++
    ".a + .b ~ .c {opacity:.5;} " ++
    "@media print { .a:nth-last-of-type(-n + 3):not(:only-child) {color:black;} }"
  let sh ← match CssParser.parseGlobal css "structural.css" with
    | .ok s => pure s
    | .error e => throw <| IO.userError e.toString
  let flat := CssParser.flattenAll #[sh]
  assertEq flat.skipped.size 0 "structural and sibling rules retained"
  assertEq flat.rules.size 6 "structural rule count"
  assertEq flat.rules[0]!.chain[0]!.tests #[{kind:=1,a:=0,b:=1}] "first-child"
  assertEq flat.rules[1]!.chain[0]!.tests #[{kind:=2,a:=0,b:=1}] "last-child"
  assertEq flat.rules[2]!.chain[0]!.tests #[{kind:=1,a:=2,b:=1}] "odd-child"
  assertEq flat.rules[3]!.specificity 0 "where structural specificity is zero"
  let logicalWhere := flat.rules[3]!.chain[0]!.predicates[0]!
  assertEq logicalWhere.kind 2 "where predicate retained"
  let logicalNot := logicalWhere.branches[0]!.chain[0]!.predicates[0]!
  assertEq logicalNot.kind 3 "not predicate retained independently"
  assertEq logicalNot.branches[0]!.chain[0]!.tests #[{kind:=2,a:=0,b:=1}] "last-child argument"
  assertEq (flat.rules[4]!.chain.map (·.combinator)) #[0,4,3] "general and adjacent sibling order"
  assertEq flat.rules[5]!.chain[0]!.tests #[{kind:=5,a:= -1,b:=3}] "signed coefficients"
  assertEq flat.rules[5]!.chain[0]!.predicates[0]!.branches[0]!.chain[0]!.tests #[{kind:=3}] "not only-child argument"
  let blob ← match LpCss.encode flat.rules flat.keyframes flat.registrations with
    | .ok b => pure b
    | .error e => throw <| IO.userError e.toString
  let decoded ← match LpCss.verify blob flat.rules flat.keyframes flat.registrations with
    | .ok d => pure d
    | .error e => throw <| IO.userError e.toString
  assertEq decoded.flags 167 "structural, logical, media and registration flags"
  for sel in #[".x:nth-child(2 n)", ".x:nth-child(n 2)", ".x:nth-child(2n+-1)", ".x:nth-child(1.5n)",
      ".x:nth-child(2147483648n)", ".x:nth-child(2n of .a)"] do
    assertCond ((CssParser.nativeChain sel).isNone) s!"unsupported selector not weakened: {sel}"
  for sel in #[".x:nth-child(-2147483648n+2147483647)", ".x:nth-child(+n - 2)", ".x:nth-child(-n+3)",
      ".x:nth-child(even)", ".x:not(:first-child,:last-child)", ".x:not(:not(:last-child))", ".x:not(:first-child:last-child)", ".x:not(:not(:first-child,:last-child))"] do
    assertCond ((CssParser.nativeChain sel).isSome) s!"supported structural syntax: {sel}"
  let bad := { flat.rules[0]!.chain[0]! with tests := #[{kind:=3,a:=1}] }
  let badRule := {flat.rules[0]! with chain := #[bad]}
  assertCond (match LpCss.encode #[badRule] with | .error _ => true | .ok _ => false) "encoder rejects noncanonical only-child coefficients"
  for malformed in #[blob.extract 0 (blob.size-1), blob.set! 6 16, blob.set! 6 3] do
    assertCond (match LpCss.decode malformed with | .error _ => true | .ok _ => false) "structural extension corruption rejected"
  let tinyCompound : ChainCompound := { combinator:=0,tag:=0xFF,pseudo:=0,classes:=#[],attrs:=#[],tests:=#[{kind:=3}] }
  let tinyRule := { flat.rules[0]! with sourceOrder:=0,media:={},chain:=#[tinyCompound],decls:=#[] }
  let tiny ← match LpCss.encode #[tinyRule] with
    | .ok b => pure b
    | .error e => throw <| IO.userError e.toString
  assertEq tiny.size 62 "byte-exact empty-table structural fixture size"
  for malformed in #[tiny.set! 50 7, tiny.set! 51 2, tiny.set! 52 1, tiny.set! 49 255, tiny.set! 44 3] do
    assertCond (match LpCss.decode malformed with | .error _ => true | .ok _ => false) "structural field validation"
  let boundaryCompound := { tinyCompound with tests:=#[{kind:=1,a:= -2147483648,b:=2147483647}] }
  let boundaryRule := {tinyRule with chain:=#[boundaryCompound]}
  let boundary ← match LpCss.encode #[boundaryRule] with
    | .ok b => pure b
    | .error e => throw <| IO.userError e.toString
  assertCond (match LpCss.verify boundary #[boundaryRule] with | .ok _ => true | .error _ => false) "signed i32 boundaries round trip"

private def testPlaceholderSelectors : IO Unit := do
  let css := "@property --hint {syntax:'*';inherits:false;initial-value:red;} " ++
    "input::placeholder {color:var(--hint);opacity:.75;} " ++
    ".parent > .hint:focus::placeholder {color:oklch(.7 .15 180);} " ++
    "@media print {.hint:first-child::placeholder {font-weight:600;}}"
  let sh ← match CssParser.parseGlobal css "placeholder.css" with
    | .ok s => pure s
    | .error e => throw <| IO.userError e.toString
  let flat := CssParser.flattenAll #[sh]
  assertEq flat.skipped.size 0 "placeholder rules retained"
  assertEq flat.rules.size 3 "placeholder fixture count"
  assertEq flat.rules[0]!.chain[0]!.pseudo (0x40 : UInt8) "placeholder pseudo bit"
  assertEq flat.rules[1]!.chain[0]!.pseudo (0x42 : UInt8) "placeholder focus state composition"
  assertEq flat.rules[1]!.specificity (CssParser.packSpecificity 0 3 1) "placeholder specificity"
  let blob ← match LpCss.encode flat.rules flat.keyframes flat.registrations with
    | .ok b => pure b
    | .error e => throw <| IO.userError e.toString
  let decoded ← match LpCss.verify blob flat.rules flat.keyframes flat.registrations with
    | .ok d => pure d
    | .error e => throw <| IO.userError e.toString
  assertEq decoded.flags 143 "all independent extensions compose"
  let compound : ChainCompound := {combinator:=0,tag:=0xFF,pseudo:=0x40,classes:=#[],attrs:=#[]}
  let rule := {flat.rules[0]! with sourceOrder:=0,chain:=#[compound],media:={},decls:=#[]}
  let tiny ← match LpCss.encode #[rule] with
    | .ok b => pure b
    | .error e => throw <| IO.userError e.toString
  assertEq tiny.size 51 "placeholder flag does not add compound bytes"
  for malformed in #[tiny.set! 6 0, tiny.set! 46 0x50, tiny.set! 46 0x60, tiny.set! 46 0x80, tiny.set! 6 16] do
    assertCond (match LpCss.decode malformed with | .error _ => true | .ok _ => false) "placeholder pseudo capability and one-hot validation"
  for invalid in #[{rule with chain:=#[{compound with pseudo:=0x70, extPseudo:=0}]},
                   {rule with chain:=#[{compound with pseudo:=0x70, extPseudo:=9}]}] do
    assertCond (match LpCss.encode #[invalid] with | .error _ => true | .ok _ => false) "encoder rejects invalid extended pseudo-element code"
  for sel in #[".a::placeholder .b", ".a::before::placeholder"] do
    assertCond ((CssParser.nativeChain sel).isNone) "placeholder cannot be ancestor or second pseudo element"

private def testSupportsGrammarAndConditionalMetadata : IO Unit := do
  let cases : Array (String × Array NativeSupportsOp) := #[
    ("(display: flex)", #[.declaration "display" "flex"]),
    ("not (color: red)", #[.declaration "color" "red", .negate]),
    ("(color:red) AND (width:85px)", #[.declaration "color" "red", .declaration "width" "85px", .conjunction]),
    ("(color:red) or ((display:flex) and (width:calc(1px + 2px)))", #[.declaration "color" "red", .declaration "display" "flex", .declaration "width" "calc(1px + 2px)", .conjunction, .disjunction]),
    (r##"(content: "a);:and")"##, #[.declaration "content" "\"a);:and\""]),
    ("(--empty:)", #[.declaration "--empty" ""]),
    ("(DISPLAY:flex !IMPORTANT)", #[.declaration "display" "flex"]),
    ("selector(.a)", #[.opaque "selector(.a)"]),
    ("not future-feature(foo)", #[.generalEnclosed "future-feature(foo)", .negate]),
    ("(future syntax)", #[.generalEnclosed "(future syntax)"])
  ]
  for (query, expected) in cases do
    match CssParser.parseSupports query with
    | .ok ops => assertEq ops expected s!"supports program: {query}"
    | .error why => throw <| IO.userError s!"unexpected supports grammar rejection {query}: {why}"
  for query in #["(color:red) and (width:1px) or (display:flex)", "not (color:red) and (width:1px)",
      "(color:red) and", "(color:red))", "(color:red;)", "(color:red !bogus)", "selector(.a]", "not future(\"a\nb\")", "", "color:red"] do
    assertCond (match CssParser.parseSupports query with | .error _ => true | _ => false) s!"invalid supports grammar: {query}"
  let css := r##"@layer established;
@supports (color:red) {
 :root { --conditional: red; }
 .a { color:blue; @supports (width:85px) { width:85px; } }
 @layer future { .must-not-hoist { color:red; } }
 @layer established { .existing { color:green; } }
 @property --conditional { syntax:"*"; inherits:false; initial-value:red; }
 @keyframes conditional { from { opacity:0; } to { opacity:1; } }
 @font-face { font-family:x; src:url(x); }
}
@supports selector(.a) { .opaque { color:red; } }
@supports (color:red) and (width:1px) or (display:flex) { .invalid { color:red; } }
"##
  let sh ← match CssParser.parseGlobal css "supports.css" with
    | .ok v => pure v | .error e => throw <| IO.userError e.toString
  let flat := CssParser.flattenAll #[sh]
  assertEq flat.registrations.size 0 "conditional registration not hoisted"
  assertEq flat.keyframes.size 0 "conditional keyframes not hoisted"
  assertEq flat.theme.size 0 "guarded root tokens not hoisted"
  assertEq flat.layers #["established"] "conditional new layer not established"
  assertCond (flat.rules.all (fun r => !r.supports.isEmpty)) "all retained styles preserve guards"
  assertCond (!flat.rules.any (fun r => r.chain.any (fun c => c.classes.contains "must-not-hoist" || c.classes.contains "invalid"))) "new-layer and invalid condition blocks omitted"
  assertCond (flat.rules.any (fun r => r.supports == #[.declaration "color" "red", .declaration "width" "85px", .conjunction])) "nested guards AND"
  assertCond (flat.rules.any (fun r => r.chain.any (fun c => c.classes.contains "existing"))) "established layer guarded style retained"
  assertCond (flat.skipped.any (fun d => containsSub d.reason "unknown")) "opaque query explicit gate"
  assertCond (flat.skipped.any (fun d => containsSub d.reason "conditional")) "conditional metadata explicit gate"

/-- Independent minimal LPCS subject: no encoder-produced bytes form this fixture. -/
private def supportsWireFixture (count : UInt16) (program : ByteArray)
    (strings : Array String := #["color", "red"]) : ByteArray := Id.run do
  let mut b := ByteArray.empty
  b := pushU32LE b 0x5343504C
  b := pushU16LE b 1
  b := pushU16LE b 16
  b := pushU32LE b (UInt32.ofNat strings.size)
  b := pushU32LE b 1
  b := pushU32LE b 0
  b := pushU32LE b 0
  for str in strings do
    b := (pushU16LE b (UInt16.ofNat str.toUTF8.size)) ++ str.toUTF8
  b := pushU16LE b 0xFFFF
  b := pushU32LE b 0
  b := pushU32LE b 0
  b := pushU8 b 0
  b := pushU32LE b 0
  b := pushU32LE b 0
  b := b ++ ByteArray.mk #[1, 0, 255, 0, 0, 0] -- chain count, comb/tag/pseudo/classes/attrs
  b := pushU16LE b 0
  return (pushU16LE b count) ++ program

private def testContainerQueries : IO Unit := do
  let css := r##".x { container: card / inline-size; }
@container card (min-width: 300px) { .a { color: red; } }
@container (400px < width <= 50em) { .b { color: red; } }
@container not (width < 10px) { .c { color: red; } }
@container (aspect-ratio > 16/9) and (orientation: landscape) { .d { color: red; } }
@container a (width > 1px) { @container b (block-size > 2rem) { .e { color: red; } } }
.n { @container (width >= 40rem) { &:hover { color: blue; } } }
@container (width > 1px) or (height > 2px) { .x1 { color: red; } }
@container a (width > 1px), b (width > 2px) { .x6 { color: red; } }
@container not (200px <= width <= 400px) { .x7 { color: red; } }
@container card (((width > 100px) and (width < 400px)) or (width >= 30ch)) { .x8 { color: red; } }
@container (min-width: 20rch) { .x9 { color: red; } }
@container style(--x: 1) { .s1 { color: red; } }
@container card style(--flag) { .s2 { color: red; } }
@container not style(--theme: dark) { .s3 { color: red; } }
@container (min-width: 200px) and style((--a: 1) or (not (--b: "x and y"))) { .s4 { color: red; } }
@container style(--empty: ) { .s5 { color: red; } }
@container scroll-state(stuck: top) { .ss1 { color: red; } }
@container hdr scroll-state(scrollable: block-end) { .ss2 { color: red; } }
@container not scroll-state(snapped: none) { .ss3 { color: red; } }
@container (width >= 200px) and scroll-state((stuck: top) or (scrollable: bottom)) { .ss4 { color: red; } }
@container scroll-state(stuck) { .ss5 { color: red; } }
@container scroll-state(stuck: x) { .u0 { color: red; } }
@container scroll-state(snapped: top) { .u0b { color: red; } }
@container style(color: red) { .u1 { color: red; } }
@container (width > 1vw) { .x3 { color: red; } }
@container none (width > 1px) { .x4 { color: red; } }
@container card { .x5 { color: red; } }
@container (width > 1px) and (width < 2px) or (width > 3px) { .x10 { color: red; } }
@container (width > 1px) { @keyframes k { from { opacity: 0; } } }
"##
  let sh ← match CssParser.parseGlobal css "container.css" with
    | .ok v => pure v | .error e => throw <| IO.userError e.toString
  let flat := CssParser.flattenAll #[sh]
  assertEq flat.rules.size 22 "twenty-two native rules (1 unconditional, 6 flag-512, 5 flag-2048, 5 flag-16384, 5 scroll-state)"
  assertEq (flat.skipped.filter (fun k => (k.reason.splitOn "container query not modeled natively").length > 1)).size 7 "seven unsupported container preludes diagnosed"
  assertEq (flat.skipped.filter (fun k => k.reason == "conditional keyframes not modeled (kept for web)")).size 1 "container-conditioned keyframes diagnosed"
  let q := fun (i : Nat) => flat.rules[i]!.containers
  let eq := fun (i : Nat) => flat.rules[i]!.extContainers
  assertEq (q 0) #[] "unconditional rule"
  assertEq (q 1) #[{ name := some "card", atoms := #[{ axis := 0, op := 0, unit := 0, value := 300 }] }] "named min-width"
  assertEq (q 2) #[{ name := none, atoms := #[{ axis := 0, op := 1, value := 400 }, { axis := 0, op := 2, unit := 2, value := 50 }] }] "double range keeps em"
  assertEq (q 3) #[{ name := none, atoms := #[{ axis := 0, op := 0, value := 10 }] }] "negated single atom stays flag-512"
  assertEq ((q 4)[0]!.atoms.map (·.axis)) #[2, 3] "aspect and orientation"
  assertEq ((q 5).map (·.name)) #[some "a", some "b"] "nested containers conjoin per query"
  assertEq ((q 5)[1]!.atoms) #[{ axis := 1, op := 1, unit := 1, value := 2 }] "block-size keeps rem"
  assertEq ((q 6)[0]!.atoms) #[{ axis := 0, op := 0, unit := 1, value := 40 }] "nested-in-rule container lowered"
  assertEq (eq 7).size 1 "OR query lowered to extContainers"
  assertEq (eq 8)[0]!.branches.size 2 "comma query list has two named branches"
  assertEq ((eq 8)[0]!.branches.map (·.name)) #[some "a", some "b"] "comma branches keep per-branch names"
  assertEq (eq 9)[0]!.branches[0]!.ops.size 4 "compound negated range has 2 atoms + AND + NOT"
  assertEq (eq 10)[0]!.branches[0]!.name (some "card") "nested boolean query keeps container name"
  assertEq (eq 11)[0]!.branches[0]!.ops #[.atom { axis := 0, op := 0, unit := 4, value := 20 }] "rch unit encoded as unit 4"
  assertEq (eq 12)[0]!.branches[0]!.ops #[.styleAtom "--x" (some "1")] "style(--x: 1) lowered to styleAtom"
  assertEq (eq 13)[0]!.branches[0]!.name (some "card") "named style() preserves container name"
  assertEq (eq 13)[0]!.branches[0]!.ops #[.styleAtom "--flag" none] "boolean style(--flag) encodes none value"
  assertEq (eq 14)[0]!.branches[0]!.ops #[.styleAtom "--theme" (some "dark"), .negate] "not style() encodes negate"
  assertEq (eq 15)[0]!.branches[0]!.ops.size 6 "mixed size + compound inner style() encodes 6 ops"
  assertEq (eq 16)[0]!.branches[0]!.ops #[.styleAtom "--empty" (some "")] "empty style(--empty: ) encodes empty string"
  assertEq (eq 17)[0]!.branches[0]!.ops #[.scrollStateAtom 1 2] "scroll-state(stuck: top) lowered to scrollStateAtom 1 2"
  assertEq (eq 18)[0]!.branches[0]!.name (some "hdr") "named scroll-state() preserves container name"
  assertEq (eq 18)[0]!.branches[0]!.ops #[.scrollStateAtom 3 8] "scroll-state(scrollable: block-end) encodes 3 8"
  assertEq (eq 19)[0]!.branches[0]!.ops #[.scrollStateAtom 2 1, .negate] "not scroll-state(snapped: none) encodes negate"
  assertEq (eq 20)[0]!.branches[0]!.ops.size 5 "mixed size + compound scroll-state() encodes 5 ops"
  assertEq (eq 21)[0]!.branches[0]!.ops #[.scrollStateAtom 1 0] "boolean scroll-state(stuck) encodes value 0"
  -- Simple-only subset sets ONLY flag 512 (not flag 2048, 16384, or 32768) for byte-stability.
  let simpleBlob ← match LpCss.encode (flat.rules.extract 0 7) #[] #[] with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  assertEq ((simpleBlob.get! 7) &&& 2) (2 : UInt8) "simple subset sets flag 512"
  assertEq ((simpleBlob.get! 7) &&& 200) (0 : UInt8) "simple subset does not set flags 2048, 16384, or 32768"
  -- Size-only extended subset sets flag 2048 but NOT flag 16384 or 32768.
  let sizeExtBlob ← match LpCss.encode (flat.rules.extract 0 12) #[] #[] with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  assertEq ((sizeExtBlob.get! 7) &&& 8) (8 : UInt8) "size-only ext subset sets flag 2048"
  assertEq ((sizeExtBlob.get! 7) &&& 192) (0 : UInt8) "size-only ext subset does not set flag 16384 or 32768"
  -- Style-only subset sets flag 16384 but NOT flag 32768.
  let styleOnlyBlob ← match LpCss.encode (flat.rules.extract 0 17) #[] #[] with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  assertEq ((styleOnlyBlob.get! 7) &&& 64) (64 : UInt8) "style subset sets flag 16384"
  assertEq ((styleOnlyBlob.get! 7) &&& 128) (0 : UInt8) "style subset does not set flag 32768"
  let blob ← match LpCss.encode flat.rules flat.keyframes flat.registrations with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  assertEq ((blob.get! 7) &&& 2) (2 : UInt8) "header advertises container extension (flag 512)"
  assertEq ((blob.get! 7) &&& 8) (8 : UInt8) "header advertises extended container extension (flag 2048)"
  assertEq ((blob.get! 7) &&& 64) (64 : UInt8) "header advertises style container extension (flag 16384)"
  assertEq ((blob.get! 7) &&& 128) (128 : UInt8) "header advertises extensible trailer (flag 32768) for scroll-state()"
  match LpCss.verify blob flat.rules flat.keyframes flat.registrations with
  | .ok _ => pure ()
  | .error e => throw <| IO.userError s!"container round trip: {e}"
  -- Legacy stylesheets stay byte-identical: no container flag without container rules.
  let legacy ← match LpCss.encode #[flat.rules[0]!] #[] #[] with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  assertEq ((legacy.get! 7) &&& 202) (0 : UInt8) "no container flags without container rules"
  for cut in [1:32] do
    assertCond (match LpCss.decode (blob.extract 0 (blob.size - cut)) with | .error _ => true | _ => false) "truncated container body rejected"
  assertCond (match LpCss.decode (blob.set! 7 ((blob.get! 7) ||| 16)) with | .error _ => true | _ => false) "unknown header flag 4096 rejected"
  assertCond (match LpCss.decode (blob.set! 7 ((blob.get! 7) &&& 0xFD)) with | .error _ => true | _ => false) "container body without flag 512 rejected"
  assertCond (match LpCss.decode (blob.set! 7 ((blob.get! 7) &&& 0xF7)) with | .error _ => true | _ => false) "extended container body without flag 2048 rejected"
  assertCond (match LpCss.decode (blob.set! 7 ((blob.get! 7) &&& 0xBF)) with | .error _ => true | _ => false) "style container opcode without flag 16384 rejected"
  assertCond (match LpCss.decode (blob.set! 7 ((blob.get! 7) &&& 0x7F)) with | .error _ => true | _ => false) "scroll-state container opcode without flag 32768 rejected"
  -- Clearing extFlagScrollState bit in trailer while opcode 6 is present must fail closed.
  let badTrailer := blob.set! (blob.size - 4) 0
  assertCond (match LpCss.decode badTrailer with | .error _ => true | _ => false) "scroll-state opcode with zero extFlags rejected"

private def testSupportsBinary : IO Unit := do
  let decl := ByteArray.mk #[1, 0, 0, 0, 0, 1, 0, 0, 0]
  let good := supportsWireFixture 1 decl
  match LpCss.decode good with
  | .ok d => assertEq d.rules[0]!.supports #[.declaration "color" "red"] "independent supports bytes"
  | .error e => throw <| IO.userError e.toString
  assertCond (match LpCss.decode (supportsWireFixture 0 ByteArray.empty) with | .ok _ => true | _ => false) "empty per-rule supports program is true"
  let emptyValue := supportsWireFixture 1 (ByteArray.mk #[1, 0, 0, 0, 0, 2, 0, 0, 0]) #["color", "red", ""]
  assertCond (match LpCss.decode emptyValue with | .ok _ => true | _ => false) "empty declaration value is valid wire data"
  let mut atLimit := decl
  for _ in [0:255] do atLimit := atLimit.push 2
  assertCond (match LpCss.decode (supportsWireFixture 256 atLimit) with | .ok _ => true | _ => false) "256 instruction boundary accepted"
  let mut maxStack := ByteArray.empty
  for _ in [0:64] do maxStack := maxStack ++ decl
  for _ in [0:63] do maxStack := maxStack.push 3
  assertCond (match LpCss.decode (supportsWireFixture 127 maxStack) with | .ok _ => true | _ => false) "64 result stack boundary accepted"
  let mut tooDeep := ByteArray.empty
  for _ in [0:65] do tooDeep := tooDeep ++ decl
  for _ in [0:64] do tooDeep := tooDeep.push 3
  for bad in #[supportsWireFixture 1 (ByteArray.mk #[2]), supportsWireFixture 1 (ByteArray.mk #[3]),
      supportsWireFixture 1 (ByteArray.mk #[7]), supportsWireFixture 257 ByteArray.empty,
      supportsWireFixture 2 (decl ++ decl), supportsWireFixture 129 tooDeep,
      supportsWireFixture 1 (ByteArray.mk #[1, 2, 0, 0, 0, 1, 0, 0, 0]),
      supportsWireFixture 1 (ByteArray.mk #[5, 2, 0, 0, 0]),
      supportsWireFixture 1 (ByteArray.mk #[1, 2, 0, 0, 0, 1, 0, 0, 0]) #["color", "red", ""],
      supportsWireFixture 1 (ByteArray.mk #[5, 2, 0, 0, 0]) #["color", "red", ""],
      supportsWireFixture 1 (ByteArray.mk #[6, 2, 0, 0, 0]) #["color", "red", ""], good.extract 0 (good.size - 1),
      good.set! 6 0, good.set! 6 32, good.push 0] do
    assertCond (match LpCss.decode bad with | .error _ => true | _ => false) "malformed supports byte program rejected"
  let css := r##"@property --x { syntax:"*"; inherits:false; initial-value:red; }
@supports (color:red) { @media print { .a:first-child::placeholder { color:red; } } }
@supports not future-feature(foo) { .b { color:blue; } }
@supports not selector(.a) { .c { color:green; } }
"##
  let sh ← match CssParser.parseGlobal css "all-flags.css" with
    | .ok v => pure v | .error e => throw <| IO.userError e.toString
  let flat := CssParser.flattenAll #[sh]
  let blob ← match LpCss.encode flat.rules flat.keyframes flat.registrations with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  assertEq (blob.get! 6) (159 : UInt8) "all extensions compose"
  match LpCss.verify blob flat.rules flat.keyframes flat.registrations with
  | .ok _ => pure () | .error e => throw <| IO.userError e.toString
  let invalid := { flat.rules[0]! with supports := #[.conjunction] }
  assertCond (match LpCss.encode #[invalid] with | .error _ => true | _ => false) "encoder independently rejects supports underflow"

private def testLogicalSelectorsAndAttributes : IO Unit := do
  let chain ← match CssParser.nativeChainResult ".outer > .card:is(.scope .card)" with
    | .ok c => pure c | .error e => throw <| IO.userError e
  assertEq chain.size 2 "outer path remains independent"
  assertEq ((CssParser.nativeChain ".a\x0c.b").get!).size 2 "CSS form-feed separates compounds"
  assertEq chain[1]!.classes #["outer"] "outer parent path"
  let pred := chain[0]!.predicates[0]!
  assertEq pred.kind 1 "IS kind"
  assertEq pred.branches[0]!.chain.size 2 "independent inner ancestor path"
  assertEq pred.branches[0]!.chain[1]!.classes #["scope"] "inner ancestor identity"
  let has ← match CssParser.nativeChainResult ".card:has(+ .peer > .deep)" with
    | .ok c => pure c | .error e => throw <| IO.userError e
  assertEq has[0]!.predicates[0]!.kind 4 "HAS kind"
  assertEq has[0]!.predicates[0]!.branches[0]!.leadingCombinator 3 "HAS anchor following sibling edge"
  assertEq (has[0]!.predicates[0]!.branches[0]!.chain.map (·.combinator)) #[0,2] "relative branch RTL path"
  for sel in #[":is()", ":where()"] do
    let c ← match CssParser.nativeChainResult sel with
      | .ok c => pure c | .error e => throw <| IO.userError e
    assertEq c[0]!.predicates[0]!.branches.size 0 "empty forgiving list matches nothing"
  for sel in #[":not(:is())", ":not(:where())"] do
    let c ← match CssParser.nativeChainResult sel with
      | .ok c => pure c | .error e => throw <| IO.userError e
    let inverse := c[0]!.predicates[0]!
    assertEq inverse.kind 3 "NOT of empty forgiving predicate is valid"
    assertEq inverse.branches[0]!.chain[0]!.predicates[0]!.branches.size 0 "false inner predicate retained, never unknown"
  for sel in #[":is(.a, > .broken)", ":where(.a, ??broken)", ":is(::before,.a)"] do
    let c ← match CssParser.nativeChainResult sel with
      | .ok c => pure c | .error e => throw <| IO.userError e
    assertEq c[0]!.predicates[0]!.branches.size 1 "certainly invalid forgiving arm discarded"
  let manyInvalid := ":is(.a," ++ ",".intercalate (List.replicate 65 "??") ++ ")"
  assertCond ((CssParser.nativeChain manyInvalid).isSome) "forgiving discarded arms do not exhaust retained branch budget"
  for sel in #[":is(.a,:indeterminate)", ":is(.a,svg|rect)", ":not(.a, > .bad)", ":not()", ":has()",
      ":has(> .a,)", ":has(:is(:has(.a)))", ":has(::before)", ":not(::after)", ":is(.a,:nth-child(2 of .b))"] do
    assertCond ((CssParser.nativeChain sel).isNone) s!"unsupported/invalid argument never weakened: {sel}"
  let attrs ← match CssParser.nativeChainResult r##"[DATA-LABEL="abc" i][data-data-x="double"][aria-expanded=true][data-É][data-é]"## with
    | .ok c => pure c | .error e => throw <| IO.userError e
  assertEq attrs[0]!.attrs[0]!.name "label" "ASCII attribute-name folding"
  assertEq attrs[0]!.attrs[0]!.flags 1 "ASCII i flag"
  assertEq attrs[0]!.attrs[1]!.name "data-x" "data prefix stripped exactly once"
  assertEq attrs[0]!.attrs[2]!.namespaceId 1 "standard metadata separate from data"
  assertEq attrs[0]!.attrs[3]!.name "É" "non-ASCII attribute name preserved"
  assertEq attrs[0]!.attrs[4]!.name "é" "distinct non-ASCII attribute name preserved"
  for (selector, opcode) in #[("[data-x]",0), ("[data-x=a]",1), ("[data-x~=a]",2), ("[data-x|=a]",3),
      ("[data-x^=a]",4), ("[data-x$=a]",5), ("[data-x*=a]",6)] do
    assertEq ((CssParser.nativeChain selector).get!)[0]!.attrs[0]!.op (UInt8.ofNat opcode) "attribute operator"
  assertEq ((CssParser.nativeChain "#anchor").get!)[0]!.attrs #[{name:="id",op:=1,val:=some "anchor",namespaceId:=1}] "ID standard equality lowering"
  assertEq (CssParser.specificity ".x:where(#a,.b)") (0,1,0) "WHERE zero specificity"
  assertEq (CssParser.specificity ".x:is(.b,#a)") (1,1,0) "IS maximum specificity"
  assertEq (CssParser.specificity ".x:not(.b,#a)") (1,1,0) "NOT maximum specificity"
  assertEq (CssParser.specificity ".x:has(> #a,.b)") (1,1,0) "relative HAS maximum specificity"
  assertEq (CssParser.specificity ":is(#bad::before,.a)") (0,1,0) "invalid forgiving arm contributes no specificity"
  let sheet ← match CssParser.parseGlobal "#anchor, [aria-expanded=true] { color:red; } .a:is(.b,.c) { color:blue; }" "logical.css" with
    | .ok sh => pure sh | .error e => throw <| IO.userError e.toString
  let flat := CssParser.flattenAll #[sheet]
  assertEq flat.rules.size 3 "one rule per original selector, no branch multiplication"
  assertCond (flat.skipped.any (fun d => containsSub d.reason "host query context")) "standard context gate explicit while retaining rule"
  let encoded ← match LpCss.encode flat.rules with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  assertCond (match LpCss.verify encoded flat.rules with | .ok _ => true | _ => false) "standard ID/attribute namespaces and predicates round trip"

private def selectorWireNode (kind leading : UInt8) (child : ByteArray) : ByteArray :=
  (ByteArray.mk #[0,255,0,0,0,1,kind,1,leading,1]) ++ child

/-- Hand-authored rule bytes; no production encoder constructs the fixture. -/
private def selectorWireFixture (compound : ByteArray) (strings : Array String := #[])
    (flags : UInt16 := 32) : ByteArray := Id.run do
  let mut b := pushU32LE ByteArray.empty 0x5343504C
  b := pushU16LE b 1
  b := pushU16LE b flags
  b := pushU32LE b (UInt32.ofNat strings.size)
  b := pushU32LE b 1
  b := pushU32LE b 0
  b := pushU32LE b 0
  for str in strings do b := (pushU16LE b (UInt16.ofNat str.toUTF8.size)) ++ str.toUTF8
  b := pushU16LE b 0xFFFF
  b := pushU32LE b 0
  b := pushU32LE b 0
  b := pushU8 b 0
  b := pushU32LE b 0
  b := pushU32LE b 0
  b := pushU8 b 1
  return (b ++ compound) ++ ByteArray.mk #[0,0]

private def testSelectorPredicateBinary : IO Unit := do
  let leaf := ByteArray.mk #[0,255,0,0,0,0]
  let good := selectorWireFixture (selectorWireNode 1 0 leaf)
  let decoded ← match LpCss.decode good with
    | .ok d => pure d | .error e => throw <| IO.userError e.toString
  assertEq decoded.rules[0]!.chain[0]!.predicates[0]!.kind 1 "independent IS wire"
  assertEq good.size 62 "independent recursive fixture byte count"
  assertCond (match LpCss.verify good decoded.rules with | .ok _ => true | _ => false) "independent recursive bytes round trip"
  for kind in #[(1:UInt8),2] do
    assertCond (match LpCss.decode (selectorWireFixture (ByteArray.mk #[0,255,0,0,0,1,kind,0])) with | .ok _ => true | _ => false) "empty IS/WHERE branches admitted"
  let inverseEmpty := selectorWireFixture (selectorWireNode 3 0 (ByteArray.mk #[0,255,0,0,0,1,1,0]))
  assertCond (match LpCss.decode inverseEmpty with | .ok _ => true | _ => false) "NOT of empty IS wire admitted without inventing unknown"
  let mut depth := leaf
  for _ in [0:16] do depth := selectorWireNode 1 0 depth
  assertCond (match LpCss.decode (selectorWireFixture depth) with | .ok _ => true | _ => false) "16 predicate depth boundary"
  let mut count32 := ByteArray.mk #[0,255,0,0,0,32]
  for _ in [0:32] do count32 := count32 ++ ByteArray.mk #[1,0]
  assertCond (match LpCss.decode (selectorWireFixture count32) with | .ok _ => true | _ => false) "32 predicates admitted"
  let budgetBody := fun last : Nat => Id.run do
    let mut bytes := ByteArray.mk #[0,255,0,0,0,1,1,64]
    for branch in [0:64] do
      let len := if branch == 63 then last else 64
      bytes := bytes.push 0 |>.push (UInt8.ofNat len)
      for node in [0:len] do
        bytes := bytes ++ ByteArray.mk #[if node == 0 then 0 else 1,255,0,0,0,0]
    return bytes
  assertCond (match LpCss.decode (selectorWireFixture (budgetBody 63)) with | .ok _ => true | _ => false) "4096 total compounds admitted"
  for bytes in #[selectorWireFixture (selectorWireNode 0 0 leaf), selectorWireFixture (selectorWireNode 5 0 leaf),
      selectorWireFixture (ByteArray.mk #[0,255,0,0,0,1,3,0]), selectorWireFixture (ByteArray.mk #[0,255,0,0,0,1,4,0]),
      selectorWireFixture (selectorWireNode 1 1 leaf), selectorWireFixture (selectorWireNode 4 0 leaf),
      selectorWireFixture (ByteArray.mk #[0,255,0,0,0,1,1,1,0,0]),
      selectorWireFixture (selectorWireNode 1 0 (leaf.set! 0 1)),
      selectorWireFixture (selectorWireNode 1 0 (leaf.set! 2 16)),
      selectorWireFixture (selectorWireNode 4 1 (selectorWireNode 1 0 (selectorWireNode 4 1 leaf))),
      selectorWireFixture (selectorWireNode 1 0 depth), selectorWireFixture (count32.set! 5 33),
      selectorWireFixture (ByteArray.mk #[0,255,0,0,0,1,1,65]), selectorWireFixture (budgetBody 64),
      good.extract 0 (good.size-1), good.set! 6 0, good.set! 6 64] do
    assertCond (match LpCss.decode bytes with | .error _ => true | _ => false) "invalid recursive selector wire rejected"
  let attrBytes := fun op flags ns (name value : UInt32) => Id.run do
    let mut bytes := ByteArray.mk #[0,255,0,0,1]
    bytes := pushU32LE bytes name
    bytes := bytes.push op
    bytes := pushU32LE bytes value
    return bytes ++ ByteArray.mk #[flags,ns,0]
  for op in [0:7] do
    let bytes := selectorWireFixture (attrBytes (UInt8.ofNat op) 0 0 0 (if op == 0 then 0 else 1)) #["x","AbC",""]
    assertCond (match LpCss.decode bytes with | .ok _ => true | _ => false) "all attribute operators admitted"
  assertCond (match LpCss.decode (selectorWireFixture (attrBytes 1 2 1 0 2) #["id","AbC",""]) with | .ok _ => true | _ => false) "explicit-sensitive standard namespace with empty equality value"
  for bad in #[attrBytes 7 0 0 0 1, attrBytes 1 3 0 0 1, attrBytes 1 0 2 0 1,
      attrBytes 0 1 0 0 0, attrBytes 0 0 0 0 1, attrBytes 1 0 0 3 1, attrBytes 1 0 0 0 3,
      attrBytes 1 0 0 2 1] do
    assertCond (match LpCss.decode (selectorWireFixture bad #["x","AbC",""]) with | .error _ => true | _ => false) "invalid attribute field rejected"
  let typed : ChainCompound := {combinator:=0,tag:=255,pseudo:=0,classes:=#[],attrs:=#[]}
  let rule := {decoded.rules[0]! with chain:=#[typed]}
  let invalid := {typed with predicates:=#[{kind:=3,branches:=#[]}]}
  assertCond (match LpCss.encode #[{rule with chain:=#[invalid]}] with | .error _ => true | _ => false) "writer rejects empty NOT"
  let tooLong := {typed with predicates:=#[{kind:=1,branches:=#[{leadingCombinator:=0,chain:=Array.replicate 256 typed}]}]}
  assertCond (match LpCss.encode #[{rule with chain:=#[tooLong]}] with | .error _ => true | _ => false) "writer rejects overlong argument chain"
  let css := r##"@property --x {syntax:'*';inherits:false;initial-value:0;}
@supports (color:red) { @media print { .a:first-child:is(.a,[data-x^="" i])::placeholder {color:red;} } }"##
  let sheet ← match CssParser.parseGlobal css "flags63.css" with
    | .ok sh => pure sh | .error e => throw <| IO.userError e.toString
  let flat := CssParser.flattenAll #[sheet]
  let bytes ← match LpCss.encode flat.rules flat.keyframes flat.registrations with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  assertEq (bytes.get! 6) (191:UInt8) "all six capabilities compose recursively"
  assertCond (match LpCss.verify bytes flat.rules flat.keyframes flat.registrations with | .ok _ => true | _ => false) "all capabilities round trip"

private def testByteExactTiny : IO Unit := do
  let css := "@layer base; @layer base { @media (min-width: 900px) { div.card > .x[data-a=\"b\"]:hover { grid-template-columns: repeat(3, minmax(0, 1fr)); } } }"
  let sh ← match CssParser.parseGlobal css "t.css" with
    | .ok s => pure s
    | .error e => throw <| IO.userError e.toString
  let flat := CssParser.flattenAll #[sh]
  let blob ← match LpCss.encode flat.rules with
    | .ok b => pure b
    | .error e => throw <| IO.userError e.toString

  let strings := #["x", "a", "b", "card", "grid-template-columns", "repeat(3, minmax(0, 1fr))"]
  let mut table := ByteArray.empty
  for s in strings do
    let sb := s.toUTF8
    table := (pushU16LE table (UInt16.ofNat sb.size)) ++ sb

  let mut rule := ByteArray.empty
  rule := pushU16LE rule 0
  rule := pushU32LE rule 0
  rule := pushU32LE rule (((0 : UInt32) <<< 16) ||| ((4 : UInt32) <<< 8) ||| (1 : UInt32))
  rule := pushU8 rule 1
  rule := pushF32LE rule 900.0
  rule := pushF32LE rule 0.0
  rule := pushU8 rule 2
  -- compound 0
  rule := (((pushU8 rule 0 |> (pushU8 · 0xFF)) |> (pushU8 · 1)) |> (pushU8 · 1))
  rule := pushU32LE rule 0
  rule := pushU8 rule 1
  rule := pushU32LE rule 1
  rule := pushU8 rule 1
  rule := pushU32LE rule 2
  -- compound 1
  rule := (((pushU8 rule 2 |> (pushU8 · 0)) |> (pushU8 · 0)) |> (pushU8 · 1))
  rule := pushU32LE rule 3
  rule := pushU8 rule 0
  -- decls
  rule := pushU16LE rule 1
  rule := pushU32LE rule 4
  rule := pushU32LE rule 5
  rule := pushU8 rule 0

  let mut hdr := ByteArray.empty
  hdr := pushU32LE hdr 0x5343504C
  hdr := pushU16LE hdr 1
  hdr := pushU16LE hdr 0
  hdr := pushU32LE hdr (UInt32.ofNat strings.size)
  hdr := pushU32LE hdr 1
  hdr := pushU32LE hdr 0
  hdr := pushU32LE hdr 0
  let want := hdr ++ table ++ rule

  assertEq (blob.extract 0 4).data "LPCS".toUTF8.data "LPCS magic"
  assertEq blob.data want.data "byte-exact tiny .lpcss"
  match LpCss.verify blob flat.rules with
  | .ok _ => pure ()
  | .error e => throw <| IO.userError s!"verify failed: {e}"

private def testKeyframesAndCalcRoundTrip : IO Unit := do
  let css := "@keyframes pulse { 0%, 100% { opacity: 0.4; transform: scale(1); } 50% { opacity: 1; transform: scale(1.08); } }\n" ++
    "@keyframes slide { from { transform: translateX(-16px); } 33.3% { opacity: 0.5; } to { transform: translateX(0); } }\n" ++
    ".card::before { content: \"\"; position: absolute; left: 0; top: 10px; width: calc(100% - 2rem); padding: clamp(8px, 2vw, 24px); }"
  let sh ← match CssParser.parseGlobal css "m.css" with
    | .ok s => pure s
    | .error e => throw <| IO.userError e.toString
  let flat := CssParser.flattenAll #[sh]
  assertEq flat.skipped.size 0 "zero skipped items"
  assertEq flat.keyframes.size 2 "2 keyframes blocks"
  assertEq (flat.keyframes[0]!.stops.map (·.offset)) #[0.0, 0.5, 1.0] "pulse offsets"
  let blob ← match LpCss.encode flat.rules flat.keyframes with
    | .ok b => pure b
    | .error e => throw <| IO.userError e.toString
  let ver ← match LpCss.verify blob flat.rules flat.keyframes with
    | .ok d => pure d
    | .error e => throw <| IO.userError e.toString
  assertEq ver.keyframes.size 2 "verified 2 keyframes"
  match LpCss.inspectBytes blob with
  | .ok j =>
    let kfc := (j.getObjValAs? Nat "keyframes_count").toOption.getD 0
    assertEq kfc 2 "inspectBytes keyframes_count"
  | .error e => throw <| IO.userError e.toString

private def testRegistrationDescriptors : IO Unit := do
  let css := "@property --x {syntax:'<length>';inherits:false;initial-value:2px;} " ++
    "@property --x {syntax:'<bogus>';inherits:false;initial-value:3px;} " ++
    "@property --y {syntax:'<number>';syntax:'<length>';inherits:false;initial-value:5px;initial-value:6px;} .a{width:var(--x);}"
  let nodes ← match CssParser.parseCss css "descriptors.css" with
    | .ok ns => pure ns
    | .error error => throw <| IO.userError (reprStr error)
  let flat := CssParser.flattenAll #[{path := "descriptors.css",kind := "global",nodes,canonical := "descriptors"}]
  assertEq flat.registrations.size 3 "preserve earlier registrations until native admission"
  assertEq (flat.registrations.map (·.name)) #["--x","--x","--y"] "duplicate stylesheet order"
  let some descriptors := flat.registrations[2]!.descriptors | throw <| IO.userError "missing descriptor records"
  assertEq (descriptors.map (·.value)) #["'<number>'","'<length>'","false","5px","6px"] "all descriptor candidates retained"
  let metadataOnly : NativeRegistration := {name := "--legacy",«syntax» := "<length>",inherits := false,initialValue := some "1px"}
  let registrations := flat.registrations.push metadataOnly
  let bytes ← match LpCss.encode flat.rules #[] registrations with
    | .ok b => pure b
    | .error error => throw <| IO.userError (reprStr error)
  let decoded ← match LpCss.verify bytes flat.rules #[] registrations with
    | .ok d => pure d
    | .error error => throw <| IO.userError (reprStr error)
  assertEq decoded.flags 129 "ordered descriptor capability requires registration table"
  assertEq decoded.registrations registrations "raw descriptors and metadata-only sentinel roundtrip"
  for length in [:bytes.size] do
    assertCond (match LpCss.decode (bytes.extract 0 length) with | .error _ => true | .ok _ => false) "every proper descriptor prefix refuses"
  for malformed in #[bytes.set! 6 1, bytes.set! 7 16, bytes.set! (bytes.size-3) 2] do
    assertCond (match LpCss.decode malformed with | .error _ => true | .ok _ => false) "descriptor flag, unknown bit4096 and truncated sentinel corruption refuse"

private def testRootIdentities : IO Unit := do
  let css := "html{font-size:20px}body{font-size:30px}body:root{font-size:90px}" ++
    "html:not(:root){color:red}.x:is(body){width:2rem}:root:first-child{height:1px}"
  let sheet ← match CssParser.parseGlobal css "root-identities.css" with
    | .ok value => pure value
    | .error error => throw <| IO.userError (reprStr error)
  let flat := CssParser.flattenAll #[sheet]
  assertCond flat.skipped.isEmpty "root selectors are retained"
  assertEq flat.rules.size 6 "all root rules retained"
  assertEq flat.rules[0]!.chain[0]!.tag (0xFD : UInt8) "HTML identity"
  assertEq flat.rules[1]!.chain[0]!.tag (0xFC : UInt8) "BODY identity"
  let impossible := flat.rules[2]!.chain[0]!
  assertEq impossible.tag (0xFC : UInt8) "body:root retains type"
  assertEq impossible.predicates[0]!.branches[0]!.chain[0]!.tag (0xFE : UInt8) "body:root retains pseudo constraint"
  assertEq flat.rules[5]!.chain[0]!.tests.size 1 "root structural condition retained"
  let bytes ← match LpCss.encode flat.rules with
    | .ok value => pure value
    | .error error => throw <| IO.userError (reprStr error)
  let decoded ← match LpCss.verify bytes flat.rules with
    | .ok value => pure value
    | .error error => throw <| IO.userError (reprStr error)
  assertCond (decoded.flags &&& 256 != 0) "root identity feature flag"
  for n in [:bytes.size] do
    assertCond (match LpCss.decode (bytes.extract 0 n) with | .error _ => true | .ok _ => false) "all root prefixes refuse"
  assertCond (match LpCss.decode (bytes.set! 7 0) with | .error _ => true | .ok _ => false) "new types require flag256"
  assertCond (match LpCss.decode (bytes.set! 7 16) with | .error _ => true | .ok _ => false) "unknown4096 refuses"
  let nested ← match LpCss.encode #[flat.rules[4]!] with
    | .ok value => pure value
    | .error error => throw <| IO.userError (reprStr error)
  assertCond ((nested.get! 7).toNat == 1) "nested-only root type sets flag256"

private def testCheckedAndDirSelectors : IO Unit := do
  -- :checked and :dir(...) parse, specificity, Tailwind patterns, and forgiving invalid arms
  let peerChecked ← match CssParser.nativeChainResult ".peer-checked\\:block:is(:where(.peer):checked ~ *)" with
    | .ok c => pure c | .error e => throw <| IO.userError e
  assertEq peerChecked[0]!.predicates[0]!.kind 1 "peer-checked outer :is"
  let innerPeer := peerChecked[0]!.predicates[0]!.branches[0]!.chain[1]!
  assertEq (innerPeer.pseudo &&& 0x80) (0x80 : UInt8) "nested :checked bit preserved"
  let twRtl ← match CssParser.nativeChainResult ".rtl\\:ps-6:where(:dir(rtl), [dir=\"rtl\"], [dir=\"rtl\"] *)" with
    | .ok c => pure c | .error e => throw <| IO.userError e
  assertEq twRtl[0]!.predicates[0]!.branches.size 3 "Tailwind rtl: preserves all 3 :where branches"
  assertEq twRtl[0]!.predicates[0]!.branches[0]!.chain[0]!.predicates[0]!.kind 6 ":dir(rtl) -> kind 6"
  let dirLtr ← match CssParser.nativeChainResult ":dir(LTR)" with
    | .ok c => pure c | .error e => throw <| IO.userError e
  assertEq dirLtr[0]!.predicates[0]!.kind 5 ":dir(LTR) case-insensitive -> kind 5"
  let dirOther ← match CssParser.nativeChainResult ":dir(foo)" with
    | .ok c => pure c | .error e => throw <| IO.userError e
  assertEq dirOther[0]!.predicates[0]!.kind 7 ":dir(foo) valid ident -> kind 7 (always false)"
  assertEq (CssParser.specificity ":dir(rtl)") (0, 1, 0) ":dir(rtl) specificity is (0,1,0)"
  assertEq (CssParser.specificity ":checked") (0, 1, 0) ":checked specificity is (0,1,0)"
  -- Invalid :dir() syntax fails standalone and is forgiven inside :is()/:where()
  for bad in #[":dir", ":dir()", ":dir(\"rtl\")", ":dir(ltr rtl)", ":dir(123)"] do
    assertCond ((CssParser.nativeChain bad).isNone) s!"invalid :dir() rejected: {bad}"
    let forg ← match CssParser.nativeChainResult s!":is(.ok, {bad})" with
      | .ok c => pure c | .error e => throw <| IO.userError s!"forgiving :is rejected {bad}: {e}"
    assertEq forg[0]!.predicates[0]!.branches.size 1 s!"forgiving :is discards invalid {bad}"
  -- Wire flag 1024 round-trip and gating
  let css := "input:checked { opacity: 1; }\n.a:dir(rtl) { padding-inline-start: 24px; }\n.b:not(:dir(foo)) { color: green; }\n"
  let sheet ← match CssParser.parseGlobal css "checked-dir.css" with
    | .ok v => pure v | .error e => throw <| IO.userError e.toString
  let flat := CssParser.flattenAll #[sheet]
  assertCond flat.skipped.isEmpty "checked/dir CSS has zero skips"
  let bytes ← match LpCss.encode flat.rules with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  let decoded ← match LpCss.verify bytes flat.rules with
    | .ok d => pure d | .error e => throw <| IO.userError e.toString
  assertCond ((decoded.flags &&& 1024) != 0) "flag 1024 set for :checked and :dir()"
  assertCond ((decoded.flags &&& 32) != 0) "flag 32 set alongside flag 1024 for :dir()"
  -- Clearing flag 1024 must reject both :checked and :dir() wire bytes
  assertCond (match LpCss.decode (bytes.set! 7 ((bytes.get! 7) &&& 0xFB)) with | .error _ => true | .ok _ => false) "clearing flag 1024 rejects :checked/:dir()"
  -- Standalone :checked sets flag 1024 without needing flag 32
  let onlyChecked ← match LpCss.encode #[flat.rules[0]!] with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  let decChecked ← match LpCss.verify onlyChecked #[flat.rules[0]!] with
    | .ok d => pure d | .error e => throw <| IO.userError e.toString
  assertEq decChecked.flags 1024 ":checked alone sets only flag 1024"
  assertCond (match LpCss.decode (onlyChecked.set! 7 0) with | .error _ => true | .ok _ => false) ":checked without flag 1024 rejected"
  -- :dir() predicate with non-zero branch count must be rejected
  assertCond (match LpCss.decode (selectorWireFixture (selectorWireNode 5 0 (ByteArray.mk #[0,255,0,0,0,0])) #[] 1056) with | .error _ => true | .ok _ => false) ":dir() with branches rejected"
  assertCond (match LpCss.decode (selectorWireFixture (ByteArray.mk #[0,255,0,0,0,1,6,0]) #[] 32) with | .error _ => true | .ok _ => false) ":dir() without flag 1024 rejected"

private def testAllElevenFlagsCompose : IO Unit := do
  let css := r##"@property --tone { syntax: '<color>'; inherits: true; initial-value: red; }
html { background: white; }
body { margin: 0; }
@supports (color: red) {
  @media screen and (min-height: 200px) {
    @container card (min-width: 320px) {
      .item:first-child:checked:dir(rtl):is(.a, [data-k^="v" i])::placeholder { color: var(--tone); }
    }
  }
}"##
  let sheet ← match CssParser.parseGlobal css "all-11-flags.css" with
    | .ok v => pure v | .error e => throw <| IO.userError e.toString
  let flat := CssParser.flattenAll #[sheet]
  assertCond flat.skipped.isEmpty "all 11 flags CSS has zero skips"
  let bytes ← match LpCss.encode flat.rules flat.keyframes flat.registrations with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  let decoded ← match LpCss.verify bytes flat.rules flat.keyframes flat.registrations with
    | .ok d => pure d | .error e => throw <| IO.userError e.toString
  assertEq decoded.flags 2047 "all 11 extension flags compose cleanly (0x07FF)"
  assertCond (LpCss.nativeReaderAccepts decoded.flags) "nativeReaderAccepts admits 0x07FF"
  -- Adding an extended @container query composes all 12 extension flags (0x0FFF = 4095).
  let css12 := css ++ "\n@container card (width > 300px) or (width < 100px) { .ext { opacity: 0.5; } }\n"
  let sheet12 ← match CssParser.parseGlobal css12 "all-12-flags.css" with
    | .ok v => pure v | .error e => throw <| IO.userError e.toString
  let flat12 := CssParser.flattenAll #[sheet12]
  assertCond flat12.skipped.isEmpty "all 12 flags CSS has zero skips"
  let bytes12 ← match LpCss.encode flat12.rules flat12.keyframes flat12.registrations with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  let decoded12 ← match LpCss.verify bytes12 flat12.rules flat12.keyframes flat12.registrations with
    | .ok d => pure d | .error e => throw <| IO.userError e.toString
  assertEq decoded12.flags 4095 "all 12 extension flags compose cleanly (0x0FFF)"
  assertCond (LpCss.nativeReaderAccepts decoded12.flags) "nativeReaderAccepts admits 0x0FFF"
  -- Adding @font-face composes all 13 extension flags (0x1FFF = 8191).
  let bigB64 := String.ofList (List.replicate 70000 'A')
  let css13 := css12 ++
    "\n@font-face { font-family: 'CustomWeb'; src: url(\"data:font/ttf;base64," ++ bigB64 ++ "\") format('truetype'); font-weight: 100 900; font-style: oblique 10deg 20deg; font-stretch: 75% 125%; unicode-range: U+0020-007E, U+00A0-00FF; size-adjust: 115%; ascent-override: 90%; descent-override: 20%; line-gap-override: 0%; font-display: swap; font-weight: 700 !important; }\n" ++
    "@media (prefers-color-scheme: dark) { @supports (display: grid) { @font-face { font-family: 'DarkFont'; src: local('DejaVu Sans'); } } }\n"
  let sheet13 ← match CssParser.parseGlobal css13 "all-13-flags.css" with
    | .ok v => pure v | .error e => throw <| IO.userError e.toString
  let flat13 := CssParser.flattenAll #[sheet13]
  assertCond flat13.skipped.isEmpty "all 13 flags CSS (with @font-face) has zero skips"
  assertEq flat13.fontFaces.size 2 "two @font-face blocks flattened"
  -- !important descriptor must be dropped per CSS Fonts Level 4 §4.1.
  assertCond (!flat13.fontFaces[0]!.descriptors.any (fun d => d.important || d.value == "700")) "!important @font-face descriptor dropped"
  assertCond flat13.fontFaces[1]!.media.dark "conditional @media preserved on @font-face"
  assertEq flat13.fontFaces[1]!.supports.size 1 "conditional @supports preserved on @font-face"
  let bytes13 ← match LpCss.encode flat13.rules flat13.keyframes flat13.registrations flat13.fontFaces with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  let decoded13 ← match LpCss.verify bytes13 flat13.rules flat13.keyframes flat13.registrations flat13.fontFaces with
    | .ok d => pure d | .error e => throw <| IO.userError e.toString
  assertEq decoded13.flags 8191 "all 13 extension flags compose cleanly (0x1FFF)"
  assertEq decoded13.fontFaces.size 2 "decoded 2 @font-face blocks including >65KB data URI"
  assertCond (LpCss.nativeReaderAccepts decoded13.flags) "nativeReaderAccepts admits 0x1FFF"
  -- Truncated @font-face payload must fail closed.
  match LpCss.decode (bytes13.extract 0 (bytes13.size - 1)) with
  | .ok _ => throw <| IO.userError "truncated @font-face .lpcss unexpectedly decoded"
  | .error _ => pure ()
  -- Adding extended pseudo-elements composes all 14 extension flags (0x3FFF = 16383).
  let css14 := css13 ++
    "\n.m ::marker { color: crimson; font-weight: 700; content: \"-> \"; }\n" ++
    ".m::marker { font-size: 20px; }\n" ++
    ".s ::selection, .s::selection { background-color: #fde047; color: #0f172a; }\n" ++
    "div::backdrop { background-color: rgba(0, 0, 0, 0.5); }\n" ++
    "p::first-line, p:first-line { text-transform: uppercase; }\n" ++
    "p::first-letter, p:first-letter { font-size: 32px; }\n"
  let sheet14 ← match CssParser.parseGlobal css14 "all-14-flags.css" with
    | .ok v => pure v | .error e => throw <| IO.userError e.toString
  let flat14 := CssParser.flattenAll #[sheet14]
  assertCond flat14.skipped.isEmpty "all 14 flags CSS (with extended pseudo-elements) has zero skips"
  let bytes14 ← match LpCss.encode flat14.rules flat14.keyframes flat14.registrations flat14.fontFaces with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  let decoded14 ← match LpCss.verify bytes14 flat14.rules flat14.keyframes flat14.registrations flat14.fontFaces with
    | .ok d => pure d | .error e => throw <| IO.userError e.toString
  assertEq decoded14.flags 16383 "all 14 extension flags compose cleanly (0x3FFF)"
  assertCond (LpCss.nativeReaderAccepts decoded14.flags) "nativeReaderAccepts admits 0x3FFF"
  -- Adding @container style() composes all 15 extension flags (0x7FFF = 32767).
  let css15 := css14 ++
    "\n@container style(--theme: dark) { .st { color: white; } }\n"
  let sheet15 ← match CssParser.parseGlobal css15 "all-15-flags.css" with
    | .ok v => pure v | .error e => throw <| IO.userError e.toString
  let flat15 := CssParser.flattenAll #[sheet15]
  assertCond flat15.skipped.isEmpty "all 15 flags CSS (with @container style()) has zero skips"
  let bytes15 ← match LpCss.encode flat15.rules flat15.keyframes flat15.registrations flat15.fontFaces with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  let decoded15 ← match LpCss.verify bytes15 flat15.rules flat15.keyframes flat15.registrations flat15.fontFaces with
    | .ok d => pure d | .error e => throw <| IO.userError e.toString
  assertEq decoded15.flags 32767 "all 15 extension flags compose cleanly (0x7FFF)"
  assertCond (LpCss.nativeReaderAccepts decoded15.flags) "nativeReaderAccepts admits 0x7FFF"
  assertCond (LpCss.nativeReaderAccepts 32768) "nativeReaderAccepts admits 0x8000 extensible trailer"
  assertCond (!LpCss.nativeReaderAccepts 65536) "nativeReaderAccepts rejects out-of-u16 flags"
  -- Adding @scope + :scope composes all 16 header flags (0xFFFF = 65535) with extFlagScope=1.
  let css16 := css15 ++
    "\n@scope (.sc-root) to (.sc-stop) {\n" ++
    "  color: #112233;\n" ++
    "  .sc-leaf { color: #223344; }\n" ++
    "  > .sc-direct { color: #334455; }\n" ++
    "  &.sc-self { color: #445566; }\n" ++
    "  :scope { color: #556677; }\n" ++
    "  @scope (.sc-inner) to (:scope > .sc-lim) {\n" ++
    "    .sc-deep { color: #667788; }\n" ++
    "  }\n" ++
    "}\n"
  let sheet16 ← match CssParser.parseGlobal css16 "all-16-flags.css" with
    | .ok v => pure v | .error e => throw <| IO.userError e.toString
  let flat16 := CssParser.flattenAll #[sheet16]
  assertCond flat16.skipped.isEmpty "all 16 flags CSS (with @scope) has zero skips"
  let bytes16 ← match LpCss.encode flat16.rules flat16.keyframes flat16.registrations flat16.fontFaces with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  let decoded16 ← match LpCss.verify bytes16 flat16.rules flat16.keyframes flat16.registrations flat16.fontFaces with
    | .ok d => pure d | .error e => throw <| IO.userError e.toString
  assertEq decoded16.flags 65535 "all 16 extension flags compose cleanly (0xFFFF)"
  assertCond (LpCss.nativeReaderAccepts decoded16.flags) "nativeReaderAccepts admits 0xFFFF"
  -- Verify specificity of direct decls (0,0,0), &.sc-self (0,1,0), :scope (0,1,0), and nested scope depth 2.
  let n16 := decoded16.rules.size
  assertEq decoded16.rules[n16 - 6]!.specificity 0 "direct @scope decls have (0,0,0) specificity"
  assertEq decoded16.rules[n16 - 5]!.specificity 256 "scoped .sc-leaf has (0,1,0) specificity"
  assertEq decoded16.rules[n16 - 4]!.specificity 256 "scoped > .sc-direct has (0,1,0) specificity"
  assertEq decoded16.rules[n16 - 3]!.specificity 256 "scoped &.sc-self has (0,1,0) specificity"
  assertEq decoded16.rules[n16 - 2]!.specificity 256 "scoped :scope has (0,1,0) specificity"
  assertEq decoded16.rules[n16 - 1]!.scopes.size 2 "nested @scope carries 2 scope levels"
  -- Clearing flag 0x8000 (byte 7 bit 7 = 0x80) must reject :scope / @scope wire bytes.
  let cleared32768 := bytes16.set! 7 ((bytes16.get! 7) &&& 0x7F)
  assertCond (match LpCss.decode cleared32768 with | .error _ => true | .ok _ => false) "clearing flag 0x8000 rejects @scope / :scope wire bytes"
  -- Invalid @scope prelude selector list is unforgiving (entire @scope skipped, 0 rules emitted).
  let badScopeSheet ← match CssParser.parseGlobal "@scope (.ok, :unknown-pseudo-xyz) { .x { color: red; } }" "bad-scope.css" with
    | .ok v => pure v | .error e => throw <| IO.userError e.toString
  let flatBadScope := CssParser.flattenAll #[badScopeSheet]
  assertEq flatBadScope.rules.size 0 "unforgiving invalid @scope drops all inner rules"
  assertCond (!flatBadScope.skipped.isEmpty) "unforgiving invalid @scope records skip diagnostic"
  -- Standalone :scope outside @scope sets only flags 32 | 0x8000 = 32800 and round-trips cleanly.
  let onlyScopePseudo ← match CssParser.parseGlobal ":scope { color: navy; }" "scope-pseudo.css" with
    | .ok v => pure v | .error e => throw <| IO.userError e.toString
  let flatScopePseudo := CssParser.flattenAll #[onlyScopePseudo]
  let bytesScopePseudo ← match LpCss.encode flatScopePseudo.rules with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  let decScopePseudo ← match LpCss.verify bytesScopePseudo flatScopePseudo.rules with
    | .ok d => pure d | .error e => throw <| IO.userError e.toString
  assertEq decScopePseudo.flags 32800 "standalone :scope sets flags 32 | 0x8000"
  -- M8l: @starting-style (top-level, nested in style rule, inside @layer, combined with @scope, invalid prelude dropped)
  let ssSrc :=
    ".box { opacity: 1; @starting-style { opacity: 0; } } " ++
    "@layer utilities { @starting-style { .u { opacity: 0.2; } } } " ++
    "@starting-style (min-width: 1px) { .bad { opacity: 0; } }"
  let ssSheet ← match CssParser.parseGlobal ssSrc "starting-style.css" with
    | .ok v => pure v | .error e => throw <| IO.userError e.toString
  let flatSs := CssParser.flattenAll #[ssSheet]
  assertEq flatSs.rules.size 3 "@starting-style emits regular, nested starting, and layered starting rules (bad prelude dropped)"
  assertCond (!flatSs.rules[0]!.isStartingStyle) "outer .box rule is not starting-style"
  assertCond flatSs.rules[1]!.isStartingStyle "nested @starting-style rule is marked starting-style"
  assertCond flatSs.rules[2]!.isStartingStyle "layered @starting-style rule is marked starting-style"
  assertCond (!flatSs.skipped.isEmpty) "invalid non-empty @starting-style prelude recorded as skipped"
  let bytesSs ← match LpCss.encode flatSs.rules with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  let decSs ← match LpCss.verify bytesSs flatSs.rules with
    | .ok d => pure d | .error e => throw <| IO.userError e.toString
  assertEq decSs.flags 32768 "@starting-style sets only header flag 0x8000"
  let clearedSs := bytesSs.set! 7 ((bytesSs.get! 7) &&& 0x7F)
  assertCond (match LpCss.decode clearedSs with | .error _ => true | .ok _ => false) "clearing 0x8000 rejects @starting-style trailer"
  -- Combined @scope + @starting-style (extFlags = 3)
  let ssScopeSrc := "@scope (.card) { .item { opacity: 1; @starting-style { opacity: 0; } } }"
  let ssScopeSheet ← match CssParser.parseGlobal ssScopeSrc "scope-ss.css" with
    | .ok v => pure v | .error e => throw <| IO.userError e.toString
  let flatSsScope := CssParser.flattenAll #[ssScopeSheet]
  let bytesSsScope ← match LpCss.encode flatSsScope.rules with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  let decSsScope ← match LpCss.verify bytesSsScope flatSsScope.rules with
    | .ok d => pure d | .error e => throw <| IO.userError e.toString
  assertEq decSsScope.rules.size 2 "@scope + @starting-style emits 2 rules"
  assertCond (!decSsScope.rules[0]!.isStartingStyle && decSsScope.rules[1]!.isStartingStyle) "@scope + @starting-style preserves per-rule flag"
  assertEq decSsScope.rules[1]!.scopes.size 1 "@scope + @starting-style preserves scope stack"
  -- Clearing flag 16384 (byte 7 bit 6 = 0x40) must reject style() wire bytes.
  let cleared16384 := bytes15.set! 7 ((bytes15.get! 7) &&& 0xBF)
  assertCond (match LpCss.decode cleared16384 with | .error _ => true | .ok _ => false) "clearing flag 16384 rejects container style() opcode"
  -- Clearing flag 8192 (byte 7 bit 5 = 0x20) must reject extended pseudo-element wire bytes.
  let cleared8192 := bytes14.set! 7 ((bytes14.get! 7) &&& 0xDF)
  assertCond (match LpCss.decode cleared8192 with | .error _ => true | .ok _ => false) "clearing flag 8192 rejects extended pseudo-elements"
  -- Standalone ::marker sets ONLY flag 8192 (and does NOT set placeholder flag 8!).
  let onlyMarkerSheet ← match CssParser.parseGlobal ".m::marker { color: red; }" "marker-only.css" with
    | .ok v => pure v | .error e => throw <| IO.userError e.toString
  let flatMarker := CssParser.flattenAll #[onlyMarkerSheet]
  let bytesMarker ← match LpCss.encode flatMarker.rules with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  let decMarker ← match LpCss.verify bytesMarker flatMarker.rules with
    | .ok d => pure d | .error e => throw <| IO.userError e.toString
  assertEq decMarker.flags 8192 "::marker alone sets only flag 8192 (not placeholder flag 8)"
  assertEq (decMarker.rules[0]!.chain[0]!.pseudo &&& 0x70) (0x30 : UInt8) "::marker encoded as 0x30"
  -- Standalone ::selection sets ONLY flag 8192 (and does NOT set placeholder flag 8!).
  let onlySelSheet ← match CssParser.parseGlobal ".s::selection { background-color: gold; }" "sel-only.css" with
    | .ok v => pure v | .error e => throw <| IO.userError e.toString
  let flatSel := CssParser.flattenAll #[onlySelSheet]
  let bytesSel ← match LpCss.encode flatSel.rules with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  let decSel ← match LpCss.verify bytesSel flatSel.rules with
    | .ok d => pure d | .error e => throw <| IO.userError e.toString
  assertEq decSel.flags 8192 "::selection alone sets only flag 8192 (not placeholder flag 8)"
  assertEq (decSel.rules[0]!.chain[0]!.pseudo &&& 0x70) (0x50 : UInt8) "::selection encoded as 0x50"
  -- Single-colon :marker / :selection, functional ::marker(x), and ancestor/unforgiving-argument ::marker must reject.
  for bad in #[":marker", ":selection", ":backdrop", "div::marker(foo)", "div::marker span", ":not(div::marker)", ":has(::selection)"] do
    assertCond ((CssParser.nativeChain bad).isNone) s!"invalid extended pseudo-element rejected: {bad}"
  -- Forgiving :is(div::marker) drops the invalid pseudo-element arm per CSS Selectors 4, yielding 0 branches.
  let forgivingChain := (CssParser.nativeChain ":is(div::marker)").get!
  assertEq forgivingChain[0]!.predicates[0]!.branches.size 0 "forgiving :is(div::marker) drops pseudo-element arm"
  -- M8w: @counter-style parsing, layer ordering, forbidden names, !important stripping, media/supports, and extFlagCounterStyle (8) wire round-trip
  let csSrc :=
    "@layer base, theme;\n" ++
    "@counter-style unlayered-cs { system: cyclic; symbols: \"*\" \"+\"; suffix: \" \" !important; prefix: \"[\"; }\n" ++
    "@layer base { @counter-style layered-cs { system: fixed 2; symbols: \"A\" \"B\"; } }\n" ++
    "@counter-style disc { system: cyclic; symbols: \"BAD\"; }\n" ++
    "@counter-style none { system: cyclic; symbols: \"BAD\"; }\n" ++
    "@counter-style Upper-Roman { system: cyclic; symbols: \"R\"; }\n" ++
    "@media (prefers-color-scheme: dark) { @supports (list-style-type: foo) { @counter-style CaseTest { system: numeric; symbols: \"0\" \"1\"; } } }\n" ++
    ".x { list-style-type: unlayered-cs; }"
  let csSheet ← match CssParser.parseGlobal csSrc "counter-style.css" with
    | .ok v => pure v | .error e => throw <| IO.userError e.toString
  let flatCs := CssParser.flattenAll #[csSheet]
  assertEq flatCs.counterStyles.size 4 "4 valid @counter-style blocks (disc/none dropped)"
  assertEq flatCs.counterStyles[0]!.name "layered-cs" "layered @counter-style ordered before unlayered"
  assertEq flatCs.counterStyles[1]!.name "unlayered-cs" "unlayered @counter-style after layered"
  assertEq flatCs.counterStyles[2]!.name "upper-roman" "predefined Upper-Roman lowercased"
  assertEq flatCs.counterStyles[3]!.name "CaseTest" "custom counter-style preserves case"
  assertCond (!flatCs.counterStyles[1]!.descriptors.any (fun d => d.prop == "suffix")) "!important @counter-style descriptor dropped"
  assertCond flatCs.counterStyles[3]!.media.dark "@media dark preserved on @counter-style"
  assertEq flatCs.counterStyles[3]!.supports.size 1 "@supports preserved on @counter-style"
  let bytesCs ← match LpCss.encode flatCs.rules flatCs.keyframes flatCs.registrations flatCs.fontFaces flatCs.counterStyles with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  let decCs ← match LpCss.verify bytesCs flatCs.rules flatCs.keyframes flatCs.registrations flatCs.fontFaces flatCs.counterStyles with
    | .ok d => pure d | .error e => throw <| IO.userError e.toString
  assertEq decCs.flags 32768 "@counter-style sets header flag 0x8000"
  assertEq decCs.counterStyles.size 4 "decoded 4 @counter-style blocks"
  let clearedCs := bytesCs.set! 7 ((bytesCs.get! 7) &&& 0x7F)
  assertCond (match LpCss.decode clearedCs with | .error _ => true | .ok _ => false) "clearing 0x8000 rejects @counter-style trailer"
  -- M8x: @position-try parsing, dashed-ident validation, §5.1 property whitelist, !important stripping, layer/media/supports, and extFlagPositionTry (16) wire round-trip
  let ptSrc :=
    "@layer base, over;\n" ++
    "@position-try --Unlayered { top: anchor(bottom); background-color: red; height: 99px !important; --custom: 1px; box-sizing: border-box; width: 80px; }\n" ++
    "@layer over { @position-try --layered { top: 60px; position-area: bottom; } }\n" ++
    "@layer base { @position-try --layered { top: 20px; } }\n" ++
    "@position-try bad-not-dashed { top: 10px; }\n" ++
    "@position-try -- { top: 10px; }\n" ++
    "@media (prefers-color-scheme: dark) { @supports (position-try-fallbacks: --Unlayered) { @position-try --CaseCheck { position-anchor: --alt; inset-block-start: anchor(end); } } }\n" ++
    ".tip { position-try-fallbacks: --Unlayered flip-inline, --layered; }"
  let ptSheet ← match CssParser.parseGlobal ptSrc "position-try.css" with
    | .ok v => pure v | .error e => throw <| IO.userError e.toString
  let flatPt := CssParser.flattenAll #[ptSheet]
  assertEq flatPt.positionTries.size 4 "4 valid @position-try blocks (non-dashed and bare -- dropped)"
  assertEq flatPt.positionTries[0]!.name "--layered" "layer base @position-try comes first"
  assertEq flatPt.positionTries[0]!.descriptors[0]!.value "20px" "layer base value preserved"
  assertEq flatPt.positionTries[1]!.name "--layered" "layer over @position-try comes second"
  assertEq flatPt.positionTries[1]!.descriptors[0]!.value "60px" "layer over value preserved"
  assertEq flatPt.positionTries[2]!.name "--Unlayered" "unlayered @position-try comes after layers and preserves case"
  assertEq flatPt.positionTries[2]!.descriptors.size 2 "disallowed props (background-color, --custom, box-sizing) and !important height dropped"
  assertEq flatPt.positionTries[3]!.name "--CaseCheck" "dark+@supports @position-try preserves case"
  assertCond flatPt.positionTries[3]!.media.dark "@media dark preserved on @position-try"
  assertEq flatPt.positionTries[3]!.supports.size 1 "@supports preserved on @position-try"
  let bytesPt ← match LpCss.encode flatPt.rules flatPt.keyframes flatPt.registrations flatPt.fontFaces flatPt.counterStyles flatPt.positionTries with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  let decPt ← match LpCss.verify bytesPt flatPt.rules flatPt.keyframes flatPt.registrations flatPt.fontFaces flatPt.counterStyles flatPt.positionTries with
    | .ok d => pure d | .error e => throw <| IO.userError e.toString
  assertEq decPt.flags 32768 "@position-try sets header flag 0x8000"
  assertEq decPt.positionTries.size 4 "decoded 4 @position-try blocks"
  let clearedPt := bytesPt.set! 7 ((bytesPt.get! 7) &&& 0x7F)
  assertCond (match LpCss.decode clearedPt with | .error _ => true | .ok _ => false) "clearing 0x8000 rejects @position-try trailer"
  -- M9c: @font-feature-values + @font-palette-values parsing, case-sensitivity, validation, layer/media/supports, and extFlagFontFeatureValues (32) + extFlagFontPaletteValues (64) wire round-trip
  let m9cSrc :=
    "@layer base, over;\n" ++
    "@font-feature-values \"M9cTest\", 'Alt Font' {\n" ++
    "  @stylistic { AltA: 1; badTwo: 1 2; badNeg: -1; badImp: 2 !important; }\n" ++
    "  @styleset { SharpSet: 1 2; SingleSet: 3; }\n" ++
    "  @character-variant { CvOne: 1; CvTwo: 2 3; badThree: 1 2 3; }\n" ++
    "  @swash { Flourish: 1; }\n" ++
    "  @ornaments { Leaf: 2; }\n" ++
    "  @annotation { Circled: 1; }\n" ++
    "}\n" ++
    "@layer over { @font-palette-values --LayeredPal { font-family: M9cTest; base-palette: dark; override-colors: 0 #ff0044; } }\n" ++
    "@layer base { @font-palette-values --LayeredPal { font-family: M9cTest; base-palette: 0; override-colors: 0 #0088ff; } }\n" ++
    "@font-palette-values --UnlayeredPal { font-family: M9cTest; base-palette: 1; override-colors: 0 rgb(10 20 30), 1 #abcdef; color: red; base-palette: 2 !important; }\n" ++
    "@font-palette-values bad-not-dashed { font-family: M9cTest; base-palette: 0; }\n" ++
    "@media (prefers-color-scheme: dark) { @supports (font-palette: --UnlayeredPal) { @font-palette-values --DarkPal { font-family: M9cTest; base-palette: dark; } } }\n" ++
    ".f { font-variant-alternates: styleset(SharpSet) historical-forms; font-palette: --UnlayeredPal; }"
  let m9cSheet ← match CssParser.parseGlobal m9cSrc "fonts4.css" with
    | .ok v => pure v | .error e => throw <| IO.userError e.toString
  let flatM9c := CssParser.flattenAll #[m9cSheet]
  assertEq flatM9c.fontFeatureValues.size 1 "1 @font-feature-values rule"
  assertEq flatM9c.fontFeatureValues[0]!.entries.size 8 "8 valid @font-feature-values entries (invalid arities/negatives/!important dropped)"
  assertEq flatM9c.fontFeatureValues[0]!.entries[0]!.name "AltA" "case preserved for <feature-value-name>"
  assertEq flatM9c.fontFeatureValues[0]!.entries[1]!.value "1 2" "@styleset multi-int preserved"
  assertEq flatM9c.fontPaletteValues.size 4 "4 valid @font-palette-values rules (non-dashed dropped)"
  assertEq flatM9c.fontPaletteValues[0]!.name "--LayeredPal" "layer base @font-palette-values first"
  assertEq flatM9c.fontPaletteValues[0]!.descriptors[1]!.value "0" "layer base base-palette preserved"
  assertEq flatM9c.fontPaletteValues[1]!.descriptors[1]!.value "dark" "layer over base-palette second"
  assertEq flatM9c.fontPaletteValues[2]!.name "--UnlayeredPal" "unlayered @font-palette-values third"
  assertEq flatM9c.fontPaletteValues[2]!.descriptors.size 3 "disallowed descriptor color and !important base-palette dropped"
  assertCond flatM9c.fontPaletteValues[3]!.media.dark "@media dark preserved on @font-palette-values"
  assertEq flatM9c.fontPaletteValues[3]!.supports.size 1 "@supports preserved on @font-palette-values"
  let bytesM9c ← match LpCss.encode flatM9c.rules flatM9c.keyframes flatM9c.registrations flatM9c.fontFaces flatM9c.counterStyles flatM9c.positionTries flatM9c.fontFeatureValues flatM9c.fontPaletteValues with
    | .ok b => pure b | .error e => throw <| IO.userError e.toString
  let decM9c ← match LpCss.verify bytesM9c flatM9c.rules flatM9c.keyframes flatM9c.registrations flatM9c.fontFaces flatM9c.counterStyles flatM9c.positionTries flatM9c.fontFeatureValues flatM9c.fontPaletteValues with
    | .ok d => pure d | .error e => throw <| IO.userError e.toString
  assertEq decM9c.flags 32768 "M9c sets header flag 0x8000"
  assertEq decM9c.fontFeatureValues.size 1 "decoded 1 @font-feature-values"
  assertEq decM9c.fontPaletteValues.size 4 "decoded 4 @font-palette-values"
  let clearedM9c := bytesM9c.set! 7 ((bytesM9c.get! 7) &&& 0x7F)
  assertCond (match LpCss.decode clearedM9c with | .error _ => true | .ok _ => false) "clearing 0x8000 rejects M9c trailer"

private def testReaderRejectsCorruption : IO Unit := do
  let sh ← match CssParser.parseGlobal ".a { color: red; } .b:focus { color: blue; }" "t.css" with
    | .ok s => pure s
    | .error e => throw <| IO.userError e.toString
  let flat := CssParser.flattenAll #[sh]
  let blob ← match LpCss.encode flat.rules with
    | .ok b => pure b
    | .error e => throw <| IO.userError e.toString
  let truncated := blob.extract 0 (blob.size - 1)
  let badMagic := "XPCS".toUTF8 ++ blob.extract 4 blob.size
  let trailing := blob.push 0
  for bad in #[truncated, badMagic, trailing] do
    match LpCss.decode bad with
    | .ok _ => throw <| IO.userError "corrupted .lpcss unexpectedly decoded"
    | .error _ => pure ()

/-- Independent extension fixture, without using the writer under test. -/
private def mediaWireFixture (mask : UInt32) (hn hx an ax : Float) (widthFlag : UInt8 := 1) : ByteArray := Id.run do
  let mut bytes := ByteArray.empty
  bytes := pushU32LE bytes 0x5343504C
  bytes := pushU16LE bytes 1
  bytes := pushU16LE bytes 64
  for value in #[(0 : UInt32),1,0,0] do bytes := pushU32LE bytes value
  bytes := pushU16LE bytes 0
  bytes := pushU32LE bytes 0
  bytes := pushU32LE bytes 0
  bytes := pushU8 bytes widthFlag
  bytes := pushF32LE bytes (if widthFlag == 0 then 0 else 100)
  bytes := pushF32LE bytes 0
  bytes := pushU8 bytes 1
  bytes := bytes ++ ByteArray.mk #[0,255,0,0,0]
  bytes := pushU16LE bytes 0
  bytes := pushU32LE bytes mask
  for value in #[hn,hx,an,ax] do bytes := pushF32LE bytes value
  return bytes

private def testExtendedMedia : IO Unit := do
  for (query,want) in #[
      ("(height > -2px)", ({minHeight:=some (-2.0),minHeightStrict:=true}:MediaCond)),
      ("(20px <= height < 40px)", {minHeight:=some 20,maxHeight:=some 40,maxHeightStrict:=true}),
      ("(height: 40px)", {minHeight:=some 40,maxHeight:=some 40}),
      ("(width = 100px)", {min:=some 100,max:=some 100}),
      ("(width: 0)", {min:=some 0,max:=some 0}),
      ("(height > -0)", {minHeight:=some 0,minHeightStrict:=true}),
      ("(4/3 < aspect-ratio <= 16/9)", {minAspect:=some (4/3),maxAspect:=some (16/9),minAspectStrict:=true}),
      ("(aspect-ratio: 0)", {minAspect:=some 0,maxAspect:=some 0}),
      ("not (orientation: portrait)", {landscape:=true}),
      ("not (height > -2px)", {maxHeight:=some (-2),maxHeightStrict:=false}),
      ("not all and (width >= 640px)", {max:=some 640,maxStrict:=true}),
      ("not (aspect-ratio < 1/2)", {minAspect:=some 0.5})] do
    assertEq (CssParser.parseMedia query) (some want) s!"extended media {query}"
  for query in #["(aspect-ratio: 1/0)","(aspect-ratio: -1/2)","(height > calc(2px))", "not (height: 2px)",
      "not all and (height>2px) and (width>2px)","(2px < height > 1px)","(height > 1vh)",
      "(width:12)","(height>12)","(height:12 px)","(width:12/**/px)"] do
    assertCond (CssParser.parseMedia query).isNone s!"unsupported/invalid media gate {query}"
  let a : MediaCond := {minHeight:=some 20,minHeightStrict:=true,maxAspect:=some 2}
  let b : MediaCond := {minHeight:=some 20,maxAspect:=some 2,maxAspectStrict:=true}
  let joined := CssParser.mediaAnd a b
  assertCond (joined.minHeightStrict && joined.maxAspectStrict) "equal-bound conjunction ORs strictness"
  assertCond (CssParser.mediaAnd {min:=some 600.000001,minStrict:=true} {min:=some 600.000002}).minStrict "f32 equal bounds retain strictness"
  let valid := mediaWireFixture (1+256+64) (-2) 0 0 0
  let decoded ← match LpCss.decode valid with
    | .ok d => pure d | .error e => throw <| IO.userError e.toString
  assertEq decoded.flags 64 "flag64 decoded"
  assertEq decoded.rules[0]!.media.minHeight (some (-2)) "negative height retained"
  assertCond (decoded.rules[0]!.media.minStrict && decoded.rules[0]!.media.minHeightStrict) "strict bits decoded"
  assertCond (match LpCss.verify valid decoded.rules with | .ok _ => true | _ => false) "extended bounds roundtrip"
  for bytes in #[mediaWireFixture 0x1000 0 0 0 0,mediaWireFixture 256 0 0 0 0,
      mediaWireFixture 64 0 0 0 0 0,mediaWireFixture 0 1 0 0 0,mediaWireFixture 16 0 0 (-1) 0,
      valid.extract 0 (valid.size-1),valid.push 0] do
    assertCond (match LpCss.decode bytes with | .error _ => true | _ => false) "malformed extended media rejected"
  let nonfinite := mediaWireFixture 1 (Ffi.bitsToF32 0x7F800000) 0 0 0
  assertCond (match LpCss.decode nonfinite with | .error _ => true | _ => false) "infinite bounds refused"
  let noTable := (mediaWireFixture 0 0 0 0 0).extract 0 (valid.size-20)
  let noTable := noTable.set! 6 0
  let legacy ← match LpCss.decode noTable with
    | .ok d => pure d | .error e => throw <| IO.userError e.toString
  let legacyBytes ← match LpCss.encode legacy.rules with
    | .ok bytes => pure bytes | .error e => throw <| IO.userError e.toString
  assertCond (legacyBytes == noTable) "legacy rule byte layout unchanged"
  let badRule := {decoded.rules[0]! with media := {minHeightStrict:=true}}
  assertCond (match LpCss.encode #[badRule] with | .error _ => true | _ => false) "writer rejects missing strict presence"
  let css := "@media (height>10px) { @media (height>=10px) { .a {color:red} } } @media (orientation:portrait), (aspect-ratio=1/1) { .b {color:blue} }"
  let sheet ← match CssParser.parseGlobal css "extended.css" with
    | .ok sh => pure sh | .error e => throw <| IO.userError e.toString
  let flat := CssParser.flattenAll #[sheet]
  assertEq flat.rules.size 3 "nested conjunction and alternatives retained"
  assertCond flat.rules[0]!.media.minHeightStrict "nested equal inclusive bound cannot weaken strict"

/-! ## 2. Utilities Unit Tests -/

private def testUtilitiesResolveAndExpanded : IO Unit := do
  let u := (Utilities.resolve "md:grid-cols-3").get!
  assertEq (u.screen, u.decls) (some "md", #[("grid-template-columns", "repeat(3, minmax(0, 1fr))")]) "md:grid-cols-3"
  assertEq ((Utilities.resolve "p-4").get!).decls #[("padding", "1rem")] "p-4"
  assertEq ((Utilities.resolve "px-2.5").get!).decls #[("padding-left", "0.625rem"), ("padding-right", "0.625rem")] "px-2.5"
  assertEq ((Utilities.resolve "hover:bg-slate-100").get!).decls #[("background-color", "#f1f5f9")] "hover:bg-slate-100"
  assertEq ((Utilities.resolve "bg-surface" #["surface"]).get!).decls #[("background-color", "var(--color-surface)")] "bg-surface"

  -- Expanded utilities
  assertCond (Utilities.resolve "aspect-video").isSome "aspect-video"
  assertCond (Utilities.resolve "aspect-[16/10]").isSome "aspect-[16/10]"
  assertCond (Utilities.resolve "appearance-none").isSome "appearance-none"
  assertCond (Utilities.resolve "grid-flow-row-dense").isSome "grid-flow-row-dense"
  assertCond (Utilities.resolve "row-span-2").isSome "row-span-2"
  assertCond (Utilities.resolve "place-content-between").isSome "place-content-between"
  assertCond (Utilities.resolve "justify-items-center").isSome "justify-items-center"
  assertCond (Utilities.resolve "justify-self-end").isSome "justify-self-end"
  assertCond (Utilities.resolve "outline-none").isSome "outline-none"
  assertEq ((Utilities.resolve "w-[calc(100%-2rem)]").get!).decls #[("width", "calc(100% - 2rem)")] "w-[calc(100%-2rem)]"
  assertCond (Utilities.resolve "p-[clamp(8px,2vw,24px)]").isSome "p-[clamp(8px,2vw,24px)]"

  for bad in #["typo-nonexistent-class", "grid-cols-13", "p-[foo]", "nope:flex", "text-blurple-500"] do
    assertCond (Utilities.resolve bad).isNone s!"expected none for {bad}"

private def testUtilitiesOrderAndMedia : IO Unit := do
  let (text, _) := Utilities.css #["md:grid-cols-3", "grid-cols-1", "px-2", "p-4"]
  let i1 := (indexOfSub? text ".grid-cols-1").get!
  let i2 := (indexOfSub? text "@media (min-width: 768px)").get!
  assertCond (i1 < i2) ".grid-cols-1 before @media"
  let ip4 := (indexOfSub? text ".p-4").get!
  let ipx2 := (indexOfSub? text ".px-2").get!
  assertCond (ip4 < ipx2) ".p-4 before .px-2"
  let sh ← match CssParser.parseGlobal text "<u>" "" (0, "") "utilities" with
    | .ok s => pure s
    | .error e => throw <| IO.userError e.toString
  let flat := CssParser.flattenAll #[sh]
  let mdRules := flat.rules.filter (fun r => r.media.min == some 768.0)
  assertCond (!mdRules.isEmpty) "expected md rule"
  assertEq mdRules[0]!.chain[0]!.classes #["md:grid-cols-3"] "md:grid-cols-3 class"

/-! ## 3. `.lp` TSX & Source Map Unit Tests -/

private def mockSheet : Sheet := {
  path := "S.css"
  kind := "local"
  nodes := #[]
  exports := #[("card", "M_card_abc123"), ("card-title", "M_card-title_abc123"), ("notes", "M_notes_abc123")]
}

private def lowerMock (text : String) (precheck : Bool := true) : IO LpResult :=
  let globals := #["flex", "gap-2", "btn", "grid"]
  LpTsx.lower text "T.lp" (fun _ _ => pure (.ok mockSheet)) (some globals) precheck none "T"

private def testTsxLoweringAndSourceMaps : IO Unit := do
  let staticSrc := "import X\nimport Y\n/-! Module docs. -/\ndef a := <div />\ndef b := <div />\n"
  let staticRes ← lowerMock staticSrc
  assertEq staticRes.diagnostics.size 0 "empty semantic containers lower without diagnostics"
  assertEq ((staticRes.lean.splitOn "content := (.container ViewApi.ContainerTag.div)").length - 1) 2 "both semantic containers retained"
  assertCond (!(containsSub staticRes.lean "_lp_ns_")) "no separately hoisted NodeStyle authority"
  assertCond (containsSub staticRes.lean "import Y import LakeportStyle") "framework import follows source imports"
  let mappedStatic ← lowerMock "import X\nimport Y\n/-! Docs. -/\ndef a := <div class=\"flex\" />\n"
  let mappedLine := (mappedStatic.lean.splitOn "\n")[3]!
  let mappedCol := (indexOfSub? mappedLine "AppCss.«flex»").get!
  assertEq (LpTsx.mapPosition0 mappedStatic.segments 4 mappedCol) (4, 22) "inline semantic presentation source mapping"
  -- JSX text whitespace & entity handling
  let rTxt ← lowerMock "import X\ndef a := <p>\n   Hello\n   world  \n  </p>\ndef b := <p>Tom &amp; Jerry</p>\n"
  assertCond (containsSub rTxt.lean "\"Hello world\"") "JSX collapsed whitespace"
  assertCond (containsSub rTxt.lean "\"Tom & Jerry\"") "JSX &amp; entity"

  -- Lowering shapes & exact line count preservation
  let src := "import X\nimport_css S from \"./S.css\"\nnamespace T\n" ++
    "def v (xs : List Nat) (e : Nat) : StyledView Nat Unit :=\n" ++
    "  <div class=\"flex gap-2\"\n       data-x={e}>\n" ++
    "    {xs.map fun n => <span key={n} class={S.cardTitle}>{n}</span>}\n" ++
    "    <button class=\"btn\" onClick={e} disabled={e > 3}>Go →</button>\n" ++
    "    <input label=\"Name\" value={\"\"} field={()} placeholder=\"Your name…\" />\n" ++
    "  </div>\nend T\n"
  let r ← lowerMock src
  assertEq r.diagnostics.size 0 "zero diagnostics on valid TSX"
  let beforeFooter := (r.lean.splitOn "\n/- Generated")[0]!
  assertEq ((beforeFooter.splitOn "\n").length) ((src.splitOn "\n").length) "preserved line count"
  for frag in #[
    "LakeportStyle.element", "AppCss.«flex»", "AppCss.«gap-2»",
    "LakeportStyle.keyed (n)", "content := .button", "enabled := !((e > 3))",
    "placeholder := \"Your name…\"", "dataAttrs := LakeportStyle.attrList [(\"x\", LakeportStyle.ToAttr.toAttr (e))]",
    "private def S.«cardTitle»", "private def AppCss.«btn»", "import LakeportStyle"
  ] do
    assertCond (containsSub r.lean frag) s!"missing fragment: {frag}"
  assertEq (r.globalClasses.map (·.1)) #["flex", "gap-2", "btn"] "globalClasses order"

  -- Source map exact columns
  let smSrc := "import X\ndef f : StyledView Nat Unit :=\n  <div class=\"flex grid\" data-test={foo}>{ foo }</div>\n"
  let smRes ← lowerMock smSrc
  let genLine3 := (smRes.lean.splitOn "\n")[2]!
  let srcLine3 := (smSrc.splitOn "\n")[2]!
  let colGrid0 := (indexOfSub? genLine3 "AppCss.«grid»").get!
  let wantGrid1 := (indexOfSub? srcLine3 "grid").get! + 1
  assertEq (LpTsx.mapPosition0 smRes.segments 3 colGrid0) (3, wantGrid1) "source map AppCss.«grid»"
  let colFoo0 := (indexOfSub? genLine3 "foo").get!
  let wantFoo1 := (indexOfSub? srcLine3 "foo").get! + 1
  assertEq (LpTsx.mapPosition0 smRes.segments 3 colFoo0) (3, wantFoo1) "source map foo"

  -- Precheck positions & --no-precheck Lean fallback
  let preSrc := "import X\nimport_css S from \"./S.css\"\ndef f : StyledView Nat Unit :=\n  <div class=\"flex typo-x\">{S.doesNotExist}</div>\n"
  let preRes ← lowerMock preSrc true
  let preLine4 := (preSrc.splitOn "\n")[3]!
  let wantTypoCol := (indexOfSub? preLine4 "typo-x").get! + 1
  let wantLocalCol := (indexOfSub? preLine4 "S.doesNotExist").get! + 1
  assertCond (preRes.diagnostics.any (fun d => d.line == 4 && d.col == wantTypoCol && d.code == "css-global")) "css-global pos"
  assertCond (preRes.diagnostics.any (fun d => d.line == 4 && d.col == wantLocalCol && d.code == "css-local")) "css-local pos"

  let noPre ← lowerMock preSrc false
  assertEq noPre.diagnostics.size 0 "--no-precheck zero tsx diags"
  assertCond (containsSub noPre.lean "AppCss.«typo-x»") "emits AppCss.«typo-x»"
  assertCond (!(containsSub noPre.lean "private def AppCss.«typo-x»")) "omits private def AppCss.«typo-x»"

  -- cx, tw, comparisons, and component errors
  let cxRes ← lowerMock "import X\ndef c := cx [S.card, \"flex gap-2\"]\ndef d := tw \"btn\"\ndef e := [\"flex\"]\n"
  assertCond (containsSub cxRes.lean "cx [S.card, (LakeportStyle.cx [AppCss.«flex», AppCss.«gap-2»])]") "cx lowering"
  assertCond (containsSub cxRes.lean "def d := (LakeportStyle.cx [AppCss.«btn»])") "tw lowering"
  assertCond (containsSub cxRes.lean "def e := [\"flex\"]") "ordinary string untouched"

  let cmpRes ← lowerMock "import X\ndef a (x y : Nat) := x < y && x<y && (x) < y\ndef b (x y : Nat) := decide (x <y)\n"
  assertEq cmpRes.diagnostics.size 0 "comparisons are not tsx"
  assertCond (containsSub cmpRes.lean "x < y && x<y && (x) < y") "comparison preserved"
  assertCond (containsSub cmpRes.lean "decide (x <y)") "x <y preserved"

  let compRes ← lowerMock "import X\ndef f := <Badge key={1} label=\"x\" tone={t}><span>a</span></Badge>\n"
  assertCond (containsSub compRes.lean "(LakeportStyle.keyed (1) (Badge (label := \"x\") (tone := (t)) (children := LakeportStyle.Slots.mk [") "Component lowering"

  let goodId ← lowerMock "import X\ndef f := <div onClick={e} id=\"x\">a</div>\n"
  assertCond (!(goodId.diagnostics.any (fun d => containsSub d.message "onClick"))) "onClick on containers is supported"
  assertCond (containsSub goodId.lean "bindings := .ofList [⟨.click, (e)⟩]") "container event binding"
  assertCond (containsSub goodId.lean "id := some \"x\"") "id lowers into a11y"
  let nestedButton ← lowerMock "import X\ndef f := <button onClick={e}><span>Save</span><svg><path d=\"M0 0\"/></svg></button>\n"
  assertCond nestedButton.diagnostics.isEmpty "buttons accept element children"
  let events ← lowerMock "import X\ndef f := <div onPointerDown={p} onKeyDown={k} onFocus={f} onScroll={s}/>\n"
  assertCond events.diagnostics.isEmpty "typed pointer/key/focus/scroll bindings on containers"
  for kind in #["pointerDown", "keyDown", "focus", "scroll"] do
    assertCond (containsSub events.lean ("⟨." ++ kind ++ ",")) s!"missing event binding: {kind}"
  let badAttr ← lowerMock "import X\ndef f := <div bogusAttr=\"x\">a</div>\n"
  assertCond (badAttr.diagnostics.any (fun d => containsSub d.message "unsupported attribute bogusAttr")) "unsupported attribute error"

  let badTag ← lowerMock "import X\ndef f := <marquee/>\n"
  assertCond (!badTag.diagnostics.isEmpty) "<marquee/> rejected"

private def testDesktopVariantNormalization : IO Unit := do
  assertEq (Project.normalizeVariantTarget "macos") "desktop" "macos -> desktop"
  assertEq (Project.normalizeVariantTarget "linux") "desktop" "linux -> desktop"
  assertEq (Project.normalizeVariantTarget "ios") "ios" "ios -> ios"

/-! Plugin manifests are package dependencies, so exercise parsing and the actual loader,
including diamond reuse, scoped resolution and duplicate registrations from distinct roots. -/
private def testPluginManifestAndDiscovery (workRoot : System.FilePath) : IO Unit := do
  let cfgPath : System.FilePath := "/fixture/lakefile.toml"
  let parsePlugin (fields : List (String × Lean.Json)) :=
    Project.parseLakeportConfig cfgPath <| Lean.Json.mkObj [
      ("lakeport", Lean.Json.mkObj [("plugin", Lean.Json.mkObj (("id", .str "dev.test.plugin") :: fields))])
    ]
  for path in #["../escape.swift", "/escape.swift", "a/../escape.swift", "C:/escape.swift", "a\\escape.swift", ""] do
    match parsePlugin [("iosSwift", .arr #[.str path])] with
    | .error _ => pure ()
    | .ok _ => throw <| IO.userError s!"unsafe plugin source path accepted: {path}"
  match parsePlugin [("webModule", .str "native/web/plugin..v2.mjs")] with
  | .ok cfg => assertEq (cfg.plugin.bind (·.webModule)) (some "native/web/plugin..v2.mjs") "dotted filename is relative"
  | .error e => throw <| IO.userError e.toString
  for cls in #["", ".Missing", "x..Missing", "x/Bad", "x.1Bad", "x.\"Bad"] do
    match parsePlugin [("androidApplicationClass", .str cls)] with
    | .error _ => pure ()
    | .ok _ => throw <| IO.userError s!"invalid Application class accepted: {cls}"
  match parsePlugin [("androidClasses", .arr #[.num 1])] with
  | .error _ => pure ()
  | .ok _ => throw <| IO.userError "non-string plugin class accepted"

  let fixture := workRoot / "plugin-discovery"
  let writePkg (dir name tail : String) : IO Unit := do
    IO.FS.createDirAll (fixture / dir)
    IO.FS.writeFile (fixture / dir / "lakefile.toml") s!"name = \"{name}\"\n{tail}"
  let requirePkg (name path : String) := s!"[[require]]\nname = \"{name}\"\npath = \"{path}\"\n"
  writePkg "plugin" "fixture-plugin" "[lakeport.plugin]\nid = \"dev.test.fixture\"\nandroidJava = [\"native/Plugin.java\"]\nandroidClasses = [\"dev.test.Plugin\"]\nandroidPermissions = [\"android.permission.CAMERA\"]\niosSwift = [\"native/Plugin.swift\"]\niosRegisterExprs = [\"Plugin.register()\"]\niosFrameworks = [\"weak:FoundationModels\"]\nlinuxC = [\"native/plugin.c\"]\nlinuxInitSymbols = [\"plugin_register\"]\nwindowsCpp = [\"native/plugin.cpp\"]\nwindowsLibs = [\"-lfoo\"]\n"
  writePkg "left" "left" (requirePkg "fixture-plugin" "../plugin")
  writePkg "right" "right" (requirePkg "fixture-plugin" "../plugin/.")
  writePkg "unconsumed" "unconsumed" "[lakeport.plugin]\nid = \"dev.test.unconsumed\"\n"
  writePkg "app" "app" (requirePkg "left" "../left" ++ requirePkg "right" "../right")
  let loadOk (root : System.FilePath) : IO Package := do
    match ← Project.loadPackage root with
    | .ok pkg => pure pkg
    | .error e => throw <| IO.userError e.toString
  let pkg ← loadOk (fixture / "app")
  let plugins := Project.discoverPlugins pkg
  assertEq (plugins.map (·.id)) #["dev.test.fixture"] "diamond plugin registered exactly once; unused sibling excluded"
  let pl := plugins[0]!
  assertEq pl.pkgRoot (← Project.resolvePath (fixture / "plugin")) "plugin source root"
  assertEq pl.androidClasses #["dev.test.Plugin"] "Android reflective registration"
  assertEq pl.androidPermissions #["android.permission.CAMERA"] "Android permissions"
  assertEq pl.iosRegisterExprs #["Plugin.register()"] "Swift registration"
  assertEq pl.iosFrameworks #["weak:FoundationModels"] "weak Apple framework"
  assertEq pl.linuxInitSymbols #["plugin_register"] "Linux registration"
  assertEq pl.windowsLibs #["-lfoo"] "Windows linkage"

  writePkg "duplicate" "duplicate" "[lakeport.plugin]\nid = \"dev.test.fixture\"\n"
  writePkg "app" "app" (requirePkg "left" "../left" ++ requirePkg "duplicate" "../duplicate")
  match ← Project.loadPackage (fixture / "app") with
  | .ok _ => throw <| IO.userError "duplicate plugin ID was silently accepted"
  | .error e =>
    assertCond (containsSub e.toString "duplicate plugin id 'dev.test.fixture'") "duplicate ID diagnostic"
    assertCond (containsSub e.toString "/plugin/lakefile.toml" && containsSub e.toString "/duplicate/lakefile.toml") "both conflicting manifest paths"

  -- A local scoped installation takes precedence over the bundled package directory.
  writePkg "scoped/lakeport_modules/@lakeport/fixture" "lakeport-plugin-fixture" "[lakeport.plugin]\nid = \"dev.test.scoped\"\n"
  writePkg "scoped" "scoped" "[[require]]\nname = \"@lakeport/fixture\"\n"
  assertEq ((Project.discoverPlugins (← loadOk (fixture / "scoped"))).map (·.id)) #["dev.test.scoped"] "offline scoped dependency resolution"

private def testPluginWebStaging (workRoot : System.FilePath) : IO Unit := do
  let root := workRoot / "plugin-web"
  let source := root / "package/native/web"
  let dist := root / "dist"
  IO.FS.createDirAll (source / "nested")
  IO.FS.writeFile (source / "plugin.mjs")
    "import { answer } from './nested/helper.mjs'; export default { id: 'dev.test.web', answer, asset: new URL('./asset.txt', import.meta.url) };\n"
  IO.FS.writeFile (source / "nested/helper.mjs") "export const answer = 42;\n"
  IO.FS.writeFile (source / "asset.txt") "plugin asset"
  let pl : PluginConfig := { id := "dev.test.web", pkgRoot := root / "package", webModule := some "native/web/plugin.mjs" }
  let modules ← Project.stageWebPlugins #[pl] dist
  let moduleRel ← match modules[0]!.getObjValAs? String "module" with
    | .ok p => pure p
    | .error e => throw <| IO.userError e
  assertCond (moduleRel.startsWith "/plugins/") "plugin public URL is rooted at the deployment, including on nested routes"
  let res ← IO.Process.output {
    cmd := "node", args := #["--input-type=module", "-e",
      "import { pathToFileURL } from 'node:url'; import { readFile } from 'node:fs/promises'; const p = (await import(pathToFileURL(process.argv[1]))).default; if(p.answer !== 42 || await readFile(p.asset, 'utf8') !== 'plugin asset') process.exit(1);",
      (dist / strDrop moduleRel 1).toString]
  }
  assertCond (res.exitCode == 0) s!"staged relative imports/assets failed: {res.stderr}"
  let noModules ← Project.stageWebPlugins #[] dist
  assertCond (noModules.isEmpty && !(← (dist / "plugins").pathExists)) "removed dependency leaves no stale public plugin resources"
  let link ← IO.Process.output { cmd := "ln", args := #["-s", "/etc/hostname", (source / "outside.txt").toString] }
  assertCond (link.exitCode == 0) "create web symlink fixture"
  let rejected ← try
      let _ ← Project.stageWebPlugins #[pl] dist
      pure false
    catch e => pure (containsSub e.toString "symlink is unsupported")
  assertCond rejected "web staging must not publish symlink targets"

private def testTransportsMediaPluginsNodeSuite : IO Unit := do
  let _ ← Toolchain.ensureInputs
  let testFile := Toolchain.cliDir / "tests/transports_media_plugins.test.mjs"
  let res ← IO.Process.output {
    cmd := "bash"
    args := #[(Toolchain.cliDir / "tests/run_web_fixture_units.sh").toString, testFile.toString]
    cwd := some Toolchain.repoDir
    env := ← Toolchain.buildEnv
  }
  assertCond (res.exitCode == 0) s!"transports_media_plugins.test.mjs failed:\n{res.stdout}\n{res.stderr}"

/-! ## 4. HMR Replay, Host Effects, and Current Runtime Boundary Tests -/

private def testHmrAndEffectsNodeSuite : IO Unit := do
  let _ ← Toolchain.ensureInputs
  let hmrTest := Toolchain.cliDir / "tests/hmr_effects.test.mjs"
  assertCond (← hmrTest.pathExists) s!"missing {hmrTest}"
  let envVars ← Toolchain.buildEnv
  let res ← IO.Process.output {
    cmd := "bash"
    args := #[(Toolchain.cliDir / "tests/run_web_fixture_units.sh").toString,
      hmrTest.toString, (Toolchain.cliDir / "tests/typed_elements.test.mjs").toString]
    cwd := some Toolchain.repoDir
    env := envVars
  }
  assertCond (res.exitCode == 0) s!"hmr_effects.test.mjs failed:\n{res.stdout}\n{res.stderr}"

/-- Doc 145: SSG pre-render (multi-entry slices, manifest, determinism), in-place hydration with
pre-hydration edit replay, zero-JS static-only pages, SVG namespace rendering and the pointer drag ghost.
Real-Wasm cases build a current task-local Workspace SPA distribution unless
LAKEPORT_SSG_REAL_DIST explicitly selects one. Build failure is never skipped. -/
private def testSsgSvgReleaseNodeSuite : IO Unit := do
  let _ ← Toolchain.ensureInputs
  let ssgTest := Toolchain.cliDir / "tests/ssg_svg_release.test.mjs"
  assertCond (← ssgTest.pathExists) s!"missing {ssgTest}"
  let mut envVars ← Toolchain.buildEnv
  if (← IO.getEnv "LAKEPORT_SSG_REAL_DIST").isNone then
    let owner ← IO.Process.getPID
    let now ← Ffi.nowMs
    let fresh := (← Toolchain.getTaskDir) / "tests" / s!"ssg-spa-{owner}-{now}"
    let project ← makeTestProject fresh "source"
    let distribution := fresh / "web"
    match ← Build.buildWeb project (some distribution) true false (some "spa") with
    | .ok _ => pure ()
    | .error error => throw <| IO.userError s!"current real SSG fixture build failed: {error}"
    envVars := envVars.push ("LAKEPORT_SSG_REAL_DIST", some distribution.toString)
  let res ← IO.Process.output {
    cmd := "bash"
    args := #[(Toolchain.cliDir / "tests/run_web_fixture_units.sh").toString, ssgTest.toString]
    cwd := some Toolchain.repoDir
    env := envVars
  }
  assertCond (res.exitCode == 0) s!"ssg_svg_release.test.mjs failed:\n{res.stdout}\n{res.stderr}"

private def testRuntimeBoundary : IO Unit := do
  let script := Toolchain.webPkgDir / "tests-instance/run.sh"
  let res ← IO.Process.output {
    cmd := "bash"
    args := #[script.toString]
    cwd := some Toolchain.repoDir
    env := ← Toolchain.buildEnv #[("LAKEPORT_LEAN_TC", some Toolchain.leanTcDir.toString)]
  }
  assertCond (res.exitCode == 0) s!"current native runtime boundary failed:\n{res.stdout}\n{res.stderr}"

/-- Execute the actual C filesystem/HTTP/ZIP boundary with plain and sanitizer
    runners. Keep its artifacts outside temporary test-project cleanup. -/
private def testCliIOBoundary (evidenceDir : System.FilePath) : IO Unit := do
  let attempt ← Ffi.nowMs
  let output := evidenceDir / s!"cli-io-bounds-{attempt}"
  let script := Toolchain.repoDir / "tests/cli-io-bounds/run.sh"
  let res ← IO.Process.output {
    cmd := "bash"
    args := #[script.toString]
    cwd := some Toolchain.repoDir
    env := ← Toolchain.buildEnv #[
      ("LAKEPORT_LEAN_TC", some Toolchain.leanTcDir.toString),
      ("LAKEPORT_CLI_IO_TASK", some output.toString)]
  }
  assertCond (res.exitCode == 0) s!"CLI I/O boundary failed:\n{res.stdout}\n{res.stderr}"

/-! ## 5. Full Compiler Integration Tests (`examples/workspace-board` + `ui-kit`) -/

private def testExternalPackageAndNegatives (workRoot : System.FilePath) : IO Unit := do
  -- 1. External package `../ui-kit`
  let proj ← makeTestProject workRoot "external"
  let chk ← match ← Build.checkProject proj "web" true true with
    | .ok r => pure r
    | .error e => throw <| IO.userError s!"external package check failed: {e}"
  let bdir := proj / ".lakeport/build/web"
  for rel in #["olean/UiKit/Badge.olean", "c/UiKit.Badge.c", "olean/Components/TaskCard.olean"] do
    assertCond (← (bdir / rel).pathExists) s!"expected {rel}"
  let h6 := strTake (Ffi.sha256Str "ui-kit/UiKit/Badge.css") 6
  let flatCls := s!"UiKit_Badge_badge_{h6}"
  let bcss ← IO.FS.readFile (bdir / "css/bundle.css")
  assertCond (containsSub bcss ("." ++ flatCls ++ " {")) "scoped UiKit class in bundle.css"
  let dec ← match ← LpCss.read (bdir / "css/bundle.lpcss") with
    | .ok d => pure d
    | .error e => throw <| IO.userError e.toString
  assertCond (dec.strings.contains flatCls) "scoped UiKit class in bundle.lpcss strings"
  assertCond (dec.rules.any (fun r => r.chain.any (fun c => c.classes.contains flatCls))) "scoped UiKit class in bundle.lpcss rules"
  let ctext ← IO.FS.readFile (bdir / "c/UiKit.Badge.c")
  assertCond (containsSub ctext flatCls) "scoped UiKit class in UiKit.Badge.c"
  let _ := chk

  -- Helper for negative cases (both precheck and --no-precheck Lean-only!) reusing warm SDK/dep oleans
  let runNegCase (caseName relFile oldS newS expectPre expectLean : String) (colOff : Nat := 0) : IO Unit := do
    let targetFile := proj / relFile
    let origText ← IO.FS.readFile targetFile
    for (mode, pre) in #[("precheck", true), ("lean-only", false)] do
      IO.FS.writeFile targetFile origText
      let (ln, c0) ← editOnce targetFile oldS newS
      let wantCol := c0 + colOff
      let res ← Build.checkProject proj "web" pre true
      IO.FS.writeFile targetFile origText
      match res with
      | .ok _ => throw <| IO.userError s!"{caseName} ({mode}) unexpectedly succeeded"
      | .error (.buildFailed diags _) =>
        let expectMsg := if pre then expectPre else expectLean
        let matchedPos := diags.any fun d =>
          d.file.endsWith relFile && d.line == ln && d.col == wantCol && containsSub d.message expectMsg
        if !matchedPos then
          let formatted := "\n".intercalate (diags.toList.map Diag.format)
          throw <| IO.userError s!"{caseName} ({mode}) expected {relFile}:{ln}:{wantCol} containing '{expectMsg}', got:\n{formatted}"
      | .error e =>
        throw <| IO.userError s!"{caseName} ({mode}) unexpected error: {e}"

  -- 2. Negative global class
  runNegCase "neg-global" "src/Components/TaskCard.lp"
    "<div class={TaskCardCss.top}>"
    "<div class=\"flex typo-nonexistent-class\">"
    "unknown CSS class \"typo-nonexistent-class\""
    "Unknown identifier `AppCss.«typo-nonexistent-class»`"
    ("<div class=\"flex ".length)

  -- 3. Negative local class
  runNegCase "neg-local" "src/Components/TaskCard.lp"
    "<p class={TaskCardCss.notes}>"
    "<p class={TaskCardCss.doesNotExist}>"
    "unknown local CSS class TaskCardCss.doesNotExist"
    "Unknown identifier `TaskCardCss.doesNotExist`"
    ("<p class={".length)

  -- 4. Negative missing `key=` on mapped list (restore TaskCard.olean first via 1s re-check, then mutate App.lp)
  let _ ← Build.checkProject proj "web" true true
  let appFile := proj / "src/App.lp"
  let origApp ← IO.FS.readFile appFile
  let (kLine, kCol) ← editOnce appFile
    "{cards.map fun t => <TaskCard key={t.id} task={t}"
    "{cards.map fun t => <TaskCard task={t}"
  let keyRes ← Build.checkProject proj "web" true true
  IO.FS.writeFile appFile origApp
  match keyRes with
  | .ok _ => throw <| IO.userError "neg-key unexpectedly succeeded"
  | .error (.buildFailed diags _) =>
    let okKey := diags.any fun d =>
      d.file.endsWith "src/App.lp" && d.line == kLine && d.col == kCol &&
      containsSub d.message "a mapped list of elements needs key={…}"
    if !okKey then
      let formatted := "\n".intercalate (diags.toList.map Diag.format)
      throw <| IO.userError s!"neg-key expected src/App.lp:{kLine}:{kCol} with key hint, got:\n{formatted}"
  | .error e => throw <| IO.userError s!"neg-key unexpected error: {e}"

/-- Missing application code must fail before toolchain probing or artifact publication. -/
private def testNativePackagingRequiresApp (workRoot : System.FilePath) : IO Unit := do
  let outApk := workRoot / "must-not-exist.apk"
  let outApp := workRoot / "must-not-exist.app"
  for (label, action) in #[
    ("Android", ApkPackager.packageApk {
      appName := "missing", applicationId := "dev.test.missing", title := "Missing",
      lpcss := workRoot / "absent.lpcss", outApk }),
    ("iOS", IosPackager.packageIosSimApp {
      appName := "missing", bundleId := "dev.test.missing", title := "Missing",
      lpcss := workRoot / "absent.lpcss", outApp })] do
    let error ← try
      let _ ← action
      pure ""
    catch e => pure e.toString
    assertCond (containsSub error "application packaging requires generatedCDir")
      s!"{label} must reject missing application code before inspecting SDKs: {error}"
  assertCond (!(← outApk.pathExists) && !(← outApp.pathExists))
    "missing application code must not publish a fixture artifact"

/-- Header edits must invalidate object reuse; a corrupted cached object must never link. -/
private def testObjectCacheInputs (workRoot : System.FilePath) : IO Unit := do
  let dir := workRoot / "object-cache-inputs"
  let cache := dir / "objects"
  IO.FS.createDirAll dir
  let source := dir / "probe.c"
  let header := dir / "value.h"
  IO.FS.writeFile source "#include \"value.h\"\nint probe(void) { return LAKEPORT_PROBE; }\n"
  IO.FS.writeFile header "#define LAKEPORT_PROBE 7\n"
  let _ ← Toolchain.ensureInputs
  let flags ← Toolchain.strictShimFlags
  let jobs : Array Build.ObjJob := #[{ name := "probe", src := source, flags }]
  let compile := fun _ : Unit => Build.compileObjectsCached cache "cache-input-test" jobs (fun _ => pure ())
  let first ← match ← compile () with
    | .ok result => pure result
    | .error error => throw <| IO.userError (reprStr error)
  assertEq first.misses 1 "initial cache miss"
  let second ← match ← compile () with
    | .ok result => pure result
    | .error error => throw <| IO.userError (reprStr error)
  assertEq second.hits 1 "unchanged preprocessed input hits"
  let sourceHash ← Ffi.sha256File source.toString
  IO.FS.writeFile header "#define LAKEPORT_PROBE 9\n"
  let changed ← match ← compile () with
    | .ok result => pure result
    | .error error => throw <| IO.userError (reprStr error)
  assertEq (← Ffi.sha256File source.toString) sourceHash "outer C file stayed identical"
  assertEq changed.misses 1 "included header invalidates key"
  assertCond (first.objects[0]! != changed.objects[0]!) "header changes select a new object"
  let wasm := dir / "probe.wasm"
  let linked ← Toolchain.runEm Toolchain.emccBin #[changed.objects[0]!.toString,
    "-sSTANDALONE_WASM=1", "--no-entry", "-Wl,--export=probe", "-o", wasm.toString]
  assertEq linked.exitCode 0 ("link changed-header specimen: " ++ linked.stderr)
  let script := dir / "probe.cjs"
  IO.FS.writeFile script "const fs=require('fs'); WebAssembly.instantiate(fs.readFileSync(process.argv[2]), {wasi_snapshot_preview1:{proc_exit(c){throw new Error(String(c));}}}).then(({instance})=>{if(instance.exports.probe()!==9)throw new Error('stale header result');}).catch(e=>{console.error(e);process.exitCode=1;});\n"
  let executed ← IO.Process.output { cmd := "node", args := #[script.toString, wasm.toString] }
  assertEq executed.exitCode 0 ("execute changed-header Wasm: " ++ executed.stderr)
  IO.FS.writeBinFile changed.objects[0]! (ByteArray.mk #[0, 1, 2, 3])
  match ← compile () with
  | .ok _ => throw <| IO.userError "corrupted cached object was accepted"
  | .error (.buildFailed diagnostics _) =>
    assertCond (diagnostics.any (fun d => d.code == "object-tamper")) "tamper gets an explicit diagnostic"
  | .error error => throw <| IO.userError ("wrong tamper refusal: " ++ reprStr error)

private def testSchedulerBudgetSettlingAndLocks (workRoot : System.FilePath) : IO Unit := do
  let dir := workRoot / "scheduler-settling"
  let tmpDir := dir / "tmp"
  IO.FS.createDirAll tmpDir

  -- 1. `runBatchSettled` inside `Toolchain.withCompileLocksUsing`: failing-first + slow-second
  -- proves every launched worker settles BEFORE return/lock release, preserving root error.
  let slowDoneFile := dir / "slow_done.txt"
  let lockHeldFile := dir / "lock_held.txt"
  let primaryLock := (dir / "test-pure-compile.lock").toString
  let secondaryLock := (dir / "test-lean-build.lock").toString
  let hasFlock := (← IO.Process.output { cmd := "sh", args := #["-c", "command -v flock >/dev/null 2>&1"] }).exitCode == 0

  let settledRes ← Toolchain.withCompileLocksUsing #[primaryLock, secondaryLock] "/usr/bin/flock" "/usr/bin/timeout" do
    WasmCache.runBatchSettled #[("fast-fail", true), ("slow-ok", false)] fun (name, shouldFail) => do
      if shouldFail then
        throw <| IO.userError s!"root-failure-{name}"
      else
        let probeCmd :=
          if hasFlock then
            "sleep 0.35; if flock -n \"$1\" -c true 2>/dev/null; then printf unlocked > \"$2\"; else printf locked > \"$2\"; fi; printf done > \"$3\""
          else
            "sleep 0.35; printf skipped > \"$2\"; printf done > \"$3\""
        let out ← IO.Process.output {
          cmd := "sh"
          args := #["-c", probeCmd, "_", primaryLock, lockHeldFile.toString, slowDoneFile.toString]
        }
        if out.exitCode != 0 then
          throw <| IO.userError s!"slow worker failed: {out.stderr}"
        pure "slow-settled"

  assertEq settledRes.size 2 "both tasks in failing batch settled"
  match settledRes[0]! with
  | ((name, _), .error e) =>
    assertEq name "fast-fail" "first item preserves batch order"
    assertCond (containsSub e.toString "root-failure-fast-fail") s!"first/root error preserved: {e}"
  | _ => throw <| IO.userError "expected first worker to fail"
  match settledRes[1]! with
  | ((name, _), .ok v) =>
    assertEq name "slow-ok" "second item preserves batch order"
    assertEq v "slow-settled" "second worker completed normally"
  | ((_, _), .error e) => throw <| IO.userError s!"expected slow worker to settle cleanly, got: {e}"
  assertCond (← slowDoneFile.pathExists) "slow sibling marker exists immediately on return (no orphan)"
  assertEq (← IO.FS.readFile slowDoneFile) "done" "slow sibling finished writing before return"
  if hasFlock then
    assertEq (← IO.FS.readFile lockHeldFile) "locked" "compile lock remained held while slow sibling ran after worker-0 failed"
    let afterUnlock ← IO.Process.output { cmd := "flock", args := #["-n", primaryLock, "-c", "true"] }
    assertEq afterUnlock.exitCode 0 "compile lock cleanly released after settled batch returned"

  -- 2. `NativeOpt.compileNativeCachedBatch`: zero/overflow refusal + failing-first/slow-second
  -- settling + proving batch 2 is NEVER launched after batch 1 fails.
  match ← NativeOpt.compileNativeCachedBatch "zero-check" "/bin/true" #[] tmpDir (some 0) with
  | .ok _ => throw <| IO.userError "compileNativeCachedBatch accepted 0 workers"
  | .error msg => assertCond (containsSub msg "native-parallelism='0'") s!"zero worker diagnostic: {msg}"
  match ← NativeOpt.compileNativeCachedBatch "overflow-check" "/bin/true" #[] tmpDir (some 17) with
  | .ok _ => throw <| IO.userError "compileNativeCachedBatch accepted >16 workers"
  | .error msg => assertCond (containsSub msg "1..16") s!"overflow diagnostic: {msg}"

  let fakeCc := dir / "fake_cc.sh"
  let slowNativeMarker := dir / "native_slow_settled.txt"
  let batch2Marker := dir / "native_batch2_ran.txt"
  let src0 := dir / "fail_first.c"
  let src1 := dir / "slow_second.c"
  let src2 := dir / "batch2_never.c"
  IO.FS.writeFile src0 "int fail_first(void) { return 0; }\n"
  IO.FS.writeFile src1 "int slow_second(void) { return 1; }\n"
  IO.FS.writeFile src2 "int batch2_never(void) { return 2; }\n"
  let fakeCcScript := String.intercalate "\n" [
    "#!/bin/sh",
    "set -eu",
    "DEP=\"\"; SRC=\"\"; OUT=\"\"",
    "while [ \"$#\" -gt 0 ]; do",
    "  case \"$1\" in",
    "    -MF) DEP=\"$2\"; shift 2 ;;",
    "    -c)  SRC=\"$2\"; shift 2 ;;",
    "    -o)  OUT=\"$2\"; shift 2 ;;",
    "    *)   shift 1 ;;",
    "  esac",
    "done",
    "case \"$SRC\" in",
    "  *fail_first.c)",
    "    echo \"root-c-error-fail-first\" >&2",
    "    exit 1",
    "    ;;",
    "  *slow_second.c)",
    "    sleep 0.35",
    s!"    printf settled > \"{slowNativeMarker}\"",
    "    printf 'obj' > \"$OUT\"",
    "    printf '%s: %s\\n' \"$OUT\" \"$SRC\" > \"$DEP\"",
    "    exit 0",
    "    ;;",
    "  *batch2_never.c)",
    s!"    printf ran > \"{batch2Marker}\"",
    "    printf 'obj' > \"$OUT\"",
    "    printf '%s: %s\\n' \"$OUT\" \"$SRC\" > \"$DEP\"",
    "    exit 0",
    "    ;;",
    "esac",
    "exit 2"
  ] ++ "\n"
  IO.FS.writeFile fakeCc fakeCcScript
  let _ ← IO.Process.output { cmd := "chmod", args := #["+x", fakeCc.toString] }
  let nativeJobs : Array NativeOpt.NativeCompileJob := #[
    { src := src0, outObj := dir / "out0.o", flags := #["-O1"] },
    { src := src1, outObj := dir / "out1.o", flags := #["-O1"] },
    { src := src2, outObj := dir / "out2.o", flags := #["-O1"] }
  ]
  match ← NativeOpt.compileNativeCachedBatch "settling-reg" fakeCc.toString nativeJobs tmpDir (some 2) with
  | .ok _ => throw <| IO.userError "expected native batch with failing first job to fail"
  | .error msg =>
    assertCond (containsSub msg "root-c-error-fail-first") s!"root native diagnostic preserved: {msg}"
  assertCond (← slowNativeMarker.pathExists) "native slow sibling settled before compileNativeCachedBatch returned"
  assertCond (!(← (dir / "out0.o").pathExists)) "failed native job out0.o not published"
  assertCond (!(← (dir / "out1.o").pathExists)) "succeeded sibling out1.o not partially published on failed batch"
  assertCond (!(← batch2Marker.pathExists)) "native batch 2 was NOT launched after batch 1 failed"

  -- 3. `WasmCache.compileObjectsFast` and `Build.compileObjectsCached` refuse 0 workers before disk mutation.
  let wasmZeroDir := dir / "wasm-zero-dir"
  match ← WasmCache.compileObjectsFast wasmZeroDir "debug" #[] (some 0) (fun _ => pure ()) with
  | .ok _ => throw <| IO.userError "compileObjectsFast accepted 0 workers"
  | .error (.toolError msg) =>
    assertCond (containsSub msg "emcc-parallelism='0'") s!"compileObjectsFast zero diagnostic: {msg}"
  | .error other => throw <| IO.userError s!"unexpected compileObjectsFast zero error: {reprStr other}"
  assertCond (!(← wasmZeroDir.pathExists)) "compileObjectsFast did not create cacheDir on invalid 0 workers"

  let cachedZeroDir := dir / "cached-zero-dir"
  match ← Build.compileObjectsCached cachedZeroDir "debug" #[] (fun _ => pure ()) (some 0) with
  | .ok _ => throw <| IO.userError "compileObjectsCached accepted 0 workers"
  | .error (.toolError msg) =>
    assertCond (containsSub msg "emcc-parallelism='0'") s!"compileObjectsCached zero diagnostic: {msg}"
  | .error other => throw <| IO.userError s!"unexpected compileObjectsCached zero error: {reprStr other}"
  assertCond (!(← cachedZeroDir.pathExists)) "compileObjectsCached did not create cacheDir on invalid 0 workers"

  -- 4. Apple framework & SSH build scripts emit bounded worker counts (clang/swiftc/swift build),
  --    never unbounded sysctl hw.ncpu, clamp 0/99, and pass POSIX `sh -n`.
  let fw2 := String.intercalate "\n" (NativeOpt.appleFwCacheShellLines "$WORK" "-O1" "" 2)
  assertCond (containsSub fw2 "NCPU=2") "appleFwCacheShellLines emits bounded NCPU=2"
  assertCond (!containsSub fw2 "hw.ncpu") "appleFwCacheShellLines does not emit unbounded sysctl hw.ncpu"
  let fw0 := String.intercalate "\n" (NativeOpt.appleFwCacheShellLines "$WORK" "-O1" "" 0)
  assertCond (containsSub fw0 "NCPU=1") "appleFwCacheShellLines clamps 0 to NCPU=1"
  let fw99 := String.intercalate "\n" (NativeOpt.appleFwCacheShellLines "$WORK" "-O1" "" 99)
  assertCond (containsSub fw99 "NCPU=16") "appleFwCacheShellLines clamps 99 to NCPU=16"

  let iosScript2 := IosPackager.renderIosBuildScript "/tmp/r" "DemoApp" "17.0" #["arm64"] "init_Demo" false false "" "" #[] true 2
  assertCond (containsSub iosScript2 "NCPU=2") "iOS script emits NCPU=2"
  assertCond (containsSub iosScript2 "-j 2") "iOS script passes -j 2 to swiftc"
  assertCond (containsSub iosScript2 "swift build -j 2") "iOS script passes -j 2 to swift build"
  assertCond (!containsSub iosScript2 "hw.ncpu") "iOS script never emits hw.ncpu"
  let iosScript0 := IosPackager.renderIosBuildScript "/tmp/r" "DemoApp" "17.0" #["arm64"] "init_Demo" false false "" "" #[] true 0
  assertCond (containsSub iosScript0 "swift build -j 1") "iOS script clamps 0 workers to 1"
  let iosScript99 := IosPackager.renderIosBuildScript "/tmp/r" "DemoApp" "17.0" #["arm64"] "init_Demo" false false "" "" #[] true 99
  assertCond (containsSub iosScript99 "swift build -j 16") "iOS script clamps 99 workers to 16"
  let iosScriptPath := dir / "ios_build_check.sh"
  IO.FS.writeFile iosScriptPath iosScript2
  let iosSyntax ← IO.Process.output { cmd := "/bin/sh", args := #["-n", iosScriptPath.toString] }
  assertEq iosSyntax.exitCode 0 s!"rendered iOS build script failed sh -n: {iosSyntax.stderr}"

  let macScript2 := DesktopPackager.renderMacosBuildScript "/tmp/r" "DemoApp" "14.0" "init_Demo" false false "" "" #[] true 2
  assertCond (containsSub macScript2 "NCPU=2") "macOS script emits NCPU=2"
  assertCond (containsSub macScript2 "-j 2") "macOS script passes -j 2 to swiftc"
  assertCond (containsSub macScript2 "swift build -j 2") "macOS script passes -j 2 to swift build"
  assertCond (!containsSub macScript2 "hw.ncpu") "macOS script never emits hw.ncpu"
  let macScript0 := DesktopPackager.renderMacosBuildScript "/tmp/r" "DemoApp" "14.0" "init_Demo" false false "" "" #[] true 0
  assertCond (containsSub macScript0 "swift build -j 1") "macOS script clamps 0 workers to 1"
  let macScript99 := DesktopPackager.renderMacosBuildScript "/tmp/r" "DemoApp" "14.0" "init_Demo" false false "" "" #[] true 99
  assertCond (containsSub macScript99 "swift build -j 16") "macOS script clamps 99 workers to 16"
  let macScriptPath := dir / "macos_build_check.sh"
  IO.FS.writeFile macScriptPath macScript2
  let macSyntax ← IO.Process.output { cmd := "/bin/sh", args := #["-n", macScriptPath.toString] }
  assertEq macSyntax.exitCode 0 s!"rendered macOS build script failed sh -n: {macSyntax.stderr}"

  -- 5. Canonical/symlink-aware `/dev/shm` refusal + `withCompileLocksUsing` flock-failure cleanup.
  assertCond (!(← Toolchain.isDevShmPath dir)) "disk-backed dir is not /dev/shm"
  assertCond (← Toolchain.isDevShmPath (System.FilePath.mk "/dev/shm")) "direct /dev/shm rejected"
  assertCond (← Toolchain.isDevShmPath (System.FilePath.mk "/dev/./foo/../shm/nested")) "normalized /dev/shm rejected"
  let shmLink := dir / "shm-symlink"
  let lnRes ← IO.Process.output { cmd := "ln", args := #["-sfn", "/dev/shm", shmLink.toString] }
  assertEq lnRes.exitCode 0 s!"create /dev/shm symlink fixture: {lnRes.stderr}"
  assertCond (← Toolchain.isDevShmPath shmLink) "symlink to /dev/shm rejected"
  assertCond (← Toolchain.isDevShmPath (shmLink / "nonexistent/nested")) "nonexistent child under /dev/shm symlink rejected"
  let danglingShmLink := dir / "dangling-shm-symlink"
  let lnDangling ← IO.Process.output { cmd := "ln", args := #["-sfn", "/dev/shm/nonexistent_lakeport_probe", danglingShmLink.toString] }
  assertEq lnDangling.exitCode 0 s!"create dangling /dev/shm symlink fixture: {lnDangling.stderr}"
  assertCond (← Toolchain.isDevShmPath danglingShmLink) "dangling symlink directly targeting /dev/shm/nonexistent rejected"
  assertCond (← Toolchain.isDevShmPath (danglingShmLink / "sub/file")) "child under dangling /dev/shm symlink rejected"
  let hopLink := dir / "hop-shm-symlink"
  let lnHop ← IO.Process.output { cmd := "ln", args := #["-sfn", "dangling-shm-symlink", hopLink.toString] }
  assertEq lnHop.exitCode 0 s!"create chained symlink fixture: {lnHop.stderr}"
  assertCond (← Toolchain.isDevShmPath (hopLink / "leaf")) "relative multi-hop dangling symlink to /dev/shm rejected"

  let failFlock := dir / "fail_flock.sh"
  IO.FS.writeFile failFlock "#!/bin/sh\necho 'simulated flock failure' >&2\nexit 1\n"
  let _ ← IO.Process.output { cmd := "chmod", args := #["+x", failFlock.toString] }
  let flockFailedCleanly ← try
    let _ ← Toolchain.withCompileLocksUsing #[(dir / "l1.lock").toString, (dir / "l2.lock").toString]
      failFlock.toString "/usr/bin/timeout" (pure ())
    pure false
  catch e =>
    pure (containsSub e.toString "compile locks busy or holder failed")
  assertCond flockFailedCleanly "withCompileLocksUsing returns clean error when flock helper fails"

  -- 6. `Build.matchRuntimeClosureSdkModules`: source + .olean + archive + transitive dependency validation.
  let sdkFx := dir / "sdk-closure-fixture"
  let fxRepo := sdkFx / "worktree"
  let fxPkgRoot := fxRepo / "packages/lakeport-style"
  let fxBaseSrc := fxPkgRoot / "LakeportStyle/Base.lean"
  let fxAppSrc := fxPkgRoot / "LakeportStyle/App.lean"
  let fxClosure := sdkFx / "closure"
  let fxLib := fxClosure / "lib"
  let fxBaseOlean := fxLib / "LakeportStyle/Base.olean"
  let fxAppOlean := fxLib / "LakeportStyle/App.olean"
  let fxArchive := fxClosure / "archives/libComponentEntry2Closure.a"
  IO.FS.createDirAll (fxPkgRoot / "LakeportStyle")
  IO.FS.createDirAll (fxLib / "LakeportStyle")
  IO.FS.createDirAll (fxClosure / "archives")
  IO.FS.writeFile fxBaseSrc "def baseVal : Nat := 1\n"
  IO.FS.writeFile fxAppSrc "import LakeportStyle.Base\ndef appVal : Nat := baseVal\n"
  IO.FS.writeBinFile fxBaseOlean (ByteArray.mk #[1, 2, 3, 4])
  IO.FS.writeBinFile fxAppOlean (ByteArray.mk #[5, 6, 7, 8])
  IO.FS.writeBinFile fxArchive (ByteArray.mk #[9, 10, 11, 12])
  let baseSrcSha ← Ffi.sha256File fxBaseSrc.toString
  let appSrcSha ← Ffi.sha256File fxAppSrc.toString
  let baseOleanSha ← Ffi.sha256File fxBaseOlean.toString
  let appOleanSha ← Ffi.sha256File fxAppOlean.toString
  let archSha ← Ffi.sha256File fxArchive.toString
  let sdkReceipt := Lean.Json.mkObj [
    ("schema", .str "lakeport.current-runtime-closure/1"),
    ("roots", .arr #[.str "LakeportStyle.App"]),
    ("archives", Lean.Json.mkObj [(fxArchive.toString, .str archSha)]),
    ("modules", .arr #[
      Lean.Json.mkObj [
        ("module", .str "LakeportStyle.Base"),
        ("source", .str "/old/main/checkout/packages/lakeport-style/LakeportStyle/Base.lean"),
        ("source_sha256", .str baseSrcSha),
        ("imports", .arr #[.str "Init"]),
        ("artifacts", Lean.Json.mkObj [(fxBaseOlean.toString, .str baseOleanSha)])
      ],
      Lean.Json.mkObj [
        ("module", .str "LakeportStyle.App"),
        ("source", .str "/old/main/checkout/packages/lakeport-style/LakeportStyle/App.lean"),
        ("source_sha256", .str appSrcSha),
        ("imports", .arr #[.str "LakeportStyle.Base"]),
        ("artifacts", Lean.Json.mkObj [(fxAppOlean.toString, .str appOleanSha)])
      ]
    ])
  ]
  Toolchain.saveJson (fxClosure / "receipt.json") sdkReceipt
  let fxPkg : Package := { name := "lakeport-style", root := fxPkgRoot, srcDir := fxPkgRoot, isSdk := true }
  let fxBaseMod : Module := {
    name := "LakeportStyle.Base", pkgName := "lakeport-style", pkgRoot := fxPkgRoot,
    pkgSrcDir := fxPkgRoot, kind := "lean", source := fxBaseSrc, baseSource := fxBaseSrc
  }
  let fxAppMod : Module := {
    name := "LakeportStyle.App", pkgName := "lakeport-style", pkgRoot := fxPkgRoot,
    pkgSrcDir := fxPkgRoot, kind := "lean", source := fxAppSrc, baseSource := fxAppSrc
  }
  let fxMap : Std.HashMap String Module :=
    (({} : Std.HashMap String Module).insert "LakeportStyle.Base" fxBaseMod).insert "LakeportStyle.App" fxAppMod
  let fxBaseArr := #["LakeportStyle.Base", "LakeportStyle.App"]

  -- 6a. Valid worktree match succeeds for both modules
  let matchedOk ← Build.matchRuntimeClosureSdkModules fxClosure fxLib fxArchive fxRepo fxBaseArr #[fxPkg] fxMap fxBaseArr
  assertEq matchedOk #["LakeportStyle.Base", "LakeportStyle.App"] "valid worktree SDK closure matches"

  -- 6b. Modifying Base invalidates BOTH Base and downstream App
  IO.FS.writeFile fxBaseSrc "def baseVal : Nat := 2\n"
  let matchedModified ← Build.matchRuntimeClosureSdkModules fxClosure fxLib fxArchive fxRepo fxBaseArr #[fxPkg] fxMap fxBaseArr
  assertEq matchedModified #[] "editing runtime-provided SDK dep invalidates both dep and downstream SDK module"
  IO.FS.writeFile fxBaseSrc "def baseVal : Nat := 1\n"

  -- 6c. Tampering .olean invalidates affected modules; tampering archive invalidates all
  IO.FS.writeBinFile fxBaseOlean (ByteArray.mk #[99, 99, 99, 99])
  let matchedBadOlean ← Build.matchRuntimeClosureSdkModules fxClosure fxLib fxArchive fxRepo fxBaseArr #[fxPkg] fxMap fxBaseArr
  assertEq matchedBadOlean #[] "tampered .olean invalidates runtime closure match"
  IO.FS.writeBinFile fxBaseOlean (ByteArray.mk #[1, 2, 3, 4])

  IO.FS.writeBinFile fxArchive (ByteArray.mk #[0, 0, 0, 0])
  let matchedBadArch ← Build.matchRuntimeClosureSdkModules fxClosure fxLib fxArchive fxRepo fxBaseArr #[fxPkg] fxMap fxBaseArr
  assertEq matchedBadArch #[] "tampered closureArchive invalidates runtime closure match"
  IO.FS.writeBinFile fxArchive (ByteArray.mk #[9, 10, 11, 12])

  -- 6d. Mismatched oleanBaseSource directory rejected
  let otherLib := sdkFx / "other-lib"
  IO.FS.createDirAll otherLib
  let matchedWrongLib ← Build.matchRuntimeClosureSdkModules fxClosure otherLib fxArchive fxRepo fxBaseArr #[fxPkg] fxMap fxBaseArr
  assertEq matchedWrongLib #[] "mismatched oleanBaseSource rejected"

  -- 6e. External SDK override outside repoDir cannot match by suffix
  let extPkgRoot := sdkFx / "external-override/packages/lakeport-style"
  let extBaseSrc := extPkgRoot / "LakeportStyle/Base.lean"
  IO.FS.createDirAll (extPkgRoot / "LakeportStyle")
  IO.FS.writeFile extBaseSrc "def baseVal : Nat := 1\n"
  let extPkg : Package := { name := "lakeport-style", root := extPkgRoot, srcDir := extPkgRoot, isSdk := true }
  let extMod : Module := {
    name := "LakeportStyle.Base", pkgName := "lakeport-style", pkgRoot := extPkgRoot,
    pkgSrcDir := extPkgRoot, kind := "lean", source := extBaseSrc, baseSource := extBaseSrc
  }
  let extMap : Std.HashMap String Module := ({} : Std.HashMap String Module).insert "LakeportStyle.Base" extMod
  let matchedExt ← Build.matchRuntimeClosureSdkModules fxClosure fxLib fxArchive fxRepo #["LakeportStyle.Base"] #[extPkg] extMap #["LakeportStyle.Base"]
  assertEq matchedExt #[] "external SDK override outside repoDir cannot satisfy receipt by suffix"

  -- 6f. Stray unrecorded companion, tampered recorded companion, missing imports, and transitive dep tamper rejected
  let strayPriv := System.FilePath.mk (fxBaseOlean.toString ++ ".private")
  IO.FS.writeBinFile strayPriv (ByteArray.mk #[7, 7, 7])
  let matchedStrayComp ← Build.matchRuntimeClosureSdkModules fxClosure fxLib fxArchive fxRepo fxBaseArr #[fxPkg] fxMap fxBaseArr
  assertEq matchedStrayComp #[] "stray unrecorded .olean.private companion rejected"
  IO.FS.removeFile strayPriv

  -- Record a split companion in receipt for Base, verify match succeeds, then tamper companion -> rejected
  let basePriv := System.FilePath.mk (fxBaseOlean.toString ++ ".private")
  IO.FS.writeBinFile basePriv (ByteArray.mk #[11, 22, 33, 44])
  let basePrivSha ← Ffi.sha256File basePriv.toString
  let splitSdkReceipt := Lean.Json.mkObj [
    ("schema", .str "lakeport.current-runtime-closure/1"),
    ("roots", .arr #[.str "LakeportStyle.App"]),
    ("archives", Lean.Json.mkObj [(fxArchive.toString, .str archSha)]),
    ("modules", .arr #[
      Lean.Json.mkObj [
        ("module", .str "LakeportStyle.Base"),
        ("source", .str "/old/main/checkout/packages/lakeport-style/LakeportStyle/Base.lean"),
        ("source_sha256", .str baseSrcSha),
        ("imports", .arr #[.str "Init"]),
        ("artifacts", Lean.Json.mkObj [
          (fxBaseOlean.toString, .str baseOleanSha),
          (basePriv.toString, .str basePrivSha)
        ])
      ],
      Lean.Json.mkObj [
        ("module", .str "LakeportStyle.App"),
        ("source", .str "/old/main/checkout/packages/lakeport-style/LakeportStyle/App.lean"),
        ("source_sha256", .str appSrcSha),
        ("imports", .arr #[.str "LakeportStyle.Base"]),
        ("artifacts", Lean.Json.mkObj [(fxAppOlean.toString, .str appOleanSha)])
      ]
    ])
  ]
  Toolchain.saveJson (fxClosure / "receipt.json") splitSdkReceipt
  let matchedSplitOk ← Build.matchRuntimeClosureSdkModules fxClosure fxLib fxArchive fxRepo fxBaseArr #[fxPkg] fxMap fxBaseArr
  assertEq matchedSplitOk #["LakeportStyle.Base", "LakeportStyle.App"] "valid recorded split companion matches"
  -- Tamper recorded .olean.private companion: even if Base is ONLY a transitive dep (not in modMap), App must be rejected!
  IO.FS.writeBinFile basePriv (ByteArray.mk #[99, 88, 77, 66])
  let appOnlyMap : Std.HashMap String Module := ({} : Std.HashMap String Module).insert "LakeportStyle.App" fxAppMod
  let matchedTamperedDepComp ← Build.matchRuntimeClosureSdkModules fxClosure fxLib fxArchive fxRepo fxBaseArr #[fxPkg] appOnlyMap #["LakeportStyle.App"]
  assertEq matchedTamperedDepComp #[] "tampered transitive dependency .olean.private companion rejected"
  IO.FS.removeFile basePriv

  -- Missing `imports` field in receipt row must fail closed (not default to empty imports)
  let noImportsReceipt := Lean.Json.mkObj [
    ("schema", .str "lakeport.current-runtime-closure/1"),
    ("roots", .arr #[.str "LakeportStyle.App"]),
    ("archives", Lean.Json.mkObj [(fxArchive.toString, .str archSha)]),
    ("modules", .arr #[
      Lean.Json.mkObj [
        ("module", .str "LakeportStyle.App"),
        ("source", .str "/old/main/checkout/packages/lakeport-style/LakeportStyle/App.lean"),
        ("source_sha256", .str appSrcSha),
        ("artifacts", Lean.Json.mkObj [(fxAppOlean.toString, .str appOleanSha)])
      ]
    ])
  ]
  Toolchain.saveJson (fxClosure / "receipt.json") noImportsReceipt
  let matchedMissingImp ← Build.matchRuntimeClosureSdkModules fxClosure fxLib fxArchive fxRepo fxBaseArr #[fxPkg] appOnlyMap #["LakeportStyle.App"]
  assertEq matchedMissingImp #[] "missing imports field in closure receipt fails closed"
  Toolchain.saveJson (fxClosure / "receipt.json") sdkReceipt

  -- 7. `DesktopPackager.buildValidatedLinuxClosureArchive`: strict receipt, object hash, and stale-.o enforcement.
  let linFx := dir / "linux-closure-fixture"
  let linObjDir := linFx / "native/obj/plain"
  let linTmp := dir / "linux-closure-tmp"
  IO.FS.createDirAll linObjDir
  IO.FS.createDirAll linTmp
  let objA := linObjDir / "Demo.A.o"
  let objB := linObjDir / "Demo.B.o"
  IO.FS.writeBinFile objA (ByteArray.mk #[0x7f, 0x45, 0x4c, 0x46, 0x01])
  IO.FS.writeBinFile objB (ByteArray.mk #[0x7f, 0x45, 0x4c, 0x46, 0x02])
  let objASha ← Ffi.sha256File objA.toString
  let objBSha ← Ffi.sha256File objB.toString
  let linReceipt := Lean.Json.mkObj [
    ("schema", .str "lakeport.current-runtime-closure/1"),
    ("roots", .arr #[.str "Demo.B"]),
    ("modules", .arr #[
      Lean.Json.mkObj [
        ("module", .str "Demo.A"),
        ("imports", .arr #[.str "Init"]),
        ("artifacts", Lean.Json.mkObj [(objA.toString, .str objASha)])
      ],
      Lean.Json.mkObj [
        ("module", .str "Demo.B"),
        ("imports", .arr #[.str "Demo.A"]),
        ("artifacts", Lean.Json.mkObj [(objB.toString, .str objBSha)])
      ]
    ])
  ]
  Toolchain.saveJson (linFx / "receipt.json") linReceipt

  -- 7a. Valid fixture builds archive and returns provenance JSON
  let (builtArch, prov) ← DesktopPackager.buildValidatedLinuxClosureArchive linFx linTmp #[]
  assertCond (← builtArch.pathExists) "validated Linux closure archive created"
  assertEq ((prov.getObjValAs? Nat "included_object_count").toOption.getD 0) 2 "provenance records 2 included objects"

  -- 7b. Extra untracked/stale .o file on disk is rejected
  let staleObj := linObjDir / "Stale.Extra.o"
  IO.FS.writeBinFile staleObj (ByteArray.mk #[1, 2, 3])
  let staleRejected ← try
    let _ ← DesktopPackager.buildValidatedLinuxClosureArchive linFx linTmp #[]
    pure false
  catch e =>
    pure (containsSub e.toString "untracked/stale")
  assertCond staleRejected "buildValidatedLinuxClosureArchive rejects stale untracked .o files"
  IO.FS.removeFile staleObj

  -- 7c. Tampered .o SHA-256 is rejected
  IO.FS.writeBinFile objA (ByteArray.mk #[0xff, 0xff, 0xff])
  let tamperRejected ← try
    let _ ← DesktopPackager.buildValidatedLinuxClosureArchive linFx linTmp #[]
    pure false
  catch e =>
    pure (containsSub e.toString "sha256 mismatch")
  assertCond tamperRejected "buildValidatedLinuxClosureArchive rejects tampered .o SHA-256"
  IO.FS.writeBinFile objA (ByteArray.mk #[0x7f, 0x45, 0x4c, 0x46, 0x01])

  -- 7d. Missing expected .o is rejected
  IO.FS.removeFile objB
  let missingObjRejected ← try
    let _ ← DesktopPackager.buildValidatedLinuxClosureArchive linFx linTmp #[]
    pure false
  catch e =>
    pure (containsSub e.toString "expected object missing")
  assertCond missingObjRejected "buildValidatedLinuxClosureArchive rejects missing expected .o"
  IO.FS.writeBinFile objB (ByteArray.mk #[0x7f, 0x45, 0x4c, 0x46, 0x02])

  -- 7e. Missing receipt.json is rejected (no silent s3TaskCache fallback)
  IO.FS.removeFile (linFx / "receipt.json")
  let missingReceiptRejected ← try
    let _ ← DesktopPackager.buildValidatedLinuxClosureArchive linFx linTmp #[]
    pure false
  catch e =>
    pure (containsSub e.toString "receipt missing")
  assertCond missingReceiptRejected "buildValidatedLinuxClosureArchive rejects missing receipt.json"

  -- 8. `Build.ProofAudit` v2: companion/.c digest collection, receipt validation, envelope protocol, and fail-closed subprocess handling.
  let dummySha64 := "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
  let otherSha64 := "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"
  let cSha64 := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  let cShaOther64 := "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  let compIrSha := "1111111111111111111111111111111111111111111111111111111111111111"
  let compIrSigSha := "2222222222222222222222222222222222222222222222222222222222222222"
  let compPrivSha := "3333333333333333333333333333333333333333333333333333333333333333"
  let compSrvSha := "4444444444444444444444444444444444444444444444444444444444444444"
  let splitDigests : Build.ProofAudit.ModuleArtifactDigests := {
    oleanSha256 := dummySha64
    splitModule := true
    companionsSha256 := #[
      ("ir", compIrSha),
      ("ir.sig", compIrSigSha),
      ("olean.private", compPrivSha),
      ("olean.server", compSrvSha)
    ]
    proofOnly := false
    cSha256 := cSha64
  }
  let goodRec : Build.ProofAudit.ModuleAuditRecord := {
    moduleName := "Demo.Mod"
    checkedConstants := 4
    observedStandardAxioms := #["propext", "Quot.sound"]
    violations := #[]
    missingModule := false
  }
  let admJson := Build.ProofAudit.mkAdmissionReceiptJson "Demo.Mod" "srcsha" splitDigests "basesha" "cachekey1" goodRec
  assertCond (Build.ProofAudit.validateAdmissionReceiptJson admJson "Demo.Mod" "srcsha" splitDigests "basesha" "cachekey1")
    "valid v2 split-module admission receipt accepted"
  assertCond (!Build.ProofAudit.validateAdmissionReceiptJson admJson "Demo.Mod" "srcsha" { splitDigests with oleanSha256 := otherSha64 } "basesha" "cachekey1")
    "mismatched .olean SHA-256 rejected"
  let swappedPrivDigests : Build.ProofAudit.ModuleArtifactDigests := {
    splitDigests with
    companionsSha256 := #[
      ("ir", compIrSha),
      ("ir.sig", compIrSigSha),
      ("olean.private", otherSha64),
      ("olean.server", compSrvSha)
    ]
  }
  assertCond (!Build.ProofAudit.validateAdmissionReceiptJson admJson "Demo.Mod" "srcsha" swappedPrivDigests "basesha" "cachekey1")
    "mismatched .olean.private companion SHA-256 rejected"
  assertCond (!Build.ProofAudit.validateAdmissionReceiptJson admJson "Demo.Mod" "srcsha" { splitDigests with cSha256 := cShaOther64 } "basesha" "cachekey1")
    "mismatched generated .c SHA-256 rejected"
  assertCond (!Build.ProofAudit.validateAdmissionReceiptJson admJson "Demo.Mod" "srcsha" { splitDigests with proofOnly := true, cSha256 := "" } "basesha" "cachekey1")
    "mismatched proof_only flag rejected"
  assertCond (!Build.ProofAudit.validateAdmissionReceiptJson admJson "Demo.Mod" "srcsha2" splitDigests "basesha" "cachekey1")
    "mismatched source SHA-256 rejected"
  assertCond (!Build.ProofAudit.validateAdmissionReceiptJson admJson "Demo.Mod" "srcsha" splitDigests "basesha" "cachekey2")
    "mismatched dependency cacheKey rejected"
  let badRec : Build.ProofAudit.ModuleAuditRecord := {
    moduleName := "Demo.Mod"
    checkedConstants := 4
    observedStandardAxioms := #[]
    violations := #[{ declName := "Demo.Mod.bad", nonStandardAxioms := #["sorryAx"], missingConstants := #[] }]
    missingModule := false
  }
  let badAdmJson := Build.ProofAudit.mkAdmissionReceiptJson "Demo.Mod" "srcsha" splitDigests "basesha" "cachekey1" badRec
  assertCond (!Build.ProofAudit.validateAdmissionReceiptJson badAdmJson "Demo.Mod" "srcsha" splitDigests "basesha" "cachekey1")
    "failed audit record receipt rejected"

  -- 8b. `collectModuleArtifactDigests`: non-split, split (all 4), stray companion, missing companion, missing .c
  let artDir := dir / "proof-audit-art-fx"
  IO.FS.createDirAll artDir
  let fxOlean := artDir / "Sample.olean"
  let fxC := artDir / "Sample.c"
  IO.FS.writeBinFile fxOlean (ByteArray.mk #[1, 2, 3, 4])
  IO.FS.writeFile fxC "/* sample c */\n"
  match ← Build.ProofAudit.collectModuleArtifactDigests fxOlean fxC false with
  | .ok d => assertCond (!d.splitModule && d.companionsSha256.isEmpty && Build.ProofAudit.isSha256Hex d.cSha256) "non-split collectModuleArtifactDigests"
  | .error e => throw <| IO.userError s!"non-split collectModuleArtifactDigests failed: {e}"
  -- Dropping a single stray .olean.private companion next to non-split .olean must fail closed
  let fxPriv := System.FilePath.mk (fxOlean.toString ++ ".private")
  IO.FS.writeBinFile fxPriv (ByteArray.mk #[9, 9, 9])
  match ← Build.ProofAudit.collectModuleArtifactDigests fxOlean fxC false with
  | .ok _ => throw <| IO.userError "stray .olean.private companion must be rejected"
  | .error msg => assertCond (containsSub msg "incomplete or stray") "stray companion diagnostic"
  -- Adding remaining 3 companions succeeds with splitModule=true and 4 digests
  IO.FS.writeBinFile (System.FilePath.mk (fxOlean.toString ++ ".server")) (ByteArray.mk #[8, 8])
  IO.FS.writeBinFile (fxOlean.withExtension "ir") (ByteArray.mk #[7, 7])
  IO.FS.writeBinFile (fxOlean.withExtension "ir.sig") (ByteArray.mk #[6, 6])
  match ← Build.ProofAudit.collectModuleArtifactDigests fxOlean fxC false with
  | .ok d => assertCond (d.splitModule && d.companionsSha256.size == 4) "complete 4-companion split collectModuleArtifactDigests"
  | .error e => throw <| IO.userError s!"complete split collectModuleArtifactDigests failed: {e}"
  -- Missing .c when proofOnly=false fails closed; proofOnly=true succeeds with empty cSha256
  IO.FS.removeFile fxC
  match ← Build.ProofAudit.collectModuleArtifactDigests fxOlean fxC false with
  | .ok _ => throw <| IO.userError "missing .c when proofOnly=false must be rejected"
  | .error msg => assertCond (containsSub msg "missing generated .c") "missing .c diagnostic"
  match ← Build.ProofAudit.collectModuleArtifactDigests fxOlean fxC true with
  | .ok d => assertCond (d.proofOnly && d.cSha256.isEmpty) "proofOnly=true accepts absent .c"
  | .error e => throw <| IO.userError s!"proofOnly=true failed: {e}"

  -- 8c. `parseAuditResponseEnvelope` and `auditCompiledModulesWithExe` fail-closed tests
  let goodEnvJson := Build.ProofAudit.mkAuditResponseEnvelope #["Demo.Mod"] #[goodRec]
  match Build.ProofAudit.parseAuditResponseEnvelope goodEnvJson.compress #["Demo.Mod"] with
  | .ok recs => assertCond (recs.size == 1 && recs[0]!.isAdmitted) "valid audit response envelope parsed"
  | .error e => throw <| IO.userError s!"valid envelope parse failed: {e}"
  match Build.ProofAudit.parseAuditResponseEnvelope "[]" #["Demo.Mod"] with
  | .ok _ => throw <| IO.userError "bare JSON array must be rejected by envelope parser"
  | .error _ => pure ()
  match Build.ProofAudit.parseAuditResponseEnvelope goodEnvJson.compress #["Demo.Mod", "Demo.Other"] with
  | .ok _ => throw <| IO.userError "missing module in envelope must be rejected"
  | .error _ => pure ()
  -- Nonexistent executable must return .error without throwing
  match ← Build.ProofAudit.auditCompiledModulesWithExe (dir / "nonexistent-audit-exe") artDir #["Demo.Mod"] with
  | .ok _ => throw <| IO.userError "nonexistent audit exe must fail closed"
  | .error _ => pure ()
  -- Wrong executable returning exit 0 with empty stdout or bare [] must fail closed
  let wrongEchoExe := dir / "wrong_echo_exe.sh"
  IO.FS.writeFile wrongEchoExe "#!/bin/sh\necho '[]'\nexit 0\n"
  let _ ← IO.Process.output { cmd := "chmod", args := #["+x", wrongEchoExe.toString] }
  match ← Build.ProofAudit.auditCompiledModulesWithExe wrongEchoExe artDir #["Demo.Mod"] with
  | .ok _ => throw <| IO.userError "wrong exe echoing [] must fail closed"
  | .error _ => pure ()
  let malformedExe := dir / "malformed_json_exe.sh"
  IO.FS.writeFile malformedExe "#!/bin/sh\necho '{not-json'\nexit 0\n"
  let _ ← IO.Process.output { cmd := "chmod", args := #["+x", malformedExe.toString] }
  match ← Build.ProofAudit.auditCompiledModulesWithExe malformedExe artDir #["Demo.Mod"] with
  | .ok _ => throw <| IO.userError "wrong exe emitting malformed JSON must fail closed"
  | .error _ => pure ()
  let failingExe := dir / "failing_audit_exe.sh"
  IO.FS.writeFile failingExe "#!/bin/sh\necho 'boom' >&2\nexit 1\n"
  let _ ← IO.Process.output { cmd := "chmod", args := #["+x", failingExe.toString] }
  match ← Build.ProofAudit.auditCompiledModulesWithExe failingExe artDir #["Demo.Mod"] with
  | .ok _ => throw <| IO.userError "failing audit exe must fail closed"
  | .error _ => pure ()

  match Build.ProofAudit.ModuleAuditRecord.fromJson? goodRec.toJson with
  | .ok r =>
    assertCond (r.isAdmitted && r.moduleName == "Demo.Mod" && r.checkedConstants == 4 && r.observedStandardAxioms == #["propext", "Quot.sound"])
      "good ModuleAuditRecord JSON roundtrip"
  | .error e => throw <| IO.userError s!"good ModuleAuditRecord.fromJson? failed: {e}"
  match Build.ProofAudit.ModuleAuditRecord.fromJson? badRec.toJson with
  | .ok r =>
    assertCond (!r.isAdmitted && r.violations.size == 1 && r.violations[0]!.declName == "Demo.Mod.bad" && r.violations[0]!.nonStandardAxioms == #["sorryAx"])
      "bad ModuleAuditRecord JSON roundtrip"
  | .error e => throw <| IO.userError s!"bad ModuleAuditRecord.fromJson? failed: {e}"

private def testCompileLockWaitPolicy (workRoot : System.FilePath) : IO Unit := do
  let dir := workRoot / "compile-lock-wait-policy"
  IO.FS.createDirAll dir
  let hasFlock := (← IO.Process.output { cmd := "sh", args := #["-c", "command -v flock >/dev/null 2>&1"] }).exitCode == 0

  -- 1. Two-process starvation (flock): looping holder yields periodically; waiter acquires within generous bound.
  if hasFlock then
    let l0 := (dir / "starve-flock-pure-compile.lock").toString
    let l1 := (dir / "starve-flock-lean-build.lock").toString
    let stopF := dir / "starve-flock.stop"
    let readyF := dir / "starve-flock.ready"
    let holderScript := String.intercalate "\n" [
      "L0=\"$1\"; L1=\"$2\"; STOP=\"$3\"; READY=\"$4\"; i=0",
      "while [ ! -f \"$STOP\" ] && [ \"$i\" -lt 80 ]; do",
      "  ( exec 9>\"$L0\"; flock 9; exec 8>\"$L1\"; flock 8; touch \"$READY\"; sleep 0.05 )",
      "  i=$((i + 1))",
      "  if [ $((i % 3)) -eq 0 ]; then sleep 0.35; fi",
      "done"
    ]
    let holder ← IO.Process.spawn {
      cmd := "/bin/sh", args := #["-c", holderScript, "_", l0, l1, stopF.toString, readyF.toString]
      stdout := .null, stderr := .null
    }
    try
      for _ in [0:40] do
        if ← readyF.pathExists then break
        IO.sleep 25
      let acquired ← IO.mkRef false
      Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
        (acquired.set true) 60 (waitTimeoutSec? := some 15)
      assertCond (← acquired.get) "two-process flock starvation: waiter acquired compile locks"
    finally
      IO.FS.writeFile stopF "stop\n"
      let _ ← try holder.wait catch _ => pure 0

  -- 2. Two-process starvation (lockdir): looping lockdir holder yields periodically; waiter acquires within bound.
  do
    let l0 := (dir / "starve-ld-pure-compile.lock").toString
    let l1 := (dir / "starve-ld-lean-build.lock").toString
    let ld0 := Toolchain.lockdirPathFor l0
    let ld1 := Toolchain.lockdirPathFor l1
    let stopF := dir / "starve-ld.stop"
    let readyF := dir / "starve-ld.ready"
    let holderScript := String.intercalate "\n" [
      "LD0=\"$1\"; LD1=\"$2\"; STOP=\"$3\"; READY=\"$4\"; i=0",
      "ST=\"$(awk -F') ' '{split($2,a,\" \"); print a[20]}' \"/proc/$$/stat\" 2>/dev/null || echo unknown)\"",
      "while [ ! -f \"$STOP\" ] && [ \"$i\" -lt 80 ]; do",
      "  if mkdir \"$LD0\" 2>/dev/null; then",
      "    printf 'pid=%s\\nstart_time=%s\\ntoken=h0-%s\\ncmd=holder\\n' \"$$\" \"$ST\" \"$i\" > \"$LD0/.tmp\" && mv \"$LD0/.tmp\" \"$LD0/owner\"",
      "    if mkdir \"$LD1\" 2>/dev/null; then",
      "      printf 'pid=%s\\nstart_time=%s\\ntoken=h1-%s\\ncmd=holder\\n' \"$$\" \"$ST\" \"$i\" > \"$LD1/.tmp\" && mv \"$LD1/.tmp\" \"$LD1/owner\"",
      "      touch \"$READY\"; sleep 0.05",
      "      rm -rf \"$LD1\"",
      "    fi",
      "    rm -rf \"$LD0\"",
      "    i=$((i + 1))",
      "    if [ $((i % 3)) -eq 0 ]; then sleep 0.45; fi",
      "  else",
      "    sleep 0.05",
      "  fi",
      "done"
    ]
    let holder ← IO.Process.spawn {
      cmd := "/bin/sh", args := #["-c", holderScript, "_", ld0.toString, ld1.toString, stopF.toString, readyF.toString]
      stdout := .null, stderr := .null
    }
    try
      for _ in [0:40] do
        if ← readyF.pathExists then break
        IO.sleep 25
      let acquired ← IO.mkRef false
      Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
        (acquired.set true) 60 (waitTimeoutSec? := some 15) (forceLockdir := true)
      assertCond (← acquired.get) "two-process lockdir starvation: waiter acquired lockdirs"
    finally
      IO.FS.writeFile stopF "stop\n"
      let _ ← try holder.wait catch _ => pure 0

  -- 3. Stale lockdir: dead PID reclaimed, start-time mismatch reclaimed, live PID never reclaimed,
  --    missing/unreadable owner treated as unknown (never reclaimed).
  do
    let l0 := (dir / "stale-pure-compile.lock").toString
    let l1 := (dir / "stale-lean-build.lock").toString
    let ld0 := Toolchain.lockdirPathFor l0
    let ld1 := Toolchain.lockdirPathFor l1

    -- 3a. Dead PID is reclaimed
    let shortOut ← IO.Process.output { cmd := "/bin/sh", args := #["-c", "echo $$"] }
    let deadPid := (strTrim shortOut.stdout).toNat?.getD 999999
    IO.FS.createDirAll ld0
    IO.FS.writeFile (ld0 / "owner") s!"pid={deadPid}\nstart_time=999999\ntoken=dead-tok\ncmd=dead\n"
    let enteredDead ← IO.mkRef false
    Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
      (enteredDead.set true) 60 (waitTimeoutSec? := some 2) (forceLockdir := true)
    assertCond (← enteredDead.get) "stale lockdir with dead PID was reclaimed"
    assertCond (!(← ld0.pathExists) && !(← ld1.pathExists)) "lockdirs removed after release"

    -- 3b. Verified same-kind start-time mismatch (PID recycled) is reclaimed
    let myPid ← Ffi.getPid
    let myStartProbe ← Ffi.procStartTime myPid
    let myStart := if myStartProbe.startsWith "OK:" then strDrop myStartProbe 3 else "unknown"
    let otherSameKindStart :=
      if Toolchain.classifyStartTime myStart == .digits then
        if myStart == "1" then "2" else "1"
      else if Toolchain.classifyStartTime myStart == .secUsec then
        if myStart == "1.1" then "2.2" else "1.1"
      else if Toolchain.classifyStartTime myStart == .lstart then
        if myStart == "Mon Dec 1 00:15:30 2026" then "Mon Dec 1 00:16:00 2026" else "Mon Dec 1 00:15:30 2026"
      else "1"
    IO.FS.createDirAll ld0
    IO.FS.writeFile (ld0 / "owner") s!"pid={myPid}\nstart_time={otherSameKindStart}\ntoken=recycled-tok\ncmd=old\n"
    let enteredMismatch ← IO.mkRef false
    Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
      (enteredMismatch.set true) 60 (waitTimeoutSec? := some 2) (forceLockdir := true)
    assertCond (← enteredMismatch.get) "stale lockdir with verified same-kind start-time mismatch was reclaimed"

    -- 3b2. Start-time canonical kind rule unit checks + mixed/fallback start_time NEVER reclaims live PID
    assertEq (Toolchain.classifyStartTime "12345678") .digits "classify Linux jiffies as digits"
    assertEq (Toolchain.classifyStartTime "133771234560000000") .digits "classify Windows FILETIME as digits"
    assertEq (Toolchain.classifyStartTime "1732998001.421005") .secUsec "classify darwin sec.usec"
    assertEq (Toolchain.classifyStartTime "Mon Dec  1 00:15:30 2026") .lstart "classify ps lstart"
    assertEq (Toolchain.classifyStartTime "mono-1732998001234") .unknown "classify mono- fallback as unknown"
    assertEq (Toolchain.classifyStartTime "ticks-638685500000000000") .unknown "classify ticks- fallback as unknown"
    assertEq (Toolchain.classifyStartTime "UNKNOWN") .unknown "classify UNKNOWN as unknown"
    assertCond (Toolchain.startTimeIndicatesReuse "12345" "67890") "same kind digits different -> reuse"
    assertCond (!Toolchain.startTimeIndicatesReuse "12345" "12345") "same kind digits equal -> not reuse"
    assertCond (Toolchain.startTimeIndicatesReuse "1732998001.100" "1732998001.200") "same kind sec.usec different -> reuse"
    assertCond (Toolchain.startTimeIndicatesReuse "Mon Dec 1 00:15:30 2026" "Mon Dec 1 00:16:00 2026") "same kind lstart different -> reuse"
    assertCond (!Toolchain.startTimeIndicatesReuse "Mon Dec  1 00:15:30 2026" "Mon Dec 1 00:15:30 2026") "same kind lstart ws-equal -> not reuse"
    assertCond (!Toolchain.startTimeIndicatesReuse "1732998001.421005" "Mon Dec 1 00:15:30 2026") "mixed sec.usec vs lstart -> NEVER reuse"
    assertCond (!Toolchain.startTimeIndicatesReuse "Mon Dec 1 00:15:30 2026" "1732998001.421005") "mixed lstart vs sec.usec -> NEVER reuse"
    assertCond (!Toolchain.startTimeIndicatesReuse "1732998001.421005" "12345678") "mixed sec.usec vs digits -> NEVER reuse"
    assertCond (!Toolchain.startTimeIndicatesReuse "mono-12345" "12345678") "mono- vs digits -> NEVER reuse"
    assertCond (!Toolchain.startTimeIndicatesReuse "ticks-638685500000000000" "133771234560000000") "ticks- vs FILETIME -> NEVER reuse"
    assertCond (!Toolchain.startTimeIndicatesReuse "mono-1" "mono-2") "unknown vs unknown -> NEVER reuse"
    assertCond (!Toolchain.startTimeIndicatesReuse "UNKNOWN" "12345") "UNKNOWN vs digits -> NEVER reuse"

    for (label, badStart) in #[
      ("sec.usec", "1732998001.421005"),
      ("lstart", "Mon Dec 1 00:15:30 2026"),
      ("mono-", "mono-1732998001234"),
      ("ticks-", "ticks-638685500000000000")
    ] do
      IO.FS.createDirAll ld0
      IO.FS.writeFile (ld0 / "owner") s!"pid={myPid}\nstart_time={badStart}\ntoken=mixed-tok\ncmd=mixed-live\n"
      let mixedTimedOut ← try
        Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
          (pure ()) 60 (waitTimeoutSec? := some 0) (forceLockdir := true)
        pure false
      catch e =>
        pure (Toolchain.isLockTimeoutError e)
      assertCond mixedTimedOut s!"live PID with {label} start_time was NOT reclaimed by {myStart} probe"
      assertCond (← (ld0 / "owner").pathExists) s!"live PID lockdir with {label} start_time remained intact"
      let _ ← Toolchain.removeLockdirIfTokenMatches ld0 "mixed-tok" true

    -- 3c. Live PID with matching start time is NEVER reclaimed
    IO.FS.createDirAll ld0
    IO.FS.writeFile (ld0 / "owner") s!"pid={myPid}\nstart_time={myStart}\ntoken=live-tok\ncmd=live-owner\n"
    let liveTimedOut ← try
      Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
        (pure ()) 60 (waitTimeoutSec? := some 1) (forceLockdir := true)
      pure false
    catch e =>
      pure (Toolchain.isLockTimeoutError e)
    assertCond liveTimedOut "live-PID lockdir was not reclaimed and timed out cleanly"
    assertCond (← (ld0 / "owner").pathExists) "live-PID lockdir and owner file remained intact"
    let removedLive ← Toolchain.removeLockdirIfTokenMatches ld0 "live-tok" true
    assertCond removedLive "live-PID lockdir fixture cleaned up by owner token"

    -- 3d. Missing owner file means unknown (NOT dead), never reclaimed
    IO.FS.createDirAll ld0
    let unknownTimedOut ← try
      Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
        (pure ()) 60 (waitTimeoutSec? := some 1) (forceLockdir := true)
      pure false
    catch e =>
      pure (Toolchain.isLockTimeoutError e)
    assertCond unknownTimedOut "lockdir with missing owner file was treated as unknown and not reclaimed"
    assertCond (← ld0.pathExists) "lockdir with missing owner file remained intact"
    IO.FS.removeDirAll ld0

  -- 4. Lockdir race: late release with stale token never deletes newer owner; concurrent reclaimers preserve mutual exclusion.
  do
    let l0 := (dir / "race-pure-compile.lock").toString
    let l1 := (dir / "race-lean-build.lock").toString
    let ld0 := Toolchain.lockdirPathFor l0
    let tokNew? ← Toolchain.tryAcquireLockdirOnce ld0
    let some tokNew := tokNew? | throw <| IO.userError "failed to acquire lockdir for late-release race test"
    let staleRemoved ← Toolchain.removeLockdirIfTokenMatches ld0 "stale-old-token-xyz" true
    assertCond (!staleRemoved) "late release with stale token must NOT remove newer owner's lockdir"
    assertCond (← (ld0 / "owner").pathExists) "newer owner's lockdir owner file survived stale late release"
    let newRemoved ← Toolchain.removeLockdirIfTokenMatches ld0 tokNew true
    assertCond newRemoved "matching token cleanly released lockdir"

    -- Concurrent stale-reclaim race with 4 competing tasks: strictly 1 inside critical section at a time.
    let shortOut ← IO.Process.output { cmd := "/bin/sh", args := #["-c", "echo $$"] }
    let deadPid := (strTrim shortOut.stdout).toNat?.getD 999999
    IO.FS.createDirAll ld0
    IO.FS.writeFile (ld0 / "owner") s!"pid={deadPid}\nstart_time=12345\ntoken=race-stale-tok\ncmd=dead\n"
    let activeRef ← IO.mkRef (0 : Nat)
    let maxActiveRef ← IO.mkRef (0 : Nat)
    let completedRef ← IO.mkRef (0 : Nat)
    let mut tasks : Array (Task (Except IO.Error Unit)) := #[]
    for _ in [0:4] do
      let t ← IO.asTask (prio := .dedicated) do
        Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
          (do
            let cur ← activeRef.modifyGet fun n => (n + 1, n + 1)
            maxActiveRef.modify fun m => Nat.max m cur
            IO.sleep 35
            activeRef.modify fun n => n - 1
            completedRef.modify (· + 1))
          60 (waitTimeoutSec? := some 10) (forceLockdir := true)
      tasks := tasks.push t
    for t in tasks do
      let res ← IO.wait t
      match res with
      | .ok () => pure ()
      | .error e => throw e
    assertEq (← maxActiveRef.get) 1 "concurrent lockdir reclaim race preserved mutual exclusion (max active == 1)"
    assertEq (← completedRef.get) 4 "all 4 lockdir contenders acquired and completed sequentially"
    assertCond (!(← ld0.pathExists) && !(← (Toolchain.lockdirPathFor l1).pathExists)) "no lockdirs left after race"

  -- 5. Timeout (single deadline across both locks, exit 75 + blocked:, distinct from compiler failure)
  --    and `--progress=json` heartbeat with `subprocess: "flock"` during contended wait.
  if hasFlock then
    let l0 := (dir / "timeout-pure-compile.lock").toString
    let l1 := (dir / "timeout-lean-build.lock").toString
    let h0 ← IO.Process.spawn {
      cmd := "/usr/bin/flock", args := #["-n", l0, "/bin/sh", "-c", "echo READY; sleep 0.7"]
      stdout := .piped, stderr := .null
    }
    let h1 ← IO.Process.spawn {
      cmd := "/usr/bin/flock", args := #["-n", l1, "/bin/sh", "-c", "echo READY; read _"]
      stdin := .piped, stdout := .piped, stderr := .null
    }
    try
      assertEq (strTrim (← h0.stdout.getLine)) "READY" "timeout fixture lock0 ready"
      assertEq (strTrim (← h1.stdout.getLine)) "READY" "timeout fixture lock1 ready"
      let capturedJson ← IO.mkRef (#[] : Array String)
      let tStart ← Ffi.nowMs
      let timedOut ← Progress.withSession "build" "web" .json true (heartbeatMsOpt := some 120)
        (capturedJson := some capturedJson) (act := do
          try
            Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
              (pure ()) 60 (waitTimeoutSec? := some 1)
            pure false
          catch e =>
            pure (Toolchain.isLockTimeoutError e))
      let elapsedMs := ((← Ffi.nowMs) - tStart).toNat
      assertCond timedOut "single-deadline timeout threw blocked: compile lock timeout"
      assertCond (elapsedMs < 2400) s!"single deadline covered both locks without doubling (elapsed {elapsedMs}ms)"
      let afterL0 ← IO.Process.output { cmd := "/usr/bin/flock", args := #["-n", l0, "-c", "true"] }
      assertEq afterL0.exitCode 0 "first lock released cleanly when second lock timed out"
      let events ← capturedJson.get
      let hasFlockHeartbeat := events.any fun ln =>
        containsSub ln "\"event\":\"heartbeat\"" && containsSub ln "\"subprocess\":\"flock\""
      assertCond hasFlockHeartbeat s!"--progress=json emitted flock heartbeat during wait; events={events}"

      -- Also verify lockedArgv wrapper exits 75 with `blocked:` when busy, vs compiler failures (exit 1 or compiler's own exit 75 without marker).
      let (wCmd, wArgs) := Toolchain.lockedArgv "/bin/sh" #["-c", "exit 1"] 30 1
      let busyOut ← IO.Process.output {
        cmd := wCmd
        args := (wArgs.set! 4 l0).set! 5 l1
        env := #[("LAKEPORT_COMPILE_LOCK_WAIT_SEC", some "0")]
      }
      assertEq busyOut.exitCode 75 s!"lockedArgv busy timeout exited 75 (got {busyOut.exitCode}): {busyOut.stderr}"
      assertCond (Toolchain.isToolLockTimeout busyOut.exitCode busyOut.stderr) s!"lockedArgv timeout classified as lockTimeout: {busyOut.stderr}"
      let freeL0 := (dir / "free-pure-compile.lock").toString
      let freeL1 := (dir / "free-lean-build.lock").toString
      let compOut ← IO.Process.output {
        cmd := wCmd
        args := (wArgs.set! 4 freeL0).set! 5 freeL1
      }
      assertEq compOut.exitCode 1 "compiler failure under free locks exits 1 (distinct from lock timeout 75)"
      assertCond (!Toolchain.isToolLockTimeout compOut.exitCode compOut.stderr) "compiler failure does not trigger lockTimeout"
      let (w75Cmd, w75Args) := Toolchain.lockedArgv "/bin/sh" #["-c", "echo 'compiler custom exit 75' >&2; exit 75"] 30 1
      let comp75Out ← IO.Process.output {
        cmd := w75Cmd
        args := (w75Args.set! 4 freeL0).set! 5 freeL1
      }
      assertEq comp75Out.exitCode 75 "wrapped compiler's own exit 75 is preserved"
      assertCond (!Toolchain.isToolLockTimeout comp75Out.exitCode comp75Out.stderr)
        s!"wrapped compiler's own exit 75 without marker is classified as build failure, not lockTimeout: {comp75Out.stderr}"

      -- Verify lockedArgvWrapperSh lockdir path: dead-PID reclaim, live-PID protection, timeout exit 75 + blocked:
      let wldL0 := (dir / "wrapper-ld-pure-compile.lock").toString
      let wldL1 := (dir / "wrapper-ld-lean-build.lock").toString
      let wld0 := Toolchain.lockdirPathFor wldL0
      let deadShort ← IO.Process.output { cmd := "/bin/sh", args := #["-c", "echo $$"] }
      let deadPidW := (strTrim deadShort.stdout).toNat?.getD 999999
      IO.FS.createDirAll wld0
      IO.FS.writeFile (wld0 / "owner") s!"pid={deadPidW}\nstart_time=99999\ntoken=wdead\ncmd=dead\n"
      let (wOkCmd, wOkArgs) := Toolchain.lockedArgv "/bin/sh" #["-c", "grep -q '^cmd=' \"$1/owner\"", "_", wld0.toString] 30 2
      let wReclaim ← IO.Process.output {
        cmd := wOkCmd
        args := (wOkArgs.set! 4 wldL0).set! 5 wldL1
        env := #[("LAKEPORT_COMPILE_LOCK_BACKEND", some "lockdir")]
      }
      assertEq wReclaim.exitCode 0 s!"lockedArgv lockdir path reclaimed dead PID and wrote cmd=: {wReclaim.stderr}"
      let myPidW ← Ffi.getPid
      let myStWProbe ← Ffi.procStartTime myPidW
      let myStW := if myStWProbe.startsWith "OK:" then strDrop myStWProbe 3 else "unknown"
      IO.FS.createDirAll wld0
      IO.FS.writeFile (wld0 / "owner") s!"pid={myPidW}\nstart_time={myStW}\ntoken=wlive\ncmd=live-holder\n"
      let wLive ← IO.Process.output {
        cmd := wOkCmd
        args := (wOkArgs.set! 4 wldL0).set! 5 wldL1
        env := #[("LAKEPORT_COMPILE_LOCK_BACKEND", some "lockdir"), ("LAKEPORT_COMPILE_LOCK_WAIT_SEC", some "1")]
      }
      assertEq wLive.exitCode 75 s!"lockedArgv lockdir path did not reclaim live PID (exit {wLive.exitCode}): {wLive.stderr}"
      assertCond (Toolchain.isToolLockTimeout wLive.exitCode wLive.stderr) s!"lockedArgv lockdir live timeout emits blocked: {wLive.stderr}"
      assertCond (← (wld0 / "owner").pathExists) "lockedArgv lockdir live owner remained intact"
      let _ ← Toolchain.removeLockdirIfTokenMatches wld0 "wlive" true
    finally
      try
        h1.stdin.putStrLn "release"
        h1.stdin.flush
      catch _ => pure ()
      let _ ← try h0.wait catch _ => pure 0
      let _ ← try h1.wait catch _ => pure 0

  -- 6. Cancellation mid-wait: no orphan holder child and no retained first lock (flock + lockdir).
  if hasFlock then
    let l0 := (dir / "cancel-flock-pure-compile.lock").toString
    let l1 := (dir / "cancel-flock-lean-build.lock").toString
    let h1 ← IO.Process.spawn {
      cmd := "/usr/bin/flock", args := #["-n", l1, "/bin/sh", "-c", "echo READY; read _"]
      stdin := .piped, stdout := .piped, stderr := .null
    }
    try
      assertEq (strTrim (← h1.stdout.getLine)) "READY" "cancel fixture lock1 ready"
      let cancelRef ← IO.mkRef false
      let waitTask ← IO.asTask (prio := .dedicated) do
        Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
          (pure ()) 60 (waitTimeoutSec? := some 60) (cancelRef? := some cancelRef)
      -- Wait until waiter has acquired lock0 and is blocked on lock1
      let mut l0Busy := false
      for _ in [0:40] do
        let p ← IO.Process.output { cmd := "/usr/bin/flock", args := #["-n", l0, "-c", "true"] }
        if p.exitCode != 0 then
          l0Busy := true
          break
        IO.sleep 25
      assertCond l0Busy "flock cancellation fixture observed lock0 acquired while waiting on lock1"
      let tCancel ← Ffi.nowMs
      cancelRef.set true
      let waitRes ← IO.wait waitTask
      let cancelMs := ((← Ffi.nowMs) - tCancel).toNat
      match waitRes with
      | .ok () => throw <| IO.userError "cancelled lock wait unexpectedly succeeded"
      | .error e =>
        assertCond (containsSub e.toString "cancelled") s!"cancelled lock wait returned cancel error: {e}"
      assertCond (cancelMs < 3000) s!"cancellation settled promptly ({cancelMs}ms)"
      let afterCancelL0 ← IO.Process.output { cmd := "/usr/bin/flock", args := #["-n", l0, "-c", "true"] }
      assertEq afterCancelL0.exitCode 0 "no retained first lock after flock cancellation"
      let orphanCheck ← IO.Process.output {
        cmd := "/bin/sh", args := #["-c", "ps -eo args= | grep -F \"$1\" | grep -v grep || true", "_", l0]
      }
      assertEq (strTrim orphanCheck.stdout) "" s!"no orphan holder child after flock cancellation: {orphanCheck.stdout}"
    finally
      try
        h1.stdin.putStrLn "release"
        h1.stdin.flush
      catch _ => pure ()
      let _ ← try h1.wait catch _ => pure 0

  do
    let l0 := (dir / "cancel-ld-pure-compile.lock").toString
    let l1 := (dir / "cancel-ld-lean-build.lock").toString
    let ld0 := Toolchain.lockdirPathFor l0
    let ld1 := Toolchain.lockdirPathFor l1
    let some tok1 ← Toolchain.tryAcquireLockdirOnce ld1
      | throw <| IO.userError "failed to acquire lockdir1 for cancel fixture"
    try
      let cancelRef ← IO.mkRef false
      let waitTask ← IO.asTask (prio := .dedicated) do
        Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
          (pure ()) 60 (waitTimeoutSec? := some 60) (forceLockdir := true) (cancelRef? := some cancelRef)
      for _ in [0:40] do
        if ← (ld0 / "owner").pathExists then break
        IO.sleep 25
      assertCond (← (ld0 / "owner").pathExists) "lockdir cancel fixture observed lockdir0 acquired while waiting on lockdir1"
      cancelRef.set true
      let waitRes ← IO.wait waitTask
      match waitRes with
      | .ok () => throw <| IO.userError "cancelled lockdir wait unexpectedly succeeded"
      | .error e =>
        assertCond (containsSub e.toString "cancelled") s!"cancelled lockdir wait returned cancel error: {e}"
      assertCond (!(← ld0.pathExists)) "no retained first lockdir after cancellation"
    finally
      let _ ← Toolchain.removeLockdirIfTokenMatches ld1 tok1 true

  -- 7. (Review 1a) Stop AFTER locks are acquired while a TERM-ignoring child (+ grandchild)
  --    and a concurrent runBatchSettled batch are running:
  --    - locks remain held while child is still alive during grace window;
  --    - shutdown completes within a small bound (TERM -> 2s grace -> KILL -> reap group);
  --    - zero descendants survive;
  --    - another process can immediately take both locks afterward.
  if hasFlock then
    let l0 := (dir / "active-cancel-pure-compile.lock").toString
    let l1 := (dir / "active-cancel-lean-build.lock").toString
    let readyF := dir / "term-ignore-ready.txt"
    let marker := s!"lp-term-ignore-marker-{← Ffi.getPid}-{← Ffi.nowMs}"
    let pyScript :=
      "import pathlib, signal, subprocess, sys, time\n" ++
      "signal.signal(signal.SIGTERM, signal.SIG_IGN)\n" ++
      "ready, marker = sys.argv[1], sys.argv[2]\n" ++
      "grand = subprocess.Popen(['python3', '-c', 'import signal, time; signal.signal(signal.SIGTERM, signal.SIG_IGN); time.sleep(60)', marker])\n" ++
      "pathlib.Path(ready).write_text(f'{grand.pid}\\n')\n" ++
      "time.sleep(60)\n"
    Toolchain.clearCompileLockCancel
    try
      let workTask ← IO.asTask (prio := .dedicated) do
        Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
          (do
            let _ ← WasmCache.runBatchSettled #["w1", "w2"] fun tag => do
              let rFile := if tag == "w1" then readyF.toString else (dir / "term-ignore-ready-2.txt").toString
              Toolchain.runCancellableProcess "/usr/bin/timeout"
                #["--kill-after=5", "900", "python3", "-c", pyScript, rFile, s!"{marker}-{tag}"]
                (timeoutSec := 915)
            pure ())
          60 (waitTimeoutSec? := some 10)
      -- Wait until locks are acquired AND the TERM-ignoring child+grandchild are active
      let mut childReady := false
      for _ in [0:120] do
        if ← readyF.pathExists then
          childReady := true
          break
        IO.sleep 25
      assertCond childReady "TERM-ignoring active child started under acquired compile locks"
      let busyBefore ← IO.Process.output { cmd := "/usr/bin/flock", args := #["-n", l0, "-c", "true"] }
      assertCond (busyBefore.exitCode != 0) "lock0 is held while TERM-ignoring child is active"

      let tCancel ← Ffi.nowMs
      Toolchain.requestCompileLockCancel
      -- During the 2s grace window (200ms after cancel), TERM-ignoring child is still alive so lock MUST stay held
      IO.sleep 200
      let busyDuringGrace ← IO.Process.output { cmd := "/usr/bin/flock", args := #["-n", l0, "-c", "true"] }
      assertCond (busyDuringGrace.exitCode != 0) "locks must NOT be released while TERM-ignoring child is still running"

      let joinRes ← IO.wait workTask
      let cancelMs := ((← Ffi.nowMs) - tCancel).toNat
      match joinRes with
      | .ok () => pure () -- runBatchSettled returns settled array with per-worker .error "compile cancelled"
      | .error e =>
        assertCond (containsSub e.toString "cancelled") s!"active cancel returned unexpected error: {e}"
      assertCond (cancelMs < 6000) s!"active TERM-ignoring cancel completed within small bound ({cancelMs}ms)"

      -- Zero descendants survive
      let survCheck ← IO.Process.output {
        cmd := "/bin/sh", args := #["-c", "ps -eo args= | grep -F \"$1\" | grep -v grep || true", "_", marker]
      }
      assertEq (strTrim survCheck.stdout) "" s!"no TERM-ignoring child or grandchild survived cancel: {survCheck.stdout}"

      -- Another process can immediately acquire both locks
      let afterL0 ← IO.Process.output { cmd := "/usr/bin/flock", args := #["-n", l0, "-c", "true"] }
      let afterL1 ← IO.Process.output { cmd := "/usr/bin/flock", args := #["-n", l1, "-c", "true"] }
      assertEq afterL0.exitCode 0 "lock0 is free for another process after active-work cancel"
      assertEq afterL1.exitCode 0 "lock1 is free for another process after active-work cancel"

      -- Verify GNU timeout --kill-after itself bounds a TERM-ignoring child (no cancellation)
      Toolchain.clearCompileLockCancel
      let tTo ← Ffi.nowMs
      let toOut ← Toolchain.runCancellableProcess "/usr/bin/timeout"
        #["--kill-after=0.4", "0.2", "/bin/sh", "-c", "trap '' TERM; sleep 30"]
        (timeoutSec := 10)
      let toMs := ((← Ffi.nowMs) - tTo).toNat
      assertEq toOut.exitCode 137 s!"timeout --kill-after killed TERM-ignoring child with 137 (got {toOut.exitCode})"
      assertCond (toMs < 3000) s!"timeout --kill-after bounded TERM-ignoring child ({toMs}ms)"
    finally
      Toolchain.clearCompileLockCancel

  -- 8. (Review 1b) Cancel racing a successful acquisition right before `act` runs:
  --    no work is launched (or it is cleaned up) and both locks are released (flock + lockdir).
  for useLd in #[false, true] do
    if !useLd && !hasFlock then continue
    let tag := if useLd then "lockdir" else "flock"
    let l0 := (dir / s!"race-cancel-{tag}-pure-compile.lock").toString
    let l1 := (dir / s!"race-cancel-{tag}-lean-build.lock").toString

    -- 8a. Deterministic post-acquire race: cancel arrives immediately after both locks are acquired, before `act`
    let cancelRef ← IO.mkRef false
    let actRanRef ← IO.mkRef false
    let raceRes : Except IO.Error Unit ← try
      Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
        (actRanRef.set true) 60 (waitTimeoutSec? := some 5)
        (forceLockdir := useLd) (cancelRef? := some cancelRef)
        (afterAcquireHook? := some (cancelRef.set true))
      pure (.ok ())
    catch e =>
      pure (.error e)
    match raceRes with
    | .ok () => throw <| IO.userError s!"{tag}: cancel racing acquisition unexpectedly ran act"
    | .error e =>
      assertCond (containsSub e.toString "cancelled") s!"{tag}: race cancel returned cancel error: {e}"
    assertCond (!(← actRanRef.get)) s!"{tag}: act was NOT launched when cancel raced acquisition"
    if useLd then
      assertCond (!(← (Toolchain.lockdirPathFor l0).pathExists) && !(← (Toolchain.lockdirPathFor l1).pathExists))
        "lockdir: both lockdirs released after acquisition cancel race"
    else
      let f0 ← IO.Process.output { cmd := "/usr/bin/flock", args := #["-n", l0, "-c", "true"] }
      let f1 ← IO.Process.output { cmd := "/usr/bin/flock", args := #["-n", l1, "-c", "true"] }
      assertEq f0.exitCode 0 "flock: lock0 released after acquisition cancel race"
      assertEq f1.exitCode 0 "flock: lock1 released after acquisition cancel race"
      let orphanCheck ← IO.Process.output {
        cmd := "/bin/sh", args := #["-c", "ps -eo args= | grep -F \"$1\" | grep -v grep || true", "_", l0]
      }
      assertEq (strTrim orphanCheck.stdout) "" s!"flock: no orphan holder after acquisition cancel race: {orphanCheck.stdout}"

    -- 8b. Pre-cancelled fast path when locks are free: act never runs, locks stay free
    let preActRan ← IO.mkRef false
    let preRes : Except IO.Error Unit ← try
      Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
        (preActRan.set true) 60 (waitTimeoutSec? := some 5)
        (forceLockdir := useLd) (cancelRef? := some cancelRef)
      pure (.ok ())
    catch e =>
      pure (.error e)
    match preRes with
    | .ok () => throw <| IO.userError s!"{tag}: pre-cancelled call unexpectedly ran act"
    | .error e =>
      assertCond (containsSub e.toString "cancelled") s!"{tag}: pre-cancelled returned cancel error: {e}"
    assertCond (!(← preActRan.get)) s!"{tag}: pre-cancelled call did not launch act"

  -- 8c. Live concurrent holder-release vs cancel race on flock: zero leaks, both locks released
  if hasFlock then
    let l0 := (dir / "live-race-pure-compile.lock").toString
    let l1 := (dir / "live-race-lean-build.lock").toString
    let marker := s!"lp-live-race-{← Ffi.getPid}-{← Ffi.nowMs}"
    for delayMs in #[0, 10, 25] do
      let h0 ← IO.Process.spawn {
        cmd := "/usr/bin/flock", args := #["-n", l0, "/bin/sh", "-c", "echo READY; read _"]
        stdin := .piped, stdout := .piped, stderr := .null
      }
      let tok ← Ffi.cancelTokenNew
      try
        assertEq (strTrim (← h0.stdout.getLine)) "READY" "live race holder ready"
        let cancelRef ← IO.mkRef false
        let t ← IO.asTask (prio := .dedicated) do
          Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
            (do
              let _ ← Toolchain.runCancellableProcess "/bin/sh"
                #["-c", "trap '' TERM; exec sleep 30", marker]
                (graceMs := 300) (cancelToken := tok)
              pure ())
            60 (waitTimeoutSec? := some 10) (cancelRef? := some cancelRef)
        IO.sleep 60
        -- Release holder and cancel concurrently around the acquisition edge
        try h0.stdin.putStrLn "release"; h0.stdin.flush catch _ => pure ()
        if delayMs > 0 then IO.sleep (UInt32.ofNat delayMs)
        cancelRef.set true
        Ffi.cancelTokenCancel tok
        let _ ← IO.wait t
        let _ ← try h0.wait catch _ => pure 0
        let f0 ← IO.Process.output { cmd := "/usr/bin/flock", args := #["-n", l0, "-c", "true"] }
        let f1 ← IO.Process.output { cmd := "/usr/bin/flock", args := #["-n", l1, "-c", "true"] }
        assertEq f0.exitCode 0 s!"live race (delay {delayMs}ms): lock0 released"
        assertEq f1.exitCode 0 s!"live race (delay {delayMs}ms): lock1 released"
        let surv ← IO.Process.output {
          cmd := "/bin/sh", args := #["-c", "ps -eo args= | grep -F \"$1\" | grep -v grep || true", "_", marker]
        }
        assertEq (strTrim surv.stdout) "" s!"live race (delay {delayMs}ms): no surviving descendant"
      finally
        Ffi.cancelTokenFree tok
        try h0.stdin.putStrLn "release"; h0.stdin.flush catch _ => pure ()
        let _ ← try h0.wait catch _ => pure 0

  -- 9. (Review 2) Residual group on ordinary leader exit + cancel racing immediate leader exit:
  --    leader exits 0 immediately after forking a TERM-ignoring grandchild.
  --    The owned process group MUST be drained (TERM -> grace -> KILL -> ESRCH) before return/lock release.
  if hasFlock then
    let l0 := (dir / "residual-pure-compile.lock").toString
    let l1 := (dir / "residual-lean-build.lock").toString

    -- 9a. Ordinary leader exit (no cancel) leaving TERM-ignoring grandchild
    let markerA := s!"lp-residual-ord-{← Ffi.getPid}-{← Ffi.nowMs}"
    let readyA := dir / "residual-ord-ready.txt"
    let leaderScript :=
      "import pathlib, signal, subprocess, sys\n" ++
      "ready, marker = sys.argv[1], sys.argv[2]\n" ++
      "g = subprocess.Popen(['python3', '-c', 'import signal, time; signal.signal(signal.SIGTERM, signal.SIG_IGN); time.sleep(60)', marker])\n" ++
      "pathlib.Path(ready).write_text(f'{g.pid}\\n')\n" ++
      "sys.exit(0)\n"
    let t0A ← Ffi.nowMs
    let ordOut ← Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
      (Toolchain.runCancellableProcess "python3" #["-c", leaderScript, readyA.toString, markerA] (graceMs := 400))
      60 (waitTimeoutSec? := some 5)
    let elapsedA := ((← Ffi.nowMs) - t0A).toNat
    assertEq ordOut.exitCode 0 s!"ordinary leader exit returned 0 after draining residual group (got {ordOut.exitCode})"
    assertCond (← readyA.pathExists) "ordinary leader spawned grandchild before exiting"
    assertCond (elapsedA < 4000) s!"ordinary leader residual-group drain bounded ({elapsedA}ms)"
    let survA ← IO.Process.output {
      cmd := "/bin/sh", args := #["-c", "ps -eo args= | grep -F \"$1\" | grep -v grep || true", "_", markerA]
    }
    assertEq (strTrim survA.stdout) "" s!"no residual grandchild survived ordinary leader exit: {survA.stdout}"
    let afterOrd0 ← IO.Process.output { cmd := "/usr/bin/flock", args := #["-n", l0, "-c", "true"] }
    assertEq afterOrd0.exitCode 0 "locks released after ordinary leader residual group drained"

    -- 9b. Cancel racing immediate leader exit leaving TERM-ignoring grandchild
    let markerB := s!"lp-residual-race-{← Ffi.getPid}-{← Ffi.nowMs}"
    let readyB := dir / "residual-race-ready.txt"
    let tokB ← Ffi.cancelTokenNew
    try
      let tRace ← IO.asTask (prio := .dedicated) do
        Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
          (do
            let _ ← Toolchain.runCancellableProcess "python3"
              #["-c", leaderScript, readyB.toString, markerB]
              (graceMs := 400) (cancelToken := tokB)
            pure ())
          60 (waitTimeoutSec? := some 5)
      for _ in [0:80] do
        if ← readyB.pathExists then break
        IO.sleep 10
      let tCancelB ← Ffi.nowMs
      Ffi.cancelTokenCancel tokB
      let _ ← IO.wait tRace
      let elapsedB := ((← Ffi.nowMs) - tCancelB).toNat
      assertCond (elapsedB < 4000) s!"cancel racing immediate leader exit settled promptly ({elapsedB}ms)"
      let survB ← IO.Process.output {
        cmd := "/bin/sh", args := #["-c", "ps -eo args= | grep -F \"$1\" | grep -v grep || true", "_", markerB]
      }
      assertEq (strTrim survB.stdout) "" s!"no grandchild survived cancel-vs-leader-exit race: {survB.stdout}"
      let afterB0 ← IO.Process.output { cmd := "/usr/bin/flock", args := #["-n", l0, "-c", "true"] }
      let afterB1 ← IO.Process.output { cmd := "/usr/bin/flock", args := #["-n", l1, "-c", "true"] }
      assertEq afterB0.exitCode 0 "lock0 released after cancel-vs-leader-exit race"
      assertEq afterB1.exitCode 0 "lock1 released after cancel-vs-leader-exit race"
    finally
      Ffi.cancelTokenFree tokB

  -- 10. (Review 3) Bounded polling under continuous stdout + stderr flood during cancellation:
  --     draining must stay bounded per tick so cancellation completes within a small bound.
  if hasFlock then
    let l0 := (dir / "flood-pure-compile.lock").toString
    let l1 := (dir / "flood-lean-build.lock").toString
    let readyFlood := dir / "flood-ready.txt"
    let markerFlood := s!"lp-flood-marker-{← Ffi.getPid}-{← Ffi.nowMs}"
    let floodScript :=
      "import os, pathlib, signal, sys\n" ++
      "signal.signal(signal.SIGTERM, signal.SIG_IGN)\n" ++
      "pathlib.Path(sys.argv[1]).write_text('ready\\n')\n" ++
      "chunk = b'X' * 65536\n" ++
      "while True:\n" ++
      "    try:\n" ++
      "        os.write(1, chunk)\n" ++
      "        os.write(2, chunk)\n" ++
      "    except OSError:\n" ++
      "        pass\n"
    let tokF ← Ffi.cancelTokenNew
    try
      let floodTask ← IO.asTask (prio := .dedicated) do
        Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
          (do
            let _ ← Toolchain.runCancellableProcess "python3"
              #["-c", floodScript, readyFlood.toString, markerFlood]
              (graceMs := 500) (cancelToken := tokF)
            pure ())
          60 (waitTimeoutSec? := some 5)
      let mut floodReady := false
      for _ in [0:120] do
        if ← readyFlood.pathExists then
          floodReady := true
          break
        IO.sleep 20
      assertCond floodReady "stream-flood child started"
      IO.sleep 100
      let tFloodCancel ← Ffi.nowMs
      Ffi.cancelTokenCancel tokF
      let floodRes ← IO.wait floodTask
      let floodCancelMs := ((← Ffi.nowMs) - tFloodCancel).toNat
      match floodRes with
      | .ok () => throw <| IO.userError "cancelled stream-flood task unexpectedly returned ok"
      | .error e =>
        assertCond (containsSub e.toString "cancelled") s!"stream-flood cancel returned cancel error: {e}"
      assertCond (floodCancelMs < 4000) s!"cancellation under stdout+stderr flood stayed bounded ({floodCancelMs}ms)"
      let survF ← IO.Process.output {
        cmd := "/bin/sh", args := #["-c", "ps -eo args= | grep -F \"$1\" | grep -v grep || true", "_", markerFlood]
      }
      assertEq (strTrim survF.stdout) "" s!"no stream-flood process survived cancel: {survF.stdout}"
      let afterF0 ← IO.Process.output { cmd := "/usr/bin/flock", args := #["-n", l0, "-c", "true"] }
      let afterF1 ← IO.Process.output { cmd := "/usr/bin/flock", args := #["-n", l1, "-c", "true"] }
      assertEq afterF0.exitCode 0 "lock0 free after stream-flood cancel"
      assertEq afterF1.exitCode 0 "lock1 free after stream-flood cancel"
    finally
      Ffi.cancelTokenFree tokF

  -- 11. (Review A) Lockdir registration & owner-publication failures fail closed (no exec, explicit error,
  --     contender not fooled).
  do
    let l0 := (dir / "failpub-pure-compile.lock").toString
    let l1 := (dir / "failpub-lean-build.lock").toString
    let ld0 := Toolchain.lockdirPathFor l0
    let ld1 := Toolchain.lockdirPathFor l1
    let execMarker := dir / "failpub-must-not-exec.txt"

    -- 11a. Registration failure before `act` runs: aborts, releases lockdirs, never runs `act`
    let actRan ← IO.mkRef false
    let regErr : Except IO.Error Unit ← try
      Ffi.testSetLockFaults 1 0
      Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
        (actRan.set true) 60 (waitTimeoutSec? := some 2) (forceLockdir := true)
      pure (.ok ())
    catch e =>
      pure (.error e)
    finally
      Ffi.testSetLockFaults 0 0
    match regErr with
    | .ok () => throw <| IO.userError "lockdirHoldRegister unexpectedly succeeded under injected publish failure"
    | .error e =>
      assertCond (containsSub e.toString "registration failed") s!"registration failure reported explicitly: {e}"
    assertCond (!(← actRan.get)) "act did not run when lockdir registration failed"
    assertCond (!(← ld0.pathExists) && !(← ld1.pathExists)) "lockdirs cleaned up after registration failure"

    -- 11b. Publication failure during `lp_run_cancellable_pgroup`: child NEVER execs, explicit error
    let pubErr : Except IO.Error Unit ← try
      Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
        (do
          Ffi.testSetLockFaults 1 0
          let _ ← Toolchain.runCancellableProcess "/bin/sh"
            #["-c", "echo RAN > \"$1\"", "_", execMarker.toString]
          pure ())
        60 (waitTimeoutSec? := some 2) (forceLockdir := true)
      pure (.ok ())
    catch e =>
      pure (.error e)
    finally
      Ffi.testSetLockFaults 0 0
    match pubErr with
    | .ok () => throw <| IO.userError "runCancellableProcess unexpectedly succeeded when owner publication failed"
    | .error e =>
      assertCond (containsSub e.toString "owner publication failed") s!"owner publication failure reported explicitly: {e}"
    assertCond (!(← execMarker.pathExists)) "child NEVER exec'd when owner publication failed"
    assertCond (!(← ld0.pathExists) && !(← ld1.pathExists)) "lockdirs released cleanly after aborted pre-exec launch"

  -- 12. (Review B) Undrained process group fails closed and retains locks so contenders stay excluded.
  if hasFlock then
    let l0 := (dir / "undrained-flock-pure-compile.lock").toString
    let l1 := (dir / "undrained-flock-lean-build.lock").toString
    let drainErr : Except IO.Error Unit ← try
      Ffi.testSetLockFaults 0 1
      Toolchain.withCompileLocksUsing #[l0, l1] "/usr/bin/flock" "/usr/bin/timeout"
        (do
          let _ ← Toolchain.runCancellableProcess "/bin/sh" #["-c", "true"]
          pure ())
        60 (waitTimeoutSec? := some 2)
      pure (.ok ())
    catch e =>
      pure (.error e)
    finally
      Ffi.testSetLockFaults 0 0
    match drainErr with
    | .ok () => throw <| IO.userError "undrained group unexpectedly succeeded"
    | .error e =>
      assertCond (containsSub e.toString "undrained_process_group") s!"undrained group reported explicit error: {e}"
    -- Both flock FDs were deliberately retained for the life of this process -> external contender MUST stay excluded!
    let cont0 ← IO.Process.output { cmd := "/usr/bin/flock", args := #["-n", "-E", "75", l0, "-c", "true"] }
    let cont1 ← IO.Process.output { cmd := "/usr/bin/flock", args := #["-n", "-E", "75", l1, "-c", "true"] }
    assertEq cont0.exitCode 75 "flock contender stayed excluded on lock0 after undrained group"
    assertEq cont1.exitCode 75 "flock contender stayed excluded on lock1 after undrained group"


private def testViewTransitionSelectorsAndAtRule : IO Unit := do
  let css :=
    "@layer base { @view-transition { navigation: auto; types: base-slide; } }\n" ++
    "@view-transition { navigation: auto; types: forward, hero-zoom; unknown-desc: foo; }\n" ++
    "@media (min-width: 800px) { @supports (view-transition-name: hero) { @view-transition { navigation: none; } } }\n" ++
    "@view-transition bad-prelude { navigation: auto; }\n" ++
    "::view-transition { background: #000000; }\n" ++
    "::view-transition-group(*) { animation-duration: 300ms; }\n" ++
    "::view-transition-group(hero) { animation-duration: 400ms; }\n" ++
    "::view-transition-image-pair(.card) { isolation: isolate; }\n" ++
    "::view-transition-old(hero.card.elevated) { opacity: 0.5; }\n" ++
    "::view-transition-new(*.card) { opacity: 1; }\n" ++
    "html:active-view-transition { color: #112233; }\n" ++
    ":root:active-view-transition-type(slide-left, back) .panel { opacity: 0.8; }\n" ++
    "::view-transition-group(hero .card) { opacity: 0; }\n" ++
    "::view-transition-group(initial) { opacity: 0; }\n" ++
    ":active-view-transition-type(none) { opacity: 0; }\n" ++
    ":active-view-transition-type() { opacity: 0; }\n"
  let sh ← match CssParser.parseGlobal css "vt.css" "" (0, "vt.css") "app" with
    | .ok s => pure s
    | .error e => throw <| IO.userError s!"parseGlobal failed: {e}"
  let flat := CssParser.flattenAll #[sh]
  assertEq flat.viewTransitionRules.size 3 "3 valid @view-transition rules"
  assertEq flat.viewTransitionRules[0]!.descriptors.size 2 "layer base @view-transition first"
  assertEq flat.viewTransitionRules[1]!.descriptors.size 2 "unlayered @view-transition filters unknown-desc"
  assertEq flat.viewTransitionRules[2]!.media.min (some 800.0) "media-gated @view-transition"
  assertEq flat.rules.size 8 "8 valid view-transition rules (4 invalid skipped)"
  assertEq flat.rules[0]!.chain[0]!.extPseudo 4 "::view-transition extPseudo"
  assertEq flat.rules[0]!.specificity 0x000001 "::view-transition specificity (0,0,1)"
  assertEq flat.rules[1]!.chain[0]!.extPseudo 5 "::view-transition-group(*) extPseudo"
  assertEq flat.rules[1]!.chain[0]!.vtName none "::view-transition-group(*) vtName"
  assertEq flat.rules[1]!.specificity 0x000000 "::view-transition-group(*) specificity (0,0,0)"
  assertEq flat.rules[2]!.chain[0]!.vtName (some "hero") "::view-transition-group(hero) vtName"
  assertEq flat.rules[2]!.specificity 0x000001 "::view-transition-group(hero) specificity (0,0,1)"
  assertEq flat.rules[3]!.chain[0]!.extPseudo 6 "::view-transition-image-pair(.card) extPseudo"
  assertEq flat.rules[3]!.chain[0]!.vtName none "::view-transition-image-pair(.card) vtName"
  assertEq flat.rules[3]!.chain[0]!.vtClasses #["card"] "::view-transition-image-pair(.card) vtClasses"
  assertEq flat.rules[3]!.specificity 0x000001 "::view-transition-image-pair(.card) specificity (0,0,1)"
  assertEq flat.rules[4]!.chain[0]!.extPseudo 7 "::view-transition-old(hero.card.elevated) extPseudo"
  assertEq flat.rules[4]!.chain[0]!.vtName (some "hero") "vt old name"
  assertEq flat.rules[4]!.chain[0]!.vtClasses #["card", "elevated"] "vt old classes"
  assertEq flat.rules[4]!.specificity 0x000003 "::view-transition-old(hero.card.elevated) specificity (0,0,3)"
  assertEq flat.rules[5]!.chain[0]!.extPseudo 8 "::view-transition-new(*.card) extPseudo"
  assertEq flat.rules[5]!.chain[0]!.vtName none "vt new * name"
  assertEq flat.rules[5]!.chain[0]!.vtClasses #["card"] "vt new * classes"
  assertEq flat.rules[5]!.specificity 0x000001 "::view-transition-new(*.card) specificity (0,0,1)"
  assertEq flat.rules[6]!.chain[0]!.predicates[0]!.kind 9 ":active-view-transition pred kind"
  assertEq flat.rules[6]!.specificity 0x000101 "html:active-view-transition specificity (0,1,1)"
  assertEq flat.rules[7]!.chain[1]!.predicates[0]!.kind 10 ":active-view-transition-type pred kind"
  assertEq flat.rules[7]!.chain[1]!.predicates[0]!.vtTypes #["slide-left", "back"] ":active-view-transition-type args"
  let blob ← match LpCss.encode flat.rules flat.keyframes flat.registrations flat.fontFaces flat.counterStyles flat.positionTries flat.fontFeatureValues flat.fontPaletteValues flat.viewTransitionRules with
    | .ok b => pure b
    | .error e => throw <| IO.userError s!"encode failed: {e}"
  let dec ← match LpCss.verify blob flat.rules flat.keyframes flat.registrations flat.fontFaces flat.counterStyles flat.positionTries flat.fontFeatureValues flat.fontPaletteValues flat.viewTransitionRules with
    | .ok d => pure d
    | .error e => throw <| IO.userError s!"verify failed: {e}"
  assertCond ((dec.flags &&& 0x8000) != 0) "ext flag 0x8000 set"
  assertEq dec.viewTransitionRules.size 3 "decoded 3 @view-transition rules"
  let insp ← match LpCss.inspectBytes blob with
    | .ok j => pure j
    | .error e => throw <| IO.userError s!"inspectBytes failed: {e}"
  assertCond (containsSub insp.compress "\"view_transition_rules_count\":3") "inspectBytes reports view_transition_rules_count"

private def testStarter : IO Unit := do
  let result ← IO.Process.output {
    cmd := "node"
    args := #[(Toolchain.cliDir / "tests/starter.test.mjs").toString]
    env := ← Toolchain.buildEnv
  }
  assertCond (result.exitCode == 0) s!"starter failed:\n{result.stdout}\n{result.stderr}"

/-- Verify real Binaryen `wasm-split` multi-chunk emission (`core.wasm` + `chunk-deferred.wasm`),
    `hydration-manifest.json` metadata/SHA-256/gzip sizes, Node `WebAssembly.compile` validation,
    and `--no-split` fallback to `eager-core`. -/
private def testWasmSplitMultiChunk (workRoot : System.FilePath) : IO Unit := do
  let splitBin := Toolchain.wasmSplitBin
  let wasmAsBin := splitBin.parent.getD (System.FilePath.mk ".") / "wasm-as"
  assertCond (← splitBin.pathExists) s!"Binaryen wasm-split must exist at {splitBin}"
  assertCond (← wasmAsBin.pathExists) s!"Binaryen wasm-as must exist at {wasmAsBin}"

  let dir := workRoot / "wasm-split-test"
  removeDirIfExists dir
  let webDir := dir / "web"
  let wasmDir := webDir / "wasm"
  IO.FS.createDirAll wasmDir

  let watPath := dir / "app_lp2.wat"
  let watSrc :=
    "(module\n" ++
    "  (memory (export \"memory\") 1)\n" ++
    "  (func $l_App_Main_render (export \"render\") (param i32) (result i32)\n" ++
    "    (call $l_App_Settings_view (local.get 0)))\n" ++
    "  (func $l_App_Settings_view (param i32) (result i32)\n" ++
    "    (i32.add (local.get 0) (call $l_App_Settings_helper (i32.const 7))))\n" ++
    "  (func $l_App_Settings_helper (param i32) (result i32)\n" ++
    "    (i32.mul (local.get 0) (i32.const 3)))\n" ++
    ")\n"
  IO.FS.writeFile watPath watSrc
  let appWasm := wasmDir / "app_lp2.wasm"
  let appJs := wasmDir / "app_lp2.js"
  IO.FS.writeFile appJs "export default {};\n"
  let asRes ← IO.Process.output { cmd := wasmAsBin.toString, args := #["-g", watPath.toString, "-o", appWasm.toString] }
  assertCond (asRes.exitCode == 0) s!"wasm-as failed: {asRes.stderr}"

  let modOrder : Array String := #["App.Main", "App.Settings"]
  let mut modDeps : Std.HashMap String (Array String) := {}
  modDeps := modDeps.insert "App.Main" #["App.Settings"]
  modDeps := modDeps.insert "App.Settings" #[]
  let routes : Array WasmSplit.RouteHydrationEntry := #[
    { route := "/", htmlFile := "index.html", staticOnly := false, strategy := "eager" },
    { route := "/settings", htmlFile := "settings/index.html", staticOnly := false, strategy := "interaction" }
  ]

  -- 1. Real multi-chunk split + Node WebAssembly.compile verification
  let (manifestPath, manifest) ← match ← WasmSplit.emitHydrationManifest
      webDir "split-demo" "web-ssg" true modOrder modDeps routes none
      { splitOverride := some true, deferredModules := #["App.Settings"], deferredRoutes := #["/settings"], verifyWithNode := true } with
    | .ok r => pure r
    | .error e => throw <| IO.userError s!"emitHydrationManifest failed: {e}"
  assertCond (← manifestPath.pathExists) "hydration-manifest.json written"
  assertEq ((manifest.getObjValAs? String "splitting_mode").toOption.getD "") "wasm-split-deferred" "splitting_mode"
  let caps := (manifest.getObjVal? "toolchain_capabilities").toOption.getD (.mkObj [])
  assertEq ((caps.getObjValAs? String "secondary_module_split_status").toOption.getD "") "split-active" "secondary_module_split_status"
  let defArr := match manifest.getObjVal? "deferred_chunks" with
    | .ok (.arr xs) => xs
    | _ => #[]
  assertEq defArr.size 1 "deferred_chunks count"
  let defChunk := defArr[0]!
  assertEq ((defChunk.getObjValAs? String "id").toOption.getD "") "deferred" "deferred chunk id"
  assertEq ((defChunk.getObjValAs? String "wasm").toOption.getD "") "/wasm/chunk-deferred.wasm" "deferred wasm url"
  assertCond (((defChunk.getObjValAs? String "wasm_sha256").toOption.getD "").length == 64) "deferred sha256"
  assertCond (((defChunk.getObjValAs? Nat "wasm_raw_bytes").toOption.getD 0) > 0) "deferred raw bytes > 0"
  assertCond (((defChunk.getObjValAs? Nat "wasm_gzip_bytes").toOption.getD 0) > 0) "deferred gzip bytes > 0"
  assertCond (((defChunk.getObjValAs? Nat "split_function_count").toOption.getD 0) >= 2) "split_function_count >= 2"
  assertEq ((defChunk.getObjValAs? Bool "node_wasm_validated").toOption.getD false) true "node_wasm_validated"
  assertCond (← (wasmDir / "core.wasm").pathExists) "core.wasm exists"
  assertCond (← (wasmDir / "core.wasm.gz").pathExists) "core.wasm.gz exists"
  assertCond (← (wasmDir / "chunk-deferred.wasm").pathExists) "chunk-deferred.wasm exists"
  assertCond (← (wasmDir / "chunk-deferred.wasm.gz").pathExists) "chunk-deferred.wasm.gz exists"
  assertCond (← (wasmDir / "core.wasm.placeholders").pathExists) "core.wasm.placeholders exists"

  -- 2. Explicit --no-split falls back cleanly to eager-core
  let (_, eagerManifest) ← match ← WasmSplit.emitHydrationManifest
      webDir "split-demo" "web-ssg" true modOrder modDeps routes none
      { splitOverride := some false } with
    | .ok r => pure r
    | .error e => throw <| IO.userError s!"emitHydrationManifest (--no-split) failed: {e}"
  assertEq ((eagerManifest.getObjValAs? String "splitting_mode").toOption.getD "") "eager-core" "no-split mode"
  let eagerCaps := (eagerManifest.getObjVal? "toolchain_capabilities").toOption.getD (.mkObj [])
  assertEq ((eagerCaps.getObjValAs? String "secondary_module_split_status").toOption.getD "") "disabled-by-flag" "no-split status"
  let eagerDef := match eagerManifest.getObjVal? "deferred_chunks" with
    | .ok (.arr xs) => xs
    | _ => #[]
  assertEq eagerDef.size 0 "no-split deferred_chunks empty"

/-- Verify `--release` vs `--distribute` intent separation and fail-closed signing refusal across
    CLI argument parsing, `lakeport.json` config, and all native packagers (Android, iOS, macOS, Linux, Windows). -/
private def testDistributeIntentSeparation (workRoot : System.FilePath) : IO Unit := do
  let dir := workRoot / "distribute-intent"
  removeDirIfExists dir
  IO.FS.createDirAll dir
  let dummyGenDir := dir / "gen-c"
  IO.FS.createDirAll dummyGenDir
  let dummyLpcss := dir / "bundle.lpcss"
  IO.FS.writeBinFile dummyLpcss ByteArray.empty

  -- 1. CLI argument parsing: `--release` and `--distribute` are distinct; `--distribute` implies `--release`.
  -- `--no-lto` is an explicit web-release opt-out; LTO is never dropped automatically.
  match Build.parseBuildCliArgs ["web", "/tmp/demo", "--release", "--no-lto"] with
  | .ok o =>
    assertCond (o.release && o.noLto && !o.sizeMax) "web --release --no-lto parses as release without LTO"
  | other => throw <| IO.userError s!"unexpected parseBuildCliArgs --no-lto: {reprStr other}"
  match Build.parseBuildCliArgs ["web", "/tmp/demo", "--no-lto"] with
  | .err _ => pure ()
  | other => throw <| IO.userError s!"--no-lto without --release must be rejected: {reprStr other}"
  match Build.parseBuildCliArgs ["android", "/tmp/demo", "--release", "--no-lto"] with
  | .err _ => pure ()
  | other => throw <| IO.userError s!"--no-lto on a native target must be rejected: {reprStr other}"
  match Build.parseBuildCliArgs ["web", "/tmp/demo", "--size-max"] with
  | .ok o => assertCond (o.release && o.sizeMax) "--size-max implies release"
  | other => throw <| IO.userError s!"unexpected parseBuildCliArgs --size-max: {reprStr other}"
  match Build.parseBuildCliArgs ["android", "/tmp/demo"] with
  | .ok o =>
    assertEq o.release false "plain build release=false"
    assertEq o.distribute false "plain build distribute=false"
  | other => throw <| IO.userError s!"unexpected parseBuildCliArgs plain: {reprStr other}"

  match Build.parseBuildCliArgs ["android", "/tmp/demo", "--release"] with
  | .ok o =>
    assertEq o.release true "--release sets release=true"
    assertEq o.distribute false "--release does not set distribute"
  | other => throw <| IO.userError s!"unexpected parseBuildCliArgs --release: {reprStr other}"

  match Build.parseBuildCliArgs ["android", "/tmp/demo", "--distribute"] with
  | .ok o =>
    assertEq o.release true "--distribute implies release=true"
    assertEq o.distribute true "--distribute sets distribute=true"
  | other => throw <| IO.userError s!"unexpected parseBuildCliArgs --distribute: {reprStr other}"

  -- 2. Android: `--distribute` fails closed without real keystore credentials or when keystore is missing.
  let androidNoCreds : ApkPackager.ApkBuildSpec := {
    appName := "demo", applicationId := "com.lakeport.demo", title := "Demo",
    lpcss := dummyLpcss, generatedCDir := some dummyGenDir, outApk := dir / "demo.apk",
    release := true, distribute := true
  }
  let androidRefusedMissing ← try
    let _ ← ApkPackager.packageApk androidNoCreds
    pure false
  catch e =>
    pure (containsSub e.toString "debug.keystore" && containsSub e.toString "LAKEPORT_ANDROID_KEYSTORE")
  assertCond androidRefusedMissing "Android packageApk refuses --distribute without release signing credentials"

  let androidBadKs : ApkPackager.ApkBuildSpec := {
    androidNoCreds with
    releaseKeystore := some (dir / "missing.keystore"),
    releaseKeyAlias := some "release",
    releaseStorePassword := some "storepass",
    releaseKeyPassword := some "keypass"
  }
  let androidRefusedBadKs ← try
    let _ ← ApkPackager.packageApk androidBadKs
    pure false
  catch e =>
    pure (containsSub e.toString "does not exist")
  assertCond androidRefusedBadKs "Android packageApk refuses nonexistent release keystore"

  let dummyKs := dir / "release.keystore"
  IO.FS.writeBinFile dummyKs (ByteArray.mk #[1, 2, 3, 4])
  let androidValidKs ← ApkPackager.validateDistribution { androidBadKs with releaseKeystore := some dummyKs }
  assertCond androidValidKs.isSome "Android validateDistribution accepts complete existing keystore credentials"

  -- 3. iOS: `--distribute` refuses missing identity, ad-hoc `-`, and missing/nonexistent provisioning profile.
  let iosNoCreds : IosPackager.IosBuildSpec := {
    appName := "demo", bundleId := "com.lakeport.demo", title := "Demo",
    lpcss := dummyLpcss, generatedCDir := some dummyGenDir, outApp := dir / "demo.app",
    release := true, distribute := true
  }
  let iosRefusedMissingId ← try
    let _ ← IosPackager.packageIosSimApp iosNoCreds
    pure false
  catch e =>
    pure (containsSub e.toString "LAKEPORT_IOS_SIGNING_IDENTITY" && containsSub e.toString "codesign --sign -")
  assertCond iosRefusedMissingId "iOS packageIosSimApp refuses --distribute without signing identity"

  let iosRefusedAdHoc ← try
    let _ ← IosPackager.packageIosSimApp { iosNoCreds with signingIdentity := some "-" }
    pure false
  catch e =>
    pure (containsSub e.toString "ad-hoc signing identity '-'")
  assertCond iosRefusedAdHoc "iOS packageIosSimApp refuses ad-hoc '-' signing identity under --distribute"

  let iosRefusedMissingProf ← try
    let _ ← IosPackager.packageIosSimApp { iosNoCreds with signingIdentity := some "Apple Distribution: Example (TEAM)" }
    pure false
  catch e =>
    pure (containsSub e.toString "LAKEPORT_IOS_PROVISIONING_PROFILE")
  assertCond iosRefusedMissingProf "iOS packageIosSimApp refuses --distribute without provisioning profile"

  let iosRefusedBadProf ← try
    let _ ← IosPackager.packageIosSimApp {
      iosNoCreds with
      signingIdentity := some "Apple Distribution: Example (TEAM)",
      provisioningProfile := some (dir / "missing.mobileprovision")
    }
    pure false
  catch e =>
    pure (containsSub e.toString "does not exist")
  assertCond iosRefusedBadProf "iOS packageIosSimApp refuses nonexistent provisioning profile"

  let dummyProf := dir / "dist.mobileprovision"
  IO.FS.writeBinFile dummyProf (ByteArray.mk #[5, 6, 7, 8])
  let iosValid ← IosPackager.validateDistribution {
    iosNoCreds with
    signingIdentity := some "Apple Distribution: Example (TEAM)",
    provisioningProfile := some dummyProf
  }
  assertCond iosValid.isSome "iOS validateDistribution accepts real identity + existing provisioning profile"

  let iosDistScript := IosPackager.renderIosBuildScript "/tmp/r" "DemoApp" "17.0" #["arm64"] "init_Demo"
    true false "" "" #[] false 2 (some "Apple Distribution: Example (TEAM)") true
  assertCond (containsSub iosDistScript "--sign 'Apple Distribution: Example (TEAM)'") "iOS distribute script signs with verified identity"
  assertCond (containsSub iosDistScript "embedded.mobileprovision") "iOS distribute script embeds provisioning profile"
  assertCond (!containsSub iosDistScript "--sign -") "iOS distribute script never falls back to ad-hoc --sign -"

  -- 4. macOS: `--distribute` refuses missing identity and ad-hoc `-`; verified script uses hardened runtime.
  let macNoCreds : DesktopPackager.DesktopBuildSpec := {
    appName := "demo", bundleId := "com.lakeport.demo", title := "Demo",
    lpcss := dummyLpcss, generatedCDir := dummyGenDir, rootSymbol := "initialize_Demo",
    outPath := dir / "demo.app", release := true, distribute := true
  }
  let macRefusedMissingId ← try
    let _ ← DesktopPackager.packageMacos macNoCreds
    pure false
  catch e =>
    pure (containsSub e.toString "LAKEPORT_MACOS_SIGNING_IDENTITY" && containsSub e.toString "codesign --sign -")
  assertCond macRefusedMissingId "macOS packageMacos refuses --distribute without signing identity"

  let macRefusedAdHoc ← try
    let _ ← DesktopPackager.packageMacos { macNoCreds with signingIdentity := some "-" }
    pure false
  catch e =>
    pure (containsSub e.toString "ad-hoc signing identity '-'")
  assertCond macRefusedAdHoc "macOS packageMacos refuses ad-hoc '-' identity under --distribute"

  let macValid ← DesktopPackager.validateMacosDistribution { macNoCreds with signingIdentity := some "Developer ID Application: Example" }
  assertEq macValid (some "Developer ID Application: Example") "macOS validateMacosDistribution accepts real identity"

  let macDistScript := DesktopPackager.renderMacosBuildScript "/tmp/r" "DemoApp" "14.0" "init_Demo"
    true false "" "" #[] false 2 (some "Developer ID Application: Example")
  assertCond (containsSub macDistScript "--options runtime --sign 'Developer ID Application: Example'") "macOS distribute script signs with hardened runtime"
  assertCond (!containsSub macDistScript "--sign -") "macOS distribute script never falls back to ad-hoc --sign -"

  -- 5. Linux & Windows: `--distribute` fails closed rather than claiming distributionVerified on unsigned binaries.
  let linuxRefusedNoSigner ← try
    let _ ← DesktopPackager.packageLinux { macNoCreds with outPath := dir / "demo-linux" }
    pure false
  catch e =>
    pure (containsSub e.toString "LAKEPORT_LINUX_SIGNER" && containsSub e.toString "unsigned ELF")
  assertCond linuxRefusedNoSigner "Linux packageLinux refuses --distribute without signer"

  let linuxRefusedUnintegrated ← try
    let _ ← DesktopPackager.packageLinux { macNoCreds with outPath := dir / "demo-linux", linuxSigner := some "gpg:ABC123" }
    pure false
  catch e =>
    pure (containsSub e.toString "distributionVerified")
  assertCond linuxRefusedUnintegrated "Linux packageLinux fails closed under --distribute rather than emitting unsigned binary"

  let winRefusedNoCert ← try
    let _ ← DesktopPackager.packageWindows { macNoCreds with outPath := dir / "demo.exe" }
    pure false
  catch e =>
    pure (containsSub e.toString "LAKEPORT_WINDOWS_CERT" && containsSub e.toString "unsigned PE")
  assertCond winRefusedNoCert "Windows packageWindows refuses --distribute without certificate"

  let winRefusedUnintegrated ← try
    let _ ← DesktopPackager.packageWindows { macNoCreds with outPath := dir / "demo.exe", windowsCertificate := some "cert.pfx" }
    pure false
  catch e =>
    pure (containsSub e.toString "distributionVerified")
  assertCond winRefusedUnintegrated "Windows packageWindows fails closed under --distribute rather than emitting unsigned exe"

  -- 6. `lakeport.json` distribution config parsing + `distribute` implies `release`.
  let cfgDir := dir / "cfg-proj"
  IO.FS.createDirAll cfgDir
  IO.FS.writeFile (cfgDir / "lakeport.json") (
    "{\n" ++
    "  \"distribution\": {\n" ++
    "    \"android\": { \"keystorePath\": \"keys/rel.jks\", \"keyAlias\": \"app\", \"storePasswordEnv\": \"MY_SP\", \"keyPasswordEnv\": \"MY_KP\" },\n" ++
    "    \"ios\": { \"signingIdentity\": \"Apple Distribution: Co\", \"provisioningProfile\": \"keys/app.mobileprovision\" },\n" ++
    "    \"macos\": { \"signingIdentity\": \"Developer ID Application: Co\" },\n" ++
    "    \"desktop\": { \"linuxSigner\": \"gpg:KEY\", \"windowsCertificate\": \"keys/win.pfx\" }\n" ++
    "  }\n" ++
    "}\n")
  let dummyPkg : Package := { name := "cfg-proj", root := cfgDir, srcDir := cfgDir }
  match ← Config.loadResolvedConfig dummyPkg "build" "android" false none true with
  | .error e => throw <| IO.userError s!"loadResolvedConfig failed: {e}"
  | .ok cfg =>
    assertEq cfg.distribute true "ResolvedConfig distribute=true"
    assertEq cfg.release true "ResolvedConfig distribute implies release=true"
    assertEq cfg.distribution.android.keystorePath (some "keys/rel.jks") "parsed android keystorePath"
    assertEq cfg.distribution.android.keyAlias (some "app") "parsed android keyAlias"
    assertEq cfg.distribution.ios.signingIdentity (some "Apple Distribution: Co") "parsed ios signingIdentity"
    assertEq cfg.distribution.macos.signingIdentity (some "Developer ID Application: Co") "parsed macos signingIdentity"
    assertEq cfg.distribution.desktop.linuxSigner (some "gpg:KEY") "parsed desktop linuxSigner"
    assertEq cfg.distribution.desktop.windowsCertificate (some "keys/win.pfx") "parsed desktop windowsCertificate"

/-- Verify the stat-validated `Ffi.sha256File` in-process cache, racy-clean settle guard,
    symlink/rename/same-length-in-place invalidation, and fail-closed `Toolchain.checkPins`
    tamper detection. -/
private def testSha256StatCacheAndPinTamper (workRoot : System.FilePath) : IO Unit := do
  let dir := workRoot / "sha256-stat-cache"
  removeDirIfExists dir
  IO.FS.createDirAll dir

  let target := dir / "pinned.bin"
  let contentA := "alpha-0123456789"
  let contentB := "bravo-9876543210" -- exact same byte length (16 bytes)
  let contentC := "charl-1122334455" -- exact same byte length (16 bytes)
  assertEq contentA.toUTF8.size contentB.toUTF8.size "same byte length A vs B"
  assertEq contentA.toUTF8.size contentC.toUTF8.size "same byte length A vs C"

  IO.FS.writeFile target contentA
  -- Wait past the 20ms coarse-clock settle guard so `target` becomes eligible for stat-caching.
  IO.sleep 35
  Ffi.sha256CacheClear
  let h0 ← Ffi.sha256CacheHits
  let m0 ← Ffi.sha256CacheMisses
  assertEq h0 0 "cache clear resets hits to 0"
  assertEq m0 0 "cache clear resets misses to 0"

  let sigA ← Ffi.fileStatSig target.toString
  assertCond (!sigA.isEmpty) "fileStatSig non-empty for existing regular file"

  -- 1. First read computes full SHA-256 (miss = 1, hit = 0) and populates stat-keyed cache.
  let shaA1 ← Ffi.sha256File target.toString
  assertEq shaA1 (Ffi.sha256Str contentA) "cold sha256File matches contentA"
  assertEq (← Ffi.sha256CacheHits) 0 "first read records 0 hits"
  assertEq (← Ffi.sha256CacheMisses) 1 "first read records 1 miss"

  -- 2. Repeated reads on unchanged file return identical SHA-256 via stat-validated cache hits.
  let shaA2 ← Ffi.sha256File target.toString
  let shaA3 ← Ffi.sha256File target.toString
  assertEq shaA2 shaA1 "cached hit #1 returns identical SHA-256"
  assertEq shaA3 shaA1 "cached hit #2 returns identical SHA-256"
  assertEq (← Ffi.sha256CacheHits) 2 "two unchanged reads increment hits to 2"
  assertEq (← Ffi.sha256CacheMisses) 1 "unchanged reads keep misses at 1"

  -- 3. Toolchain.checkPins succeeds via cache hit on valid pinned file.
  let validPins := #[(target.toString, shaA1)]
  let checkedValid ← Toolchain.checkPins validPins "test-pin"
  assertEq checkedValid validPins "checkPins succeeds on cached unchanged file"
  assertEq (← Ffi.sha256CacheHits) 3 "checkPins uses stat-validated cache hit"

  -- 4. Modifying file content in-place (even exact same 16-byte length!) IMMEDIATELY invalidates
  --    cache, returns new SHA-256, and triggers fail-closed checkPins failure on tampering.
  IO.FS.writeFile target contentB
  let sigB ← Ffi.fileStatSig target.toString
  assertCond (sigB != sigA) "in-place modification changes fileStatSig"
  let tamperDetectedInPlace ← try
    let _ ← Toolchain.checkPins validPins "test-pin"
    pure false
  catch e =>
    pure (containsSub e.toString "pin mismatch")
  assertCond tamperDetectedInPlace "checkPins immediately fails closed on same-length in-place tampering"
  assertEq (← Ffi.sha256CacheHits) 3 "tampered file does NOT hit stale cache"
  assertEq (← Ffi.sha256CacheMisses) 2 "tampered file triggers immediate re-hash miss"
  let shaB ← Ffi.sha256File target.toString
  assertEq shaB (Ffi.sha256Str contentB) "sha256File immediately returns new SHA-256 after same-length edit"

  -- 5. Atomic rename replacement (same 16-byte length, new inode/ctime) IMMEDIATELY invalidates
  --    cached entry and triggers fail-closed checkPins failure.
  IO.sleep 35
  let shaBSettled1 ← Ffi.sha256File target.toString
  let hitsBeforeSettleCheck ← Ffi.sha256CacheHits
  let shaBSettled2 ← Ffi.sha256File target.toString
  assertEq shaBSettled1 shaB "settled B digest"
  assertEq shaBSettled2 shaB "settled B cached digest"
  assertEq (← Ffi.sha256CacheHits) (hitsBeforeSettleCheck + 1) "settled B hits cache"

  let tmpReplace := dir / "pinned.bin.tmp"
  IO.FS.writeFile tmpReplace contentC
  IO.FS.rename tmpReplace target
  let sigC ← Ffi.fileStatSig target.toString
  assertCond (sigC != sigB) "atomic rename replacement changes fileStatSig (inode/ctime)"
  let tamperDetectedRename ← try
    let _ ← Toolchain.checkPins #[(target.toString, shaB)] "test-pin"
    pure false
  catch e =>
    pure (containsSub e.toString "pin mismatch")
  assertCond tamperDetectedRename "checkPins immediately fails closed on atomic-rename replacement"
  let shaC ← Ffi.sha256File target.toString
  assertEq shaC (Ffi.sha256Str contentC) "sha256File returns new SHA-256 after atomic rename"

  -- 6. Sub-millisecond rapid same-length in-place overwrites (within coarse kernel timestamp tick)
  --    never return stale cached SHA-256 digests.
  let rapidFile := dir / "rapid.bin"
  for i in [0:50] do
    let payload := s!"tick-{10000 + i}-xyz" -- constant 14-byte length
    IO.FS.writeFile rapidFile payload
    let got ← Ffi.sha256File rapidFile.toString
    assertEq got (Ffi.sha256Str payload) s!"rapid same-length overwrite #{i} never returns stale digest"

  -- 7. Symlink retargeting immediately invalidates cached digest; deletion invalidates and fails closed.
  if !System.Platform.isWindows then
    let symA := dir / "sym_a.bin"
    let symB := dir / "sym_b.bin"
    let symLink := dir / "sym_link.bin"
    IO.FS.writeFile symA "symlink-target-one"
    IO.FS.writeFile symB "symlink-target-two"
    IO.sleep 35
    let r1 ← IO.Process.output { cmd := "ln", args := #["-sf", symA.toString, symLink.toString] }
    assertEq r1.exitCode 0 "ln -sf symA"
    let s1 ← Ffi.sha256File symLink.toString
    let hitsPreSym ← Ffi.sha256CacheHits
    let s2 ← Ffi.sha256File symLink.toString
    assertEq s1 (Ffi.sha256Str "symlink-target-one") "symlink target A digest"
    assertEq s2 s1 "symlink target A cached hit"
    assertEq (← Ffi.sha256CacheHits) (hitsPreSym + 1) "symlink target A hit incremented"
    let r2 ← IO.Process.output { cmd := "ln", args := #["-sf", symB.toString, symLink.toString] }
    assertEq r2.exitCode 0 "ln -sf symB"
    let s3 ← Ffi.sha256File symLink.toString
    assertEq s3 (Ffi.sha256Str "symlink-target-two") "retargeted symlink immediately returns target B digest"

  IO.FS.removeFile target
  assertEq (← Ffi.fileStatSig target.toString) "" "deleted file returns empty fileStatSig"
  let missingPinDetected ← try
    let _ ← Toolchain.checkPins #[(target.toString, shaC)] "test-pin"
    pure false
  catch e =>
    pure (containsSub e.toString "missing")
  assertCond missingPinDetected "checkPins fails closed when pinned file is deleted"

/-- Verify `release-inputs.lock.json` parsing, `"unmeasured"` refusal, next-to-binary lock & bundle discovery,
    Android NDK pin generation & mismatch refusal, v2 vs v3 bundle acceptance, relocatable `android-runtime/2`
    receipts, Android signing flags, and `lakeport init` `lean-toolchain` / `--no-setup`. -/
private def testManagedCliLifecycle (workRoot : System.FilePath) : IO Unit := do
  let dir := workRoot / "managed-cli-lifecycle"
  removeDirIfExists dir
  IO.FS.createDirAll dir

  let shaA := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  let shaB := "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  let shaC := "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
  let shaD := "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"
  let shaE := "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"
  let shaF := "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"

  -- 1. Lock parsing & `"unmeasured"` refusal
  let mkLockJson (leanSha emSha clangSha twSha srcPropsSha toolClangSha : String) : String :=
    "{\n" ++
    "  \"schema\": \"lakeport.release-inputs/1\",\n" ++
    "  \"inputs\": {\n" ++
    "    \"lean-toolchain\": { \"version\": \"4.35.0\", \"commit\": \"eb6cafb7\", \"hosts\": {\n" ++
    s!"      \"linux-x64\": \{ \"url\": \"https://example.invalid/lean-4.35.0-linux.tar.zst\", \"sha256\": \"{leanSha}\", \"bytes\": 100, \"strip\": 1 }\n" ++
    "    } },\n" ++
    "    \"emsdk\": { \"version\": \"3.1.44\", \"releases_hash\": \"b90507fc\", \"hosts\": {\n" ++
    s!"      \"linux-x64\": \{ \"url\": \"https://example.invalid/wasm-binaries.tbz2\", \"sha256\": \"{emSha}\", \"clang_sha256\": \"{clangSha}\" }\n" ++
    "    } },\n" ++
    "    \"android-ndk\": { \"version\": \"28.2.13676358\", \"release\": \"r28c\",\n" ++
    s!"      \"source_properties_sha256\": \"{srcPropsSha}\",\n" ++
    "      \"hosts\": {\n" ++
    s!"        \"linux-x64\": \{ \"url\": \"https://example.invalid/ndk.zip\", \"sha256\": \"{shaE}\", \"prebuilt\": \"linux-x86_64\",\n" ++
    s!"          \"tools\": \{ \"clang\": \"{toolClangSha}\", \"ld.lld\": \"{shaD}\" } }\n" ++
    "      }\n" ++
    "    },\n" ++
    "    \"android-sdk-packages\": { \"build-tools\": \"35.0.0\", \"platform\": \"android-35\", \"platform-tools\": \"any\" },\n" ++
    "    \"tailwind\": { \"version\": \"4.3.5\", \"hosts\": {\n" ++
    s!"      \"linux-x64\": \{ \"url\": \"https://example.invalid/tailwindcss-linux-x64\", \"sha256\": \"{twSha}\" }\n" ++
    "    } }\n" ++
    "  }\n" ++
    "}\n"

  let validLock ← match Toolchain.parseReleaseInputsLock (mkLockJson shaA shaB shaC shaD shaE shaA) with
    | .ok l => pure l
    | .error e => throw <| IO.userError s!"valid lock parse failed: {e}"
  match validLock.resolveLeanHost "linux-x64" with
  | .ok h => assertEq h.sha256 shaA "lock lean sha256"
  | .error e => throw <| IO.userError s!"resolveLeanHost failed: {e}"
  match validLock.resolveEmsdkHost "linux-x64" with
  | .ok h =>
    assertEq h.sha256 shaB "lock emsdk sha256"
    assertEq h.clangSha256 (some shaC) "lock emsdk clang_sha256"
  | .error e => throw <| IO.userError s!"resolveEmsdkHost failed: {e}"
  match validLock.resolveTailwindHost "linux-x64" with
  | .ok h => assertEq h.sha256 shaD "lock tailwind sha256"
  | .error e => throw <| IO.userError s!"resolveTailwindHost failed: {e}"
  match validLock.resolveAndroidNdkHost "linux-x64" with
  | .ok (ver, propsSha, host) =>
    assertEq ver "28.2.13676358" "lock ndk version"
    assertEq propsSha shaE "lock ndk source_properties_sha256"
    assertEq host.prebuilt "linux-x86_64" "lock ndk prebuilt"
  | .error e => throw <| IO.userError s!"resolveAndroidNdkHost failed: {e}"

  -- Refuse `"unmeasured"` on every input hash
  let assertUnmeasuredRefused {α : Type} (label : String) (res : Except String α) : IO Unit := do
    match res with
    | .ok _ => throw <| IO.userError s!"expected unmeasured refusal for {label}"
    | .error e => assertCond (containsSub e "unmeasured") s!"{label} error must mention unmeasured, got: {e}"

  let unmLean ← match Toolchain.parseReleaseInputsLock (mkLockJson "unmeasured" shaB shaC shaD shaE shaA) with
    | .ok l => pure l | .error e => throw <| IO.userError e
  assertUnmeasuredRefused "lean" (unmLean.resolveLeanHost "linux-x64")
  let unmEm ← match Toolchain.parseReleaseInputsLock (mkLockJson shaA "unmeasured" shaC shaD shaE shaA) with
    | .ok l => pure l | .error e => throw <| IO.userError e
  assertUnmeasuredRefused "emsdk" (unmEm.resolveEmsdkHost "linux-x64")
  let unmClang ← match Toolchain.parseReleaseInputsLock (mkLockJson shaA shaB "unmeasured" shaD shaE shaA) with
    | .ok l => pure l | .error e => throw <| IO.userError e
  assertUnmeasuredRefused "emsdk.clang_sha256" (unmClang.resolveEmsdkHost "linux-x64")
  let unmTw ← match Toolchain.parseReleaseInputsLock (mkLockJson shaA shaB shaC "unmeasured" shaE shaA) with
    | .ok l => pure l | .error e => throw <| IO.userError e
  assertUnmeasuredRefused "tailwind" (unmTw.resolveTailwindHost "linux-x64")
  let unmProps ← match Toolchain.parseReleaseInputsLock (mkLockJson shaA shaB shaC shaD "unmeasured" shaA) with
    | .ok l => pure l | .error e => throw <| IO.userError e
  assertUnmeasuredRefused "ndk.source_properties" (unmProps.resolveAndroidNdkHost "linux-x64")
  let unmTool ← match Toolchain.parseReleaseInputsLock (mkLockJson shaA shaB shaC shaD shaE "unmeasured") with
    | .ok l => pure l | .error e => throw <| IO.userError e
  assertUnmeasuredRefused "ndk.tools.clang" (unmTool.resolveAndroidNdkHost "linux-x64")

  -- 2. Next-to-binary lock and runtime bundle discovery (zero env vars)
  let prefixDir := dir / "consumer-prefix"
  let binPath := prefixDir / "bin/lakeport"
  let shareDir := prefixDir / "share/lakeport"
  let shareRtDir := shareDir / "runtime"
  IO.FS.createDirAll (prefixDir / "bin")
  IO.FS.createDirAll shareRtDir
  IO.FS.writeFile binPath "fake-cli"
  IO.FS.writeFile (shareDir / "release-inputs.lock.json") (mkLockJson shaA shaB shaC shaD shaE shaA)
  let foundLock ← Toolchain.resolveReleaseInputsLockPathUsing none binPath (dir / "no-repo") (dir / "no-cli") (dir / "no-tc")
  assertEq foundLock (some (shareDir / "release-inputs.lock.json")) "discovers lock next to binary"

  let embeddedContract ← match Setup.loadEmbeddedContract with
    | .ok c => pure c
    | .error e => throw <| IO.userError s!"embedded contract error: {e}"
  assertCond (embeddedContract.supportedSchemas.contains "lakeport.runtime-bundle/2") "contract supports v2"
  assertCond (embeddedContract.supportedSchemas.contains "lakeport.runtime-bundle/3") "contract supports v3"
  assertCond (embeddedContract.allowedTopLevelDirs.contains "android") "contract allows android/"
  assertCond (embeddedContract.v3Capabilities.contains "android-runtime-v2") "contract v3 cap android-runtime-v2"
  assertCond (embeddedContract.v3Capabilities.contains "host-sources-v1") "contract v3 cap host-sources-v1"
  assertCond (embeddedContract.v3Capabilities.contains "em-cache-record-v1") "contract v3 cap em-cache-record-v1"

  let tarName := "lakeport-runtime-0.2.0-linux-x64.tar.gz"
  let tarPath := shareRtDir / tarName
  IO.FS.writeFile tarPath "synthetic-tar-bytes"
  let tarSha ← Ffi.sha256File tarPath.toString
  IO.FS.writeFile (shareRtDir / "SHA256SUMS.txt") s!"{tarSha}  {tarName}\n"
  match ← Setup.discoverBundledRuntimeForApp binPath embeddedContract "linux-x64" with
  | .ok (some (foundTar, entry)) =>
    assertEq foundTar tarPath "discovers bundled runtime tarball next to binary"
    assertEq entry.assetName tarName "bundled runtime assetName"
    assertEq entry.resolvedVersion "0.2.0" "bundled runtime resolvedVersion"
    assertEq entry.sha256 tarSha "bundled runtime sha256"
  | other => throw <| IO.userError s!"discoverBundledRuntimeForApp unexpected: {reprStr other}"

  -- 3. Android NDK pin generation and mismatch refusal (no TOFU)
  let fakeNdk := dir / "fake-ndk"
  let fakeBin := fakeNdk / "toolchains/llvm/prebuilt/linux-x86_64/bin"
  IO.FS.createDirAll fakeBin
  IO.FS.writeFile (fakeNdk / "source.properties") "Pkg.Desc = Android NDK\nPkg.Revision = 28.2.13676358\n"
  IO.FS.writeFile (fakeBin / "clang") "clang-binary-bytes"
  IO.FS.writeFile (fakeBin / "ld.lld") "lld-binary-bytes"
  let propsHash ← Ffi.sha256File (fakeNdk / "source.properties").toString
  let clangHash ← Ffi.sha256File (fakeBin / "clang").toString
  let lldHash ← Ffi.sha256File (fakeBin / "ld.lld").toString
  let expectedTools := #[("clang", clangHash), ("ld.lld", lldHash)]
  match ← Setup.verifyAndroidNdkAgainstLock fakeNdk propsHash "linux-x86_64" expectedTools with
  | .ok pins =>
    assertEq pins.size 2 "generated 2 NDK tool pins"
    assertEq pins[0]! ((fakeBin / "clang").toString, clangHash) "clang pin matches"
    assertEq pins[1]! ((fakeBin / "ld.lld").toString, lldHash) "ld.lld pin matches"
  | .error e => throw <| IO.userError s!"verifyAndroidNdkAgainstLock failed unexpectedly: {e}"

  -- Tamper with clang and verify mismatch refusal names the exact file
  IO.FS.writeFile (fakeBin / "clang") "tampered-clang-bytes"
  match ← Setup.verifyAndroidNdkAgainstLock fakeNdk propsHash "linux-x86_64" expectedTools with
  | .ok _ => throw <| IO.userError "verifyAndroidNdkAgainstLock must refuse tampered clang"
  | .error e =>
    assertCond (containsSub e (fakeBin / "clang").toString) s!"NDK mismatch error must name file, got: {e}"

  -- 4. v2 vs v3 bundle manifest acceptance
  let miniContract : Setup.RuntimeBundleContract := {
    contractSchema := "lakeport.runtime-bundle-contract/1"
    bundleSchema := "lakeport.runtime-bundle/2"
    supportedSchemas := #["lakeport.runtime-bundle/2", "lakeport.runtime-bundle/3"]
    legacySchemas := #["lakeport.runtime-bundle/1"]
    releaseRepository := "lakeport/lakeport"
    defaultReleaseBaseUrl := "https://github.com/lakeport/lakeport/releases"
    assetPrefix := "lakeport-runtime-"
    assetSuffix := ".tar.gz"
    checksumsFilename := "SHA256SUMS.txt"
    supportedTargets := #["linux-x64"]
    pinLean := "4.35.0"
    pinLeanToolchain := "leanprover/lean4:v4.35.0"
    pinEmsdk := "3.1.44"
    pinTailwind := "4.3.5"
    capabilities := #["managed-web-sdk-v2", "closure-receipt-relocation"]
    v3Capabilities := #["android-runtime-v2", "host-sources-v1", "em-cache-record-v1"]
    supportedAndroidAbis := #["arm64-v8a", "x86_64"]
    allowedTopLevelDirs := #["archives", "closure", "webrt", "em-cache", "sdk", "android", "sdk-cache"]
    allowedTopLevelFiles := #["manifest.json"]
    requiredFiles := #["manifest.json", "archives/libStd.a", "closure/archives/libComponentEntry2Closure.a", "webrt/build/leanrt/libleanrt.a", "webrt/build/init/libInit.a"]
    requiredArchiveFiles := #["archives/libStd.a", "closure/archives/libComponentEntry2Closure.a", "webrt/build/leanrt/libleanrt.a"]
    requiredWebrtPins := #[("webrt/build/init/libInit.a", shaD)]
    requiredClosureRoots := #["LakeportWeb.Entry2.Root"]
    requiredSdkPackages := #["lakeport-style"]
    requiredNonEmptyPrefixes := #["closure/lib/"]
  }
  let baseFiles : List (String × Lean.Json) := [
    ("archives/libStd.a", .str shaA),
    ("closure/archives/libComponentEntry2Closure.a", .str shaB),
    ("closure/lib/LakeportStyle.olean", .str shaC),
    ("webrt/build/leanrt/libleanrt.a", .str shaC),
    ("webrt/build/init/libInit.a", .str shaD)
  ]
  let baseDisk : Array (String × String) := #[
    ("manifest.json", shaA),
    ("archives/libStd.a", shaA),
    ("closure/archives/libComponentEntry2Closure.a", shaB),
    ("closure/lib/LakeportStyle.olean", shaC),
    ("webrt/build/leanrt/libleanrt.a", shaC),
    ("webrt/build/init/libInit.a", shaD)
  ]
  let pinsJson := Lean.Json.mkObj [
    ("lean", .str "4.35.0"), ("leanToolchain", .str "leanprover/lean4:v4.35.0"),
    ("emsdk", .str "3.1.44"), ("tailwind", .str "4.3.5")
  ]
  let v2Manifest := Lean.Json.mkObj [
    ("schema", .str "lakeport.runtime-bundle/2"),
    ("contract_schema", .str "lakeport.runtime-bundle-contract/1"),
    ("version", .str "0.1.0"), ("target", .str "linux-x64"),
    ("pins", pinsJson),
    ("capabilities", .arr #[.str "managed-web-sdk-v2", .str "closure-receipt-relocation"]),
    ("files", Lean.Json.mkObj baseFiles)
  ]
  match Setup.validateBundleManifestPure miniContract "linux-x64" v2Manifest baseDisk with
  | .ok v => assertEq v.schema "lakeport.runtime-bundle/2" "v2 bundle accepted"
  | .error e => throw <| IO.userError s!"v2 manifest unexpectedly rejected: {e}"

  let v3ExtraFiles : List (String × String) := [
    ("em-cache/lakeport-em-cache.json", shaE),
    ("sdk-cache/LakeportStyle.olean", shaF),
    ("android/arm64-v8a/receipt.json", shaA),
    ("android/arm64-v8a/libInit_android.a", shaA),
    ("android/arm64-v8a/libleanrt_android.a", shaB),
    ("android/arm64-v8a/libuv.a", shaC),
    ("android/arm64-v8a/libStd_android.a", shaD),
    ("android/arm64-v8a/libLakeportFramework_android.a", shaE)
  ]
  -- Also verify embedded runtime-bundle-contract.json includes sdk-cache, sdk_optional_tracked_dirs, sdk_tracked_excludes
  let embJson ← match Lean.Json.parse Setup.embeddedRuntimeBundleContractJson with
    | .ok j => pure j
    | .error e => throw <| IO.userError s!"embedded runtime-bundle-contract.json parse failed: {e}"
  let embTopDirs ← match embJson.getObjValAs? (Array String) "allowed_top_level_dirs" with
    | .ok a => pure a
    | .error e => throw <| IO.userError s!"allowed_top_level_dirs parse failed: {e}"
  assertCond (embTopDirs.contains "android" && embTopDirs.contains "sdk-cache")
    "embedded contract allows android and sdk-cache top-level dirs"
  -- Docs ship with the SDK snapshot (required since #28 landed); the optional list stays parseable.
  let embTracked ← match embJson.getObjValAs? (Array String) "sdk_tracked_dirs" with
    | .ok a => pure a
    | .error e => throw <| IO.userError s!"sdk_tracked_dirs parse failed: {e}"
  assertCond (embTracked.contains "docs/api" && embTracked.contains "docs/cookbook" && embTracked.contains "site/content/docs")
    "embedded contract requires docs/api, docs/cookbook, site/content/docs in sdk_tracked_dirs"
  match embJson.getObjValAs? (Array String) "sdk_optional_tracked_dirs" with
    | .ok _ => pure ()
    | .error e => throw <| IO.userError s!"sdk_optional_tracked_dirs parse failed: {e}"
  let embExcludes ← match embJson.getObjValAs? (Array String) "sdk_tracked_excludes" with
    | .ok a => pure a
    | .error e => throw <| IO.userError s!"sdk_tracked_excludes parse failed: {e}"
  assertCond (embExcludes.contains "docs/cookbook/fixtures/**")
    "embedded contract excludes docs/cookbook/fixtures/**"
  let v3FilesJson := Lean.Json.mkObj (baseFiles ++ v3ExtraFiles.map (fun (k, v) => (k, .str v)))
  let v3Disk := baseDisk ++ v3ExtraFiles.toArray
  let v3Manifest := Lean.Json.mkObj [
    ("schema", .str "lakeport.runtime-bundle/3"),
    ("contract_schema", .str "lakeport.runtime-bundle-contract/1"),
    ("version", .str "0.2.0"), ("target", .str "linux-x64"),
    ("pins", pinsJson),
    ("capabilities", .arr #[.str "managed-web-sdk-v2", .str "closure-receipt-relocation",
      .str "android-runtime-v2", .str "host-sources-v1", .str "em-cache-record-v1"]),
    ("android_abis", .arr #[.str "arm64-v8a"]),
    ("files", v3FilesJson)
  ]
  match Setup.validateBundleManifestPure miniContract "linux-x64" v3Manifest v3Disk with
  | .ok v =>
    assertEq v.schema "lakeport.runtime-bundle/3" "v3 bundle accepted"
    assertEq v.androidAbis #["arm64-v8a"] "v3 android_abis parsed"
  | .error e => throw <| IO.userError s!"v3 manifest unexpectedly rejected: {e}"

  let v3MissingCap := Lean.Json.mkObj [
    ("schema", .str "lakeport.runtime-bundle/3"),
    ("contract_schema", .str "lakeport.runtime-bundle-contract/1"),
    ("version", .str "0.2.0"), ("target", .str "linux-x64"),
    ("pins", pinsJson),
    ("capabilities", .arr #[.str "managed-web-sdk-v2", .str "closure-receipt-relocation"]),
    ("android_abis", .arr #[.str "arm64-v8a"]),
    ("files", v3FilesJson)
  ]
  assertCond (!(Setup.validateBundleManifestPure miniContract "linux-x64" v3MissingCap v3Disk).isOk)
    "v3 bundle missing v3 capabilities rejected"

  -- 5. Relocatable `lakeport.android-runtime/2` receipt & prebuilt framework archive verification
  let rtV2Root := dir / "android-rt-v2"
  let abiDir := rtV2Root / "arm64-v8a"
  IO.FS.createDirAll (abiDir / "include/lean")
  let mut relHashes : List (String × Lean.Json) := []
  for (rel, content) in #[
    ("libInit_android.a", "init"), ("libleanrt_android.a", "leanrt"),
    ("libuv.a", "uv"), ("libStd_android.a", "std"),
    ("include/lean/lean.h", "h1"), ("include/lean/config.h", "h2"),
    ("include/lean/version.h", "h3"), ("include/githash.h", "h4")
  ] do
    IO.FS.writeFile (abiDir / rel) content
    let h ← Ffi.sha256File (abiDir / rel).toString
    relHashes := relHashes ++ [(rel, .str h)]
  let fwFile := abiDir / "libLakeportFramework_android.a"
  IO.FS.writeFile fwFile "framework-archive-bytes"
  let fwHash ← Ffi.sha256File fwFile.toString
  Toolchain.saveJson (abiDir / "libLakeportFramework_android.a.receipt.json") (Lean.Json.mkObj [
    ("schema", .str "lakeport.android-framework/1"),
    ("abi", .str "arm64-v8a"),
    ("archive", .str "libLakeportFramework_android.a"),
    ("archive_sha256", .str fwHash)
  ])
  Toolchain.saveJson (abiDir / "receipt.json") (Lean.Json.mkObj [
    ("schema", .str "lakeport.android-runtime/2"),
    ("abi", .str "arm64-v8a"),
    ("files", Lean.Json.mkObj relHashes)
  ])
  let (incDirs, baseArchs, closArchs, prebuiltFw?, _, _) ← ApkPackager.loadAndroidRuntimeV2 rtV2Root "arm64-v8a" true
  assertEq incDirs #[abiDir / "include"] "v2 includeDirs"
  assertEq baseArchs.size 3 "v2 baseArchives count"
  assertEq closArchs #[abiDir / "libStd_android.a"] "v2 closureArchives"
  assertEq prebuiltFw? (some fwFile) "v2 prebuilt framework archive verified"

  -- Tampered framework archive fails closed
  IO.FS.writeFile fwFile "tampered-framework-bytes"
  let fwTamperCaught ← try
    let _ ← ApkPackager.loadAndroidRuntimeV2 rtV2Root "arm64-v8a" true
    pure false
  catch e => pure (containsSub e.toString "sha256 mismatch")
  assertCond fwTamperCaught "loadAndroidRuntimeV2 refuses tampered prebuilt framework archive"

  -- 6. Android signing CLI flags & release enforcement + `init` `lean-toolchain` / `--no-setup`
  match Build.parseBuildCliArgs ["android", "/tmp/demo", "--release", "--keystore", "rel.jks",
      "--key-alias", "app", "--keystore-password-env", "KS_PASS", "--key-password-env", "KEY_PASS"] with
  | .ok o =>
    assertEq o.keystore (some "rel.jks") "parsed --keystore"
    assertEq o.keyAlias (some "app") "parsed --key-alias"
    assertEq o.keystorePasswordEnv (some "KS_PASS") "parsed --keystore-password-env"
    assertEq o.keyPasswordEnv (some "KEY_PASS") "parsed --key-password-env"
  | other => throw <| IO.userError s!"parseBuildCliArgs android signing unexpected: {reprStr other}"

  -- Expo-style intent separation: --release without any credentials is a locally
  -- debug-signed optimized build; partial credentials and --distribute fail closed.
  let releaseNoKs ← ApkPackager.validateDistribution {
    appName := "demo", applicationId := "com.lakeport.demo", title := "Demo",
    lpcss := "", outApk := dir / "demo.apk", release := true, distribute := false
  }
  assertEq releaseNoKs.isNone true "Android --release without credentials is debug-key signed (no release signing)"
  let releasePartialRefused ← try
    let _ ← ApkPackager.validateDistribution {
      appName := "demo", applicationId := "com.lakeport.demo", title := "Demo",
      lpcss := "", outApk := dir / "demo.apk", release := true, distribute := false,
      releaseKeystore := some (dir / "rel.jks")
    }
    pure false
  catch e => pure (containsSub e.toString "--keystore" && containsSub e.toString "debug.keystore")
  assertCond releasePartialRefused "Android --release with partial credentials fails closed"
  let distributeNoKsRefused ← try
    let _ ← ApkPackager.validateDistribution {
      appName := "demo", applicationId := "com.lakeport.demo", title := "Demo",
      lpcss := "", outApk := dir / "demo.apk", release := true, distribute := true
    }
    pure false
  catch e => pure (containsSub e.toString "--distribute")
  assertCond distributeNoKsRefused "Android --distribute requires keystore signing credentials"

  match Init.parseArgs ["my-app", "--template", "mobile", "--no-setup", "--yes"] with
  | .ok opts =>
    assertEq opts.noSetup true "init --no-setup parsed"
    let genFiles := Init.generateFiles opts
    assertCond (genFiles.any fun (p, c) => p == "lean-toolchain" && c == "leanprover/lean4:v4.35.0\n")
      "init writes lean-toolchain = leanprover/lean4:v4.35.0"
  | .error e => throw <| IO.userError s!"Init.parseArgs failed: {e}"

/-- Verify portable mkdir lockdirs (stale dead-PID recovery & live-PID refusal), portable timeout,
    JDK discovery + lock parsing, iOS/macOS signing flags + `--release` enforcement,
    `lakeport.apple-runtime/1` verification, and darwin v3 runtime bundle contract checks. -/
private def testDarwinConsumerLifecycle (workRoot : System.FilePath) : IO Unit := do
  let dir := workRoot / "darwin-consumer-lifecycle"
  removeDirIfExists dir
  IO.FS.createDirAll dir

  -- 1. Portable mkdir lockdirs: normal acquire/release, stale dead-PID recovery, live-PID refusal
  let lockBase := dir / "locks"
  IO.FS.createDirAll lockBase
  let lockPure := lockBase / "pure-compile.lock"
  let lockBuild := lockBase / "lean-build.lock"
  let pureLockDir := Toolchain.lockDirPathFor lockPure.toString
  let buildLockDir := Toolchain.lockDirPathFor lockBuild.toString
  assertEq pureLockDir (lockBase / "pure-compile.lockdir") "lockDirPathFor pure-compile.lock"
  assertEq buildLockDir (lockBase / "lean-build.lockdir") "lockDirPathFor lean-build.lock"

  let ranLocked ← Toolchain.withMkdirCompileLocks #[lockPure.toString, lockBuild.toString] do
    assertCond (← pureLockDir.pathExists) "pure-compile.lockdir exists while held"
    assertCond (← buildLockDir.pathExists) "lean-build.lockdir exists while held"
    pure true
  assertEq ranLocked true "withMkdirCompileLocks executed action"
  assertCond (!(← pureLockDir.pathExists)) "pure-compile.lockdir removed after release"
  assertCond (!(← buildLockDir.pathExists)) "lean-build.lockdir removed after release"

  -- Exception thrown inside withMkdirCompileLocks must release BOTH lockdirs (no let-mut rollback leak)
  let threwCleanly ← try
    let _ ← Toolchain.withMkdirCompileLocks #[lockPure.toString, lockBuild.toString] (do
      throw <| IO.userError "intentional lock test failure" : IO Unit)
    pure false
  catch _ =>
    pure true
  assertEq threwCleanly true "withMkdirCompileLocks propagated exception"
  assertCond (!(← pureLockDir.pathExists)) "pure-compile.lockdir released after exception"
  assertCond (!(← buildLockDir.pathExists)) "lean-build.lockdir released after exception"

  -- Stale dead-PID lockdir is recovered automatically
  let staleDir := lockBase / "stale.lockdir"
  IO.FS.createDirAll staleDir
  IO.FS.writeFile (staleDir / "pid") "99999999\n"
  let staleAcquired ← try
    Toolchain.acquireMkdirLockDir staleDir
    pure true
  catch _ =>
    pure false
  assertEq staleAcquired true "stale dead-PID lockdir recovered"
  Toolchain.releaseMkdirLockDir staleDir
  assertCond (!(← staleDir.pathExists)) "recovered lockdir cleaned up"

  -- Live-PID lockdir (our own PID) is NEVER deleted or stolen
  let liveDir := lockBase / "live.lockdir"
  IO.FS.createDirAll liveDir
  let myPid ← IO.Process.getPID
  IO.FS.writeFile (liveDir / "pid") s!"{myPid}\n"
  let liveAcquired ← try
    Toolchain.acquireMkdirLockDir liveDir
    pure true
  catch _ =>
    pure false
  assertEq liveAcquired false "live-PID lockdir must not be stolen or removed"
  assertCond (← liveDir.pathExists) "live-PID lockdir preserved intact"
  IO.FS.removeDirAll liveDir

  -- 2. Portable timeout: 0, non-zero exit code preservation, and 124 on timeout
  let (rOk, _) ← Toolchain.runWithTimeout "/bin/sh" #["-c", "printf hello"] 5
  assertEq rOk.exitCode 0 "runWithTimeout exit 0"
  assertEq rOk.stdout "hello" "runWithTimeout stdout preserved"
  let (rNonZero, _) ← Toolchain.runWithTimeout "/bin/sh" #["-c", "exit 7"] 5
  assertEq rNonZero.exitCode 7 "runWithTimeout preserves non-zero exit code"
  let (rTimedOut, _) ← Toolchain.runWithTimeout "/bin/sh" #["-c", "sleep 5"] 1
  assertEq rTimedOut.exitCode 124 "runWithTimeout returns 124 on timeout"

  -- 3. JDK discovery priority (JAVA_HOME -> Android Studio JBR -> managed toolchains/jdk-17) & lock parsing
  let fakeEnvJdk := dir / "jdk-env"
  let fakeHome := dir / "fake-home"
  let fakeJbrJdk := fakeHome / "Applications/Android Studio.app/Contents/jbr/Contents/Home"
  let fakeManagedJdk := dir / "tc/jdk-17/Contents/Home"
  for j in #[fakeEnvJdk, fakeJbrJdk, fakeManagedJdk] do
    IO.FS.createDirAll (j / "bin")
    IO.FS.writeFile (j / "bin/java") "#!/bin/sh\n"
    IO.FS.writeFile (j / "bin/javac") "#!/bin/sh\n"
  let d1 ← Toolchain.discoverJdkHomeUsing (some fakeEnvJdk.toString) "darwin" fakeHome (dir / "tc") false
  assertEq d1 (some fakeEnvJdk) "JDK discovery prefers JAVA_HOME"
  let d2 ← Toolchain.discoverJdkHomeUsing none "darwin" fakeHome (dir / "tc") false
  assertEq d2 (some fakeJbrJdk) "JDK discovery falls back to Android Studio JBR (normalized Contents/Home)"
  let d3 ← Toolchain.discoverJdkHomeUsing none "darwin" (dir / "empty-home") (dir / "tc") false
  assertEq d3 (some fakeManagedJdk) "JDK discovery falls back to managed toolchains/jdk-17"

  -- Parse repo release-inputs.lock.json and verify host-prereqs.jdk has measured sha256s for all 5 hosts
  let repoLockPath := System.FilePath.mk "packages/lakeport-cli/release-inputs.lock.json"
  if ← repoLockPath.pathExists then
    let repoLock ← match Toolchain.parseReleaseInputsLock (← IO.FS.readFile repoLockPath) with
      | .ok l => pure l
      | .error e => throw <| IO.userError s!"repo release-inputs.lock.json parse failed: {e}"
    for hostKey in #["linux-x64", "linux-arm64", "darwin-x64", "darwin-arm64", "win32-x64"] do
      match repoLock.resolveJdkHost hostKey with
      | .ok (_, j) =>
        assertCond (Toolchain.isValidLockSha256 j.sha256) s!"JDK lock sha256 valid for {hostKey}"
        assertCond (j.bytes > 100000000) s!"JDK lock bytes plausible for {hostKey}"
      | .error e => throw <| IO.userError s!"resolveJdkHost failed for {hostKey}: {e}"

  -- 4. iOS/macOS signing CLI flags, TOML parsing, and `--release` ad-hoc refusal
  match Build.parseBuildCliArgs ["ios", "/tmp/demo", "--release",
      "--signing-identity", "Apple Distribution: Acme", "--provisioning-profile", "/tmp/app.mobileprovision",
      "--team-id", "TEAM12345"] with
  | .ok o =>
    assertEq o.signingIdentity (some "Apple Distribution: Acme") "parsed --signing-identity for ios"
    assertEq o.provisioningProfile (some "/tmp/app.mobileprovision") "parsed --provisioning-profile for ios"
    assertEq o.teamId (some "TEAM12345") "parsed --team-id for ios"
  | other => throw <| IO.userError s!"parseBuildCliArgs ios signing unexpected: {reprStr other}"

  match Build.parseBuildCliArgs ["macos", "/tmp/demo", "--signing-identity", "Developer ID Application: Acme", "--team-id", "TEAM12345"] with
  | .ok o =>
    assertEq o.signingIdentity (some "Developer ID Application: Acme") "parsed --signing-identity for macos"
    assertEq o.teamId (some "TEAM12345") "parsed --team-id for macos"
  | other => throw <| IO.userError s!"parseBuildCliArgs macos signing unexpected: {reprStr other}"

  match Build.parseBuildCliArgs ["web", "/tmp/demo", "--signing-identity", "Bad"] with
  | .ok _ => throw <| IO.userError "parseBuildCliArgs must reject --signing-identity on web target"
  | _ => pure ()

  -- TOML [ios.signing] and [macos.signing]
  let tomlDir := dir / "toml-signing"
  IO.FS.createDirAll tomlDir
  IO.FS.writeFile (tomlDir / "lakefile.toml") (
    "name = \"sigdemo\"\n" ++
    "[ios]\n" ++
    "bundle_id = \"dev.lakeport.sigdemo\"\n" ++
    "[ios.signing]\n" ++
    "identity = \"Apple Distribution: Toml\"\n" ++
    "provisioning_profile = \"profiles/dist.mobileprovision\"\n" ++
    "team_id = \"TOMLTEAM1\"\n" ++
    "[macos.signing]\n" ++
    "identity = \"Developer ID Application: Toml\"\n" ++
    "team_id = \"TOMLTEAM2\"\n")
  let parsedPkg ← match ← Project.loadPackage tomlDir with
    | .ok p => pure p
    | .error e => throw <| IO.userError s!"loadPackage failed: {e}"
  assertEq parsedPkg.lakeport.ios.signing.signingIdentity (some "Apple Distribution: Toml") "parsed [ios.signing].identity"
  assertEq parsedPkg.lakeport.ios.signing.provisioningProfile (some "profiles/dist.mobileprovision") "parsed [ios.signing].provisioning_profile"
  assertEq parsedPkg.lakeport.ios.signing.teamId (some "TOMLTEAM1") "parsed [ios.signing].team_id"
  assertEq parsedPkg.lakeport.desktop.signing.signingIdentity (some "Developer ID Application: Toml") "parsed [macos.signing].identity"
  assertEq parsedPkg.lakeport.desktop.signing.teamId (some "TOMLTEAM2") "parsed [macos.signing].team_id"

  -- `--release` without an identity is an ad-hoc optimized build on iOS/macOS (Expo-style);
  -- `--distribute` requires a real identity, and an explicit ad-hoc '-' identity is refused.
  let iosDevOk ← IosPackager.validateDistribution {
    appName := "demo", bundleId := "com.lakeport.demo", title := "Demo",
    lpcss := dir / "a.lpcss", outApp := dir / "demo.app", release := false, distribute := false
  }
  assertEq iosDevOk none "iOS dev build allows ad-hoc signing"

  let iosRelAdHoc ← IosPackager.validateDistribution {
    appName := "demo", bundleId := "com.lakeport.demo", title := "Demo",
    lpcss := dir / "a.lpcss", outApp := dir / "demo.app", release := true, distribute := false
  }
  assertEq iosRelAdHoc none "iOS --release without identity is ad-hoc signed"

  let iosRelRefused ← try
    let _ ← IosPackager.validateDistribution {
      appName := "demo", bundleId := "com.lakeport.demo", title := "Demo",
      lpcss := dir / "a.lpcss", outApp := dir / "demo.app", release := true, distribute := false,
      signingIdentity := some "-"
    }
    pure false
  catch e => pure (containsSub e.toString "--release" && containsSub e.toString "ad-hoc signing identity '-'")
  assertCond iosRelRefused "iOS --release refuses an explicit ad-hoc '-' identity"

  let macDevOk ← DesktopPackager.validateMacosDistribution {
    appName := "demo", bundleId := "com.lakeport.demo", title := "Demo",
    lpcss := dir / "a.lpcss", generatedCDir := dir, rootSymbol := "initialize_Demo",
    outPath := dir / "demo.app", release := false, distribute := false
  }
  assertEq macDevOk none "macOS dev build allows ad-hoc signing"

  let macRelRefused ← try
    let _ ← DesktopPackager.validateMacosDistribution {
      appName := "demo", bundleId := "com.lakeport.demo", title := "Demo",
      lpcss := dir / "a.lpcss", generatedCDir := dir, rootSymbol := "initialize_Demo",
      outPath := dir / "demo.app", release := true, distribute := false, signingIdentity := some "-"
    }
    pure false
  catch e => pure (containsSub e.toString "ad-hoc signing identity '-'")
  assertCond macRelRefused "macOS --release refuses ad-hoc '-' signing identity"

  -- 5. `lakeport.apple-runtime/1` verification + tamper detection
  let appleRoot := dir / "apple-rt"
  let slDir := appleRoot / "ios-sim-x86_64"
  IO.FS.createDirAll (slDir / "include/lean")
  let mut appleHashes : List (String × Lean.Json) := []
  for (rel, content) in #[
    ("libInit_ios.a", "init"), ("libleanrt_ios.a", "leanrt"),
    ("libuv.a", "uv"), ("libStd_ios.a", "std"),
    ("include/lean/lean.h", "h1"), ("include/githash.h", "h2")
  ] do
    IO.FS.writeFile (slDir / rel) content
    let h ← Ffi.sha256File (slDir / rel).toString
    appleHashes := appleHashes ++ [(rel, .str h)]
  let appleFw := slDir / "libLakeportFramework_ios.a"
  IO.FS.writeFile appleFw "apple-fw-bytes"
  let appleFwHash ← Ffi.sha256File appleFw.toString
  Toolchain.saveJson (slDir / "libLakeportFramework_ios.a.receipt.json") (Lean.Json.mkObj [
    ("schema", .str "lakeport.apple-framework/1"),
    ("slice", .str "ios-sim-x86_64"),
    ("archive", .str "libLakeportFramework_ios.a"),
    ("archive_sha256", .str appleFwHash)
  ])
  Toolchain.saveJson (slDir / "receipt.json") (Lean.Json.mkObj [
    ("schema", .str "lakeport.apple-runtime/1"),
    ("slice", .str "ios-sim-x86_64"),
    ("files", Lean.Json.mkObj appleHashes)
  ])
  let (_, hasFw, _) ← IosPackager.verifyAppleRuntimeSlice appleRoot "ios-sim-x86_64" "ios"
  assertEq hasFw true "verifyAppleRuntimeSlice verifies valid slice + prebuilt framework"

  IO.FS.writeFile appleFw "tampered-apple-fw"
  let appleFwTamper ← try
    let _ ← IosPackager.verifyAppleRuntimeSlice appleRoot "ios-sim-x86_64" "ios"
    pure false
  catch e => pure (containsSub e.toString "SHA-256 mismatch")
  assertCond appleFwTamper "verifyAppleRuntimeSlice refuses tampered prebuilt framework"

  -- 6. Darwin v3 bundle manifest contract requires `apple-runtime-v1` + `apple_targets` + `apple/<slice>/...`
  let shaA := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  let shaB := "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  let shaC := "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
  let shaD := "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"
  let shaE := "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"
  let darwinContract : Setup.RuntimeBundleContract := {
    contractSchema := "lakeport.runtime-bundle-contract/1"
    bundleSchema := "lakeport.runtime-bundle/2"
    supportedSchemas := #["lakeport.runtime-bundle/2", "lakeport.runtime-bundle/3"]
    legacySchemas := #["lakeport.runtime-bundle/1"]
    releaseRepository := "lakeport/lakeport"
    defaultReleaseBaseUrl := "https://github.com/lakeport/lakeport/releases"
    assetPrefix := "lakeport-runtime-"
    assetSuffix := ".tar.gz"
    checksumsFilename := "SHA256SUMS.txt"
    supportedTargets := #["darwin-x64", "linux-x64"]
    pinLean := "4.35.0"
    pinLeanToolchain := "leanprover/lean4:v4.35.0"
    pinEmsdk := "3.1.44"
    pinTailwind := "4.3.5"
    capabilities := #["managed-web-sdk-v2", "closure-receipt-relocation"]
    v3Capabilities := #["android-runtime-v2", "host-sources-v1", "em-cache-record-v1"]
    v3DarwinCapabilities := #["apple-runtime-v1"]
    supportedAndroidAbis := #["arm64-v8a", "x86_64"]
    supportedAppleTargets := #["macos-x86_64", "ios-sim-x86_64"]
    allowedTopLevelDirs := #["archives", "closure", "webrt", "em-cache", "sdk", "android", "apple", "sdk-cache"]
    allowedTopLevelFiles := #["manifest.json"]
    requiredFiles := #["manifest.json", "archives/libStd.a", "closure/archives/libComponentEntry2Closure.a", "webrt/build/leanrt/libleanrt.a", "webrt/build/init/libInit.a"]
    requiredArchiveFiles := #["archives/libStd.a", "closure/archives/libComponentEntry2Closure.a", "webrt/build/leanrt/libleanrt.a"]
    requiredWebrtPins := #[("webrt/build/init/libInit.a", shaD)]
    requiredClosureRoots := #["LakeportWeb.Entry2.Root"]
    requiredSdkPackages := #["lakeport-style"]
    requiredNonEmptyPrefixes := #["closure/lib/"]
  }
  let pinsJson := Lean.Json.mkObj [
    ("lean", .str "4.35.0"), ("leanToolchain", .str "leanprover/lean4:v4.35.0"),
    ("emsdk", .str "3.1.44"), ("tailwind", .str "4.3.5")
  ]
  let darwinFiles : List (String × String) := [
    ("archives/libStd.a", shaA),
    ("closure/archives/libComponentEntry2Closure.a", shaB),
    ("closure/lib/LakeportStyle.olean", shaC),
    ("webrt/build/leanrt/libleanrt.a", shaC),
    ("webrt/build/init/libInit.a", shaD),
    ("em-cache/lakeport-em-cache.json", shaE),
    ("android/arm64-v8a/receipt.json", shaA),
    ("android/arm64-v8a/libInit_android.a", shaA),
    ("android/arm64-v8a/libleanrt_android.a", shaB),
    ("android/arm64-v8a/libuv.a", shaC),
    ("android/arm64-v8a/libStd_android.a", shaD),
    ("android/arm64-v8a/libLakeportFramework_android.a", shaE),
    ("apple/macos-x86_64/receipt.json", shaA),
    ("apple/macos-x86_64/libInit_macos.a", shaA),
    ("apple/macos-x86_64/libleanrt_macos.a", shaB),
    ("apple/macos-x86_64/libuv.a", shaC),
    ("apple/macos-x86_64/libStd_macos.a", shaD),
    ("apple/macos-x86_64/libLakeportFramework_macos.a", shaE),
    ("apple/macos-x86_64/include/lean/lean.h", shaA),
    ("apple/macos-x86_64/include/githash.h", shaB),
    ("apple/ios-sim-x86_64/receipt.json", shaA),
    ("apple/ios-sim-x86_64/libInit_ios.a", shaA),
    ("apple/ios-sim-x86_64/libleanrt_ios.a", shaB),
    ("apple/ios-sim-x86_64/libuv.a", shaC),
    ("apple/ios-sim-x86_64/libStd_ios.a", shaD),
    ("apple/ios-sim-x86_64/libLakeportFramework_ios.a", shaE),
    ("apple/ios-sim-x86_64/include/lean/lean.h", shaA),
    ("apple/ios-sim-x86_64/include/githash.h", shaB)
  ]
  let darwinDisk : Array (String × String) := #[("manifest.json", shaA)] ++ darwinFiles.toArray
  let darwinManifest := Lean.Json.mkObj [
    ("schema", .str "lakeport.runtime-bundle/3"),
    ("contract_schema", .str "lakeport.runtime-bundle-contract/1"),
    ("version", .str "0.2.0"), ("target", .str "darwin-x64"),
    ("pins", pinsJson),
    ("capabilities", .arr #[.str "managed-web-sdk-v2", .str "closure-receipt-relocation",
      .str "android-runtime-v2", .str "host-sources-v1", .str "em-cache-record-v1", .str "apple-runtime-v1"]),
    ("android_abis", .arr #[.str "arm64-v8a"]),
    ("apple_targets", .arr #[.str "macos-x86_64", .str "ios-sim-x86_64"]),
    ("files", Lean.Json.mkObj (darwinFiles.map fun (k, v) => (k, .str v)))
  ]
  match Setup.validateBundleManifestPure darwinContract "darwin-x64" darwinManifest darwinDisk with
  | .ok v => assertEq v.appleTargets #["macos-x86_64", "ios-sim-x86_64"] "darwin v3 bundle accepted with apple_targets"
  | .error e => throw <| IO.userError s!"darwin v3 manifest unexpectedly rejected: {e}"

  let darwinMissingAppleCap := Lean.Json.mkObj [
    ("schema", .str "lakeport.runtime-bundle/3"),
    ("contract_schema", .str "lakeport.runtime-bundle-contract/1"),
    ("version", .str "0.2.0"), ("target", .str "darwin-x64"),
    ("pins", pinsJson),
    ("capabilities", .arr #[.str "managed-web-sdk-v2", .str "closure-receipt-relocation",
      .str "android-runtime-v2", .str "host-sources-v1", .str "em-cache-record-v1"]),
    ("android_abis", .arr #[.str "arm64-v8a"]),
    ("apple_targets", .arr #[.str "macos-x86_64", .str "ios-sim-x86_64"]),
    ("files", Lean.Json.mkObj (darwinFiles.map fun (k, v) => (k, .str v)))
  ]
  assertCond (!(Setup.validateBundleManifestPure darwinContract "darwin-x64" darwinMissingAppleCap darwinDisk).isOk)
    "darwin v3 bundle missing apple-runtime-v1 capability rejected"

/-- Verify Windows (win32-x64) consumer lifecycle primitives:
    1. `--cert` / `--cert-password-env` CLI arg parsing and target restriction;
    2. `[windows.signing]` TOML parsing in `lakefile.toml`;
    3. unsigned `--release` and `--distribute` refusal vs unsigned dev allowance;
    4. `win32-x64` v3 runtime bundle manifest validation (`windows-desktop-v1`, `windows_targets`,
       `windows/x64/{receipt.json,libComponentEntry2Closure.a}`);
    5. `release-inputs.lock.json` includes pinned `host-prereqs.zlib` and embedded bundle contract allows `windows`. -/
private def testWindowsConsumerLifecycle (workRoot : System.FilePath) : IO Unit := do
  let dir := workRoot / "win32-consumer-lifecycle"
  removeDirIfExists dir
  IO.FS.createDirAll dir

  -- 1. Windows signing CLI flags
  match Build.parseBuildCliArgs ["windows", "/tmp/demo", "--release",
      "--cert", "keys/code.pfx", "--cert-password-env", "WIN_CERT_PASS"] with
  | .ok o =>
    assertEq o.cert (some "keys/code.pfx") "parsed --cert for windows"
    assertEq o.certPasswordEnv (some "WIN_CERT_PASS") "parsed --cert-password-env for windows"
    assertEq o.release true "parsed --release for windows"
  | other => throw <| IO.userError s!"parseBuildCliArgs windows signing unexpected: {reprStr other}"

  match Build.parseBuildCliArgs ["windows", "/tmp/demo", "--cert=keys/eq.pfx", "--cert-password-env=EQ_PASS"] with
  | .ok o =>
    assertEq o.cert (some "keys/eq.pfx") "parsed --cert= for windows"
    assertEq o.certPasswordEnv (some "EQ_PASS") "parsed --cert-password-env= for windows"
  | other => throw <| IO.userError s!"parseBuildCliArgs windows = syntax unexpected: {reprStr other}"

  for badTarget in #["web", "android", "macos", "linux"] do
    match Build.parseBuildCliArgs [badTarget, "/tmp/demo", "--cert", "keys/code.pfx"] with
    | .ok _ => throw <| IO.userError s!"parseBuildCliArgs must reject --cert on {badTarget} target"
    | _ => pure ()
    match Build.parseBuildCliArgs [badTarget, "/tmp/demo", "--cert-password-env", "WIN_CERT_PASS"] with
    | .ok _ => throw <| IO.userError s!"parseBuildCliArgs must reject --cert-password-env on {badTarget} target"
    | _ => pure ()

  -- 2. TOML `[windows.signing]` parsing
  let tomlDir := dir / "toml-win-signing"
  IO.FS.createDirAll tomlDir
  IO.FS.writeFile (tomlDir / "lakefile.toml") (
    "name = \"winsigdemo\"\n" ++
    "[windows.signing]\n" ++
    "cert = \"certs/company.pfx\"\n" ++
    "cert_password_env = \"COMPANY_PFX_PASS\"\n")
  let parsedPkg ← match ← Project.loadPackage tomlDir with
    | .ok p => pure p
    | .error e => throw <| IO.userError s!"loadPackage failed for [windows.signing]: {e}"
  assertEq parsedPkg.lakeport.desktop.windowsSigning.cert (some "certs/company.pfx") "parsed [windows.signing].cert"
  assertEq parsedPkg.lakeport.desktop.windowsSigning.certPasswordEnv (some "COMPANY_PFX_PASS") "parsed [windows.signing].cert_password_env"

  -- 3. Dev and --release unsigned allowed (Expo-style split); `--distribute` unsigned refused
  DesktopPackager.validateWindowsDistribution {
    appName := "demo", bundleId := "com.lakeport.demo", title := "Demo",
    lpcss := dir / "a.lpcss", generatedCDir := dir, rootSymbol := "initialize_Demo",
    outPath := dir / "demo.exe", release := false, distribute := false
  }
  DesktopPackager.validateWindowsDistribution {
    appName := "demo", bundleId := "com.lakeport.demo", title := "Demo",
    lpcss := dir / "a.lpcss", generatedCDir := dir, rootSymbol := "initialize_Demo",
    outPath := dir / "demo.exe", release := true, distribute := false
  }

  let winDistRefused ← try
    DesktopPackager.validateWindowsDistribution {
      appName := "demo", bundleId := "com.lakeport.demo", title := "Demo",
      lpcss := dir / "a.lpcss", generatedCDir := dir, rootSymbol := "initialize_Demo",
      outPath := dir / "demo.exe", release := true, distribute := true
    }
    pure false
  catch e => pure (containsSub e.toString "--distribute" && containsSub e.toString "unsigned PE")
  assertCond winDistRefused "Windows --distribute refuses unsigned build"

  -- 4. Embedded contract includes `windows` top-level dir and `windows-desktop-v1`
  let embJson ← match Lean.Json.parse Setup.embeddedRuntimeBundleContractJson with
    | .ok j => pure j
    | .error e => throw <| IO.userError s!"embedded runtime-bundle-contract.json parse failed: {e}"
  let embTopDirs ← match embJson.getObjValAs? (Array String) "allowed_top_level_dirs" with
    | .ok a => pure a
    | .error e => throw <| IO.userError s!"allowed_top_level_dirs parse failed: {e}"
  assertCond (embTopDirs.contains "windows") "embedded contract allows windows top-level dir"
  let embWinCaps ← match embJson.getObjValAs? (Array String) "v3_win32_capabilities" with
    | .ok a => pure a
    | .error e => throw <| IO.userError s!"v3_win32_capabilities parse failed: {e}"
  assertCond (embWinCaps.contains "windows-desktop-v1") "embedded contract lists windows-desktop-v1"

  -- 5. Win32 v3 bundle manifest validation
  let shaA := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  let shaB := "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  let shaC := "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
  let shaD := "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"
  let shaE := "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"
  let winContract : Setup.RuntimeBundleContract := {
    contractSchema := "lakeport.runtime-bundle-contract/1"
    bundleSchema := "lakeport.runtime-bundle/2"
    supportedSchemas := #["lakeport.runtime-bundle/2", "lakeport.runtime-bundle/3"]
    legacySchemas := #["lakeport.runtime-bundle/1"]
    releaseRepository := "lakeport/lakeport"
    defaultReleaseBaseUrl := "https://github.com/lakeport/lakeport/releases"
    assetPrefix := "lakeport-runtime-"
    assetSuffix := ".tar.gz"
    checksumsFilename := "SHA256SUMS.txt"
    supportedTargets := #["win32-x64", "linux-x64"]
    pinLean := "4.35.0"
    pinLeanToolchain := "leanprover/lean4:v4.35.0"
    pinEmsdk := "3.1.44"
    pinTailwind := "4.3.5"
    capabilities := #["managed-web-sdk-v2", "closure-receipt-relocation"]
    v3Capabilities := #["android-runtime-v2", "host-sources-v1", "em-cache-record-v1"]
    v3Win32Capabilities := #["windows-desktop-v1"]
    supportedAndroidAbis := #["arm64-v8a", "x86_64"]
    supportedWindowsTargets := #["x64"]
    allowedTopLevelDirs := #["archives", "closure", "webrt", "em-cache", "sdk", "android", "windows", "sdk-cache"]
    allowedTopLevelFiles := #["manifest.json"]
    requiredFiles := #["manifest.json", "archives/libStd.a", "closure/archives/libComponentEntry2Closure.a", "webrt/build/leanrt/libleanrt.a", "webrt/build/init/libInit.a"]
    requiredArchiveFiles := #["archives/libStd.a", "closure/archives/libComponentEntry2Closure.a", "webrt/build/leanrt/libleanrt.a"]
    requiredWebrtPins := #[("webrt/build/init/libInit.a", shaD)]
    requiredClosureRoots := #["LakeportWeb.Entry2.Root"]
    requiredSdkPackages := #["lakeport-style"]
    requiredNonEmptyPrefixes := #["closure/lib/"]
  }
  let pinsJson := Lean.Json.mkObj [
    ("lean", .str "4.35.0"), ("leanToolchain", .str "leanprover/lean4:v4.35.0"),
    ("emsdk", .str "3.1.44"), ("tailwind", .str "4.3.5")
  ]
  let winFiles : List (String × String) := [
    ("archives/libStd.a", shaA),
    ("closure/archives/libComponentEntry2Closure.a", shaB),
    ("closure/lib/LakeportStyle.olean", shaC),
    ("webrt/build/leanrt/libleanrt.a", shaC),
    ("webrt/build/init/libInit.a", shaD),
    ("em-cache/lakeport-em-cache.json", shaE),
    ("android/arm64-v8a/receipt.json", shaA),
    ("android/arm64-v8a/libInit_android.a", shaA),
    ("android/arm64-v8a/libleanrt_android.a", shaB),
    ("android/arm64-v8a/libuv.a", shaC),
    ("android/arm64-v8a/libStd_android.a", shaD),
    ("android/arm64-v8a/libLakeportFramework_android.a", shaE),
    ("windows/x64/receipt.json", shaA),
    ("windows/x64/libComponentEntry2Closure.a", shaB)
  ]
  let winDisk : Array (String × String) := #[("manifest.json", shaA)] ++ winFiles.toArray
  let winManifest := Lean.Json.mkObj [
    ("schema", .str "lakeport.runtime-bundle/3"),
    ("contract_schema", .str "lakeport.runtime-bundle-contract/1"),
    ("version", .str "0.2.0"), ("target", .str "win32-x64"),
    ("pins", pinsJson),
    ("capabilities", .arr #[.str "managed-web-sdk-v2", .str "closure-receipt-relocation",
      .str "android-runtime-v2", .str "host-sources-v1", .str "em-cache-record-v1", .str "windows-desktop-v1"]),
    ("android_abis", .arr #[.str "arm64-v8a"]),
    ("windows_targets", .arr #[.str "x64"]),
    ("files", Lean.Json.mkObj (winFiles.map fun (k, v) => (k, .str v)))
  ]
  match Setup.validateBundleManifestPure winContract "win32-x64" winManifest winDisk with
  | .ok v => assertEq v.windowsTargets #["x64"] "win32 v3 bundle accepted with windows_targets"
  | .error e => throw <| IO.userError s!"win32 v3 manifest unexpectedly rejected: {e}"

  let winMissingCap := Lean.Json.mkObj [
    ("schema", .str "lakeport.runtime-bundle/3"),
    ("contract_schema", .str "lakeport.runtime-bundle-contract/1"),
    ("version", .str "0.2.0"), ("target", .str "win32-x64"),
    ("pins", pinsJson),
    ("capabilities", .arr #[.str "managed-web-sdk-v2", .str "closure-receipt-relocation",
      .str "android-runtime-v2", .str "host-sources-v1", .str "em-cache-record-v1"]),
    ("android_abis", .arr #[.str "arm64-v8a"]),
    ("windows_targets", .arr #[.str "x64"]),
    ("files", Lean.Json.mkObj (winFiles.map fun (k, v) => (k, .str v)))
  ]
  assertCond (!(Setup.validateBundleManifestPure winContract "win32-x64" winMissingCap winDisk).isOk)
    "win32 v3 bundle missing windows-desktop-v1 capability rejected"

  -- 6. Deterministic Ffi.gzipFile round-trip / header check (level 9, mtime=0, OS=3)
  let gzIn := dir / "gz-in.txt"
  let gzOut := dir / "gz-in.txt.gz"
  IO.FS.writeFile gzIn "lakeport deterministic gzip test payload"
  Ffi.gzipFile gzIn.toString gzOut.toString
  let gzBytes ← IO.FS.readBinFile gzOut
  assertCond (gzBytes.size >= 18) "gzip output has valid header+trailer"
  assertEq gzBytes[0]! (0x1f : UInt8) "gzip magic 0"
  assertEq gzBytes[1]! (0x8b : UInt8) "gzip magic 1"
  assertEq gzBytes[2]! (0x08 : UInt8) "gzip deflate method"
  assertEq gzBytes[4]! (0x00 : UInt8) "gzip mtime=0 byte 0"
  assertEq gzBytes[9]! (0x03 : UInt8) "gzip OS=Unix(3)"

private def testCheckSpeedInvalidationPrebuiltAndWarmProof (workRoot : System.FilePath) : IO Unit := do
  -- 0. Skipped-gate transparency unit check
  assertEq (CheckDaemon.computeSkippedGates true true false) #[] "default check skips no gates"
  assertEq (CheckDaemon.formatSkippedGates #[]) "" "empty skipped gates formats empty"
  let skFast := CheckDaemon.computeSkippedGates true true true
  assertCond (skFast.contains "olean-proof-audit" && skFast.contains "reachability")
    "--fast explicitly lists olean-proof-audit and reachability as skipped"
  assertCond (containsSub (CheckDaemon.formatSkippedGates skFast) "skipped:")
    "formatSkippedGates renders skipped: label"
  let skNoPre := CheckDaemon.computeSkippedGates false false false
  assertCond (skNoPre.contains "precheck" && skNoPre.contains "reachability")
    "--no-precheck --no-reachability lists both skipped gates"

  -- 1. Build a 4-module project with Shared -> Consumer -> App and Independent -> App
  --    (so editing Shared must invalidate Shared, Consumer, App, Root but NOT Independent!)
  let rootDir := workRoot / "check-speed-test"
  removeDirIfExists rootDir
  let proj := rootDir / "app1"
  IO.FS.createDirAll (proj / "src")
  IO.FS.writeFile (proj / "lakefile.toml") <|
    "name = \"chktest\"\nversion = \"0.1.0\"\ndefaultTargets = [\"App\"]\n\n" ++
    "[[lean_lib]]\nname = \"App\"\nsrcDir = \"src\"\nroots = [\"App\"]\n\n" ++
    "[lakeport]\nentry = \"App\"\napp = \"App.app\"\ncss = \"src/app.css\"\noutDir = \"dist\"\n"
  IO.FS.writeFile (proj / "src/app.css") ".card { display: flex; }\n"
  let nonce ← Ffi.nowMs
  IO.FS.writeFile (proj / "src/Shared.lean") <|
    s!"namespace Shared\ndef version : Nat := {nonce}\nend Shared\n"
  IO.FS.writeFile (proj / "src/Consumer.lean") <|
    "import Shared\nnamespace Consumer\ndef label : String := \"v\" ++ toString Shared.version\nend Consumer\n"
  IO.FS.writeFile (proj / "src/Independent.lean") <|
    "namespace Independent\ndef title : String := \"Static\"\nend Independent\n"
  IO.FS.writeFile (proj / "src/App.lp") <|
    "import Consumer\nimport Independent\nimport LakeportStyle.App\nnamespace App\n" ++
    "open LakeportStyle\nstructure State where\n  commit : Nat := 0\n  deriving DecidableEq, Inhabited\n" ++
    "def view (_ : State) : StyledView Unit Unit :=\n" ++
    "  <div class=\"card\"><span>{Independent.title ++ \":\" ++ Consumer.label}</span></div>\n" ++
    "def app : StyledApp State Empty Unit Unit Empty where\n" ++
    "  initial := fun _ => {}\n  view := view\n  handleEvent := fun _ _ _ => none\n" ++
    "  edit := fun _ _ _ => none\n  message := fun _ msg => nomatch msg\n" ++
    "  decodeNamed := fun _ _ => .error (.codec .badTag)\n  commandImage := fun _ cmd => nomatch cmd\n" ++
    "  appCommit := fun s => s.commit\n  descriptor := \"chktest/1\"\nend App\n"

  let getCachedFlag (br : Build.BuildResult) (modName : String) : IO Bool := do
    let leanPhase := match br.reportJson.getObjVal? "phases" with
      | .ok ps => (ps.getObjVal? "lean").toOption
      | .error _ => none
    let row := leanPhase.bind fun lp =>
      (lp.getObjVal? "modules").toOption.bind fun ms =>
        (ms.getObjVal? modName).toOption
    match row.bind fun r => (r.getObjValAs? Bool "cached").toOption with
    | some b => pure b
    | none => throw <| IO.userError s!"missing cached flag for module {modName}"

  let getBaseStagedFlag (br : Build.BuildResult) : IO Bool := do
    let leanPhase := match br.reportJson.getObjVal? "phases" with
      | .ok ps => (ps.getObjVal? "lean").toOption
      | .error _ => none
    pure (leanPhase.bind (fun lp => (lp.getObjValAs? Bool "runtime_base_staged").toOption) |>.getD true)

  -- Cold check (emitC := false)
  let coldRes ← match ← Build.checkProject proj "web" true true false with
    | .ok br => pure br
    | .error e => throw <| IO.userError s!"check-speed cold check failed: {e}"
  assertEq (← getBaseStagedFlag coldRes) false "normal app skips 191MB oleanBase staging copy"

  -- Warm no-op check: every module must be cached
  let noopRes ← match ← Build.checkProject proj "web" true true false with
    | .ok br => pure br
    | .error e => throw <| IO.userError s!"check-speed noop check failed: {e}"
  for m in #["Shared", "Consumer", "Independent", "App", "LakeportAppRoot"] do
    assertEq (← getCachedFlag noopRes m) true s!"noop {m} cached"

  -- Semantic edit to Shared.lean: Shared, Consumer, App, LakeportAppRoot recompile; Independent stays cached!
  IO.FS.writeFile (proj / "src/Shared.lean") <|
    s!"namespace Shared\ndef version : Nat := {nonce + 1}\nend Shared\n"
  let semRes ← match ← Build.checkProject proj "web" true true false with
    | .ok br => pure br
    | .error e => throw <| IO.userError s!"check-speed semantic edit failed: {e}"
  assertEq (← getCachedFlag semRes "Shared") false "edited Shared must recompile"
  assertEq (← getCachedFlag semRes "Consumer") false "reverse dep Consumer must recompile"
  assertEq (← getCachedFlag semRes "App") false "transitive reverse dep App must recompile"
  assertEq (← getCachedFlag semRes "Independent") true "independent module Independent must remain cached"

  -- Trailing comment-only edit to Shared.lean (does not shift DeclarationRanges):
  -- only Shared recompiles; Consumer/App/Independent stay cached!
  IO.FS.writeFile (proj / "src/Shared.lean") <|
    s!"namespace Shared\ndef version : Nat := {nonce + 1}\nend Shared\n-- harmless trailing comment {nonce}\n"
  let cmtRes ← match ← Build.checkProject proj "web" true true false with
    | .ok br => pure br
    | .error e => throw <| IO.userError s!"check-speed comment edit failed: {e}"
  assertEq (← getCachedFlag cmtRes "Shared") false "comment-edited Shared must recompile"
  assertEq (← getCachedFlag cmtRes "Consumer") true "Consumer stays cached when Shared.olean is byte-identical"
  assertEq (← getCachedFlag cmtRes "Independent") true "Independent stays cached on Shared comment edit"
  assertEq (← getCachedFlag cmtRes "App") true "App stays cached when Shared.olean is byte-identical"

  -- 2. Warm daemon + proof failure test via `lakeport check --daemon` subprocess
  let selfExe ← IO.appPath
  if selfExe.fileName != some "lean" && selfExe.fileName != some "lean.exe" then
    let stopFlag := rootDir / "daemon.stop"
    let daemonChild ← IO.Process.spawn {
      cmd := selfExe.toString
      args := #["check", proj.toString, "--target", "web", "--daemon", "--stop-flag-file", stopFlag.toString]
      stdin := .null
      stdout := .null
      stderr := .null
    }
    try
      -- Wait up to 20s for daemon descriptor file to appear
      let descPath := CheckDaemon.daemonDescriptorPath (← Project.resolvePath proj) "web"
      let mut ready := false
      for _ in [0:100] do
        if ← descPath.pathExists then
          ready := true
          break
        IO.sleep 200
      assertCond ready "check daemon published descriptor file"

      -- Clean query via warm daemon
      let reqOk : CheckDaemon.CheckRequest := {
        projectDir := proj, target := "web", precheck := true, runReachability := true, emitC := false
      }
      let respOk ← match ← CheckDaemon.tryQueryCheckDaemon reqOk with
        | some r => pure r
        | none => throw <| IO.userError "tryQueryCheckDaemon returned none for live daemon"
      assertEq respOk.ok true "warm daemon clean check ok == true"
      assertEq respOk.exitCode 0 "warm daemon clean check exitCode == 0"

      -- Introduce a proof failure (`sorry`) into App.lp and verify warm mode STILL rejects it!
      let origApp ← IO.FS.readFile (proj / "src/App.lp")
      let sorryApp := origApp.replace "end App" "theorem broken_proof : (1 : Nat) = 2 := by sorry\nend App"
      IO.FS.writeFile (proj / "src/App.lp") sorryApp
      let respSorry ← match ← CheckDaemon.tryQueryCheckDaemon reqOk with
        | some r => pure r
        | none => throw <| IO.userError "tryQueryCheckDaemon returned none on sorry check"
      assertEq respSorry.ok false "warm daemon must reject sorry proof failure"
      assertEq respSorry.exitCode 1 "warm daemon sorry failure exitCode == 1"
      let hasProofDiag := respSorry.diags.any fun d =>
        d.code == "proof-admission" || containsSub d.message "sorry"
      assertCond hasProofDiag "warm daemon reports proof-admission/sorry diagnostic"

      -- Even in `--fast` incremental mode, `sorry` MUST still be rejected!
      let respSorryFast ← match ← CheckDaemon.tryQueryCheckDaemon { reqOk with fastIncremental := true } with
        | some r => pure r
        | none => throw <| IO.userError "tryQueryCheckDaemon returned none on fast sorry check"
      assertEq respSorryFast.ok false "warm daemon --fast must still reject sorry"

      -- Restore clean App.lp and verify warm daemon recovers cleanly
      IO.FS.writeFile (proj / "src/App.lp") origApp
      let respRecov ← match ← CheckDaemon.tryQueryCheckDaemon reqOk with
        | some r => pure r
        | none => throw <| IO.userError "tryQueryCheckDaemon returned none on recovery check"
      assertEq respRecov.ok true "warm daemon recovers after fixing proof failure"
    finally
      IO.FS.writeFile stopFlag "stop\n"
      let mut exited := false
      for _ in [0:40] do
        if let some _ ← daemonChild.tryWait then
          exited := true
          break
        IO.sleep 100
      if !exited then
        try daemonChild.kill catch _ => pure ()
        let _ ← try daemonChild.wait catch _ => pure 0

    -- 3. Prebuilt SDK olean cache hit + invalidation on source mutation (tested with isolated XDG_CACHE_HOME!)
    let prebuiltCache := rootDir / "prebuilt-sdk-cache"
    let isolatedXdg1 := rootDir / "xdg-prewarm"
    let isolatedXdg2 := rootDir / "xdg-consume"
    let taskDirStr := (← Toolchain.getTaskDir).toString
    IO.FS.createDirAll isolatedXdg1
    IO.FS.createDirAll isolatedXdg2
    -- Prewarm `proj` into isolatedXdg1's shared cache (with --emit-c)
    let rPre ← IO.Process.output {
      cmd := selfExe.toString
      args := #["check", proj.toString, "--target", "web", "--emit-c", "--no-daemon", "--no-reachability"]
      env := #[("XDG_CACHE_HOME", some isolatedXdg1.toString), ("LAKEPORT_TASK_DIR", some taskDirStr)]
    }
    assertEq rPre.exitCode 0 s!"prebuilt cache prewarm exited 0 (stderr={rPre.stderr})"
    let prewarmedDir := isolatedXdg1 / "lakeport/shared/olean-c-cache-v1"
    let cpPre ← IO.Process.output { cmd := "cp", args := #["-a", prewarmedDir.toString, prebuiltCache.toString] }
    assertEq cpPre.exitCode 0 "copied prewarmed cache to prebuiltCache"
    -- Remove local `.lakeport` of `proj` so it is 100% cold, then check with `LAKEPORT_PREBUILT_SDK_CACHE_DIR`
    removeDirIfExists (proj / ".lakeport")
    let rHit ← IO.Process.output {
      cmd := selfExe.toString
      args := #["check", proj.toString, "--target", "web", "--no-daemon", "--no-reachability"]
      env := #[
        ("XDG_CACHE_HOME", some isolatedXdg2.toString),
        ("LAKEPORT_TASK_DIR", some taskDirStr),
        ("LAKEPORT_PREBUILT_SDK_CACHE_DIR", some prebuiltCache.toString)
      ]
    }
    assertEq rHit.exitCode 0 s!"cold check with prebuilt cache exited 0 (stderr={rHit.stderr})"
    -- Verify NO `lean ` compile lines ran (100% prebuilt cache hit!)
    assertCond (!containsSub rHit.stdout "  lean ") s!"expected 0 lean compiles on prebuilt cache hit, got:\n{rHit.stdout}"
    -- Now tamper with a source file (`Independent.lean`) and verify prebuilt cache is INVALIDATED and recompiled!
    IO.FS.writeFile (proj / "src/Independent.lean") <|
      "namespace Independent\ndef title : String := \"Mutated\"\nend Independent\n"
    let rInv ← IO.Process.output {
      cmd := selfExe.toString
      args := #["check", proj.toString, "--target", "web", "--no-daemon", "--no-reachability"]
      env := #[
        ("XDG_CACHE_HOME", some isolatedXdg2.toString),
        ("LAKEPORT_TASK_DIR", some taskDirStr),
        ("LAKEPORT_PREBUILT_SDK_CACHE_DIR", some prebuiltCache.toString)
      ]
    }
    assertEq rInv.exitCode 0 s!"mutated source check exited 0 (stderr={rInv.stderr})"
    assertCond (containsSub rInv.stdout "  lean Independent")
      s!"mutated source must invalidate prebuilt cache and recompile Independent, got:\n{rInv.stdout}"
    -- Also verify tampering a prebuilt cache `.olean` fails validation and falls back cleanly to compiling!
    removeDirIfExists (proj / ".lakeport")
    removeDirIfExists (isolatedXdg2 / "lakeport/shared")
    for e in (← prebuiltCache.readDir) do
      if e.fileName.endsWith ".olean" then
        IO.FS.writeFile e.path "corrupted-olean-bytes"
    let rCorrupt ← IO.Process.output {
      cmd := selfExe.toString
      args := #["check", proj.toString, "--target", "web", "--no-daemon", "--no-reachability"]
      env := #[
        ("XDG_CACHE_HOME", some isolatedXdg2.toString),
        ("LAKEPORT_TASK_DIR", some taskDirStr),
        ("LAKEPORT_PREBUILT_SDK_CACHE_DIR", some prebuiltCache.toString)
      ]
    }
    assertEq rCorrupt.exitCode 0 s!"corrupted prebuilt cache safely fell back to compile (stderr={rCorrupt.stderr})"
    assertCond (containsSub rCorrupt.stdout "  lean Shared")
      s!"corrupted prebuilt cache must be rejected and recompiled from source, got:\n{rCorrupt.stdout}"

  removeDirIfExists rootDir

private def testElaborationDiagHints : IO Unit := do
  -- 1. Dotted identifier without known expected type
  let hDot := LpTsx.diagHintText?
    "Invalid dotted identifier notation: The expected type of `.inbox` could not be determined"
  match hDot with
  | none => throw <| IO.userError "expected hint for dotted identifier"
  | some h =>
    assertCond (containsSub h "Route.inbox") s!"dotted hint must suggest Route.inbox: {h}"
    assertCond (containsSub h "(.inbox : Route)") s!"dotted hint must suggest (.inbox : Route): {h}"
    assertCond (containsSub h "lakeport docs lp-elaboration-errors") s!"dotted hint must cite slug: {h}"

  -- 2. Dotted identifier WITH known expected type in context
  let hDotCtx := LpTsx.diagHintText?
    "Invalid dotted identifier notation: The expected type of `.pending` could not be determined\nexpected type\n  Status"
  match hDotCtx with
  | none => throw <| IO.userError "expected hint for dotted identifier with context"
  | some h =>
    assertCond (containsSub h "Status.pending") s!"context dotted hint must name Status.pending: {h}"
    assertCond (containsSub h "(.pending : Status)") s!"context dotted hint must name (.pending : Status): {h}"
    assertCond (containsSub h "lakeport docs lp-elaboration-errors") s!"context dotted hint must cite slug: {h}"

  -- 3. Dotted identifier with metavariable `?m.42` must not treat `?m.42` as concrete type
  let hDotMeta := LpTsx.diagHintText?
    "Invalid dotted identifier notation: The expected type of `.open` could not be determined\nexpected type\n  ?m.42"
  match hDotMeta with
  | none => throw <| IO.userError "expected hint for dotted identifier with metavariable"
  | some h =>
    assertCond (!(containsSub h "?m.42")) s!"metavariable must not leak into hint: {h}"
    assertCond (containsSub h "Route.open") s!"fallback example must use .open: {h}"

  -- 4. Type mismatch, failed to synthesize, unknown identifier (non-CSS and CSS), ToChildren
  for (label, msg, want) in #[
    ("type-mismatch", "Type mismatch\n  foo\nhas type Nat but is expected to have type String", "lakeport docs lp-elaboration-errors"),
    ("failed-to-synthesize", "failed to synthesize\n  DecidableEq Route", "lakeport docs lp-elaboration-errors"),
    ("unknown-ident", "Unknown identifier `conversationView`", "lakeport docs lp-elaboration-errors"),
    ("css-global", "Unknown identifier `AppCss.missing`", "lakeport docs lpcss"),
    ("to-children", "failed to synthesize\n  ToChildren (List (StyledView Unit Unit))", "lakeport docs virtual-lists")
  ] do
    match LpTsx.diagHintText? msg with
    | none => throw <| IO.userError s!"expected hint for {label}"
    | some h =>
      assertCond (containsSub h want) s!"{label} hint must contain '{want}', got: {h}"

  let cssBinds : Array CssBinding := #[{ name := "CardCss", path := "src/Card.css", line := 1, col := 1 }]
  match LpTsx.diagHintText? "Unknown identifier `CardCss.bogus`" cssBinds with
  | none => throw <| IO.userError "expected hint for local CSS binding"
  | some h =>
    assertCond (containsSub h "src/Card.css") s!"local CSS hint must name stylesheet: {h}"
    assertCond (containsSub h "lakeport docs lpcss") s!"local CSS hint must cite lpcss: {h}"

  -- 5. Tactic failures, heartbeat timeout, termination failure -> tactic-recipes + proofs-opt-in
  for (label, msg) in #[
    ("split", "Tactic `split` failed: Could not split an `if` or `match` expression in the goal"),
    ("rewrite", "Tactic `rewrite` failed: Did not find an occurrence of the pattern"),
    ("simp", "`simp` made no progress"),
    ("omega", "omega could not prove the goal:"),
    ("unsolved", "unsolved goals\n⊢ True"),
    ("heartbeat", "(deterministic) timeout at `isDefEq`, maximum number of heartbeats (200000) has been reached"),
    ("termination", "fail to show termination for\n  myLoop")
  ] do
    match LpTsx.diagHintText? msg with
    | none => throw <| IO.userError s!"expected hint for {label}"
    | some h =>
      assertCond (containsSub h "tactic-recipes") s!"{label} hint must cite tactic-recipes: {h}"
      assertCond (containsSub h "proofs-opt-in") s!"{label} hint must cite proofs-opt-in: {h}"

  -- 6. Toolchain and object-file format errors -> setup/doctor guidance
  for (label, msg, want) in #[
    ("elan", "no default toolchain configured. run `elan default stable` to install & configure the latest Lean 4 stable release.", "lakeport setup"),
    ("std-obj", "'Std.o': Invalid/Unsupported object file format", "lakeport doctor")
  ] do
    match LpTsx.diagHintText? msg with
    | none => throw <| IO.userError s!"expected hint for {label}"
    | some h =>
      assertCond (containsSub h want) s!"{label} hint must contain '{want}', got: {h}"

  -- 7. Unrelated message produces no spurious hint
  assertEq (LpTsx.diagHintText? "plain informational note with no error pattern") none "no spurious hint"

  -- 8. Human-readable Diag.format and additive Diag.toJson contract
  let dNoHint : Diag := { file := "src/A.lp", line := 3, col := 5, message := "oops", code := "lean", severity := "error" }
  assertEq dNoHint.format "src/A.lp:3:5: error: oops" "format without hint"
  let jNoHint := dNoHint.toJson
  assertEq (jNoHint.getObjValAs? String "file").toOption (some "src/A.lp") "toJson keeps file"
  assertCond (jNoHint.getObjVal? "hint").toOption.isNone "toJson omits hint when none"

  let dWithHint : Diag := {
    file := "src/App.lp", line := 12, col := 4,
    message := "Invalid dotted identifier notation: The expected type of `.inbox` could not be determined",
    code := "lean", severity := "error", hint := hDot
  }
  assertCond (containsSub dWithHint.format "\n  hint: ") "format includes hint line"
  assertCond (containsSub dWithHint.format "Route.inbox") "format includes concrete fix"
  let jWithHint := dWithHint.toJson
  assertEq (jWithHint.getObjValAs? String "file").toOption (some "src/App.lp") "toJson keeps file with hint"
  assertEq (jWithHint.getObjValAs? Nat "line").toOption (some 12) "toJson keeps line with hint"
  assertEq (jWithHint.getObjValAs? Nat "col").toOption (some 4) "toJson keeps col with hint"
  assertEq (jWithHint.getObjValAs? String "code").toOption (some "lean") "toJson keeps code with hint"
  assertEq (jWithHint.getObjValAs? String "severity").toOption (some "error") "toJson keeps severity with hint"
  assertEq (jWithHint.getObjValAs? String "hint").toOption hDot "toJson includes optional hint string"

/-- Run the complete pure-Lean `lakeport test` suite. -/
def runAllTests (filterOpt : Option String := none) : IO UInt32 := do
  let taskDir ← Toolchain.getTaskDir
  let workRoot := taskDir / "tests"
  let evidenceDir := taskDir / "evidence"
  IO.FS.createDirAll workRoot
  IO.FS.createDirAll evidenceDir

  let unitOnly := ((← IO.getEnv "LAKEPORT_UNIT_ONLY").getD "").length > 0

  let mut suite : Array (String × IO Unit) := #[
    ("integration.starter", testStarter),
    ("css.specificity_w3c", testSpecificityW3c),
    ("css.layers_cascade5", testLayersCascade5),
    ("css.media", testMedia),
    ("css.extended_media", testExtendedMedia),
    ("css.optimized_media_query_negation", testOptimizedMediaQueryNegation),
    ("css.local_scoping_and_hash", testLocalScopingAndHash),
    ("css.native_chain", testNativeChain),
    ("css.logical_selectors_and_attributes", testLogicalSelectorsAndAttributes),
    ("lpcss.selector_predicate_binary", testSelectorPredicateBinary),
    ("css.important_and_custom_props", testImportantAndCustomProps),
    ("css.declaration_comment_trivia", testDeclarationCommentTrivia),
    ("css.parse_errors_have_positions", testParseErrorsHavePositions),
    ("css.tailwind_nesting_and_registrations", testTailwindNestingAndRegistrations),
    ("css.media_environment_vector", testMediaEnvironmentVector),
    ("css.structural_selectors", testStructuralSelectors),
    ("css.placeholder_selectors", testPlaceholderSelectors),
    ("css.supports_grammar_and_metadata", testSupportsGrammarAndConditionalMetadata),
    ("lpcss.supports_binary", testSupportsBinary),
    ("css.container_queries", testContainerQueries),
    ("lpcss.byte_exact_tiny", testByteExactTiny),
    ("lpcss.keyframes_and_calc_round_trip", testKeyframesAndCalcRoundTrip),
    ("lpcss.reader_rejects_corruption", testReaderRejectsCorruption),
    ("lpcss.registration_descriptors", testRegistrationDescriptors),
    ("lpcss.root_identities", testRootIdentities),
    ("css.checked_and_dir_selectors", testCheckedAndDirSelectors),
    ("lpcss.all_eleven_flags_compose", testAllElevenFlagsCompose),
    ("css.view_transitions_and_lpcss", testViewTransitionSelectorsAndAtRule),
    ("utilities.resolve_and_expanded", testUtilitiesResolveAndExpanded),
    ("utilities.order_and_media", testUtilitiesOrderAndMedia),
    ("tsx.lowering_and_source_maps", testTsxLoweringAndSourceMaps),
    ("tsx.elaboration_diag_hints", testElaborationDiagHints),
    ("tsx.svg_lowering_and_diagnostics", do
      match ← LpTsx.verifySvgFixtures with
      | .ok _ => pure ()
      | .error e => throw <| IO.userError e),
    ("wasm.split_multi_chunk_binaryen", testWasmSplitMultiChunk workRoot),
    ("project.desktop_variant_normalization", testDesktopVariantNormalization),
    ("project.plugin_manifest_and_discovery", testPluginManifestAndDiscovery workRoot),
    ("project.native_inputs", TestNativeInputs.test workRoot),
    ("project.native_packaging_requires_app", testNativePackagingRequiresApp workRoot),
    ("project.plugin_web_staging", testPluginWebStaging workRoot),
    ("build.object_cache_inputs_and_tamper", testObjectCacheInputs workRoot),
    ("build.sha256_stat_cache_and_pin_tamper", testSha256StatCacheAndPinTamper workRoot),
    ("build.check_speed_invalidation_prebuilt_and_warm_proof", testCheckSpeedInvalidationPrebuiltAndWarmProof workRoot),
    ("build.scheduler_budget_settling_and_locks", testSchedulerBudgetSettlingAndLocks workRoot),
    ("build.compile_lock_wait_policy", testCompileLockWaitPolicy workRoot),
    ("build.distribute_intent_separation", testDistributeIntentSeparation workRoot),
    ("managed_cli.lock_bundle_ndk_v3_signing", testManagedCliLifecycle workRoot),
    ("managed_cli.darwin_locks_jdk_signing_apple_v3", testDarwinConsumerLifecycle workRoot),
    ("managed_cli.win32_signing_closure_bundle_v3", testWindowsConsumerLifecycle workRoot),
    ("web_runtime.transports_media_plugins", testTransportsMediaPluginsNodeSuite),
    ("web_runtime.hmr_action_log_and_effects", testHmrAndEffectsNodeSuite),
    ("web_runtime.ssg_hydration_svg_pointer_drag", testSsgSvgReleaseNodeSuite),
    ("runtime.native_boundary", testRuntimeBoundary),
    ("runtime.cli_io_boundary", testCliIOBoundary evidenceDir),
    ("mcp.protocol_docs_and_registry_unit", TestMcp.testMcpUnitAndOffline workRoot),
    ("docs.cli_and_bundle_unit", TestMcp.testDocsCli workRoot),
    ("pipeline.vite_hooks_assets_env_tailwind_unit", TestPipeline.testPipelineUnit workRoot),
    ("progress.ndjson_and_heartbeat_unit", TestPipeline.testProgressUnit)
  ]
  if !unitOnly then
    suite := suite.push ("integration.external_package_and_negatives", testExternalPackageAndNegatives workRoot)
    suite := suite.push ("integration.tailwind_v4_pipeline_and_dev_hmr_e2e", TestPipeline.testTailwindAndDevPipelineE2E workRoot)
    suite := suite.push ("mcp.stdio_gateway_and_live_http_e2e", TestMcp.testMcpEndToEnd workRoot)

  let tSuite0 ← Ffi.nowMs
  Progress.phaseStart "test" "framework"
  let jsonProg ← Progress.isJsonMode
  let mut passed : Nat := 0
  let mut failed : Nat := 0
  let mut resultsJson : Array (String × Lean.Json) := #[]

  for (name, action) in suite do
    if let some pat := filterOpt then
      if !(containsSub name pat) then
        continue
    let t0 ← Ffi.nowMs
    try
      action
      let t1 ← Ffi.nowMs
      let ms := (t1 - t0).toNat
      Progress.printlnFlushed s!"PASS  {name} ({ms} ms)"
      passed := passed + 1
      resultsJson := resultsJson.push (name, Lean.Json.mkObj [("ok", .bool true), ("ms", .num ms)])
    catch e =>
      let t1 ← Ffi.nowMs
      let ms := (t1 - t0).toNat
      if jsonProg then
        Progress.emitDiagnostic "test" { file := name, line := 1, col := 1, message := e.toString, code := "test", severity := "error" }
      else
        IO.eprintln s!"FAIL  {name} ({ms} ms): {e}"
      failed := failed + 1
      resultsJson := resultsJson.push (name, Lean.Json.mkObj [("ok", .bool false), ("ms", .num ms), ("error", .str e.toString)])

  -- Clean temporary test project copies to conserve disk space
  removeDirIfExists workRoot

  let tSuite1 ← Ffi.nowMs
  let suiteMs := (tSuite1 - tSuite0).toNat
  let suiteTenths := (suiteMs + 50) / 100
  let suiteElapsed := s!"{suiteTenths / 10}.{suiteTenths % 10}s"
  let suiteOk := failed == 0 && passed > 0
  Progress.phaseEnd "test" suiteOk suiteMs s!"{passed}/{passed + failed} passed, {failed} failed"

  let utc ← Ffi.utcIso8601
  let summary := Lean.Json.mkObj [
    ("utc", .str utc),
    ("runner", .str "LakeportCli.TestCompiler (pure Lean 4.35)"),
    ("tests_run", .num (passed + failed)),
    ("passed", .num passed),
    ("failures", .num failed),
    ("ok", .bool suiteOk),
    ("results", Lean.Json.mkObj resultsJson.toList)
  ]
  let reportPath := evidenceDir / "test_compiler.json"
  Toolchain.saveJson reportPath summary
  let statusWord := if suiteOk then "ok" else "failed"
  Progress.printlnFlushed s!"\nlakeport test: {statusWord} ({passed}/{passed + failed} passed, {failed} failed, {suiteElapsed}) -> {reportPath}"
  if passed + failed == 0 then
    if !jsonProg then
      IO.eprintln "NO_TESTS_MATCHED: no verification was executed"
    Progress.emitDone false none (some reportPath.toString) (some "test") (some "NO_TESTS_MATCHED")
    return 2
  Progress.emitDone suiteOk none (some reportPath.toString) (if suiteOk then none else some "test")
    (if suiteOk then none else some s!"{failed} test(s) failed")
  pure (if failed == 0 then 0 else 1)

end LakeportCli.TestCompiler
