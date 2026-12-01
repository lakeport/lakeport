import Lean.Data.Json

namespace LakeportCli

/-! ## Diagnostics & Error Model -/

structure Diag where
  file : String
  line : Nat
  col : Nat          -- 1-based
  message : String
  code : String := "lakeport"
  severity : String := "error"
  hint : Option String := none
  deriving Repr, Inhabited, BEq, DecidableEq

namespace Diag

def format (d : Diag) : String :=
  let base := s!"{d.file}:{d.line}:{d.col}: {d.severity}: {d.message}"
  match d.hint with
  | some h =>
    if h.isEmpty || (d.message.splitOn h).length > 1 then
      base
    else
      s!"{base}\n  hint: {h}"
  | none => base

def toJson (d : Diag) : Lean.Json :=
  let base : List (String × Lean.Json) := [
    ("file", .str d.file),
    ("line", .num d.line),
    ("col", .num d.col),
    ("message", .str d.message),
    ("code", .str d.code),
    ("severity", .str d.severity)
  ]
  let fields := match d.hint with
    | some h => if h.isEmpty then base else base ++ [("hint", .str h)]
    | none => base
  Lean.Json.mkObj fields

end Diag

inductive CliError where
  | buildFailed (diags : Array Diag) (phase : String)
  | lockTimeout (msg : String)
  | toolError (msg : String)
  | projectError (msg : String)
  | lpcssError (msg : String)
  | cssError (path : String) (line : Nat) (col : Nat) (msg : String)
  | lpError (msg : String)
  deriving Repr, Inhabited

namespace CliError

def toString : CliError → String
  | .buildFailed diags phase =>
    let errs := diags.filter (·.severity == "error")
    s!"{phase} failed with {errs.size} error(s)"
  | .lockTimeout msg => msg
  | .toolError msg => msg
  | .projectError msg => msg
  | .lpcssError msg => msg
  | .cssError path line col msg => s!"{path}:{line}:{col}: error: {msg}"
  | .lpError msg => msg

instance : ToString CliError := ⟨CliError.toString⟩

end CliError

/-! ## Project & `lakefile.toml` Model -/

structure CapsConfig where
  publicCap : Nat := 262144
  heldCap : Nat := 262144
  deriving Repr, Inhabited, BEq

structure CommandAckConfig where
  messageId : Nat
  delayMs : Nat := 120
  deriving Repr, Inhabited, BEq

structure WebRouteMeta where
  route : String
  title : Option String := none
  description : Option String := none
  deriving Repr, Inhabited, BEq

structure WebConfig where
  title : Option String := none
  description : Option String := none
  themeColor : String := "#4f46e5"
  loading : String := "Loading…"
  failure : String := "This app could not be started. Please refresh the page."
  caps : CapsConfig := {}
  commandAck : Option CommandAckConfig := none
  /-- `"spa"` (default) or `"ssg"` (build-time multi-entry pre-render, zero SSR). `--ssg`/`--spa` override. -/
  mode : String := "spa"
  /-- Validated, normalized explicit SSG routes (`/`, `/motion`, …); see `Project.effectiveSsgRoutes`. -/
  ssgRoutes : Array String := #[]
  /-- Routes pre-rendered without the Wasm boot (implicitly added to `ssgRoutes`). -/
  staticOnlyRoutes : Array String := #[]
  /-- Canonical site origin (e.g. `https://lakeport.dev`) enabling canonical/OG tags, `sitemap.xml`, and `robots.txt`. -/
  siteOrigin : Option String := none
  /-- Path to project favicon asset (e.g. `assets/icon/favicon.svg`) wired into `<head>`. -/
  favicon : Option String := none
  /-- Path or URL to default OpenGraph/Twitter social preview image (e.g. `/assets/social/og-default.png`). -/
  ogImage : Option String := none
  /-- Optional custom web module entry under `assets/` (e.g. `assets/entry.mjs`) replacing the inline boot script. -/
  entry : Option String := none
  /-- Optional per-route SEO metadata (`[[lakeport.web.routes]]`) for SSG HTML pages. -/
  routes : Array WebRouteMeta := #[]
  /-- Optional explicit Wasm code-splitting policy (`some true` = split, `some false` = eager-core, `none` = auto on deferred routes/modules). -/
  split : Option Bool := none
  /-- Lean modules assigned to deferred Wasm chunks when Binaryen `wasm-split` runs. -/
  deferredModules : Array String := #[]
  /-- Routes whose interactive code may be deferred into secondary Wasm chunks. -/
  deferredRoutes : Array String := #[]
  deriving Repr, Inhabited, BEq

structure AndroidSigningToml where
  keystore : Option String := none
  keyAlias : Option String := none
  keystorePasswordEnv : Option String := none
  keyPasswordEnv : Option String := none
  deriving Repr, Inhabited, BEq

structure AndroidConfig where
  applicationId : Option String := none
  title : Option String := none
  minSdk : Nat := 24
  targetSdk : Nat := 35
  versionCode : Nat := 1
  versionName : String := "1.0"
  signing : AndroidSigningToml := {}
  deriving Repr, Inhabited, BEq

structure AppleSigningToml where
  signingIdentity : Option String := none
  provisioningProfile : Option String := none
  teamId : Option String := none
  deriving Repr, Inhabited, BEq

structure IosConfig where
  bundleId : Option String := none
  title : Option String := none
  minIos : String := "17.0"
  archs : String := "arm64,x86_64"
  signing : AppleSigningToml := {}
  deriving Repr, Inhabited, BEq

structure WindowsSigningToml where
  cert : Option String := none
  certPasswordEnv : Option String := none
  deriving Repr, Inhabited, BEq

structure DesktopConfig where
  bundleId : Option String := none
  title : Option String := none
  width : Nat := 1280
  height : Nat := 800
  version : Option String := none
  description : Option String := none
  maintainer : Option String := none
  icon : Option String := none
  categories : Option String := none
  signing : AppleSigningToml := {}
  windowsSigning : WindowsSigningToml := {}
  deriving Repr, Inhabited, BEq

/-- Declarative native/web plugin manifest (`[lakeport.plugin]` in a plugin package's `lakefile.toml`).
    Enables Capacitor / Expo-Modules style auto-linking across Web, Android, iOS, macOS, Linux, and Windows. -/
structure PluginConfig where
  id : String
  pkgName : String := ""
  pkgRoot : System.FilePath := "."
  webModule : Option String := none
  nativeInputs : Option String := none
  androidManifest : Option String := none
  androidApplicationClass : Option String := none
  androidJava : Array String := #[]
  androidClasses : Array String := #[]
  androidPermissions : Array String := #[]
  iosSwift : Array String := #[]
  iosRegisterExprs : Array String := #[]
  iosFrameworks : Array String := #[]
  macosSwift : Array String := #[]
  macosRegisterExprs : Array String := #[]
  macosFrameworks : Array String := #[]
  linuxC : Array String := #[]
  linuxInitSymbols : Array String := #[]
  linuxLibs : Array String := #[]
  windowsCpp : Array String := #[]
  windowsInitSymbols : Array String := #[]
  windowsLibs : Array String := #[]
  deriving Repr, Inhabited, BEq

structure LakeportConfig where
  entry : Option String := none
  app : Option String := none
  hmrSave : Option String := none
  hmrLoad : Option String := none
  hmrLaw : Option String := none
  css : Option String := none
  outDir : String := "dist"
  bundleId : String := "dev.lakeport.app"
  hostEpoch : Array Nat := #[42, 1, 1]
  nodeCapacity : Nat := 65536
  web : WebConfig := {}
  android : AndroidConfig := {}
  ios : IosConfig := {}
  desktop : DesktopConfig := {}
  plugin : Option PluginConfig := none
  rawJson : Lean.Json := Lean.Json.mkObj []
  deriving Inhabited

structure Package where
  name : String
  version : Option String := none
  root : System.FilePath
  srcDir : System.FilePath
  libs : Array String := #[]
  lakeport : LakeportConfig := {}
  requires : Array Package := #[]
  isSdk : Bool := false
  configJson : Lean.Json := Lean.Json.mkObj []
  deriving Inhabited

structure Module where
  name : String
  pkgName : String
  pkgRoot : System.FilePath
  pkgSrcDir : System.FilePath
  kind : String              -- "lean" | "lp" | "root"
  source : System.FilePath
  baseSource : System.FilePath
  variants : Array (String × System.FilePath) := #[]
  deriving Repr, Inhabited

namespace Module

def rel (m : Module) : String :=
  m.name.replace "." "/"

end Module

/-! ## CSS & `.lpcss` v1 Model -/

structure CssDecl where
  prop : String
  value : String
  important : Bool
  line : Nat
  col : Nat
  deriving Repr, Inhabited, BEq

inductive CssNode where
  | style (selector : String) (decls : Array CssDecl) (line : Nat) (col : Nat)
  | atRule (name : String) (prelude : String)
           (children : Option (Array CssNode))
           (decls : Option (Array CssDecl))
           (raw : Option String)
           (line : Nat) (col : Nat)
  deriving Repr, Inhabited

/- Conjunctive environment requirements in the optional LPCS media vector.
    A false environment test does not discard the rule from the stylesheet. -/
namespace MediaRequirements
def screen : UInt32 := 1
def print : UInt32 := 2
def reduceMotion : UInt32 := 4
def normalMotion : UInt32 := 8
def hover : UInt32 := 16
def noHover : UInt32 := 32
def pointerNone : UInt32 := 64
def pointerCoarse : UInt32 := 128
def pointerFine : UInt32 := 256
def anyHover : UInt32 := 512
def noAnyHover : UInt32 := 1024
def anyPointerNone : UInt32 := 2048
def anyPointerCoarse : UInt32 := 4096
def anyPointerFine : UInt32 := 8192
def known : UInt32 := 0x3FFF
end MediaRequirements

structure MediaCond where
  minHeight : Option Float := none
  maxHeight : Option Float := none
  minAspect : Option Float := none
  maxAspect : Option Float := none
  portrait : Bool := false
  landscape : Bool := false
  minStrict : Bool := false
  maxStrict : Bool := false
  minHeightStrict : Bool := false
  maxHeightStrict : Bool := false
  minAspectStrict : Bool := false
  maxAspectStrict : Bool := false
  min : Option Float := none
  max : Option Float := none
  dark : Bool := false
  light : Bool := false
  hover : Bool := false
  requirements : UInt32 := 0
  deriving Repr, Inhabited, BEq

structure AttrMatcher where
  name : String          -- attribute name without "data-"
  op : UInt8             -- 0 exists, 1 =, 2 ~=, 3 |=, 4 ^=, 5 $=, 6 *=
  val : Option String
  flags : UInt8 := 0     -- 0 default-sensitive, 1 ASCII i, 2 explicit s
  namespaceId : UInt8 := 0 -- 0 short data name, 1 full standard name
  deriving Repr, Inhabited, BEq

/-- Structural element-index test; coefficients implement An+B for n >= 0. -/
structure StructuralTest where
  kind : UInt8          -- 1 nth-child, 2 nth-last-child, 3 only-child,
                        -- 4 nth-of-type, 5 nth-last-of-type, 6 only-of-type
  negated : Bool := false
  a : Int := 0
  b : Int := 0
  deriving Repr, Inhabited, BEq

mutual
structure ChainCompound where
  combinator : UInt8     -- 0 subject, 1 descendant, 2 child, 3 adjacent sibling, 4 general sibling
  tag : UInt8            -- 0..15 tag index, 0xFC body, 0xFD html, 0xFE root, 0xFF any
  pseudo : UInt8         -- class bits: 1 hover, 2 focus/focus-visible, 4 active, 8 disabled, 0x80 :checked;
                         -- element enum (mask 0x70): 0x10 ::before, 0x20 ::after, 0x30 ::marker, 0x40 ::placeholder,
                         --   0x50 ::selection, 0x60 ::backdrop, 0x70 extended (extPseudo 1 ::first-line, 2 ::first-letter,
                         --   3 ::file-selector-button, 4 ::view-transition, 5 ::view-transition-group,
                         --   6 ::view-transition-image-pair, 7 ::view-transition-old, 8 ::view-transition-new)
  classes : Array String
  attrs : Array AttrMatcher
  tests : Array StructuralTest := #[]
  predicates : Array NativeSelectorPredicate := #[]
  extPseudo : UInt8 := 0
  vtName : Option String := none
  vtClasses : Array String := #[]
  deriving Repr, Inhabited, BEq

structure NativeSelectorPredicate where
  kind : UInt8 -- 1 is, 2 where, 3 not, 4 has, 5 :dir(ltr), 6 :dir(rtl), 7 :dir(<other>), 8 :scope,
               -- 9 :active-view-transition, 10 :active-view-transition-type(<custom-ident>#)
  branches : Array NativeSelectorBranch
  vtTypes : Array String := #[]
  deriving Repr, Inhabited, BEq
structure NativeSelectorBranch where
  leadingCombinator : UInt8
  chain : Array ChainCompound
  deriving Repr, Inhabited, BEq
end

namespace NativeSelector

/-- Shared recursive writer/reader bounds, without claiming matching capability. -/
partial def validateChain (chain : Array ChainCompound) (depth : Nat := 0)
    (insideHas : Bool := false) (nodes : Nat := 0) : Except String Nat := do
  if depth > 16 then throw "selector predicate depth exceeds 16"
  if chain.isEmpty || chain.size > 255 then throw "selector chain length outside 1..255"
  let mut count := nodes
  for i in [0:chain.size] do
    count := count + 1
    if count > 4096 then throw "selector compound budget exceeds 4096"
    let c := chain[i]!
    if (i == 0) != (c.combinator == 0) || c.combinator > 4 then throw "invalid selector combinator"
    if !(c.tag <= 15 || c.tag == 0xFC || c.tag == 0xFD || c.tag == 0xFE || c.tag == 0xFF) then throw "invalid selector tag"
    let pe := c.pseudo &&& 0x70
    let validExt := if pe == 0x70 then (c.extPseudo >= 1 && c.extPseudo <= 8) else c.extPseudo == 0
    if !validExt || (i > 0 && pe != 0) || (depth > 0 && pe != 0) then
      throw "invalid or argument pseudo-element"
    if pe == 0x70 && c.extPseudo >= 5 && c.extPseudo <= 8 then
      if c.vtClasses.size > 32 || c.vtName.any (·.isEmpty) || c.vtClasses.any (·.isEmpty) then
        throw "invalid view-transition pseudo-element selector argument"
    else
      if c.vtName.isSome || !c.vtClasses.isEmpty then
        throw "unexpected view-transition selector argument"
    if c.classes.size > 255 || c.attrs.size > 255 || c.tests.size > 255 || c.predicates.size > 32 then
      throw "selector compound field limit exceeded"
    for a in c.attrs do
      if a.name.isEmpty || a.op > 6 || a.flags > 2 || a.namespaceId > 1 || (a.op == 0 && a.flags != 0) then
        throw "invalid selector attribute metadata"
    for t in c.tests do
      if t.kind < 1 || t.kind > 6 || ((t.kind == 3 || t.kind == 6) && (t.a != 0 || t.b != 0)) ||
          t.a < -2147483648 || t.a > 2147483647 || t.b < -2147483648 || t.b > 2147483647 then
        throw "invalid structural test"
    for p in c.predicates do
      if depth >= 16 then throw "selector predicate depth exceeds 16"
      let isAtom := (p.kind >= 5 && p.kind <= 9)
      let isStrList := p.kind == 10 || p.kind == 11
      if isAtom then
        if !p.branches.isEmpty || !p.vtTypes.isEmpty then
          throw "invalid atomic selector predicate"
      else if isStrList then
        if !p.branches.isEmpty || p.vtTypes.isEmpty || p.vtTypes.size > 32 || p.vtTypes.any (·.isEmpty) then
          throw (if p.kind == 10 then "invalid :active-view-transition-type() selector predicate" else "invalid :lang() selector predicate")
      else
        if !p.vtTypes.isEmpty || p.kind < 1 || p.kind > 4 || p.branches.size > 64 ||
            (p.branches.isEmpty && p.kind > 2) || (insideHas && p.kind == 4) then
          throw "invalid selector predicate or nested HAS"
      for branch in p.branches do
        if (p.kind == 4 && (branch.leadingCombinator < 1 || branch.leadingCombinator > 4)) ||
            (p.kind != 4 && branch.leadingCombinator != 0) then throw "invalid predicate leading combinator"
        count ← validateChain branch.chain (depth + 1) (insideHas || p.kind == 4) count
  return count

/-- Global wire features include all nested branches. -/
partial def features (chain : Array ChainCompound) : Bool × Bool × Bool := Id.run do
  let mut extended := false
  let mut structural := false
  let mut placeholder := false
  for c in chain do
    extended := extended || !c.predicates.isEmpty || c.attrs.any (fun a => a.op > 1 || a.flags != 0 || a.namespaceId != 0)
    structural := structural || !c.tests.isEmpty || c.combinator > 2
    placeholder := placeholder || (c.pseudo &&& 0x70) == 0x40
    for p in c.predicates do
      for branch in p.branches do
        let f := features branch.chain
        extended := extended || f.1
        structural := structural || f.2.1
        placeholder := placeholder || f.2.2
  return (extended, structural, placeholder)
/-- Preserve HTML/body/root identities even inside functional predicates. -/
partial def hasRootIdentity (chain : Array ChainCompound) : Bool :=
  chain.any fun c => c.tag == 0xFC || c.tag == 0xFD || c.tag == 0xFE ||
    c.predicates.any (fun p => p.branches.any (fun branch => hasRootIdentity branch.chain))
/-- Preserve :checked and :dir(...) feature bit 1024 even inside functional predicates. -/
partial def hasCheckedOrDir (chain : Array ChainCompound) : Bool :=
  chain.any fun c => (c.pseudo &&& 0x80) != 0 ||
    c.predicates.any (fun p => (p.kind >= 5 && p.kind <= 7) ||
      p.branches.any (fun branch => hasCheckedOrDir branch.chain))
/-- Preserve :scope predicate feature (header flag 0x8000 + ext_flags bit 0) even inside functional predicates. -/
partial def hasScope (chain : Array ChainCompound) : Bool :=
  chain.any fun c =>
    c.predicates.any (fun p => p.kind == 8 ||
      p.branches.any (fun branch => hasScope branch.chain))
/-- Preserve View Transitions selectors (header flag 0x8000 + ext_flags bit 7) even inside functional predicates. -/
partial def hasViewTransition (chain : Array ChainCompound) : Bool :=
  chain.any fun c =>
    (((c.pseudo &&& 0x70) == 0x70) && c.extPseudo >= 4 && c.extPseudo <= 8) ||
    c.predicates.any (fun p => p.kind == 9 || p.kind == 10 ||
      p.branches.any (fun branch => hasViewTransition branch.chain))
/-- Preserve :lang(...) selectors (header flag 0x8000 + ext_flags bit 8) even inside functional predicates. -/
partial def hasLang (chain : Array ChainCompound) : Bool :=
  chain.any fun c =>
    c.predicates.any (fun p => p.kind == 11 ||
      p.branches.any (fun branch => hasLang branch.chain))
/-- Preserve extended pseudo-elements (::marker, ::selection, ::backdrop, ::first-line, ::first-letter, ::file-selector-button, ::view-transition*) bit 8192. -/
partial def hasExtPseudo (chain : Array ChainCompound) : Bool :=
  chain.any fun c =>
    let pe := c.pseudo &&& 0x70
    pe == 0x30 || pe == 0x50 || pe == 0x60 || pe == 0x70
end NativeSelector

structure NativeDecl where
  prop : String
  value : String
  important : Bool
  deriving Repr, Inhabited, BEq

/-- Registered custom property metadata; defaults are computed values, not cascade rules. -/
structure NativeRegistration where
  name : String
  «syntax» : String := "*"
  inherits : Bool
  initialValue : Option String := none
  descriptors : Option (Array NativeDecl) := none
  requiresDescriptorAdmission : Bool := false
  deriving Repr, Inhabited, BEq

/-- Bounded postfix CSS supports program; wire opcodes are 1 through 6. -/
inductive NativeSupportsOp where
  | declaration (property value : String)
  | negate
  | conjunction
  | disjunction
  | opaque (raw : String)
  | generalEnclosed (raw : String)
  deriving Repr, Inhabited, BEq

namespace NativeSupportsOp

/-- Validate the shared wire limits independently of any capability evaluator. -/
def validate (ops : Array NativeSupportsOp) : Except String Unit := do
  if ops.size > 256 then throw "supports program exceeds 256 instructions"
  let mut depth := 0
  for op in ops do
    match op with
    | .declaration property _ =>
      if property.isEmpty then throw "empty supports property"
      depth := depth + 1
    | .opaque raw | .generalEnclosed raw =>
      if raw.isEmpty then throw "empty supports query"
      depth := depth + 1
    | .negate =>
      if depth < 1 then throw "supports NOT stack underflow"
    | .conjunction | .disjunction =>
      if depth < 2 then throw "supports binary stack underflow"
      depth := depth - 1
    if depth > 64 then throw "supports stack exceeds 64 results"
  if !ops.isEmpty && depth != 1 then throw "supports program must end with one result"

end NativeSupportsOp

/-- One container size-feature test. Axis: 0 width/inline-size, 1 height/block-size,
    2 aspect-ratio, 3 orientation. Op: 0 `>=`, 1 `>`, 2 `<=`, 3 `<`; for orientation
    0 portrait, 1 landscape. Unit: 0 px, 1 rem (root font size), 2 em (query
    container font size), 3 ch (query container '0' advance), 4 rch (root '0'
    advance); aspect ratio and orientation use unit 0. Flag 512 allows units 0..2;
    flag 2048 allows units 0..4. -/
structure ContainerAtom where
  axis : UInt8
  op : UInt8
  unit : UInt8 := 0
  value : Float := 0
  deriving Repr, Inhabited, BEq

namespace ContainerAtom
def validate (a : ContainerAtom) (maxUnit : UInt8 := 2) : Except String Unit := do
  if a.axis > 3 || a.op > 3 || a.unit > maxUnit || !a.value.isFinite then
    throw "invalid container query atom"
  if a.axis >= 2 && a.unit != 0 then throw "unit on unitless container feature"
  if a.axis == 2 && a.value < 0 then throw "negative container aspect ratio"
  if a.axis == 3 && (a.op > 1 || a.value != 0) then throw "invalid container orientation atom"
end ContainerAtom

/-- `@container [name] <size condition>`: conjunction of atoms against the nearest
    eligible ancestor query container with that name (LPCS flag 512). -/
structure ContainerQuery where
  name : Option String := none
  atoms : Array ContainerAtom
  deriving Repr, Inhabited, BEq

namespace ContainerQuery
def maxQueries : Nat := 8
def maxAtoms : Nat := 16
def validate (q : ContainerQuery) : Except String Unit := do
  if q.atoms.isEmpty || q.atoms.size > maxAtoms then throw "container query atom count out of range"
  if q.name.any (·.isEmpty) then throw "empty container name"
  for a in q.atoms do
    a.validate 2
end ContainerQuery

/-- Postfix boolean instruction in an extended `@container` branch (LPCS flag 2048;
    styleAtom opcode 5 gated under LPCS flag 16384; scrollStateAtom opcode 6 gated
    under LPCS flag 32768 + extFlagScrollState bit 2).
    Wire opcodes: 1 atom, 2 negate, 3 conjunction (AND), 4 disjunction (OR),
    5 styleAtom, 6 scrollStateAtom (feature u8, value u8).
    Scroll-state features: 1 stuck, 2 snapped, 3 scrollable.
    Scroll-state values: 0 boolean, 1 none, 2 top, 3 right, 4 bottom, 5 left,
    6 block-start, 7 inline-start, 8 block-end, 9 inline-end, 10 x, 11 y,
    12 inline, 13 block, 14 both. -/
inductive ContainerQueryOp where
  | atom (a : ContainerAtom)
  | negate
  | conjunction
  | disjunction
  | styleAtom (prop : String) (value : Option String)
  | scrollStateAtom (feature : UInt8) (value : UInt8)
  deriving Repr, Inhabited, BEq

def ContainerQueryOp.isStyle : ContainerQueryOp → Bool
  | .styleAtom _ _ => true
  | _ => false

def ContainerQueryOp.isScrollState : ContainerQueryOp → Bool
  | .scrollStateAtom _ _ => true
  | _ => false

def ContainerQueryOp.validScrollState (feature value : UInt8) : Bool :=
  if feature == 1 then value <= 9
  else if feature == 2 then value <= 1 || (value >= 10 && value <= 14)
  else if feature == 3 then value <= 13
  else false

/-- One comma-separated branch of an extended `@container` prelude, with its own
    optional container name and Kleene 3-valued postfix boolean size/style/scroll-state program. -/
structure ContainerQueryBranch where
  name : Option String := none
  ops : Array ContainerQueryOp
  deriving Repr, Inhabited, BEq

/-- One extended `@container` condition list (disjunction across comma-separated
    branches). Multiple nested `@container` rules are conjoined across groups. -/
structure ContainerQueryGroup where
  branches : Array ContainerQueryBranch
  deriving Repr, Inhabited, BEq

namespace ContainerQueryGroup
def maxBranches : Nat := 16
def maxOps : Nat := 64
def maxStack : Nat := 32

def hasStyleQueries (g : ContainerQueryGroup) : Bool :=
  g.branches.any fun b => b.ops.any ContainerQueryOp.isStyle

def hasScrollStateQueries (g : ContainerQueryGroup) : Bool :=
  g.branches.any fun b => b.ops.any ContainerQueryOp.isScrollState

def validateBranch (b : ContainerQueryBranch) : Except String Unit := do
  if b.ops.isEmpty || b.ops.size > maxOps then throw "extended container query op count out of range"
  if b.name.any (·.isEmpty) then throw "empty container name"
  let mut depth : Nat := 0
  for op in b.ops do
    match op with
    | .atom a =>
      a.validate 4
      depth := depth + 1
      if depth > maxStack then throw "extended container query stack exceeds 32"
    | .styleAtom prop _ =>
      if !prop.startsWith "--" || prop.length < 3 then
        throw "invalid container style() custom property name"
      depth := depth + 1
      if depth > maxStack then throw "extended container query stack exceeds 32"
    | .scrollStateAtom feature value =>
      if !ContainerQueryOp.validScrollState feature value then
        throw "invalid container scroll-state() feature or value"
      depth := depth + 1
      if depth > maxStack then throw "extended container query stack exceeds 32"
    | .negate =>
      if depth < 1 then throw "extended container query NOT stack underflow"
    | .conjunction | .disjunction =>
      if depth < 2 then throw "extended container query binary stack underflow"
      depth := depth - 1
  if depth != 1 then throw "extended container query program must end with one result"

def validate (g : ContainerQueryGroup) : Except String Unit := do
  if g.branches.isEmpty || g.branches.size > maxBranches then
    throw "extended container query branch count out of range"
  for b in g.branches do
    validateBranch b
end ContainerQueryGroup

/-- One `@scope [(<start>)] [to (<end>)]` layer (outermost to innermost on `NativeRule.scopes`).
    Empty `rootBranches` means implicit document/root scope (`@scope { ... }` or `@scope to (<end>) { ... }`).
    Empty `limitBranches` means no donut limit. -/
structure NativeScope where
  rootBranches : Array (Array ChainCompound) := #[]
  limitBranches : Array (Array ChainCompound) := #[]
  deriving Repr, Inhabited, BEq

namespace NativeScope
def maxDepth : Nat := 16
def maxBranches : Nat := 64

def validate (s : NativeScope) : Except String Unit := do
  if s.rootBranches.size > maxBranches || s.limitBranches.size > maxBranches then
    throw "scope selector branch count exceeds 64"
  for ch in s.rootBranches do
    let _ ← NativeSelector.validateChain ch 1 false 0
  for ch in s.limitBranches do
    let _ ← NativeSelector.validateChain ch 1 false 0
end NativeScope

structure NativeRule where
  layerPath : Array String
  layerOrder : UInt16
  sourceOrder : UInt32
  specificity : UInt32
  media : MediaCond
  chain : Array ChainCompound
  decls : Array NativeDecl
  origin : String
  supports : Array NativeSupportsOp := #[]
  requiresDistinctRootContext : Bool := false
  containers : Array ContainerQuery := #[]
  extContainers : Array ContainerQueryGroup := #[]
  scopes : Array NativeScope := #[]
  isStartingStyle : Bool := false
  deriving Repr, Inhabited, BEq

structure KeyframeStop where
  offset : Float
  decls : Array NativeDecl
  deriving Repr, Inhabited, BEq

structure NativeKeyframes where
  name : String
  stops : Array KeyframeStop
  origin : String := ""
  deriving Repr, Inhabited, BEq

/-- `@font-face` descriptor block (LPCS flag `0x1000` / 4096).
    Values are encoded inline with `u32` byte lengths so large `data:` font URIs
    never hit the `u16` string-table limit. `!important` descriptors are dropped
    per CSS Fonts Level 4 §4.1. -/
structure NativeFontFace where
  media : MediaCond := {}
  supports : Array NativeSupportsOp := #[]
  descriptors : Array NativeDecl
  origin : String := ""
  deriving Repr, Inhabited, BEq

/-- `@counter-style` descriptor block (LPCS header flag `0x8000` + `extFlagCounterStyle = 8`).
    `!important` descriptors are dropped per CSS Counter Styles Level 3 §3.
    Ordered in final cascade (layer + source) order by `CssParser.flattenAll`. -/
structure NativeCounterStyle where
  name : String
  media : MediaCond := {}
  supports : Array NativeSupportsOp := #[]
  descriptors : Array NativeDecl
  origin : String := ""
  deriving Repr, Inhabited, BEq

/-- `@position-try` fallback declaration block (LPCS header flag `0x8000` + `extFlagPositionTry = 16`).
    Only CSS Anchor Positioning Level 1 §5.1 accepted position-try properties are retained;
    `!important` declarations and disallowed properties are dropped at parse/flatten time.
    Ordered in final cascade (layer + source) order by `CssParser.flattenAll`. -/
structure NativePositionTry where
  name : String
  media : MediaCond := {}
  supports : Array NativeSupportsOp := #[]
  descriptors : Array NativeDecl
  origin : String := ""
  deriving Repr, Inhabited, BEq

/-- Single feature value entry inside a `@font-feature-values` block
    (`kind`: 1=stylistic, 2=styleset, 3=character-variant, 4=swash, 5=ornaments, 6=annotation).
    `name` is a case-sensitive `<feature-value-name>`; `value` is the validated integer list. -/
structure NativeFontFeatureEntry where
  kind : UInt8
  name : String
  value : String
  deriving Repr, Inhabited, BEq

/-- `@font-feature-values` rule (LPCS header flag `0x8000` + `extFlagFontFeatureValues = 32`).
    Ordered in final cascade (layer + source) order by `CssParser.flattenAll`. -/
structure NativeFontFeatureValues where
  families : String
  media : MediaCond := {}
  supports : Array NativeSupportsOp := #[]
  entries : Array NativeFontFeatureEntry
  origin : String := ""
  deriving Repr, Inhabited, BEq

/-- `@font-palette-values` rule (LPCS header flag `0x8000` + `extFlagFontPaletteValues = 64`).
    Only CSS Fonts Level 4 §9.2 descriptors (`font-family`, `base-palette`, `override-colors`)
    are retained; `!important` declarations are dropped at parse/flatten time.
    Ordered in final cascade (layer + source) order by `CssParser.flattenAll`. -/
structure NativeFontPaletteValues where
  name : String
  media : MediaCond := {}
  supports : Array NativeSupportsOp := #[]
  descriptors : Array NativeDecl
  origin : String := ""
  deriving Repr, Inhabited, BEq

/-- `@view-transition` rule (LPCS header flag `0x8000` + `extFlagViewTransition = 128`).
    Only CSS View Transitions Level 2 §3 descriptors (`navigation`, `types`) are retained;
    `!important` declarations are dropped at parse/flatten time.
    Ordered in final cascade (layer + source) order by `CssParser.flattenAll`. -/
structure NativeViewTransitionRule where
  media : MediaCond := {}
  supports : Array NativeSupportsOp := #[]
  descriptors : Array NativeDecl
  origin : String := ""
  deriving Repr, Inhabited, BEq

structure SkippedItem where
  atPos : String
  what : String
  reason : String
  deriving Repr, Inhabited, BEq

namespace SkippedItem

def toJson (s : SkippedItem) : Lean.Json :=
  Lean.Json.mkObj [
    ("at", .str s.atPos),
    ("what", .str s.what),
    ("reason", .str s.reason)
  ]

end SkippedItem

structure Sheet where
  path : String
  kind : String                        -- "global" | "local" | "utilities"
  nodes : Array CssNode
  canonical : String := ""
  exports : Array (String × String) := #[]
  packageName : String := ""
  orderKey : Nat × String := (0, "")
  deriving Repr, Inhabited

/-! ## `.lp` TSX Lowering & Source Map Model -/

structure Segment where
  genLine : Nat
  genCol : Nat     -- 0-based
  srcLine : Nat
  srcCol : Nat     -- 0-based
  verbatim : Nat   -- 0 or 1
  deriving Repr, Inhabited, BEq, DecidableEq

namespace Segment

def toJson (s : Segment) : Lean.Json :=
  Lean.Json.arr #[.num s.genLine, .num s.genCol, .num s.srcLine, .num s.srcCol, .num s.verbatim]

end Segment

structure CssBinding where
  name : String
  path : String
  line : Nat
  col : Nat
  sheet : Option Sheet := none
  aliases : Array (String × String) := #[]
  deriving Repr, Inhabited

structure LpResult where
  lean : String
  segments : Array Segment
  diagnostics : Array Diag
  imports : Array (String × Nat × Nat)       -- (moduleName, line, col)
  css : Array CssBinding
  globalClasses : Array (String × Nat × Nat) -- (token, line, col)
  headerLines : Nat
  deriving Repr, Inhabited

/-! ## Wasm32 Persistent-Nat Lowering Model -/

structure NatLitOcc where
  line : Nat
  function : Option String
  lhs : String
  value : Nat
  form : String     -- "u" | "s"
  original : String
  rewritten : String
  deriving Repr, Inhabited, BEq

namespace NatLitOcc

def toJson (o : NatLitOcc) : Lean.Json :=
  Lean.Json.mkObj [
    ("line", .num o.line),
    ("function", match o.function with | some f => .str f | none => .null),
    ("lhs", .str o.lhs),
    ("value", .num o.value),
    ("form", .str o.form),
    ("original", .str o.original),
    ("rewritten", .str o.rewritten)
  ]

end NatLitOcc

structure NatLitAudit where
  remainingInRangeCallsOutsideHelpers : Nat
  helpers : Nat
  onceCallSites : Nat
  inverseTransformReproducesInput : Bool
  deriving Repr, Inhabited, BEq

namespace NatLitAudit

def toJson (a : NatLitAudit) : Lean.Json :=
  Lean.Json.mkObj [
    ("remaining_in_range_calls_outside_helpers", .num a.remainingInRangeCallsOutsideHelpers),
    ("helpers", .num a.helpers),
    ("once_call_sites", .num a.onceCallSites),
    ("inverse_transform_reproduces_input", .bool a.inverseTransformReproducesInput)
  ]

end NatLitAudit

/-! ## Lean 4.35 String & JSON Helpers (avoids `String.Slice` / `Std.TreeMap.Raw` pitfalls) -/

@[inline] def strTrim (s : String) : String :=
  s.trimAscii.toString

@[inline] def strTrimStart (s : String) : String :=
  s.trimAsciiStart.toString

@[inline] def strTrimEnd (s : String) : String :=
  s.trimAsciiEnd.toString

@[inline] def strDrop (s : String) (n : Nat) : String :=
  (s.drop n).toString

@[inline] def strTake (s : String) (n : Nat) : String :=
  (s.take n).toString

def strDropWhile (s : String) (p : Char → Bool) : String :=
  String.ofList (s.toList.dropWhile p)

def strTakeWhile (s : String) (p : Char → Bool) : String :=
  String.ofList (s.toList.takeWhile p)

def strDropRightWhile (s : String) (p : Char → Bool) : String :=
  String.ofList (s.toList.reverse.dropWhile p |>.reverse)

def jsonObjToArray (j : Lean.Json) : Array (String × Lean.Json) :=
  match j with
  | .obj kvs => kvs.foldl (init := #[]) fun acc k v => acc.push (k, v)
  | _ => #[]

end LakeportCli
