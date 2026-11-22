import Lean.Data.Json
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.NativeDeps.XmlMerge

namespace LakeportCli.NativeDeps.AppleMerge

open LakeportCli.NativeDeps.XmlMerge

/-! ## Pure Lean Apple XML Property List AST, Parser, Serializer & Mergers -/

inductive PlistValue where
  | str (s : String)
  | int (n : Int)
  | real (s : String)
  | bool (b : Bool)
  | data (b64 : String)
  | date (iso : String)
  | arr (items : Array PlistValue)
  | dict (entries : Array (String × PlistValue))
  deriving Repr, Inhabited

partial def PlistValue.beq : PlistValue → PlistValue → Bool
  | .str a, .str b => a == b
  | .int a, .int b => a == b
  | .real a, .real b => a == b
  | .bool a, .bool b => a == b
  | .data a, .data b => a == b
  | .date a, .date b => a == b
  | .arr xs, .arr ys =>
    if xs.size != ys.size then false
    else Id.run do
      for i in [:xs.size] do
        if !PlistValue.beq xs[i]! ys[i]! then return false
      return true
  | .dict xs, .dict ys =>
    if xs.size != ys.size then false
    else Id.run do
      for (k, v) in xs do
        match ys.find? (fun (k2, _) => k2 == k) with
        | none => return false
        | some (_, v2) => if !PlistValue.beq v v2 then return false
      return true
  | _, _ => false

instance : BEq PlistValue := ⟨PlistValue.beq⟩

namespace PlistValue

def getDict? : PlistValue → Option (Array (String × PlistValue))
  | .dict es => some es
  | _ => none

def getKey? (v : PlistValue) (k : String) : Option PlistValue :=
  match v with
  | .dict es => (es.find? (fun (k', _) => k' == k)).map (·.2)
  | _ => none

def setKey (entries : Array (String × PlistValue)) (k : String) (v : PlistValue) :
    Array (String × PlistValue) :=
  match entries.findIdx? (fun (k', _) => k' == k) with
  | some idx => entries.set! idx (k, v)
  | none => entries.push (k, v)

def getStr? : PlistValue → Option String
  | .str s => some s
  | _ => none

def getBool? : PlistValue → Option Bool
  | .bool b => some b
  | _ => none

def getArr? : PlistValue → Option (Array PlistValue)
  | .arr xs => some xs
  | _ => none

end PlistValue

private partial def xmlToPlistValue (n : XmlNode) : Except String PlistValue := do
  match n with
  | .text t => throw s!"unexpected bare text in plist: '{strTake t 40}'"
  | .elem tag _ _children =>
    match tag with
    | "string" => return .str n.textContent
    | "integer" =>
      let t := strTrim n.textContent
      match t.toInt? with
      | some v => return .int v
      | none => throw s!"invalid plist <integer>: '{t}'"
    | "real" => return .real (strTrim n.textContent)
    | "true" => return .bool true
    | "false" => return .bool false
    | "data" => return .data (strTrim n.textContent)
    | "date" => return .date (strTrim n.textContent)
    | "array" =>
      let mut out : Array PlistValue := #[]
      for ch in n.childElems do
        out := out.push (← xmlToPlistValue ch)
      return .arr out
    | "dict" =>
      let elems := n.childElems
      if elems.size % 2 != 0 then
        throw s!"malformed plist <dict> with odd child count ({elems.size})"
      let mut out : Array (String × PlistValue) := #[]
      let mut i : Nat := 0
      while i < elems.size do
        let kNode := elems[i]!
        let vNode := elems[i + 1]!
        if kNode.tag? != some "key" then
          throw s!"expected <key> in plist <dict>, got <{kNode.tag?.getD "text"}>"
        let key := kNode.textContent
        let val ← xmlToPlistValue vNode
        out := PlistValue.setKey out key val
        i := i + 2
      return .dict out
    | other => throw s!"unsupported plist XML tag: <{other}>"

/-- Parse an Apple XML Property List document into a `PlistValue`. -/
def parsePlist (input : String) : Except String PlistValue := do
  let root ← parseXml input
  if root.tag? != some "plist" then
    throw s!"expected root <plist>, got <{root.tag?.getD "text"}>"
  let elems := root.childElems
  if elems.size != 1 then
    throw s!"expected exactly one top-level element in <plist>, got {elems.size}"
  xmlToPlistValue elems[0]!

/-- Parse an Apple XML Property List whose root is a `<dict>`. -/
def parsePlistDict (input : String) : Except String (Array (String × PlistValue)) := do
  match ← parsePlist input with
  | .dict es => return es
  | _ => throw "expected top-level <dict> in plist"

/-- Convert a `Lean.Json` value into a `PlistValue`. -/
partial def jsonToPlistValue (j : Lean.Json) : Except String PlistValue := do
  match j with
  | .str s => return .str s
  | .bool b => return .bool b
  | .num n =>
    if n.exponent == 0 then
      return .int n.mantissa
    else
      return .real (toString n)
  | .arr xs =>
    let mut out : Array PlistValue := #[]
    for x in xs do
      out := out.push (← jsonToPlistValue x)
    return .arr out
  | .obj _ =>
    let pairs := jsonObjToArray j
    let sorted := pairs.qsort fun a b => Toolchain.byteLt a.1 b.1
    let mut out : Array (String × PlistValue) := #[]
    for (k, v) in sorted do
      out := out.push (k, ← jsonToPlistValue v)
    return .dict out
  | .null => throw "plist values cannot be null"

partial def plistValueToJson (v : PlistValue) : Lean.Json :=
  match v with
  | .str s => .str s
  | .int n => .num n
  | .real s => .str s
  | .bool b => .bool b
  | .data s => .str s
  | .date s => .str s
  | .arr xs => .arr (xs.map plistValueToJson)
  | .dict es =>
    let sorted := es.qsort fun a b => Toolchain.byteLt a.1 b.1
    Lean.Json.mkObj (sorted.toList.map fun (k, val) => (k, plistValueToJson val))

private def plistIndent (n : Nat) : String :=
  String.ofList (List.replicate (n * 2) ' ')

private partial def renderPlistValue (v : PlistValue) (indent : Nat := 0) : String :=
  let pad := plistIndent indent
  match v with
  | .str s => s!"{pad}<string>{xmlEscapeText s}</string>"
  | .int n => s!"{pad}<integer>{n}</integer>"
  | .real s => s!"{pad}<real>{xmlEscapeText s}</real>"
  | .bool true => s!"{pad}<true/>"
  | .bool false => s!"{pad}<false/>"
  | .data s => s!"{pad}<data>{xmlEscapeText s}</data>"
  | .date s => s!"{pad}<date>{xmlEscapeText s}</date>"
  | .arr xs =>
    if xs.isEmpty then s!"{pad}<array/>"
    else
      let lines := xs.toList.map fun x => renderPlistValue x (indent + 1)
      s!"{pad}<array>\n{"\n".intercalate lines}\n{pad}</array>"
  | .dict es =>
    if es.isEmpty then s!"{pad}<dict/>"
    else
      let sorted := es.qsort fun a b => Toolchain.byteLt a.1 b.1
      let lines := sorted.toList.map fun (k, val) =>
        s!"{plistIndent (indent + 1)}<key>{xmlEscapeText k}</key>\n{renderPlistValue val (indent + 1)}"
      s!"{pad}<dict>\n{"\n".intercalate lines}\n{pad}</dict>"

/-- Render a `PlistValue` as a canonical Apple XML 1.0 Property List document. -/
def renderPlistDocument (v : PlistValue) : String :=
  "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
  "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n" ++
  "<plist version=\"1.0\">\n" ++
  renderPlistValue v 0 ++ "\n" ++
  "</plist>\n"

/-! ## Deterministic `Info.plist` Merger -/

structure PlistOverlay where
  source : String
  entries : Array (String × PlistValue)
  isAppOverride : Bool := false
  deriving Repr, Inhabited

private def setUnionArrayKeys : Array String := #[
  "UIBackgroundModes",
  "LSApplicationQueriesSchemes",
  "UIAppFonts",
  "LakeportIAPProductIDs",
  "UIRequiredDeviceCapabilities",
  "UISupportedInterfaceOrientations",
  "UISupportedInterfaceOrientations~ipad"
]

private def mergeUniquePlistArray (a b : Array PlistValue) : Array PlistValue :=
  b.foldl (init := a) fun acc item =>
    if acc.any (fun x => x == item) then acc else acc.push item

private def mergeUrlTypes (a b : Array PlistValue) : Except String (Array PlistValue) := do
  let mut out := a
  for item in b do
    let some d := item.getDict?
      | throw "CFBundleURLTypes entries must be <dict>"
    let nameOpt := (PlistValue.dict d).getKey? "CFBundleURLName" |>.bind PlistValue.getStr?
    match nameOpt with
    | some urlName =>
      match out.findIdx? (fun x => (x.getKey? "CFBundleURLName" |>.bind PlistValue.getStr?) == some urlName) with
      | none => out := out.push item
      | some idx =>
        let existing := out[idx]!
        let some ed := existing.getDict?
          | throw "CFBundleURLTypes existing entry must be <dict>"
        let oldSchemes := (existing.getKey? "CFBundleURLSchemes" |>.bind PlistValue.getArr?).getD #[]
        let newSchemes := ((PlistValue.dict d).getKey? "CFBundleURLSchemes" |>.bind PlistValue.getArr?).getD #[]
        let mergedSchemes := mergeUniquePlistArray oldSchemes newSchemes
        let mut mergedDict := PlistValue.setKey ed "CFBundleURLSchemes" (.arr mergedSchemes)
        for (k, v) in d do
          if k != "CFBundleURLSchemes" && (existing.getKey? k).isNone then
            mergedDict := PlistValue.setKey mergedDict k v
        out := out.set! idx (.dict mergedDict)
    | none =>
      if !out.any (fun x => x == item) then
        out := out.push item
  return out

private partial def mergePlistEntries
    (keyPath : String)
    (existing : PlistValue) (existingSrc : String) (existingIsApp : Bool)
    (incoming : PlistValue) (incomingSrc : String) (incomingIsApp : Bool) :
    Except String PlistValue := do
  if existing == incoming then
    return existing
  if keyPath == "CFBundleURLTypes" then
    match existing, incoming with
    | .arr xs, .arr ys => return .arr (← mergeUrlTypes xs ys)
    | _, _ => throw s!"Info.plist type conflict on '{keyPath}': expected array"
  if setUnionArrayKeys.contains keyPath then
    match existing, incoming with
    | .arr xs, .arr ys => return .arr (mergeUniquePlistArray xs ys)
    | _, _ => throw s!"Info.plist type conflict on '{keyPath}': expected array"
  match existing, incoming with
  | .dict es1, .dict es2 =>
    let mut merged := es1
    for (k, v2) in es2 do
      let subPath := if keyPath.isEmpty then k else s!"{keyPath}.{k}"
      match merged.findIdx? (fun (k1, _) => k1 == k) with
      | none => merged := merged.push (k, v2)
      | some idx =>
        let v1 := merged[idx]!.2
        let vMerged ← mergePlistEntries subPath v1 existingSrc existingIsApp v2 incomingSrc incomingIsApp
        merged := merged.set! idx (k, vMerged)
    return .dict merged
  | _, _ =>
    if incomingIsApp && !existingIsApp then
      return incoming
    if existingIsApp && !incomingIsApp then
      throw s!"Info.plist conflict on '{keyPath}': application owns this key (from {existingSrc}), cannot be overwritten by '{incomingSrc}'"
    throw s!"Info.plist conflict on '{keyPath}': differing values between '{existingSrc}' and '{incomingSrc}'"

/-- Merge base `Info.plist` entries with plugin and app overlays deterministically. -/
def mergeInfoPlist (baseEntries : Array (String × PlistValue)) (overlays : Array PlistOverlay) :
    Except String (Array (String × PlistValue)) := do
  -- Track (key, value, source, isAppBaseOrOverride)
  let mut table : Array (String × PlistValue × String × Bool) :=
    baseEntries.map fun (k, v) => (k, v, "base-Info.plist", true)
  for ov in overlays do
    for (k, v) in ov.entries do
      match table.findIdx? (fun (ek, _, _, _) => ek == k) with
      | none =>
        table := table.push (k, v, ov.source, ov.isAppOverride)
      | some idx =>
        let (_, oldV, oldSrc, oldIsApp) := table[idx]!
        let merged ← mergePlistEntries k oldV oldSrc oldIsApp v ov.source ov.isAppOverride
        table := table.set! idx (k, merged, if ov.isAppOverride then ov.source else oldSrc, oldIsApp || ov.isAppOverride)
  return table.map fun (k, v, _, _) => (k, v)

/-! ## Deterministic `.entitlements` Merger -/

private def setUnionEntitlementKeys : Array String := #[
  "com.apple.security.application-groups",
  "keychain-access-groups",
  "com.apple.developer.associated-domains",
  "com.apple.developer.icloud-container-identifiers",
  "com.apple.developer.icloud-services",
  "com.apple.developer.ubiquity-container-identifiers",
  "com.apple.security.temporary-exception.files.absolute-path.read-only",
  "com.apple.security.temporary-exception.files.absolute-path.read-write"
]

/-- Merge `.entitlements` dictionaries deterministically.
    Array-valued entitlements (App Groups, Keychain Sharing, Associated Domains) union cleanly.
    Scalar entitlements (e.g. `aps-environment`) fail closed on plugin conflicts unless overridden by app. -/
def mergeEntitlements (overlays : Array PlistOverlay) :
    Except String (Array (String × PlistValue)) := do
  let mut table : Array (String × PlistValue × String × Bool) := #[]
  for ov in overlays do
    for (k, v) in ov.entries do
      match table.findIdx? (fun (ek, _, _, _) => ek == k) with
      | none =>
        table := table.push (k, v, ov.source, ov.isAppOverride)
      | some idx =>
        let (_, oldV, oldSrc, oldIsApp) := table[idx]!
        if oldV == v then
          continue
        else if setUnionEntitlementKeys.contains k then
          match oldV, v with
          | .arr xs, .arr ys =>
            let merged := mergeUniquePlistArray xs ys
            table := table.set! idx (k, .arr merged, s!"{oldSrc}+{ov.source}", oldIsApp || ov.isAppOverride)
          | _, _ =>
            throw s!"entitlements type conflict on '{k}' between '{oldSrc}' and '{ov.source}'"
        else if ov.isAppOverride && !oldIsApp then
          table := table.set! idx (k, v, ov.source, true)
        else if oldIsApp && !ov.isAppOverride then
          -- App entitlement wins over plugin default
          continue
        else
          throw s!"entitlements conflict on '{k}': differing values between '{oldSrc}' and '{ov.source}'"
  return table.map fun (k, v, _, _) => (k, v)

/-! ## Deterministic `PrivacyInfo.xcprivacy` Aggregator -/

structure PrivacyApiEntry where
  apiType : String
  reasons : Array String
  deriving Repr, Inhabited, BEq

structure PrivacyCollectedDataEntry where
  dataType : String
  linked : Bool
  tracking : Bool
  purposes : Array String
  deriving Repr, Inhabited, BEq

structure PrivacyManifest where
  tracking : Bool := false
  trackingDomains : Array String := #[]
  collectedDataTypes : Array PrivacyCollectedDataEntry := #[]
  accessedApiTypes : Array PrivacyApiEntry := #[]
  deriving Repr, Inhabited, BEq

def parsePrivacyManifestPlist (v : PlistValue) : Except String PrivacyManifest := do
  let some _ := v.getDict?
    | throw "PrivacyInfo.xcprivacy root must be <dict>"
  let tracking := (v.getKey? "NSPrivacyTracking" |>.bind PlistValue.getBool?).getD false
  let mut domains : Array String := #[]
  if let some (.arr ds) := v.getKey? "NSPrivacyTrackingDomains" then
    for d in ds do
      let some s := d.getStr? | throw "NSPrivacyTrackingDomains must contain strings"
      if !s.isEmpty && !domains.contains s then domains := domains.push s
  let mut collected : Array PrivacyCollectedDataEntry := #[]
  if let some (.arr cs) := v.getKey? "NSPrivacyCollectedDataTypes" then
    for c in cs do
      let some dt := c.getKey? "NSPrivacyCollectedDataType" |>.bind PlistValue.getStr?
        | throw "NSPrivacyCollectedDataTypes item missing NSPrivacyCollectedDataType"
      let linked := (c.getKey? "NSPrivacyCollectedDataTypeLinked" |>.bind PlistValue.getBool?).getD false
      let cTrack := (c.getKey? "NSPrivacyCollectedDataTypeTracking" |>.bind PlistValue.getBool?).getD false
      let mut purposes : Array String := #[]
      if let some (.arr ps) := c.getKey? "NSPrivacyCollectedDataTypePurposes" then
        for p in ps do
          let some psStr := p.getStr? | throw "NSPrivacyCollectedDataTypePurposes must contain strings"
          if !purposes.contains psStr then purposes := purposes.push psStr
      collected := collected.push { dataType := dt, linked, tracking := cTrack, purposes }
  let mut apis : Array PrivacyApiEntry := #[]
  if let some (.arr as) := v.getKey? "NSPrivacyAccessedAPITypes" then
    for a in as do
      let some atype := a.getKey? "NSPrivacyAccessedAPIType" |>.bind PlistValue.getStr?
        | throw "NSPrivacyAccessedAPITypes item missing NSPrivacyAccessedAPIType"
      let mut reasons : Array String := #[]
      if let some (.arr rs) := a.getKey? "NSPrivacyAccessedAPITypeReasons" then
        for r in rs do
          let some rStr := r.getStr? | throw "NSPrivacyAccessedAPITypeReasons must contain strings"
          if !reasons.contains rStr then reasons := reasons.push rStr
      apis := apis.push { apiType := atype, reasons }
  return { tracking, trackingDomains := domains, collectedDataTypes := collected, accessedApiTypes := apis }

/-- Deterministically aggregate multiple Apple `PrivacyInfo.xcprivacy` manifests. -/
def aggregatePrivacyManifests (manifests : Array PrivacyManifest) : PrivacyManifest := Id.run do
  let mut tracking := false
  let mut domains : Array String := #[]
  let mut collected : Array PrivacyCollectedDataEntry := #[]
  let mut apis : Array PrivacyApiEntry := #[]
  for m in manifests do
    tracking := tracking || m.tracking
    for d in m.trackingDomains do
      if !domains.contains d then domains := domains.push d
    for c in m.collectedDataTypes do
      match collected.findIdx? (fun x => x.dataType == c.dataType) with
      | none =>
        collected := collected.push { c with purposes := Toolchain.sortByteOrder c.purposes }
      | some idx =>
        let old := collected[idx]!
        let mut mergedP := old.purposes
        for p in c.purposes do
          if !mergedP.contains p then mergedP := mergedP.push p
        collected := collected.set! idx {
          dataType := old.dataType
          linked := old.linked || c.linked
          tracking := old.tracking || c.tracking
          purposes := Toolchain.sortByteOrder mergedP
        }
    for a in m.accessedApiTypes do
      match apis.findIdx? (fun x => x.apiType == a.apiType) with
      | none =>
        apis := apis.push { a with reasons := Toolchain.sortByteOrder a.reasons }
      | some idx =>
        let old := apis[idx]!
        let mut mergedR := old.reasons
        for r in a.reasons do
          if !mergedR.contains r then mergedR := mergedR.push r
        apis := apis.set! idx {
          apiType := old.apiType
          reasons := Toolchain.sortByteOrder mergedR
        }
  return {
    tracking
    trackingDomains := Toolchain.sortByteOrder domains
    collectedDataTypes := collected.qsort fun a b => Toolchain.byteLt a.dataType b.dataType
    accessedApiTypes := apis.qsort fun a b => Toolchain.byteLt a.apiType b.apiType
  }

def privacyManifestToPlist (m : PrivacyManifest) : PlistValue :=
  let domainsArr := m.trackingDomains.map PlistValue.str
  let collectedArr := m.collectedDataTypes.map fun c =>
    PlistValue.dict #[
      ("NSPrivacyCollectedDataType", .str c.dataType),
      ("NSPrivacyCollectedDataTypeLinked", .bool c.linked),
      ("NSPrivacyCollectedDataTypePurposes", .arr (c.purposes.map PlistValue.str)),
      ("NSPrivacyCollectedDataTypeTracking", .bool c.tracking)
    ]
  let apiArr := m.accessedApiTypes.map fun a =>
    PlistValue.dict #[
      ("NSPrivacyAccessedAPIType", .str a.apiType),
      ("NSPrivacyAccessedAPITypeReasons", .arr (a.reasons.map PlistValue.str))
    ]
  PlistValue.dict #[
    ("NSPrivacyAccessedAPITypes", .arr apiArr),
    ("NSPrivacyCollectedDataTypes", .arr collectedArr),
    ("NSPrivacyTracking", .bool m.tracking),
    ("NSPrivacyTrackingDomains", .arr domainsArr)
  ]

def renderPrivacyManifest (m : PrivacyManifest) : String :=
  renderPlistDocument (privacyManifestToPlist m)

end LakeportCli.NativeDeps.AppleMerge
