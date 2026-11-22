import Lean.Data.Json
import LakeportCli.Types
import LakeportCli.Toolchain

namespace LakeportCli.NativeDeps.XmlMerge

/-! ## Self-Contained Pure Lean XML Parser, Serializer & Deterministic AndroidManifest Merger -/

structure XmlAttr where
  name : String
  value : String
  deriving Repr, Inhabited, BEq, DecidableEq

inductive XmlNode where
  | elem (tag : String) (attrs : Array XmlAttr) (children : Array XmlNode)
  | text (content : String)
  deriving Repr, Inhabited, BEq

namespace XmlNode

def tag? : XmlNode → Option String
  | .elem t _ _ => some t
  | .text _ => none

def attrsOf : XmlNode → Array XmlAttr
  | .elem _ a _ => a
  | .text _ => #[]

def childrenOf : XmlNode → Array XmlNode
  | .elem _ _ cs => cs
  | .text _ => #[]

def getAttr? (n : XmlNode) (name : String) : Option String :=
  (n.attrsOf.find? (fun a => a.name == name)).map (·.value)

def setAttr (n : XmlNode) (name value : String) : XmlNode :=
  match n with
  | .text _ => n
  | .elem tag attrs children =>
    match attrs.findIdx? (fun a => a.name == name) with
    | some idx => .elem tag (attrs.set! idx { name, value }) children
    | none => .elem tag (attrs.push { name, value }) children

def removeAttr (n : XmlNode) (name : String) : XmlNode :=
  match n with
  | .text _ => n
  | .elem tag attrs children =>
    .elem tag (attrs.filter fun a => a.name != name) children

def textContent (n : XmlNode) : String :=
  match n with
  | .text s => s
  | .elem _ _ cs =>
    "".intercalate (cs.toList.filterMap fun c =>
      match c with
      | .text s => some s
      | _ => none)

def childElems (n : XmlNode) : Array XmlNode :=
  n.childrenOf.filter fun c => match c with | .elem _ _ _ => true | .text _ => false

def findChild? (n : XmlNode) (tag : String) : Option XmlNode :=
  n.childrenOf.find? fun c => c.tag? == some tag

def findChildren (n : XmlNode) (tag : String) : Array XmlNode :=
  n.childrenOf.filter fun c => c.tag? == some tag

end XmlNode

def xmlEscapeText (s : String) : String :=
  ((s.replace "&" "&amp;").replace "<" "&lt;").replace ">" "&gt;"

def xmlEscapeAttr (s : String) : String :=
  ((((s.replace "&" "&amp;").replace "<" "&lt;").replace ">" "&gt;").replace "\"" "&quot;").replace "'" "&apos;"

partial def xmlUnescape (s : String) : String :=
  if !(s.contains '&') then s
  else
    let rec go (cs : List Char) (acc : List Char) : String :=
      match cs with
      | [] => String.ofList acc.reverse
      | '&' :: rest =>
        let rec takeEntity (xs : List Char) (ent : List Char) : Option (String × List Char) :=
          match xs with
          | [] => none
          | ';' :: tl => some (String.ofList ent.reverse, tl)
          | c :: tl =>
            if ent.length > 16 then none else takeEntity tl (c :: ent)
        match takeEntity rest [] with
        | none => go rest ('&' :: acc)
        | some (ent, tl) =>
          let decoded : Option Char :=
            if ent == "amp" then some '&'
            else if ent == "lt" then some '<'
            else if ent == "gt" then some '>'
            else if ent == "quot" then some '"'
            else if ent == "apos" then some '\''
            else if ent.startsWith "#x" || ent.startsWith "#X" then
              let hex := strDrop ent 2
              let val := hex.toList.foldl (init := some 0) fun st c =>
                match st with
                | none => none
                | some n =>
                  if '0' ≤ c && c ≤ '9' then some (n * 16 + (c.toNat - '0'.toNat))
                  else if 'a' ≤ c && c ≤ 'f' then some (n * 16 + (c.toNat - 'a'.toNat + 10))
                  else if 'A' ≤ c && c ≤ 'F' then some (n * 16 + (c.toNat - 'A'.toNat + 10))
                  else none
              val.bind fun v => if v > 0 && v < 0x110000 then some (Char.ofNat v) else none
            else if ent.startsWith "#" then
              (strDrop ent 1).toNat?.bind fun v => if v > 0 && v < 0x110000 then some (Char.ofNat v) else none
            else none
          match decoded with
          | some ch => go tl (ch :: acc)
          | none => go rest ('&' :: acc)
      | c :: rest => go rest (c :: acc)
    go s.toList []

private structure XmlParserState where
  chars : Array Char
  pos : Nat

private def XmlParserState.peek? (st : XmlParserState) : Option Char :=
  st.chars[st.pos]?

private def XmlParserState.startsWith (st : XmlParserState) (pat : String) : Bool := Id.run do
  let pcs := pat.toList.toArray
  if st.pos + pcs.size > st.chars.size then return false
  for i in [:pcs.size] do
    if st.chars[st.pos + i]! != pcs[i]! then return false
  return true

private def XmlParserState.advance (st : XmlParserState) (n : Nat := 1) : XmlParserState :=
  { st with pos := st.pos + n }

private def isXmlSpace (c : Char) : Bool :=
  c == ' ' || c == '\t' || c == '\r' || c == '\n'

private def isNameChar (c : Char) : Bool :=
  c.isAlphanum || c == '_' || c == '-' || c == '.' || c == ':'

private partial def skipSpace (st : XmlParserState) : XmlParserState :=
  match st.peek? with
  | some c => if isXmlSpace c then skipSpace (st.advance 1) else st
  | none => st

private partial def skipUntil (st : XmlParserState) (delim : String) : Except String XmlParserState :=
  if st.pos >= st.chars.size then
    .error s!"unterminated XML construct (expected '{delim}')"
  else if st.startsWith delim then
    .ok (st.advance delim.length)
  else
    skipUntil (st.advance 1) delim

private partial def skipIgnorable (st : XmlParserState) : Except String XmlParserState := do
  let st := skipSpace st
  if st.startsWith "<!--" then
    let st ← skipUntil (st.advance 4) "-->"
    skipIgnorable st
  else if st.startsWith "<?" then
    let st ← skipUntil (st.advance 2) "?>"
    skipIgnorable st
  else if st.startsWith "<!DOCTYPE" || st.startsWith "<!doctype" then
    -- Skip DOCTYPE including optional internal subset `[...]`
    let mut cur := st.advance 9
    let mut inBracket := false
    while cur.pos < cur.chars.size do
      match cur.peek? with
      | some '[' => inBracket := true; cur := cur.advance 1
      | some ']' => inBracket := false; cur := cur.advance 1
      | some '>' =>
        if !inBracket then return ← skipIgnorable (cur.advance 1)
        cur := cur.advance 1
      | _ => cur := cur.advance 1
    throw "unterminated XML DOCTYPE"
  else
    return st

private def parseName (st : XmlParserState) : Except String (String × XmlParserState) := Id.run do
  let mut cur := st
  let mut acc : Array Char := #[]
  while cur.pos < cur.chars.size do
    let c := cur.chars[cur.pos]!
    if isNameChar c then
      acc := acc.push c
      cur := cur.advance 1
    else
      break
  if acc.isEmpty then
    return .error s!"expected XML name at offset {st.pos}"
  return .ok (String.ofList acc.toList, cur)

private def parseAttrValue (st : XmlParserState) : Except String (String × XmlParserState) := do
  let quote ← match st.peek? with
    | some '"' => pure '"'
    | some '\'' => pure '\''
    | _ => throw s!"expected quoted XML attribute value at offset {st.pos}"
  let mut cur := st.advance 1
  let mut acc : Array Char := #[]
  while cur.pos < cur.chars.size do
    let c := cur.chars[cur.pos]!
    if c == quote then
      return (xmlUnescape (String.ofList acc.toList), cur.advance 1)
    acc := acc.push c
    cur := cur.advance 1
  throw s!"unterminated XML attribute value starting at offset {st.pos}"

private partial def parseElement (st : XmlParserState) (depth : Nat := 0) :
    Except String (XmlNode × XmlParserState) := do
  if depth > 256 then throw "XML nesting depth exceeds 256"
  let st ← skipIgnorable st
  if st.peek? != some '<' then
    throw s!"expected '<' at offset {st.pos}"
  let st := st.advance 1
  let (tag, st) ← parseName st
  let mut cur := st
  let mut attrs : Array XmlAttr := #[]
  let mut selfClosing := false
  while true do
    cur := skipSpace cur
    if cur.startsWith "/>" then
      cur := cur.advance 2
      selfClosing := true
      break
    else if cur.peek? == some '>' then
      cur := cur.advance 1
      break
    else if cur.pos >= cur.chars.size then
      throw s!"unterminated start tag <{tag}>"
    else
      let (aname, cur1) ← parseName cur
      let cur2 := skipSpace cur1
      if cur2.peek? != some '=' then
        throw s!"expected '=' after attribute '{aname}' in <{tag}>"
      let cur3 := skipSpace (cur2.advance 1)
      let (aval, cur4) ← parseAttrValue cur3
      attrs := attrs.push { name := aname, value := aval }
      cur := cur4
  if selfClosing then
    return (.elem tag attrs #[], cur)
  let mut children : Array XmlNode := #[]
  while true do
    if cur.pos >= cur.chars.size then
      throw s!"unclosed XML tag <{tag}>"
    if cur.startsWith "</" then
      let cur1 := cur.advance 2
      let (endTag, cur2) ← parseName cur1
      let cur3 := skipSpace cur2
      if cur3.peek? != some '>' then
        throw s!"expected '>' closing </{endTag}>"
      if endTag != tag then
        throw s!"mismatched XML closing tag: expected </{tag}>, got </{endTag}>"
      return (.elem tag attrs children, cur3.advance 1)
    else if cur.startsWith "<!--" then
      cur ← skipUntil (cur.advance 4) "-->"
    else if cur.startsWith "<![CDATA[" then
      let start := cur.pos + 9
      let curAfter ← skipUntil (cur.advance 9) "]]>"
      let endIdx := curAfter.pos - 3
      let cdata := String.ofList (cur.chars.extract start endIdx).toList
      if !cdata.isEmpty then
        children := children.push (.text cdata)
      cur := curAfter
    else if cur.startsWith "<?" then
      cur ← skipUntil (cur.advance 2) "?>"
    else if cur.peek? == some '<' then
      let (child, curNext) ← parseElement cur (depth + 1)
      children := children.push child
      cur := curNext
    else
      let mut txt : Array Char := #[]
      while cur.pos < cur.chars.size && cur.chars[cur.pos]! != '<' do
        txt := txt.push cur.chars[cur.pos]!
        cur := cur.advance 1
      let s := xmlUnescape (String.ofList txt.toList)
      if !(strTrim s).isEmpty then
        children := children.push (.text s)
  throw s!"unreachable XML parser state in <{tag}>"

/-- Parse an XML document into its root `XmlNode`. -/
def parseXml (input : String) : Except String XmlNode := do
  -- Strip UTF-8 BOM if present
  let clean := if input.startsWith "\uFEFF" then strDrop input 1 else input
  let st : XmlParserState := { chars := clean.toList.toArray, pos := 0 }
  let (root, rest) ← parseElement st 0
  let rest ← skipIgnorable rest
  if rest.pos < rest.chars.size then
    throw s!"trailing XML content after root element at offset {rest.pos}"
  return root

private def indentStr (n : Nat) : String :=
  String.ofList (List.replicate (n * 4) ' ')

private partial def renderXmlNode (node : XmlNode) (indent : Nat := 0) : String :=
  match node with
  | .text s => indentStr indent ++ xmlEscapeText s
  | .elem tag attrs children =>
    let attrStr := "".intercalate (attrs.toList.map fun a =>
      s!" {a.name}=\"{xmlEscapeAttr a.value}\"")
    if children.isEmpty then
      s!"{indentStr indent}<{tag}{attrStr} />"
    else if children.size == 1 then
      match children[0]! with
      | .text t => s!"{indentStr indent}<{tag}{attrStr}>{xmlEscapeText t}</{tag}>"
      | .elem _ _ _ =>
        let inner := renderXmlNode children[0]! (indent + 1)
        s!"{indentStr indent}<{tag}{attrStr}>\n{inner}\n{indentStr indent}</{tag}>"
    else
      let lines := children.toList.map fun c => renderXmlNode c (indent + 1)
      s!"{indentStr indent}<{tag}{attrStr}>\n{"\n".intercalate lines}\n{indentStr indent}</{tag}>"

def renderXmlDocument (root : XmlNode) : String :=
  "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n" ++ renderXmlNode root 0 ++ "\n"

/-! ## Deterministic `AndroidManifest.xml` Merger -/

structure ManifestSource where
  label : String
  xml : XmlNode
  isApp : Bool := false
  /-- Explicit package name (defaults to root `package="..."` attribute). -/
  packageName : Option String := none
  deriving Repr, Inhabited

structure AndroidMergeConfig where
  applicationId : String
  minSdk : Nat := 24
  targetSdk : Nat := 35
  /-- Additional placeholder substitutions besides `applicationId`. -/
  placeholders : Array (String × String) := #[]
  deriving Repr, Inhabited

structure AndroidMergeResult where
  manifestXml : String
  root : XmlNode
  permissions : Array String
  features : Array String
  extraPackages : Array String
  mergedComponents : Array String
  effectiveMinSdk : Nat
  reportJson : Lean.Json
  deriving Inhabited

/-- Replace `${applicationId}` and any custom `${key}` placeholders in a string. -/
def substitutePlaceholders (appId : String) (extra : Array (String × String)) (s : String) : String :=
  let s1 := s.replace "${applicationId}" appId
  extra.foldl (init := s1) fun acc (k, v) => acc.replace ("${" ++ k ++ "}") v

private partial def applyPlaceholdersNode (appId : String) (extra : Array (String × String))
    (n : XmlNode) : XmlNode :=
  match n with
  | .text t => .text (substitutePlaceholders appId extra t)
  | .elem tag attrs children =>
    let attrs' := attrs.map fun a =>
      { a with value := substitutePlaceholders appId extra a.value }
    let children' := children.map (applyPlaceholdersNode appId extra)
    .elem tag attrs' children'

/-- Resolve Android shorthand component class name (e.g. `.MyService` or `MyService`) against a source package. -/
def qualifyComponentName (pkgOpt : Option String) (rawName : String) : String :=
  let name := strTrim rawName
  if name.isEmpty then name
  else if name.startsWith "." then
    match pkgOpt with
    | some pkg => if pkg.isEmpty then name else pkg ++ name
    | none => name
  else if !(name.contains '.') then
    match pkgOpt with
    | some pkg => if pkg.isEmpty then name else pkg ++ "." ++ name
    | none => name
  else
    name

private def canonicalAttrKey (a : XmlAttr) : String := a.name

private def sortAttrs (attrs : Array XmlAttr) : Array XmlAttr :=
  attrs.qsort fun a b => Toolchain.byteLt a.name b.name

private partial def canonicalNodeSignature (n : XmlNode) : String :=
  match n with
  | .text s => "T:" ++ strTrim s
  | .elem tag attrs children =>
    let sa := (sortAttrs attrs).toList.map fun a => s!"{a.name}={a.value}"
    let sc := (children.map canonicalNodeSignature).qsort Toolchain.byteLt
    s!"E:{tag}({",".intercalate sa})[{";".intercalate sc.toList}]"

private def isComponentTag (tag : String) : Bool :=
  tag == "activity" || tag == "activity-alias" || tag == "service" ||
  tag == "receiver" || tag == "provider"

private def stripToolsAttrs (n : XmlNode) : XmlNode :=
  match n with
  | .text _ => n
  | .elem tag attrs children =>
    .elem tag (attrs.filter fun a => !a.name.startsWith "tools:") (children.map stripToolsAttrs)

/-- Merge component elements with the same `(tag, android:name)` deterministically.
    App declarations may override library attributes; conflicting plugin/library declarations fail closed. -/
private def mergeComponentNode
    (existing : XmlNode) (existingSource : String) (existingIsApp : Bool)
    (incoming : XmlNode) (incomingSource : String) (incomingIsApp : Bool) :
    Except String XmlNode := do
  let tag := existing.tag?.getD "component"
  let compName := existing.getAttr? "android:name" |>.getD "<unnamed>"
  let toolsNode := incoming.getAttr? "tools:node"
  if toolsNode == some "replace" then
    return stripToolsAttrs incoming
  let mut mergedAttrs := existing.attrsOf
  for a in incoming.attrsOf do
    if a.name.startsWith "tools:" then continue
    match mergedAttrs.findIdx? (fun x => x.name == a.name) with
    | none => mergedAttrs := mergedAttrs.push a
    | some idx =>
      let prev := mergedAttrs[idx]!
      if prev.value != a.value then
        if incomingIsApp && !existingIsApp then
          mergedAttrs := mergedAttrs.set! idx a
        else if existingIsApp && !incomingIsApp then
          -- App attribute wins over library default
          pure ()
        else
          throw s!"AndroidManifest merge conflict on <{tag} android:name=\"{compName}\"> attribute '{a.name}': '{prev.value}' (from {existingSource}) vs '{a.value}' (from {incomingSource})"
  -- Merge children (<intent-filter>, <meta-data>, <property>, etc.) deduplicating identical entries
  let mut mergedChildren := existing.childrenOf
  for ch in incoming.childrenOf do
    match ch with
    | .elem "meta-data" _ _ =>
      let mName := ch.getAttr? "android:name" |>.getD ""
      match mergedChildren.findIdx? (fun c => c.tag? == some "meta-data" && c.getAttr? "android:name" == some mName) with
      | none => mergedChildren := mergedChildren.push (stripToolsAttrs ch)
      | some idx =>
        let prev := mergedChildren[idx]!
        let prevVal := prev.getAttr? "android:value"
        let prevRes := prev.getAttr? "android:resource"
        let incVal := ch.getAttr? "android:value"
        let incRes := ch.getAttr? "android:resource"
        if prevVal != incVal || prevRes != incRes then
          if incomingIsApp && !existingIsApp then
            mergedChildren := mergedChildren.set! idx (stripToolsAttrs ch)
          else if !existingIsApp then
            throw s!"AndroidManifest merge conflict on <{tag} android:name=\"{compName}\">/<meta-data android:name=\"{mName}\">: from {existingSource} vs {incomingSource}"
    | .elem _ _ _ =>
      let sig := canonicalNodeSignature (stripToolsAttrs ch)
      if !mergedChildren.any (fun c => canonicalNodeSignature (stripToolsAttrs c) == sig) then
        mergedChildren := mergedChildren.push (stripToolsAttrs ch)
    | .text _ => pure ()
  let sortedAttrs := mergedAttrs.qsort fun a b =>
    if a.name == "android:name" && b.name != "android:name" then true
    else if b.name == "android:name" && a.name != "android:name" then false
    else Toolchain.byteLt a.name b.name
  let sortedChildren := mergedChildren.qsort fun a b =>
    Toolchain.byteLt (canonicalNodeSignature a) (canonicalNodeSignature b)
  return .elem tag sortedAttrs sortedChildren

/-- Deterministically merge a base app `AndroidManifest.xml` with zero or more declarative/library manifests.
    Detects incompatible `minSdk`, conflicting `<application>` attributes, conflicting `<meta-data>`,
    and conflicting component attributes with source-attributed diagnostics. -/
def mergeAndroidManifests (cfg : AndroidMergeConfig) (sources : Array ManifestSource) :
    Except String AndroidMergeResult := do
  if sources.isEmpty then
    throw "mergeAndroidManifests requires at least one manifest source"
  -- Canonicalize source processing order: library/plugin sources first (sorted by label),
  -- then app sources (sorted by label) so app overrides and tools:node="remove" are
  -- independent of input slice order.
  let orderedSources := sources.qsort fun a b =>
    if a.isApp != b.isApp then !a.isApp
    else Toolchain.byteLt a.label b.label
  let mut extraPackages : Array String := #[]
  let mut effectiveMinSdk : Nat := cfg.minSdk
  -- Permissions keyed by (tag, android:name) -> (XmlNode, sourceLabel)
  let mut perms : Array (String × String × XmlNode × String) := #[]
  -- Uses-feature keyed by android:name or glEsVersion -> (XmlNode, sourceLabel)
  let mut features : Array (String × XmlNode × String) := #[]
  -- Queries children deduplicated by canonical signature
  let mut queryItems : Array XmlNode := #[]
  -- Application attributes: (attr, sourceLabel, isApp)
  let mut appAttrs : Array (XmlAttr × String × Bool) := #[]
  -- Application meta-data keyed by android:name: (XmlNode, sourceLabel, isApp)
  let mut appMeta : Array (String × XmlNode × String × Bool) := #[]
  -- Application components keyed by (tag, qualifiedName): (XmlNode, sourceLabel, isApp)
  let mut components : Array (String × String × XmlNode × String × Bool) := #[]
  -- Other <application> children deduplicated by signature
  let mut otherAppChildren : Array XmlNode := #[]
  -- Root extra namespace attributes
  let mut extraRootAttrs : Array XmlAttr := #[]

  for src in orderedSources do
    let root := applyPlaceholdersNode cfg.applicationId cfg.placeholders src.xml
    if root.tag? != some "manifest" then
      throw s!"manifest source '{src.label}' root element must be <manifest>, got <{root.tag?.getD "text"}>"
    let srcPkg := src.packageName.orElse fun () => root.getAttr? "package"
    if !src.isApp then
      if let some p := srcPkg then
        if !p.isEmpty && p != cfg.applicationId && !extraPackages.contains p then
          extraPackages := extraPackages.push p
    -- Preserve extra xmlns declarations (e.g., xmlns:dist) except tools
    for a in root.attrsOf do
      if a.name.startsWith "xmlns:" && a.name != "xmlns:android" && a.name != "xmlns:tools" then
        if !extraRootAttrs.any (fun x => x.name == a.name) then
          extraRootAttrs := extraRootAttrs.push a

    for child in root.childElems do
      match child.tag? with
      | some "uses-sdk" =>
        if let some minStr := child.getAttr? "android:minSdkVersion" then
          if let some libMin := minStr.toNat? then
            if libMin > cfg.minSdk then
              throw s!"AndroidManifest minSdk conflict: '{src.label}' requires minSdkVersion={libMin}, which exceeds app minSdk={cfg.minSdk}"
            if libMin > effectiveMinSdk then
              effectiveMinSdk := libMin
      | some "uses-permission" | some "uses-permission-sdk-23" =>
        let tag := child.tag?.getD "uses-permission"
        let some pName := child.getAttr? "android:name"
          | throw s!"manifest source '{src.label}' has <{tag}> without android:name"
        let clean := stripToolsAttrs child
        let toolsNode := child.getAttr? "tools:node"
        if toolsNode == some "remove" then
          perms := perms.filter fun (t, n, _, _) => !(t == tag && n == pName)
        else
          match perms.findIdx? (fun (t, n, _, _) => t == tag && n == pName) with
          | none => perms := perms.push (tag, pName, clean, src.label)
          | some idx =>
            -- If one has maxSdkVersion and the other does not, unconstrained permission wins;
            -- if both have maxSdkVersion, higher maxSdkVersion wins.
            let (_, _, oldNode, _) := perms[idx]!
            let oldMax := oldNode.getAttr? "android:maxSdkVersion" |>.bind (·.toNat?)
            let newMax := clean.getAttr? "android:maxSdkVersion" |>.bind (·.toNat?)
            let chosen := match oldMax, newMax with
              | none, _ => oldNode
              | some _, none => clean
              | some a, some b => if b > a then clean else oldNode
            perms := perms.set! idx (tag, pName, chosen, src.label)
      | some "uses-feature" =>
        let key := (child.getAttr? "android:name").getD
          ("glEsVersion:" ++ (child.getAttr? "android:glEsVersion").getD "")
        let clean := stripToolsAttrs child
        let toolsNode := child.getAttr? "tools:node"
        if toolsNode == some "remove" then
          features := features.filter fun (k, _, _) => k != key
        else
          match features.findIdx? (fun (k, _, _) => k == key) with
          | none => features := features.push (key, clean, src.label)
          | some idx =>
            let (_, oldNode, _) := features[idx]!
            let oldReq := (oldNode.getAttr? "android:required").getD "true" == "true"
            let newReq := (clean.getAttr? "android:required").getD "true" == "true"
            -- Required=true dominates required=false per Android manifest merger rules
            let merged := if oldReq || newReq then
              clean.setAttr "android:required" "true"
            else clean
            features := features.set! idx (key, merged, src.label)
      | some "queries" =>
        for qChild in child.childElems do
          let cleanQ := stripToolsAttrs qChild
          let sig := canonicalNodeSignature cleanQ
          if !queryItems.any (fun q => canonicalNodeSignature q == sig) then
            queryItems := queryItems.push cleanQ
      | some "application" =>
        for a in child.attrsOf do
          if a.name.startsWith "tools:" then continue
          let val := if a.name == "android:name" then qualifyComponentName srcPkg a.value else a.value
          let attr := { a with value := val }
          match appAttrs.findIdx? (fun (x, _, _) => x.name == a.name) with
          | none => appAttrs := appAttrs.push (attr, src.label, src.isApp)
          | some idx =>
            let (prev, prevSrc, prevIsApp) := appAttrs[idx]!
            if prev.value != attr.value then
              if src.isApp && !prevIsApp then
                appAttrs := appAttrs.set! idx (attr, src.label, true)
              else if prevIsApp && !src.isApp then
                -- App-owned application attribute wins over library defaults
                pure ()
              else
                throw s!"AndroidManifest merge conflict on <application> attribute '{a.name}': '{prev.value}' (from {prevSrc}) vs '{attr.value}' (from {src.label})"
        for appChild in child.childElems do
          match appChild.tag? with
          | some "meta-data" =>
            let some mName := appChild.getAttr? "android:name"
              | throw s!"manifest source '{src.label}' has <meta-data> without android:name"
            let toolsNode := appChild.getAttr? "tools:node"
            if toolsNode == some "remove" then
              appMeta := appMeta.filter fun (k, _, _, _) => k != mName
            else
              let cleanM := stripToolsAttrs appChild
              match appMeta.findIdx? (fun (k, _, _, _) => k == mName) with
              | none => appMeta := appMeta.push (mName, cleanM, src.label, src.isApp)
              | some idx =>
                let (_, prevNode, prevSrc, prevIsApp) := appMeta[idx]!
                let sameVal := prevNode.getAttr? "android:value" == cleanM.getAttr? "android:value" &&
                  prevNode.getAttr? "android:resource" == cleanM.getAttr? "android:resource"
                if !sameVal then
                  if toolsNode == some "replace" || (src.isApp && !prevIsApp) then
                    appMeta := appMeta.set! idx (mName, cleanM, src.label, src.isApp)
                  else if prevIsApp && !src.isApp then
                    pure ()
                  else
                    throw s!"AndroidManifest merge conflict on <meta-data android:name=\"{mName}\">: from {prevSrc} vs {src.label}"
          | some cTag =>
            if isComponentTag cTag then
              let some rawName := appChild.getAttr? "android:name"
                | throw s!"manifest source '{src.label}' has <{cTag}> without android:name"
              let qualName := qualifyComponentName srcPkg rawName
              let qualified := appChild.setAttr "android:name" qualName
              let toolsNode := appChild.getAttr? "tools:node"
              if toolsNode == some "remove" then
                components := components.filter fun (t, n, _, _, _) => !(t == cTag && n == qualName)
              else
                match components.findIdx? (fun (t, n, _, _, _) => t == cTag && n == qualName) with
                | none =>
                  components := components.push (cTag, qualName, stripToolsAttrs qualified, src.label, src.isApp)
                | some idx =>
                  let (_, _, prevNode, prevSrc, prevIsApp) := components[idx]!
                  let merged ← mergeComponentNode prevNode prevSrc prevIsApp qualified src.label src.isApp
                  components := components.set! idx (cTag, qualName, merged, if src.isApp then src.label else prevSrc, prevIsApp || src.isApp)
            else
              let cleanOther := stripToolsAttrs appChild
              let sig := canonicalNodeSignature cleanOther
              if !otherAppChildren.any (fun c => canonicalNodeSignature c == sig) then
                otherAppChildren := otherAppChildren.push cleanOther
          | none => pure ()
      | _ => pure ()

  -- Deterministic ordering of all manifest sections, attributes, and components
  let sortedExtraRootAttrs := extraRootAttrs.qsort fun a b => Toolchain.byteLt a.name b.name
  let rootAttrs : Array XmlAttr := #[
    { name := "xmlns:android", value := "http://schemas.android.com/apk/res/android" },
    { name := "package", value := cfg.applicationId }
  ] ++ sortedExtraRootAttrs
  let sortedPerms := perms.qsort fun a b =>
    if a.1 == b.1 then Toolchain.byteLt a.2.1 b.2.1 else Toolchain.byteLt a.1 b.1
  let sortedFeatures := features.qsort fun a b => Toolchain.byteLt a.1 b.1
  let sortedQueries := queryItems.qsort fun a b =>
    Toolchain.byteLt (canonicalNodeSignature a) (canonicalNodeSignature b)
  let sortedAppAttrs := appAttrs.qsort fun a b => Toolchain.byteLt a.1.name b.1.name
  let sortedMeta := appMeta.qsort fun a b => Toolchain.byteLt a.1 b.1
  let sortedComponents := components.qsort fun a b =>
    if a.1 == b.1 then Toolchain.byteLt a.2.1 b.2.1 else Toolchain.byteLt a.1 b.1
  let sortedOtherAppChildren := otherAppChildren.qsort fun a b =>
    Toolchain.byteLt (canonicalNodeSignature a) (canonicalNodeSignature b)
  let sortedExtraPkgs := Toolchain.sortByteOrder extraPackages

  let mut manifestChildren : Array XmlNode := #[]
  for (_, _, node, _) in sortedPerms do
    manifestChildren := manifestChildren.push node
  for (_, node, _) in sortedFeatures do
    manifestChildren := manifestChildren.push node
  if !sortedQueries.isEmpty then
    manifestChildren := manifestChildren.push (.elem "queries" #[] sortedQueries)

  let mut appChildren : Array XmlNode := #[]
  for (_, node, _, _) in sortedMeta do
    appChildren := appChildren.push node
  for (_, _, node, _, _) in sortedComponents do
    appChildren := appChildren.push node
  appChildren := appChildren ++ sortedOtherAppChildren

  let appNode := XmlNode.elem "application" (sortedAppAttrs.map (·.1)) appChildren
  manifestChildren := manifestChildren.push appNode

  let mergedRoot := XmlNode.elem "manifest" rootAttrs manifestChildren
  let rendered := renderXmlDocument mergedRoot
  let permNames := sortedPerms.map (·.2.1)
  let featNames := sortedFeatures.map (·.1)
  let compNames := sortedComponents.map fun (t, n, _, _, _) => s!"{t}:{n}"

  let report := Lean.Json.mkObj [
    ("schema", .str "lakeport.android-manifest-merge/1"),
    ("applicationId", .str cfg.applicationId),
    ("effectiveMinSdk", .num effectiveMinSdk),
    ("sources", .arr (orderedSources.map fun s => .str s.label)),
    ("permissions", .arr (permNames.map Lean.Json.str)),
    ("features", .arr (featNames.map Lean.Json.str)),
    ("components", .arr (compNames.map Lean.Json.str)),
    ("extraPackages", .arr (sortedExtraPkgs.map Lean.Json.str))
  ]
  return {
    manifestXml := rendered
    root := mergedRoot
    permissions := permNames
    features := featNames
    extraPackages := sortedExtraPkgs
    mergedComponents := compNames
    effectiveMinSdk
    reportJson := report
  }

end LakeportCli.NativeDeps.XmlMerge
