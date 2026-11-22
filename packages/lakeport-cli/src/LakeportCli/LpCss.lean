import Lean.Data.Json
import Std.Data.HashMap
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain

namespace LakeportCli.LpCss

/-! ## `.lpcss` v1 Binary Constants (Little-Endian) -/

def magic : UInt32 := 0x5343504C -- "LPCS"
def version : UInt16 := 1
def headerBytes : Nat := 24

def mediaMin : UInt8 := 1
def mediaMax : UInt8 := 2
def mediaDark : UInt8 := 4
def mediaLight : UInt8 := 8
def mediaHover : UInt8 := 16

structure DecodedLpCss where
  version : Nat
  flags : Nat
  rules : Array NativeRule
  keyframes : Array NativeKeyframes
  registrations : Array NativeRegistration := #[]
  fontFaces : Array NativeFontFace := #[]
  counterStyles : Array NativeCounterStyle := #[]
  positionTries : Array NativePositionTry := #[]
  fontFeatureValues : Array NativeFontFeatureValues := #[]
  fontPaletteValues : Array NativeFontPaletteValues := #[]
  viewTransitionRules : Array NativeViewTransitionRule := #[]
  strings : Array String
  deriving Repr, Inhabited, BEq

/-! ## Little-Endian Packing & Unpacking Helpers -/

@[inline] private def pushU8 (ba : ByteArray) (v : UInt8) : ByteArray :=
  ba.push v

@[inline] private def pushU16LE (ba : ByteArray) (v : UInt16) : ByteArray :=
  let n := v.toNat
  let ba := ba.push (UInt8.ofNat (n &&& 0xFF))
  ba.push (UInt8.ofNat ((n >>> 8) &&& 0xFF))

@[inline] private def pushU32LE (ba : ByteArray) (v : UInt32) : ByteArray :=
  let n := v.toNat
  let ba := ba.push (UInt8.ofNat (n &&& 0xFF))
  let ba := ba.push (UInt8.ofNat ((n >>> 8) &&& 0xFF))
  let ba := ba.push (UInt8.ofNat ((n >>> 16) &&& 0xFF))
  ba.push (UInt8.ofNat ((n >>> 24) &&& 0xFF))

@[inline] private def pushF32LE (ba : ByteArray) (v : Float) : ByteArray :=
  pushU32LE ba (Ffi.f32ToBits v)

@[inline] private def readU8 (buf : ByteArray) (off : Nat) : UInt8 :=
  buf.get! off

@[inline] private def readU16LE (buf : ByteArray) (off : Nat) : UInt16 :=
  let b0 := (buf.get! off).toNat
  let b1 := (buf.get! (off + 1)).toNat
  UInt16.ofNat (b0 ||| (b1 <<< 8))

@[inline] private def readU32LE (buf : ByteArray) (off : Nat) : UInt32 :=
  let b0 := (buf.get! off).toNat
  let b1 := (buf.get! (off + 1)).toNat
  let b2 := (buf.get! (off + 2)).toNat
  let b3 := (buf.get! (off + 3)).toNat
  UInt32.ofNat (b0 ||| (b1 <<< 8) ||| (b2 <<< 16) ||| (b3 <<< 24))

@[inline] private def readF32LE (buf : ByteArray) (off : Nat) : Float :=
  Ffi.bitsToF32 (readU32LE buf off)

def mediaFlags (m : MediaCond) : UInt8 :=
  let f0 : UInt8 := if m.min.isSome then mediaMin else 0
  let f1 : UInt8 := if m.max.isSome then f0 ||| mediaMax else f0
  let f2 : UInt8 := if m.dark then f1 ||| mediaDark else f1
  let f3 := if m.light then f2 ||| mediaLight else f2
  if m.hover then f3 ||| mediaHover else f3

/-- Flag64 per-rule table mask; width thresholds remain in the legacy record. -/
def extendedMediaMask (m : MediaCond) : UInt32 :=
  (#[(m.minHeight.isSome,1),(m.maxHeight.isSome,2),(m.portrait,4),(m.landscape,8),
      (m.minAspect.isSome,16),(m.maxAspect.isSome,32),(m.minStrict,64),(m.maxStrict,128),
      (m.minHeightStrict,256),(m.maxHeightStrict,512),(m.minAspectStrict,1024),(m.maxAspectStrict,2048)] : Array (Bool × UInt32)).foldl
    (fun mask pair => if pair.1 then mask ||| pair.2 else mask) 0

private def validateMedia (m : MediaCond) : Except CliError Unit := do
  for value in #[m.min,m.max,m.minHeight,m.maxHeight,m.minAspect,m.maxAspect] do
    if let some number := value then
      if !number.isFinite || !(Ffi.f32Round number).isFinite then throw (.lpcssError "nonfinite media bound")
  if (m.minStrict && m.min.isNone) || (m.maxStrict && m.max.isNone) ||
     (m.minHeightStrict && m.minHeight.isNone) || (m.maxHeightStrict && m.maxHeight.isNone) ||
     (m.minAspectStrict && m.minAspect.isNone) || (m.maxAspectStrict && m.maxAspect.isNone) then
    throw (.lpcssError "strict media bound without presence")
  if m.minAspect.any (· < 0) || m.maxAspect.any (· < 0) then throw (.lpcssError "negative aspect bound")

/-- Header extension flags accepted by the shared native C reader (`lpcss_parse`):
    registrations 1, media requirements 2, extended selectors 4, placeholder 8,
    supports 16, extended predicates 32, extended media 64, ordered registration
    descriptors 128, distinct root/html/body context 256, container queries 512,
    checked and directionality (:checked / :dir()) 1024, extended container
    queries (OR / comma lists / compound NOT / ch+rch) 2048, @font-face table
    (CSS Fonts Level 4 descriptors with u32-length inline values) 4096,
    extended pseudo-elements (::marker, ::selection, ::backdrop, ::first-line,
    ::first-letter, ::file-selector-button, ::view-transition*) 8192, container
    style() queries (opcode 5 inside extended container branches) 16384,
    extensible trailer (`u32 ext_flags` + sections; bit 0 = `@scope` / `:scope`,
    bit 1 = `@starting-style`, bit 2 = container `scroll-state()` opcode 6,
    bit 3 = `@counter-style`, bit 4 = `@position-try`, bit 5 = `@font-feature-values`,
    bit 6 = `@font-palette-values`, bit 7 = `@view-transition` + View Transition selectors) 32768.
    Packagers refuse anything else before bundling. Keep in sync with `lpcss_parse`. -/
def nativeReaderFlags : UInt16 := 0xFFFF
def extFlagScope : UInt32 := 1
def extFlagStartingStyle : UInt32 := 2
def extFlagScrollState : UInt32 := 4
def extFlagCounterStyle : UInt32 := 8
def extFlagPositionTry : UInt32 := 16
def extFlagFontFeatureValues : UInt32 := 32
def extFlagFontPaletteValues : UInt32 := 64
def extFlagViewTransition : UInt32 := 128
def extFlagLang : UInt32 := 256
def extFlagsKnown : UInt32 := 511

/-- Header flag word (as read) is admissible to the shared native reader. -/
def nativeReaderAccepts (flags : Nat) : Bool :=
  flags < 0x10000 && (flags &&& (0xFFFF ^^^ nativeReaderFlags.toNat)) == 0

/-! ## String Table Interner (First-Seen Order, Matching `lpcss.py`) -/

private structure StringInterner where
  index : Std.HashMap String UInt32 := {}
  items : Array String := #[]

private def internStr (st : StringInterner) (s : String) : Except CliError (StringInterner × UInt32) :=
  match st.index[s]? with
  | some idx => .ok (st, idx)
  | none =>
    let b := s.toUTF8
    if b.size > 0xFFFF then
      .error (.lpcssError s!"string too long for u16 length: '{strTake s 40}…'")
    else
      let idx := UInt32.ofNat st.items.size
      .ok ({ index := st.index.insert s idx, items := st.items.push s }, idx)

/-! ## Encoder (`encode`) -/

private partial def encodeSelectorChain (initialSt : StringInterner) (initialBody : ByteArray)
    (chain : Array ChainCompound) (extendedSelectors extendedPredicates : Bool) :
    Except CliError (StringInterner × ByteArray) := do
  let mut st := initialSt
  let mut body := initialBody
  for ci in [0:chain.size] do
    let c := chain[ci]!
    if c.classes.size > 255 || c.attrs.size > 255 || c.tests.size > 255 then
      throw (.lpcssError "compound too large")
    if (ci == 0) != (c.combinator == 0) || c.combinator > 4 then
      throw (.lpcssError s!"bad combinator {c.combinator} at chain[{ci}]")
    if !(c.tag <= 14 || c.tag == 0xFC || c.tag == 0xFD || c.tag == 0xFE || c.tag == 0xFF) then
      throw (.lpcssError s!"bad tag {c.tag}")
    let pe := c.pseudo &&& 0x70
    let validExt := if pe == 0x70 then (c.extPseudo >= 1 && c.extPseudo <= 8) else c.extPseudo == 0
    if !validExt || (ci > 0 && pe != 0) then
      throw (.lpcssError "bad pseudo flags")
    body := pushU8 body c.combinator
    body := pushU8 body c.tag
    body := pushU8 body c.pseudo
    body := pushU8 body (UInt8.ofNat c.classes.size)
    if pe == 0x70 then
      body := pushU8 body c.extPseudo
      if c.extPseudo >= 5 && c.extPseudo <= 8 then
        let vtNameIdx ← match c.vtName with
          | none => pure (0xFFFFFFFF : UInt32)
          | some nm =>
            let (st', idx) ← internStr st nm
            st := st'
            pure idx
        body := pushU32LE body vtNameIdx
        body := pushU8 body (UInt8.ofNat c.vtClasses.size)
        for vtc in c.vtClasses do
          let (st', idx) ← internStr st vtc
          st := st'
          body := pushU32LE body idx
    for cls in c.classes do
      let (st', cid) ← internStr st cls
      st := st'
      body := pushU32LE body cid
    body := pushU8 body (UInt8.ofNat c.attrs.size)
    for a in c.attrs do
      if a.op > 6 then
        throw (.lpcssError s!"bad attr op {a.op}")
      let (st', nid) ← internStr st a.name
      st := st'
      let vid ←
        if a.op > 0 then
          let (st'', v) ← internStr st (a.val.getD "")
          st := st''
          pure v
        else
          pure 0
      body := pushU32LE body nid
      body := pushU8 body a.op
      body := pushU32LE body vid
      if extendedPredicates then
        body := pushU8 body a.flags
        body := pushU8 body a.namespaceId
    if extendedSelectors then
      body := pushU8 body (UInt8.ofNat c.tests.size)
      for t in c.tests do
        if t.kind < 1 || t.kind > 6 || ((t.kind == 3 || t.kind == 6) && (t.a != 0 || t.b != 0)) ||
            t.a < -2147483648 || t.a > 2147483647 || t.b < -2147483648 || t.b > 2147483647 then
          throw (.lpcssError "invalid structural test")
        body := pushU8 body t.kind
        body := pushU8 body (if t.negated then 1 else 0)
        body := pushU32LE body (UInt32.ofNat (t.a % 4294967296).toNat)
        body := pushU32LE body (UInt32.ofNat (t.b % 4294967296).toNat)
    if extendedPredicates then
      body := pushU8 body (UInt8.ofNat c.predicates.size)
      for pred in c.predicates do
        body := pushU8 body pred.kind
        body := pushU8 body (UInt8.ofNat pred.branches.size)
        if pred.kind == 10 || pred.kind == 11 then
          body := pushU8 body (UInt8.ofNat pred.vtTypes.size)
          for vtt in pred.vtTypes do
            let (st', idx) ← internStr st vtt
            st := st'
            body := pushU32LE body idx
        for branch in pred.branches do
          body := pushU8 body branch.leadingCombinator
          body := pushU8 body (UInt8.ofNat branch.chain.size)
          let (nextSt, nextBody) ← encodeSelectorChain st body branch.chain extendedSelectors extendedPredicates
          st := nextSt
          body := nextBody
  return (st, body)

def encode (rules : Array NativeRule) (keyframes : Array NativeKeyframes := #[])
    (registrations : Array NativeRegistration := #[])
    (fontFaces : Array NativeFontFace := #[])
    (counterStyles : Array NativeCounterStyle := #[])
    (positionTries : Array NativePositionTry := #[])
    (fontFeatureValues : Array NativeFontFeatureValues := #[])
    (fontPaletteValues : Array NativeFontPaletteValues := #[])
    (viewTransitionRules : Array NativeViewTransitionRule := #[]) :
    Except CliError ByteArray := do
  let mut st : StringInterner := {}
  let mut body := ByteArray.empty
  let hasSupports := rules.any (fun r => !r.supports.isEmpty)
  for r in rules do
    match NativeSelector.validateChain r.chain with
    | .error why => throw (.lpcssError why)
    | .ok _ => pure ()
    if r.scopes.size > NativeScope.maxDepth then
      throw (.lpcssError "scope nesting exceeds native bound")
    for sc in r.scopes do
      match sc.validate with
      | .error why => throw (.lpcssError why)
      | .ok _ => pure ()
  let scopeChainsAny (r : NativeRule) (pred : Array ChainCompound → Bool) : Bool :=
    r.scopes.any fun sc => sc.rootBranches.any pred || sc.limitBranches.any pred
  let extendedPredicates := rules.any (fun r => (NativeSelector.features r.chain).1 || scopeChainsAny r (fun ch => (NativeSelector.features ch).1))
  let extendedSelectors := rules.any (fun r => (NativeSelector.features r.chain).2.1 || scopeChainsAny r (fun ch => (NativeSelector.features ch).2.1))
  let hasRootIdentities := rules.any (fun r => r.requiresDistinctRootContext || NativeSelector.hasRootIdentity r.chain || scopeChainsAny r NativeSelector.hasRootIdentity)
  let hasPlaceholder := rules.any (fun r => (NativeSelector.features r.chain).2.2)
  let hasCheckedOrDir := rules.any (fun r => NativeSelector.hasCheckedOrDir r.chain || scopeChainsAny r NativeSelector.hasCheckedOrDir)
  let hasExtPseudo := rules.any (fun r => NativeSelector.hasExtPseudo r.chain)
  let hasScope := rules.any (fun r => !r.scopes.isEmpty || NativeSelector.hasScope r.chain || scopeChainsAny r NativeSelector.hasScope)
  let hasViewTransitionSel := rules.any (fun r => NativeSelector.hasViewTransition r.chain || scopeChainsAny r NativeSelector.hasViewTransition)
  let hasLangSel := rules.any (fun r => NativeSelector.hasLang r.chain || scopeChainsAny r NativeSelector.hasLang)
  for r in rules do
    if r.chain.isEmpty || r.chain.size > 255 then
      throw (.lpcssError s!"chain length {r.chain.size}")
    if r.decls.size > 0xFFFF then
      throw (.lpcssError "too many declarations")
    validateMedia r.media
    let mf := mediaFlags r.media
    let mn := r.media.min.getD 0.0
    let mx := r.media.max.getD 0.0
    if !mn.isFinite || !mx.isFinite then
      throw (.lpcssError "NaN media width")
    body := pushU16LE body r.layerOrder
    body := pushU32LE body r.sourceOrder
    body := pushU32LE body r.specificity
    body := pushU8 body mf
    body := pushF32LE body mn
    body := pushF32LE body mx
    body := pushU8 body (UInt8.ofNat r.chain.size)
    let (nextSt, nextBody) ← encodeSelectorChain st body r.chain extendedSelectors extendedPredicates
    st := nextSt
    body := nextBody
    body := pushU16LE body (UInt16.ofNat r.decls.size)
    for d in r.decls do
      if d.prop.isEmpty then
        throw (.lpcssError "empty property name")
      let (st1, pid) ← internStr st d.prop
      let (st2, vid) ← internStr st1 d.value
      st := st2
      body := pushU32LE body pid
      body := pushU32LE body vid
      body := pushU8 body (if d.important then 1 else 0)

  let mut kfBody := ByteArray.empty
  for kf in keyframes do
    if kf.name.isEmpty || kf.stops.isEmpty || kf.stops.size > 0xFFFF then
      throw (.lpcssError s!"bad @keyframes '{kf.name}'")
    let (st', nameId) ← internStr st kf.name
    st := st'
    kfBody := pushU32LE kfBody nameId
    kfBody := pushU16LE kfBody (UInt16.ofNat kf.stops.size)
    let mut prev : Float := -1.0
    for stop in kf.stops do
      let fo := Ffi.f32Round stop.offset
      if fo.isNaN || fo < 0.0 || fo > 1.0 || fo < prev then
        throw (.lpcssError s!"bad keyframe stop offset {stop.offset} in {kf.name}")
      prev := fo
      if stop.decls.size > 0xFFFF then
        throw (.lpcssError "too many keyframe declarations")
      kfBody := pushF32LE kfBody fo
      kfBody := pushU16LE kfBody (UInt16.ofNat stop.decls.size)
      for d in stop.decls do
        if d.prop.isEmpty then
          throw (.lpcssError "empty property name")
        let (st1, pid) ← internStr st d.prop
        let (st2, vid) ← internStr st1 d.value
        st := st2
        kfBody := pushU32LE kfBody pid
        kfBody := pushU32LE kfBody vid
        kfBody := pushU8 kfBody (if d.important then 1 else 0)

  let mut registrationBody := ByteArray.empty
  for r in registrations do
    if !r.name.startsWith "--" || r.name.length <= 2 || r.syntax.isEmpty then
      throw (.lpcssError "invalid property registration")
    let (st1, ni) ← internStr st r.name
    let (st2, si) ← internStr st1 r.syntax
    st := st2
    let vi ← match r.initialValue with
      | none => pure (0xFFFFFFFF : UInt32)
      | some v =>
        let (st3, idx) ← internStr st v
        st := st3
        pure idx
    registrationBody := pushU32LE registrationBody ni
    registrationBody := pushU32LE registrationBody si
    registrationBody := pushU8 registrationBody (if r.inherits then 1 else 0)
    registrationBody := pushU32LE registrationBody vi

  let hasMediaRequirements := rules.any (·.media.requirements != 0)
  let mut mediaBody := ByteArray.empty
  if hasMediaRequirements then
    for r in rules do
      if (r.media.requirements &&& ~~~MediaRequirements.known) != 0 then
        throw (.lpcssError "unknown media requirement bits")
      mediaBody := pushU32LE mediaBody r.media.requirements

  let mut supportsBody := ByteArray.empty
  if hasSupports then
    for r in rules do
      match NativeSupportsOp.validate r.supports with
      | .error why => throw (.lpcssError why)
      | .ok _ => pure ()
      supportsBody := pushU16LE supportsBody (UInt16.ofNat r.supports.size)
      for op in r.supports do
        match op with
        | .declaration property value =>
          let (st1, pi) ← internStr st property
          let (st2, vi) ← internStr st1 value
          st := st2
          supportsBody := pushU8 supportsBody 1
          supportsBody := pushU32LE supportsBody pi
          supportsBody := pushU32LE supportsBody vi
        | .negate => supportsBody := pushU8 supportsBody 2
        | .conjunction => supportsBody := pushU8 supportsBody 3
        | .disjunction => supportsBody := pushU8 supportsBody 4
        | .opaque raw | .generalEnclosed raw =>
          let (st1, ri) ← internStr st raw
          st := st1
          let opcode : UInt8 := match op with | .opaque _ => 5 | _ => 6
          supportsBody := pushU8 supportsBody opcode
          supportsBody := pushU32LE supportsBody ri

  let hasExtendedMedia := rules.any (fun rule => extendedMediaMask rule.media != 0)
  let mut extendedMediaBody := ByteArray.empty
  if hasExtendedMedia then
    for rule in rules do
      extendedMediaBody := pushU32LE extendedMediaBody (extendedMediaMask rule.media)
      for value in #[rule.media.minHeight,rule.media.maxHeight,rule.media.minAspect,rule.media.maxAspect] do
        extendedMediaBody := pushF32LE extendedMediaBody (value.getD 0)

  let hasRegistrationDescriptors := registrations.any (fun r => r.requiresDescriptorAdmission || r.descriptors.isSome)
  let mut descriptorBody := ByteArray.empty
  if hasRegistrationDescriptors then
    for registration in registrations do
      match registration.descriptors with
      | none => descriptorBody := pushU16LE descriptorBody 0xFFFF
      | some descriptors =>
        if descriptors.size >= 0xFFFF then throw (.lpcssError "too many registration descriptors")
        descriptorBody := pushU16LE descriptorBody (UInt16.ofNat descriptors.size)
        for descriptor in descriptors do
          if descriptor.prop.isEmpty then throw (.lpcssError "empty registration descriptor name")
          let (st1, pi) ← internStr st descriptor.prop
          let (st2, vi) ← internStr st1 descriptor.value
          st := st2
          descriptorBody := pushU32LE descriptorBody pi
          descriptorBody := pushU32LE descriptorBody vi
          descriptorBody := pushU8 descriptorBody (if descriptor.important then 1 else 0)

  let hasContainers := rules.any (fun r => !r.containers.isEmpty)
  let hasExtContainers := rules.any (fun r => !r.extContainers.isEmpty)
  let hasStyleContainers := rules.any (fun r => r.extContainers.any ContainerQueryGroup.hasStyleQueries)
  let hasScrollStateContainers := rules.any (fun r => r.extContainers.any ContainerQueryGroup.hasScrollStateQueries)
  for rule in rules do
    if rule.containers.size + rule.extContainers.size > ContainerQuery.maxQueries then
      throw (.lpcssError "container query nesting exceeds native bound")
  let mut containerBody := ByteArray.empty
  if hasContainers then
    for rule in rules do
      containerBody := pushU8 containerBody (UInt8.ofNat rule.containers.size)
      for q in rule.containers do
        match q.validate with
        | .error why => throw (.lpcssError why)
        | .ok _ => pure ()
        let ni ← match q.name with
          | none => pure (0xFFFFFFFF : UInt32)
          | some n =>
            let (st1, idx) ← internStr st n
            st := st1
            pure idx
        containerBody := pushU32LE containerBody ni
        containerBody := pushU8 containerBody (UInt8.ofNat q.atoms.size)
        for a in q.atoms do
          if !(Ffi.f32Round a.value).isFinite then throw (.lpcssError "nonfinite container bound")
          containerBody := pushU8 containerBody a.axis
          containerBody := pushU8 containerBody a.op
          containerBody := pushU8 containerBody a.unit
          containerBody := pushF32LE containerBody a.value

  let mut extContainerBody := ByteArray.empty
  if hasExtContainers then
    for rule in rules do
      extContainerBody := pushU8 extContainerBody (UInt8.ofNat rule.extContainers.size)
      for g in rule.extContainers do
        match g.validate with
        | .error why => throw (.lpcssError why)
        | .ok _ => pure ()
        extContainerBody := pushU8 extContainerBody (UInt8.ofNat g.branches.size)
        for b in g.branches do
          let ni ← match b.name with
            | none => pure (0xFFFFFFFF : UInt32)
            | some n =>
              let (st1, idx) ← internStr st n
              st := st1
              pure idx
          extContainerBody := pushU32LE extContainerBody ni
          extContainerBody := pushU8 extContainerBody (UInt8.ofNat b.ops.size)
          for op in b.ops do
            match op with
            | .atom a =>
              if !(Ffi.f32Round a.value).isFinite then throw (.lpcssError "nonfinite container bound")
              extContainerBody := pushU8 extContainerBody 1
              extContainerBody := pushU8 extContainerBody a.axis
              extContainerBody := pushU8 extContainerBody a.op
              extContainerBody := pushU8 extContainerBody a.unit
              extContainerBody := pushF32LE extContainerBody a.value
            | .negate => extContainerBody := pushU8 extContainerBody 2
            | .conjunction => extContainerBody := pushU8 extContainerBody 3
            | .disjunction => extContainerBody := pushU8 extContainerBody 4
            | .styleAtom prop valOpt =>
              let (st1, pi) ← internStr st prop
              st := st1
              let vi ← match valOpt with
                | none => pure (0xFFFFFFFF : UInt32)
                | some v =>
                  let (st2, idx) ← internStr st v
                  st := st2
                  pure idx
              extContainerBody := pushU8 extContainerBody 5
              extContainerBody := pushU32LE extContainerBody pi
              extContainerBody := pushU32LE extContainerBody vi
            | .scrollStateAtom feat val =>
              extContainerBody := pushU8 extContainerBody 6
              extContainerBody := pushU8 extContainerBody feat
              extContainerBody := pushU8 extContainerBody val

  let hasFontFaces := !fontFaces.isEmpty
  let mut fontFaceBody := ByteArray.empty
  if hasFontFaces then
    fontFaceBody := pushU32LE fontFaceBody (UInt32.ofNat fontFaces.size)
    for ff in fontFaces do
      validateMedia ff.media
      if (ff.media.requirements &&& ~~~MediaRequirements.known) != 0 then
        throw (.lpcssError "unknown media requirement bits in @font-face")
      match NativeSupportsOp.validate ff.supports with
      | .error why => throw (.lpcssError why)
      | .ok _ => pure ()
      if ff.descriptors.size > 0xFFFF then
        throw (.lpcssError "too many @font-face descriptors")
      fontFaceBody := pushU8 fontFaceBody (mediaFlags ff.media)
      fontFaceBody := pushF32LE fontFaceBody (ff.media.min.getD 0.0)
      fontFaceBody := pushF32LE fontFaceBody (ff.media.max.getD 0.0)
      fontFaceBody := pushU32LE fontFaceBody ff.media.requirements
      fontFaceBody := pushU32LE fontFaceBody (extendedMediaMask ff.media)
      for value in #[ff.media.minHeight, ff.media.maxHeight, ff.media.minAspect, ff.media.maxAspect] do
        fontFaceBody := pushF32LE fontFaceBody (value.getD 0.0)
      fontFaceBody := pushU16LE fontFaceBody (UInt16.ofNat ff.supports.size)
      for op in ff.supports do
        match op with
        | .declaration property value =>
          let (st1, pi) ← internStr st property
          let (st2, vi) ← internStr st1 value
          st := st2
          fontFaceBody := pushU8 fontFaceBody 1
          fontFaceBody := pushU32LE fontFaceBody pi
          fontFaceBody := pushU32LE fontFaceBody vi
        | .negate => fontFaceBody := pushU8 fontFaceBody 2
        | .conjunction => fontFaceBody := pushU8 fontFaceBody 3
        | .disjunction => fontFaceBody := pushU8 fontFaceBody 4
        | .opaque raw | .generalEnclosed raw =>
          let (st1, ri) ← internStr st raw
          st := st1
          let opcode : UInt8 := match op with | .opaque _ => 5 | _ => 6
          fontFaceBody := pushU8 fontFaceBody opcode
          fontFaceBody := pushU32LE fontFaceBody ri
      fontFaceBody := pushU16LE fontFaceBody (UInt16.ofNat ff.descriptors.size)
      for d in ff.descriptors do
        if d.prop.isEmpty then
          throw (.lpcssError "empty @font-face descriptor name")
        let pb := d.prop.toUTF8
        let vb := d.value.toUTF8
        if pb.size > 0xFFFF || vb.size > 32 * 1024 * 1024 then
          throw (.lpcssError "@font-face descriptor exceeds size limit")
        if pb.data.any (· == 0) || vb.data.any (· == 0) then
          throw (.lpcssError "NUL byte in @font-face descriptor")
        fontFaceBody := pushU16LE fontFaceBody (UInt16.ofNat pb.size)
        fontFaceBody := fontFaceBody ++ pb
        fontFaceBody := pushU32LE fontFaceBody (UInt32.ofNat vb.size)
        fontFaceBody := fontFaceBody ++ vb

  let hasStartingStyle := rules.any (fun r => r.isStartingStyle)
  let hasCounterStyles := !counterStyles.isEmpty
  let hasPositionTries := !positionTries.isEmpty
  let hasFontFeatureValues := !fontFeatureValues.isEmpty
  let hasFontPaletteValues := !fontPaletteValues.isEmpty
  let hasViewTransition := !viewTransitionRules.isEmpty || hasViewTransitionSel
  let extFlags : UInt32 :=
    (if hasScope then extFlagScope else 0) |||
    (if hasStartingStyle then extFlagStartingStyle else 0) |||
    (if hasScrollStateContainers then extFlagScrollState else 0) |||
    (if hasCounterStyles then extFlagCounterStyle else 0) |||
    (if hasPositionTries then extFlagPositionTry else 0) |||
    (if hasFontFeatureValues then extFlagFontFeatureValues else 0) |||
    (if hasFontPaletteValues then extFlagFontPaletteValues else 0) |||
    (if hasViewTransition then extFlagViewTransition else 0) |||
    (if hasLangSel then extFlagLang else 0)
  let mut extTrailerBody := ByteArray.empty
  if extFlags != 0 then
    extTrailerBody := pushU32LE extTrailerBody extFlags
    if (extFlags &&& extFlagScope) != 0 then
      let mut scopePool : Array NativeScope := #[]
      let mut ruleScopeIdxs : Array (Array UInt32) := Array.mkEmpty rules.size
      for r in rules do
        let mut idxs : Array UInt32 := Array.mkEmpty r.scopes.size
        for sc in r.scopes do
          let idx ← match scopePool.findIdx? (· == sc) with
            | some existing => pure (UInt32.ofNat existing)
            | none =>
              let nextIdx := UInt32.ofNat scopePool.size
              scopePool := scopePool.push sc
              pure nextIdx
          idxs := idxs.push idx
        ruleScopeIdxs := ruleScopeIdxs.push idxs
      extTrailerBody := pushU32LE extTrailerBody (UInt32.ofNat scopePool.size)
      for sc in scopePool do
        extTrailerBody := pushU8 extTrailerBody (UInt8.ofNat sc.rootBranches.size)
        for ch in sc.rootBranches do
          extTrailerBody := pushU8 extTrailerBody (UInt8.ofNat ch.size)
          let (nextSt, nextBody) ← encodeSelectorChain st extTrailerBody ch extendedSelectors extendedPredicates
          st := nextSt
          extTrailerBody := nextBody
        extTrailerBody := pushU8 extTrailerBody (UInt8.ofNat sc.limitBranches.size)
        for ch in sc.limitBranches do
          extTrailerBody := pushU8 extTrailerBody (UInt8.ofNat ch.size)
          let (nextSt, nextBody) ← encodeSelectorChain st extTrailerBody ch extendedSelectors extendedPredicates
          st := nextSt
          extTrailerBody := nextBody
      if !scopePool.isEmpty then
        for idxs in ruleScopeIdxs do
          extTrailerBody := pushU8 extTrailerBody (UInt8.ofNat idxs.size)
          for idx in idxs do
            extTrailerBody := pushU32LE extTrailerBody idx
    if (extFlags &&& extFlagStartingStyle) != 0 then
      let mut ssIdxs : Array UInt32 := #[]
      for ri in [:rules.size] do
        if rules[ri]!.isStartingStyle then
          ssIdxs := ssIdxs.push (UInt32.ofNat ri)
      extTrailerBody := pushU32LE extTrailerBody (UInt32.ofNat ssIdxs.size)
      for idx in ssIdxs do
        extTrailerBody := pushU32LE extTrailerBody idx
    if (extFlags &&& extFlagCounterStyle) != 0 then
      extTrailerBody := pushU32LE extTrailerBody (UInt32.ofNat counterStyles.size)
      for cs in counterStyles do
        if cs.name.isEmpty then
          throw (.lpcssError "empty @counter-style name")
        validateMedia cs.media
        if (cs.media.requirements &&& ~~~MediaRequirements.known) != 0 then
          throw (.lpcssError "unknown media requirement bits in @counter-style")
        match NativeSupportsOp.validate cs.supports with
        | .error why => throw (.lpcssError why)
        | .ok _ => pure ()
        if cs.descriptors.size > 0xFFFF then
          throw (.lpcssError "too many @counter-style descriptors")
        let (st0, ni) ← internStr st cs.name
        st := st0
        extTrailerBody := pushU32LE extTrailerBody ni
        extTrailerBody := pushU8 extTrailerBody (mediaFlags cs.media)
        extTrailerBody := pushF32LE extTrailerBody (cs.media.min.getD 0.0)
        extTrailerBody := pushF32LE extTrailerBody (cs.media.max.getD 0.0)
        extTrailerBody := pushU32LE extTrailerBody cs.media.requirements
        extTrailerBody := pushU32LE extTrailerBody (extendedMediaMask cs.media)
        for value in #[cs.media.minHeight, cs.media.maxHeight, cs.media.minAspect, cs.media.maxAspect] do
          extTrailerBody := pushF32LE extTrailerBody (value.getD 0.0)
        extTrailerBody := pushU16LE extTrailerBody (UInt16.ofNat cs.supports.size)
        for op in cs.supports do
          match op with
          | .declaration property value =>
            let (st1, pi) ← internStr st property
            let (st2, vi) ← internStr st1 value
            st := st2
            extTrailerBody := pushU8 extTrailerBody 1
            extTrailerBody := pushU32LE extTrailerBody pi
            extTrailerBody := pushU32LE extTrailerBody vi
          | .negate => extTrailerBody := pushU8 extTrailerBody 2
          | .conjunction => extTrailerBody := pushU8 extTrailerBody 3
          | .disjunction => extTrailerBody := pushU8 extTrailerBody 4
          | .opaque raw | .generalEnclosed raw =>
            let (st1, ri) ← internStr st raw
            st := st1
            let opcode : UInt8 := match op with | .opaque _ => 5 | _ => 6
            extTrailerBody := pushU8 extTrailerBody opcode
            extTrailerBody := pushU32LE extTrailerBody ri
        extTrailerBody := pushU16LE extTrailerBody (UInt16.ofNat cs.descriptors.size)
        for d in cs.descriptors do
          if d.prop.isEmpty then
            throw (.lpcssError "empty @counter-style descriptor name")
          let (st1, pi) ← internStr st d.prop
          let (st2, vi) ← internStr st1 d.value
          st := st2
          extTrailerBody := pushU32LE extTrailerBody pi
          extTrailerBody := pushU32LE extTrailerBody vi
    if (extFlags &&& extFlagPositionTry) != 0 then
      extTrailerBody := pushU32LE extTrailerBody (UInt32.ofNat positionTries.size)
      for pt in positionTries do
        if !pt.name.startsWith "--" || pt.name.length < 3 then
          throw (.lpcssError s!"invalid @position-try dashed-ident name: '{pt.name}'")
        validateMedia pt.media
        if (pt.media.requirements &&& ~~~MediaRequirements.known) != 0 then
          throw (.lpcssError "unknown media requirement bits in @position-try")
        match NativeSupportsOp.validate pt.supports with
        | .error why => throw (.lpcssError why)
        | .ok _ => pure ()
        if pt.descriptors.size > 0xFFFF then
          throw (.lpcssError "too many @position-try descriptors")
        let (st0, ni) ← internStr st pt.name
        st := st0
        extTrailerBody := pushU32LE extTrailerBody ni
        extTrailerBody := pushU8 extTrailerBody (mediaFlags pt.media)
        extTrailerBody := pushF32LE extTrailerBody (pt.media.min.getD 0.0)
        extTrailerBody := pushF32LE extTrailerBody (pt.media.max.getD 0.0)
        extTrailerBody := pushU32LE extTrailerBody pt.media.requirements
        extTrailerBody := pushU32LE extTrailerBody (extendedMediaMask pt.media)
        for value in #[pt.media.minHeight, pt.media.maxHeight, pt.media.minAspect, pt.media.maxAspect] do
          extTrailerBody := pushF32LE extTrailerBody (value.getD 0.0)
        extTrailerBody := pushU16LE extTrailerBody (UInt16.ofNat pt.supports.size)
        for op in pt.supports do
          match op with
          | .declaration property value =>
            let (st1, pi) ← internStr st property
            let (st2, vi) ← internStr st1 value
            st := st2
            extTrailerBody := pushU8 extTrailerBody 1
            extTrailerBody := pushU32LE extTrailerBody pi
            extTrailerBody := pushU32LE extTrailerBody vi
          | .negate => extTrailerBody := pushU8 extTrailerBody 2
          | .conjunction => extTrailerBody := pushU8 extTrailerBody 3
          | .disjunction => extTrailerBody := pushU8 extTrailerBody 4
          | .opaque raw | .generalEnclosed raw =>
            let (st1, ri) ← internStr st raw
            st := st1
            let opcode : UInt8 := match op with | .opaque _ => 5 | _ => 6
            extTrailerBody := pushU8 extTrailerBody opcode
            extTrailerBody := pushU32LE extTrailerBody ri
        extTrailerBody := pushU16LE extTrailerBody (UInt16.ofNat pt.descriptors.size)
        for d in pt.descriptors do
          if d.prop.isEmpty then
            throw (.lpcssError "empty @position-try descriptor name")
          let (st1, pi) ← internStr st d.prop
          let (st2, vi) ← internStr st1 d.value
          st := st2
          extTrailerBody := pushU32LE extTrailerBody pi
          extTrailerBody := pushU32LE extTrailerBody vi
    if (extFlags &&& extFlagFontFeatureValues) != 0 then
      extTrailerBody := pushU32LE extTrailerBody (UInt32.ofNat fontFeatureValues.size)
      for ffv in fontFeatureValues do
        if ffv.families.isEmpty then
          throw (.lpcssError "empty @font-feature-values font-family list")
        validateMedia ffv.media
        if (ffv.media.requirements &&& ~~~MediaRequirements.known) != 0 then
          throw (.lpcssError "unknown media requirement bits in @font-feature-values")
        match NativeSupportsOp.validate ffv.supports with
        | .error why => throw (.lpcssError why)
        | .ok _ => pure ()
        if ffv.entries.size > 0xFFFF then
          throw (.lpcssError "too many @font-feature-values entries")
        let (st0, fi) ← internStr st ffv.families
        st := st0
        extTrailerBody := pushU32LE extTrailerBody fi
        extTrailerBody := pushU8 extTrailerBody (mediaFlags ffv.media)
        extTrailerBody := pushF32LE extTrailerBody (ffv.media.min.getD 0.0)
        extTrailerBody := pushF32LE extTrailerBody (ffv.media.max.getD 0.0)
        extTrailerBody := pushU32LE extTrailerBody ffv.media.requirements
        extTrailerBody := pushU32LE extTrailerBody (extendedMediaMask ffv.media)
        for value in #[ffv.media.minHeight, ffv.media.maxHeight, ffv.media.minAspect, ffv.media.maxAspect] do
          extTrailerBody := pushF32LE extTrailerBody (value.getD 0.0)
        extTrailerBody := pushU16LE extTrailerBody (UInt16.ofNat ffv.supports.size)
        for op in ffv.supports do
          match op with
          | .declaration property value =>
            let (st1, pi) ← internStr st property
            let (st2, vi) ← internStr st1 value
            st := st2
            extTrailerBody := pushU8 extTrailerBody 1
            extTrailerBody := pushU32LE extTrailerBody pi
            extTrailerBody := pushU32LE extTrailerBody vi
          | .negate => extTrailerBody := pushU8 extTrailerBody 2
          | .conjunction => extTrailerBody := pushU8 extTrailerBody 3
          | .disjunction => extTrailerBody := pushU8 extTrailerBody 4
          | .opaque raw | .generalEnclosed raw =>
            let (st1, ri) ← internStr st raw
            st := st1
            let opcode : UInt8 := match op with | .opaque _ => 5 | _ => 6
            extTrailerBody := pushU8 extTrailerBody opcode
            extTrailerBody := pushU32LE extTrailerBody ri
        extTrailerBody := pushU16LE extTrailerBody (UInt16.ofNat ffv.entries.size)
        for ent in ffv.entries do
          if ent.kind < 1 || ent.kind > 6 || ent.name.isEmpty || ent.value.isEmpty then
            throw (.lpcssError "invalid @font-feature-values entry")
          let (st1, ni) ← internStr st ent.name
          let (st2, vi) ← internStr st1 ent.value
          st := st2
          extTrailerBody := pushU8 extTrailerBody ent.kind
          extTrailerBody := pushU32LE extTrailerBody ni
          extTrailerBody := pushU32LE extTrailerBody vi
    if (extFlags &&& extFlagFontPaletteValues) != 0 then
      extTrailerBody := pushU32LE extTrailerBody (UInt32.ofNat fontPaletteValues.size)
      for fpv in fontPaletteValues do
        if !fpv.name.startsWith "--" || fpv.name.length < 3 then
          throw (.lpcssError s!"invalid @font-palette-values dashed-ident name: '{fpv.name}'")
        validateMedia fpv.media
        if (fpv.media.requirements &&& ~~~MediaRequirements.known) != 0 then
          throw (.lpcssError "unknown media requirement bits in @font-palette-values")
        match NativeSupportsOp.validate fpv.supports with
        | .error why => throw (.lpcssError why)
        | .ok _ => pure ()
        if fpv.descriptors.size > 0xFFFF then
          throw (.lpcssError "too many @font-palette-values descriptors")
        let (st0, ni) ← internStr st fpv.name
        st := st0
        extTrailerBody := pushU32LE extTrailerBody ni
        extTrailerBody := pushU8 extTrailerBody (mediaFlags fpv.media)
        extTrailerBody := pushF32LE extTrailerBody (fpv.media.min.getD 0.0)
        extTrailerBody := pushF32LE extTrailerBody (fpv.media.max.getD 0.0)
        extTrailerBody := pushU32LE extTrailerBody fpv.media.requirements
        extTrailerBody := pushU32LE extTrailerBody (extendedMediaMask fpv.media)
        for value in #[fpv.media.minHeight, fpv.media.maxHeight, fpv.media.minAspect, fpv.media.maxAspect] do
          extTrailerBody := pushF32LE extTrailerBody (value.getD 0.0)
        extTrailerBody := pushU16LE extTrailerBody (UInt16.ofNat fpv.supports.size)
        for op in fpv.supports do
          match op with
          | .declaration property value =>
            let (st1, pi) ← internStr st property
            let (st2, vi) ← internStr st1 value
            st := st2
            extTrailerBody := pushU8 extTrailerBody 1
            extTrailerBody := pushU32LE extTrailerBody pi
            extTrailerBody := pushU32LE extTrailerBody vi
          | .negate => extTrailerBody := pushU8 extTrailerBody 2
          | .conjunction => extTrailerBody := pushU8 extTrailerBody 3
          | .disjunction => extTrailerBody := pushU8 extTrailerBody 4
          | .opaque raw | .generalEnclosed raw =>
            let (st1, ri) ← internStr st raw
            st := st1
            let opcode : UInt8 := match op with | .opaque _ => 5 | _ => 6
            extTrailerBody := pushU8 extTrailerBody opcode
            extTrailerBody := pushU32LE extTrailerBody ri
        extTrailerBody := pushU16LE extTrailerBody (UInt16.ofNat fpv.descriptors.size)
        for d in fpv.descriptors do
          if d.prop.isEmpty then
            throw (.lpcssError "empty @font-palette-values descriptor name")
          let (st1, pi) ← internStr st d.prop
          let (st2, vi) ← internStr st1 d.value
          st := st2
          extTrailerBody := pushU32LE extTrailerBody pi
          extTrailerBody := pushU32LE extTrailerBody vi
    if (extFlags &&& extFlagViewTransition) != 0 then
      extTrailerBody := pushU32LE extTrailerBody (UInt32.ofNat viewTransitionRules.size)
      for vt in viewTransitionRules do
        validateMedia vt.media
        if (vt.media.requirements &&& ~~~MediaRequirements.known) != 0 then
          throw (.lpcssError "unknown media requirement bits in @view-transition")
        match NativeSupportsOp.validate vt.supports with
        | .error why => throw (.lpcssError why)
        | .ok _ => pure ()
        if vt.descriptors.size > 0xFFFF then
          throw (.lpcssError "too many @view-transition descriptors")
        extTrailerBody := pushU8 extTrailerBody (mediaFlags vt.media)
        extTrailerBody := pushF32LE extTrailerBody (vt.media.min.getD 0.0)
        extTrailerBody := pushF32LE extTrailerBody (vt.media.max.getD 0.0)
        extTrailerBody := pushU32LE extTrailerBody vt.media.requirements
        extTrailerBody := pushU32LE extTrailerBody (extendedMediaMask vt.media)
        for value in #[vt.media.minHeight, vt.media.maxHeight, vt.media.minAspect, vt.media.maxAspect] do
          extTrailerBody := pushF32LE extTrailerBody (value.getD 0.0)
        extTrailerBody := pushU16LE extTrailerBody (UInt16.ofNat vt.supports.size)
        for op in vt.supports do
          match op with
          | .declaration property value =>
            let (st1, pi) ← internStr st property
            let (st2, vi) ← internStr st1 value
            st := st2
            extTrailerBody := pushU8 extTrailerBody 1
            extTrailerBody := pushU32LE extTrailerBody pi
            extTrailerBody := pushU32LE extTrailerBody vi
          | .negate => extTrailerBody := pushU8 extTrailerBody 2
          | .conjunction => extTrailerBody := pushU8 extTrailerBody 3
          | .disjunction => extTrailerBody := pushU8 extTrailerBody 4
          | .opaque raw | .generalEnclosed raw =>
            let (st1, ri) ← internStr st raw
            st := st1
            let opcode : UInt8 := match op with | .opaque _ => 5 | _ => 6
            extTrailerBody := pushU8 extTrailerBody opcode
            extTrailerBody := pushU32LE extTrailerBody ri
        extTrailerBody := pushU16LE extTrailerBody (UInt16.ofNat vt.descriptors.size)
        for d in vt.descriptors do
          if d.prop.isEmpty then
            throw (.lpcssError "empty @view-transition descriptor name")
          let (st1, pi) ← internStr st d.prop
          let (st2, vi) ← internStr st1 d.value
          st := st2
          extTrailerBody := pushU32LE extTrailerBody pi
          extTrailerBody := pushU32LE extTrailerBody vi

  let mut table := ByteArray.empty
  for s in st.items do
    let b := s.toUTF8
    table := pushU16LE table (UInt16.ofNat b.size)
    table := table ++ b

  let mut header := ByteArray.emptyWithCapacity headerBytes
  header := pushU32LE header magic
  header := pushU16LE header version
  header := pushU16LE header ((if registrations.isEmpty then 0 else 1) ||| (if hasMediaRequirements then 2 else 0) ||| (if extendedSelectors then 4 else 0) ||| (if hasPlaceholder then 8 else 0) ||| (if hasSupports then 16 else 0) ||| (if extendedPredicates then 32 else 0) ||| (if hasExtendedMedia then 64 else 0) ||| (if hasRegistrationDescriptors then 128 else 0) ||| (if hasRootIdentities then 256 else 0) ||| (if hasContainers then 512 else 0) ||| (if hasCheckedOrDir then 1024 else 0) ||| (if hasExtContainers then 2048 else 0) ||| (if hasFontFaces then 4096 else 0) ||| (if hasExtPseudo then 8192 else 0) ||| (if hasStyleContainers then 16384 else 0) ||| (if extFlags != 0 then 32768 else 0))
  header := pushU32LE header (UInt32.ofNat st.items.size)
  header := pushU32LE header (UInt32.ofNat rules.size)
  header := pushU32LE header (UInt32.ofNat keyframes.size)
  header := pushU32LE header (UInt32.ofNat registrations.size)

  return header ++ table ++ body ++ kfBody ++ registrationBody ++ mediaBody ++ supportsBody ++ extendedMediaBody ++ descriptorBody ++ containerBody ++ extContainerBody ++ fontFaceBody ++ extTrailerBody

/-! ## Independent Fail-Closed Decoder (`decode`) -/

private def lookupStr (strings : Array String) (idx : UInt32) : Except CliError String :=
  let i := idx.toNat
  if i >= strings.size then
    .error (.lpcssError s!"string index {i} out of range")
  else
    .ok strings[i]!

private partial def decodeSelectorChain (buf : ByteArray) (strings : Array String)
    (flg : UInt16) (k cl initialOff depth : Nat) (insideHas : Bool) (initialNodes : Nat) :
    Except CliError (Array ChainCompound × Nat × Nat) := do
  if cl < 1 || cl > 255 || depth > 16 then throw (.lpcssError "selector chain length/depth limit")
  let mut off := initialOff
  let mut nodes := initialNodes
  let mut chain : Array ChainCompound := Array.mkEmpty cl
  for ci in [0:cl] do
    nodes := nodes + 1
    if nodes > 4096 then throw (.lpcssError "selector compound budget exceeds 4096")
    if off + 4 > buf.size then
      throw (.lpcssError s!"rule {k}: truncated compound")
    let comb := readU8 buf off
    let tag := readU8 buf (off + 1)
    let pseudo := readU8 buf (off + 2)
    let ncls := (readU8 buf (off + 3)).toNat
    off := off + 4
    if (ci == 0) != (comb == 0) || comb > (if (flg &&& 4) != 0 then 4 else 2) then
      throw (.lpcssError s!"rule {k}: bad combinator {comb} at {ci}")
    if !(tag <= 14 || tag == 0xFE || tag == 0xFF || ((flg &&& 256) != 0 && (tag == 0xFC || tag == 0xFD))) then
      throw (.lpcssError s!"rule {k}: bad tag {tag}")
    let pe := pseudo &&& 0x70
    let isExtPe := pe == 0x30 || pe == 0x50 || pe == 0x60 || pe == 0x70
    if ((pseudo &&& 0x80) != 0 && (flg &&& 1024) == 0) ||
        (isExtPe && (flg &&& 8192) == 0) ||
        (ci > 0 && pe != 0) || (depth > 0 && pe != 0) || (pe == 0x40 && (flg &&& 8) == 0) then
      throw (.lpcssError s!"rule {k}: bad pseudo flags")
    let mut extPseudo : UInt8 := 0
    let mut vtName : Option String := none
    let mut vtClasses : Array String := #[]
    if pe == 0x70 then
      if off >= buf.size then
        throw (.lpcssError s!"rule {k}: truncated ext pseudo")
      extPseudo := readU8 buf off
      off := off + 1
      if extPseudo < 1 || extPseudo > 8 then
        throw (.lpcssError s!"rule {k}: bad ext pseudo {extPseudo}")
      if extPseudo >= 4 && (flg &&& 0x8000) == 0 then
        throw (.lpcssError s!"rule {k}: view-transition pseudo requires flag 32768")
      if extPseudo >= 5 && extPseudo <= 8 then
        if off + 5 > buf.size then
          throw (.lpcssError s!"rule {k}: truncated view-transition selector arg")
        let vtNameIdx := readU32LE buf off
        let vtClassCount := (readU8 buf (off + 4)).toNat
        off := off + 5
        if vtClassCount > 32 || off + vtClassCount * 4 > buf.size then
          throw (.lpcssError s!"rule {k}: invalid view-transition selector classes")
        if vtNameIdx != 0xFFFFFFFF then
          let nm ← lookupStr strings vtNameIdx
          if nm.isEmpty then throw (.lpcssError s!"rule {k}: empty view-transition name")
          vtName := some nm
        for _ in [0:vtClassCount] do
          let ciIdx := readU32LE buf off
          off := off + 4
          let vtc ← lookupStr strings ciIdx
          if vtc.isEmpty then throw (.lpcssError s!"rule {k}: empty view-transition class")
          vtClasses := vtClasses.push vtc
    if off + ncls * 4 + 1 > buf.size then
      throw (.lpcssError s!"rule {k}: truncated classes")
    let mut classes : Array String := Array.mkEmpty ncls
    for _ in [0:ncls] do
      let cidx := readU32LE buf off
      off := off + 4
      classes := classes.push (← lookupStr strings cidx)
    let na := (readU8 buf off).toNat
    off := off + 1
    if off + na * (if (flg &&& 32) != 0 then 11 else 9) > buf.size then
      throw (.lpcssError s!"rule {k}: truncated attrs")
    let mut attrs : Array AttrMatcher := Array.mkEmpty na
    for _ in [0:na] do
      let ni := readU32LE buf off
      let op := readU8 buf (off + 4)
      let vi := readU32LE buf (off + 5)
      off := off + 9
      let attrFlags := if (flg &&& 32) != 0 then readU8 buf off else 0
      let namespaceId := if (flg &&& 32) != 0 then readU8 buf (off + 1) else 0
      if (flg &&& 32) != 0 then off := off + 2
      if op > (if (flg &&& 32) != 0 then 6 else 1) || attrFlags > 2 || namespaceId > 1 ||
          (op == 0 && (vi != 0 || attrFlags != 0)) then
        throw (.lpcssError s!"rule {k}: bad attr op")
      let aname ← lookupStr strings ni
      if aname.isEmpty then throw (.lpcssError "empty selector attribute name")
      let aval ← if op > 0 then some <$> lookupStr strings vi else pure none
      attrs := attrs.push { name := aname, op, val := aval, flags := attrFlags, namespaceId }
    let mut tests : Array StructuralTest := #[]
    if (flg &&& 4) != 0 then
      if off + 1 > buf.size then throw (.lpcssError "truncated structural test count")
      let count := (readU8 buf off).toNat
      off := off + 1
      if off + count * 10 > buf.size then throw (.lpcssError "truncated structural tests")
      for _ in [0:count] do
        let kind := readU8 buf off
        let neg := readU8 buf (off + 1)
        let aw := (readU32LE buf (off + 2)).toNat
        let bw := (readU32LE buf (off + 6)).toNat
        let a : Int := if aw >= 2147483648 then Int.ofNat aw - 4294967296 else Int.ofNat aw
        let b : Int := if bw >= 2147483648 then Int.ofNat bw - 4294967296 else Int.ofNat bw
        off := off + 10
        if kind < 1 || kind > 6 || neg > 1 || ((kind == 3 || kind == 6) && (a != 0 || b != 0)) then
          throw (.lpcssError "invalid structural test")
        tests := tests.push { kind, negated := neg == 1, a, b }
    let mut predicates : Array NativeSelectorPredicate := #[]
    if (flg &&& 32) != 0 then
      if off >= buf.size then throw (.lpcssError "truncated selector predicate count")
      let count := (readU8 buf off).toNat
      off := off + 1
      if count > 32 || (count > 0 && depth >= 16) then throw (.lpcssError "selector predicate count/depth limit")
      for _ in [0:count] do
        if off + 2 > buf.size then throw (.lpcssError "truncated selector predicate header")
        let kind := readU8 buf off
        let branchesCount := (readU8 buf (off + 1)).toNat
        off := off + 2
        let isDirPred := kind >= 5 && kind <= 7
        let isScopePred := kind == 8
        let isActiveVtPred := kind == 9
        let isActiveVtTypePred := kind == 10
        let isLangPred := kind == 11
        if (isDirPred && ((flg &&& 1024) == 0 || branchesCount != 0)) ||
            ((isScopePred || isActiveVtPred || isActiveVtTypePred || isLangPred) && ((flg &&& 0x8000) == 0 || branchesCount != 0)) ||
            (!isDirPred && !isScopePred && !isActiveVtPred && !isActiveVtTypePred && !isLangPred &&
              (kind < 1 || kind > 4 || branchesCount > 64 || (branchesCount == 0 && kind > 2) ||
              (insideHas && kind == 4))) then throw (.lpcssError "invalid selector predicate kind/branches/nested HAS")
        let mut vtTypes : Array String := #[]
        if isActiveVtTypePred || isLangPred then
          if off >= buf.size then throw (.lpcssError "truncated predicate string list count")
          let tcnt := (readU8 buf off).toNat
          off := off + 1
          if tcnt == 0 || tcnt > 32 || off + tcnt * 4 > buf.size then
            throw (.lpcssError "invalid predicate string list count")
          for _ in [0:tcnt] do
            let tidx := readU32LE buf off
            off := off + 4
            let tstr ← lookupStr strings tidx
            if tstr.isEmpty then throw (.lpcssError "empty predicate string list item")
            vtTypes := vtTypes.push tstr
        let mut branches : Array NativeSelectorBranch := #[]
        for _ in [0:branchesCount] do
          if off + 2 > buf.size then throw (.lpcssError "truncated selector branch header")
          let leadingCombinator := readU8 buf off
          let len := (readU8 buf (off + 1)).toNat
          off := off + 2
          if (kind == 4 && (leadingCombinator < 1 || leadingCombinator > 4)) ||
              (kind != 4 && leadingCombinator != 0) then throw (.lpcssError "invalid predicate leading combinator")
          let (subchain, nextOff, nextNodes) ← decodeSelectorChain buf strings flg k len off (depth + 1) (insideHas || kind == 4) nodes
          off := nextOff
          nodes := nextNodes
          branches := branches.push { leadingCombinator, chain := subchain }
        predicates := predicates.push { kind, branches, vtTypes }
    chain := chain.push { combinator := comb, tag, pseudo, classes, attrs, tests, predicates, extPseudo, vtName, vtClasses }

  return (chain, off, nodes)

def decode (buf : ByteArray) : Except CliError DecodedLpCss := do
  if buf.size < headerBytes then
    throw (.lpcssError "truncated header")
  let mg := readU32LE buf 0
  if mg != magic then
    throw (.lpcssError s!"bad magic {mg}")
  let ver := readU16LE buf 4
  let flg := readU16LE buf 6
  let sc := (readU32LE buf 8).toNat
  let rc := (readU32LE buf 12).toNat
  let kc := (readU32LE buf 16).toNat
  let res := readU32LE buf 20
  if ver != version || ((flg &&& 16384) != 0 && (flg &&& 2048) == 0) || ((flg &&& 128) != 0 && ((flg &&& 1) == 0 || res == 0)) || ((flg &&& 1) == 0 && res != 0) || ((flg &&& 1) != 0 && res == 0) then
    throw (.lpcssError "bad header fields")

  let mut off : Nat := headerBytes
  if sc * 2 > buf.size - off then
    throw (.lpcssError "truncated string table")
  let mut strings : Array String := Array.mkEmpty sc
  for _ in [0:sc] do
    if off + 2 > buf.size then
      throw (.lpcssError "truncated string table")
    let slen := (readU16LE buf off).toNat
    off := off + 2
    if off + slen > buf.size then
      throw (.lpcssError "truncated string")
    let slice := buf.extract off (off + slen)
    let some decodedStr := String.fromUTF8? slice
      | throw (.lpcssError "malformed UTF-8 string")
    strings := strings.push decodedStr
    off := off + slen

  if rc * 27 > buf.size - off then
    throw (.lpcssError "truncated rule table")
  let mut rules : Array NativeRule := Array.mkEmpty rc
  for k in [0:rc] do
    if off + 20 > buf.size then
      throw (.lpcssError s!"rule {k}: truncated header")
    let lo := readU16LE buf off
    let so := readU32LE buf (off + 2)
    let spec := readU32LE buf (off + 6)
    let mf := readU8 buf (off + 10)
    let mn := readF32LE buf (off + 11)
    let mx := readF32LE buf (off + 15)
    let cl := (readU8 buf (off + 19)).toNat
    off := off + 20
    if cl < 1 then
      throw (.lpcssError s!"rule {k}: empty chain")
    let (chain, nextOff, _) ← decodeSelectorChain buf strings flg k cl off 0 false 0
    off := nextOff
    match NativeSelector.validateChain chain with
    | .error why => throw (.lpcssError why)
    | .ok _ => pure ()

    if off + 2 > buf.size then
      throw (.lpcssError s!"rule {k}: truncated declCount")
    let nd := (readU16LE buf off).toNat
    off := off + 2
    if off + nd * 9 > buf.size then
      throw (.lpcssError s!"rule {k}: truncated decls")
    let mut decls : Array NativeDecl := Array.mkEmpty nd
    for _ in [0:nd] do
      let pi := readU32LE buf off
      let vi := readU32LE buf (off + 4)
      let imp := readU8 buf (off + 8)
      off := off + 9
      if imp != 0 && imp != 1 then
        throw (.lpcssError s!"rule {k}: bad important flag")
      let prop ← lookupStr strings pi
      if prop.isEmpty then
        throw (.lpcssError s!"rule {k}: empty property name")
      let val ← lookupStr strings vi
      decls := decls.push { prop, value := val, important := imp == 1 }

    if so.toNat != k then
      throw (.lpcssError s!"rule {k}: sourceOrder {so}")
    if (mf &&& 0xE0) != 0 then
      throw (.lpcssError s!"rule {k}: bad media flags")
    if !mn.isFinite || !mx.isFinite then
      throw (.lpcssError s!"rule {k}: NaN media width")
    if ((mf &&& mediaMin) == 0 && mn != 0.0) || ((mf &&& mediaMax) == 0 && mx != 0.0) then
      throw (.lpcssError s!"rule {k}: width without flag")

    let media : MediaCond := {
      min := if (mf &&& mediaMin) != 0 then some mn else none
      max := if (mf &&& mediaMax) != 0 then some mx else none
      dark := (mf &&& mediaDark) != 0
      light := (mf &&& mediaLight) != 0
      hover := (mf &&& mediaHover) != 0
    }
    rules := rules.push {
      layerPath := #[]
      layerOrder := lo
      sourceOrder := so
      specificity := spec
      media
      chain
      decls
      origin := ""
      requiresDistinctRootContext := (flg &&& 256) != 0
    }

  if kc * 12 > buf.size - off then
    throw (.lpcssError "truncated keyframes table")
  let mut keyframes : Array NativeKeyframes := Array.mkEmpty kc
  for k in [0:kc] do
    if off + 6 > buf.size then
      throw (.lpcssError "truncated keyframes header")
    let ni := readU32LE buf off
    let scKf := (readU16LE buf (off + 4)).toNat
    off := off + 6
    let kName ← lookupStr strings ni
    if kName.isEmpty || scKf < 1 then
      throw (.lpcssError s!"keyframes {k}: bad header")
    let mut stops : Array KeyframeStop := Array.mkEmpty scKf
    let mut prev : Float := -1.0
    for _ in [0:scKf] do
      if off + 6 > buf.size then
        throw (.lpcssError "truncated keyframe stop")
      let soF := readF32LE buf off
      let nd := (readU16LE buf (off + 4)).toNat
      off := off + 6
      if soF.isNaN || soF < 0.0 || soF > 1.0 || soF < prev then
        throw (.lpcssError s!"keyframes {k}: bad offset {soF}")
      prev := soF
      if off + nd * 9 > buf.size then
        throw (.lpcssError s!"keyframes {k}: truncated stop decls")
      let mut decls : Array NativeDecl := Array.mkEmpty nd
      for _ in [0:nd] do
        let pi := readU32LE buf off
        let vi := readU32LE buf (off + 4)
        let imp := readU8 buf (off + 8)
        off := off + 9
        if imp != 0 && imp != 1 then
          throw (.lpcssError s!"keyframes {k}: bad important flag")
        let prop ← lookupStr strings pi
        if prop.isEmpty then
          throw (.lpcssError s!"keyframes {k}: empty property name")
        let val ← lookupStr strings vi
        decls := decls.push { prop, value := val, important := imp == 1 }
      stops := stops.push { offset := soF, decls }
    keyframes := keyframes.push { name := kName, stops, origin := "" }

  let registrationCount := res.toNat
  if registrationCount * 13 > buf.size - off then
    throw (.lpcssError "truncated registration table")
  let mut registrations : Array NativeRegistration := #[]
  for _ in [0:registrationCount] do
    let name ← lookupStr strings (readU32LE buf off)
    let syntaxValue ← lookupStr strings (readU32LE buf (off + 4))
    let inheritsFlag := readU8 buf (off + 8)
    let initialIdx := readU32LE buf (off + 9)
    off := off + 13
    if !name.startsWith "--" || name.length <= 2 || syntaxValue.isEmpty || inheritsFlag > 1 then
      throw (.lpcssError "invalid registration entry")
    if (flg &&& 128) == 0 && registrations.any (·.name == name) then
      throw (.lpcssError "duplicate registration entry")
    let initialValue ← if initialIdx == 0xFFFFFFFF then pure none else some <$> lookupStr strings initialIdx
    if (flg &&& 128) == 0 && syntaxValue != "*" && initialValue.isNone then
      throw (.lpcssError "registration requires initial value")
    registrations := registrations.push {
      name := name
      «syntax» := syntaxValue
      inherits := inheritsFlag == 1
      initialValue := initialValue }

  if (flg &&& 2) != 0 then
    if rc * 4 > buf.size - off then
      throw (.lpcssError "truncated media requirements vector")
    for i in [0:rc] do
      let requirements := readU32LE buf off
      off := off + 4
      if (requirements &&& ~~~MediaRequirements.known) != 0 then
        throw (.lpcssError "unknown media requirement bits")
      let rule := rules[i]!
      rules := rules.set! i { rule with media := { rule.media with requirements } }

  if (flg &&& 16) != 0 then
    for i in [0:rc] do
      if off + 2 > buf.size then throw (.lpcssError "truncated supports instruction count")
      let count := (readU16LE buf off).toNat
      off := off + 2
      if count > 256 then throw (.lpcssError "supports program exceeds 256 instructions")
      let mut ops : Array NativeSupportsOp := #[]
      for _ in [0:count] do
        if off >= buf.size then throw (.lpcssError "truncated supports opcode")
        let opcode := readU8 buf off
        off := off + 1
        if opcode == 1 then
          if off + 8 > buf.size then throw (.lpcssError "truncated supports declaration")
          let property ← lookupStr strings (readU32LE buf off)
          let value ← lookupStr strings (readU32LE buf (off + 4))
          off := off + 8
          ops := ops.push (.declaration property value)
        else if opcode == 2 then ops := ops.push .negate
        else if opcode == 3 then ops := ops.push .conjunction
        else if opcode == 4 then ops := ops.push .disjunction
        else if opcode == 5 || opcode == 6 then
          if off + 4 > buf.size then throw (.lpcssError "truncated supports query")
          let raw ← lookupStr strings (readU32LE buf off)
          off := off + 4
          ops := ops.push (if opcode == 5 then .opaque raw else .generalEnclosed raw)
        else throw (.lpcssError s!"unknown supports opcode {opcode}")
      match NativeSupportsOp.validate ops with
      | .error why => throw (.lpcssError why)
      | .ok _ => pure ()
      rules := rules.set! i { rules[i]! with supports := ops }

  if (flg &&& 64) != 0 then
    if rules.size * 20 > buf.size - off then throw (.lpcssError "truncated extended media table")
    for i in [:rules.size] do
      let mask := readU32LE buf off
      let hn := readF32LE buf (off+4)
      let hx := readF32LE buf (off+8)
      let an := readF32LE buf (off+12)
      let ax := readF32LE buf (off+16)
      off := off+20
      if (mask &&& 0xFFFFF000) != 0 then throw (.lpcssError "unknown extended media bits")
      let present := fun bit => (mask &&& bit) != 0
      for (bit,value) in #[(1,hn),(2,hx),(16,an),(32,ax)] do
        if !value.isFinite || (!present bit && value != 0) then throw (.lpcssError "bad extended media value")
      let media : MediaCond := { rules[i]!.media with
        minHeight := if present 1 then some hn else none
        maxHeight := if present 2 then some hx else none
        portrait := present 4, landscape := present 8
        minAspect := if present 16 then some an else none
        maxAspect := if present 32 then some ax else none
        minStrict := present 64, maxStrict := present 128
        minHeightStrict := present 256, maxHeightStrict := present 512
        minAspectStrict := present 1024, maxAspectStrict := present 2048 }
      validateMedia media
      rules := rules.set! i {rules[i]! with media}

  if (flg &&& 128) != 0 then
    for i in [:registrations.size] do
      if off + 2 > buf.size then throw (.lpcssError "truncated registration descriptors")
      let count := (readU16LE buf off).toNat
      off := off + 2
      if count != 0xFFFF then
        if count * 9 > buf.size - off then throw (.lpcssError "truncated registration descriptors")
        let mut descriptors : Array NativeDecl := #[]
        for _ in [:count] do
          let property ← lookupStr strings (readU32LE buf off)
          let value ← lookupStr strings (readU32LE buf (off+4))
          let important := readU8 buf (off+8)
          off := off+9
          if property.isEmpty || important > 1 then throw (.lpcssError "invalid registration descriptor")
          descriptors := descriptors.push {prop := property, value, important := important == 1}
        registrations := registrations.set! i {registrations[i]! with descriptors := some descriptors}

  if (flg &&& 512) != 0 then
    for i in [:rules.size] do
      if off >= buf.size then throw (.lpcssError "truncated container query count")
      let count := (readU8 buf off).toNat
      off := off + 1
      if count > ContainerQuery.maxQueries then throw (.lpcssError "container query nesting exceeds native bound")
      let mut queries : Array ContainerQuery := #[]
      for _ in [:count] do
        if off + 5 > buf.size then throw (.lpcssError "truncated container query")
        let ni := readU32LE buf off
        let ac := (readU8 buf (off+4)).toNat
        off := off + 5
        let name ← if ni == 0xFFFFFFFF then pure none else (some <$> lookupStr strings ni)
        if ac * 7 > buf.size - off then throw (.lpcssError "truncated container atoms")
        let mut atoms : Array ContainerAtom := #[]
        for _ in [:ac] do
          atoms := atoms.push { axis := readU8 buf off, op := readU8 buf (off+1), unit := readU8 buf (off+2), value := readF32LE buf (off+3) }
          off := off + 7
        let q : ContainerQuery := { name, atoms }
        match q.validate with
        | .error why => throw (.lpcssError why)
        | .ok _ => pure ()
        queries := queries.push q
      rules := rules.set! i { rules[i]! with containers := queries }

  let mut sawScrollState : Bool := false
  if (flg &&& 2048) != 0 then
    for i in [:rules.size] do
      if off >= buf.size then throw (.lpcssError "truncated extended container group count")
      let gcount := (readU8 buf off).toNat
      off := off + 1
      if rules[i]!.containers.size + gcount > ContainerQuery.maxQueries then
        throw (.lpcssError "container query nesting exceeds native bound")
      let mut groups : Array ContainerQueryGroup := #[]
      for _ in [:gcount] do
        if off >= buf.size then throw (.lpcssError "truncated extended container branch count")
        let bcount := (readU8 buf off).toNat
        off := off + 1
        if bcount == 0 || bcount > ContainerQueryGroup.maxBranches then
          throw (.lpcssError "extended container branch count out of range")
        let mut branches : Array ContainerQueryBranch := #[]
        for _ in [:bcount] do
          if off + 5 > buf.size then throw (.lpcssError "truncated extended container branch")
          let ni := readU32LE buf off
          let oc := (readU8 buf (off + 4)).toNat
          off := off + 5
          let name ← if ni == 0xFFFFFFFF then pure none else (some <$> lookupStr strings ni)
          if oc == 0 || oc > ContainerQueryGroup.maxOps then
            throw (.lpcssError "extended container op count out of range")
          let mut ops : Array ContainerQueryOp := #[]
          for _ in [:oc] do
            if off >= buf.size then throw (.lpcssError "truncated extended container op")
            let opcode := readU8 buf off
            off := off + 1
            if opcode == 1 then
              if off + 7 > buf.size then throw (.lpcssError "truncated extended container atom")
              ops := ops.push (.atom {
                axis := readU8 buf off, op := readU8 buf (off + 1),
                unit := readU8 buf (off + 2), value := readF32LE buf (off + 3)
              })
              off := off + 7
            else if opcode == 2 then ops := ops.push .negate
            else if opcode == 3 then ops := ops.push .conjunction
            else if opcode == 4 then ops := ops.push .disjunction
            else if opcode == 5 then
              if (flg &&& 16384) == 0 then
                throw (.lpcssError "style container opcode requires flag 16384")
              if off + 8 > buf.size then
                throw (.lpcssError "truncated style container atom")
              let pi := readU32LE buf off
              let vi := readU32LE buf (off + 4)
              off := off + 8
              let prop ← lookupStr strings pi
              let val ← if vi == 0xFFFFFFFF then pure none else (some <$> lookupStr strings vi)
              ops := ops.push (.styleAtom prop val)
            else if opcode == 6 then
              if (flg &&& 0x8000) == 0 then
                throw (.lpcssError "scroll-state container opcode requires flag 32768")
              if off + 2 > buf.size then
                throw (.lpcssError "truncated scroll-state container atom")
              let feat := readU8 buf off
              let val := readU8 buf (off + 1)
              off := off + 2
              ops := ops.push (.scrollStateAtom feat val)
              sawScrollState := true
            else throw (.lpcssError s!"unknown extended container opcode {opcode}")
          branches := branches.push { name, ops }
        let g : ContainerQueryGroup := { branches }
        match g.validate with
        | .error why => throw (.lpcssError why)
        | .ok _ => pure ()
        groups := groups.push g
      rules := rules.set! i { rules[i]! with extContainers := groups }

  let mut fontFaces : Array NativeFontFace := #[]
  if (flg &&& 4096) != 0 then
    if off + 4 > buf.size then throw (.lpcssError "truncated @font-face count")
    let ffc := (readU32LE buf off).toNat
    off := off + 4
    if ffc == 0 || ffc * 37 > buf.size - off then
      throw (.lpcssError "invalid @font-face count")
    for _ in [:ffc] do
      if off + 35 > buf.size then throw (.lpcssError "truncated @font-face header")
      let mf := readU8 buf off
      let mn := readF32LE buf (off + 1)
      let mx := readF32LE buf (off + 5)
      let req := readU32LE buf (off + 9)
      let emask := readU32LE buf (off + 13)
      let minH := readF32LE buf (off + 17)
      let maxH := readF32LE buf (off + 21)
      let minA := readF32LE buf (off + 25)
      let maxA := readF32LE buf (off + 29)
      let scnt := (readU16LE buf (off + 33)).toNat
      off := off + 35
      if (mf &&& ~~~0x1F) != 0 || (req &&& ~~~MediaRequirements.known) != 0 || (emask &&& ~~~0xFFF) != 0 then
        throw (.lpcssError "invalid @font-face media flags")
      let media : MediaCond := {
        min := if (mf &&& mediaMin) != 0 then some mn else none
        max := if (mf &&& mediaMax) != 0 then some mx else none
        dark := (mf &&& mediaDark) != 0
        light := (mf &&& mediaLight) != 0
        hover := (mf &&& mediaHover) != 0
        requirements := req
        minHeight := if (emask &&& 1) != 0 then some minH else none
        maxHeight := if (emask &&& 2) != 0 then some maxH else none
        portrait := (emask &&& 4) != 0
        landscape := (emask &&& 8) != 0
        minAspect := if (emask &&& 16) != 0 then some minA else none
        maxAspect := if (emask &&& 32) != 0 then some maxA else none
        minStrict := (emask &&& 64) != 0
        maxStrict := (emask &&& 128) != 0
        minHeightStrict := (emask &&& 256) != 0
        maxHeightStrict := (emask &&& 512) != 0
        minAspectStrict := (emask &&& 1024) != 0
        maxAspectStrict := (emask &&& 2048) != 0
      }
      validateMedia media
      if scnt > 256 then throw (.lpcssError "@font-face supports exceeds 256 instructions")
      let mut ops : Array NativeSupportsOp := Array.mkEmpty scnt
      for _ in [:scnt] do
        if off >= buf.size then throw (.lpcssError "truncated @font-face supports op")
        let opcode := readU8 buf off
        off := off + 1
        if opcode == 1 then
          if off + 8 > buf.size then throw (.lpcssError "truncated @font-face supports decl")
          let pi := readU32LE buf off
          let vi := readU32LE buf (off + 4)
          off := off + 8
          let prop ← lookupStr strings pi
          let value ← lookupStr strings vi
          ops := ops.push (.declaration prop value)
        else if opcode == 2 then ops := ops.push .negate
        else if opcode == 3 then ops := ops.push .conjunction
        else if opcode == 4 then ops := ops.push .disjunction
        else if opcode == 5 || opcode == 6 then
          if off + 4 > buf.size then throw (.lpcssError "truncated @font-face supports raw")
          let ri := readU32LE buf off
          off := off + 4
          let raw ← lookupStr strings ri
          ops := ops.push (if opcode == 5 then .opaque raw else .generalEnclosed raw)
        else throw (.lpcssError s!"unknown @font-face supports opcode {opcode}")
      match NativeSupportsOp.validate ops with
      | .error why => throw (.lpcssError why)
      | .ok _ => pure ()
      if off + 2 > buf.size then throw (.lpcssError "truncated @font-face descriptor count")
      let dcnt := (readU16LE buf off).toNat
      off := off + 2
      let mut descs : Array NativeDecl := Array.mkEmpty dcnt
      for _ in [:dcnt] do
        if off + 2 > buf.size then throw (.lpcssError "truncated @font-face descriptor prop len")
        let plen := (readU16LE buf off).toNat
        off := off + 2
        if plen == 0 || off + plen > buf.size then
          throw (.lpcssError "invalid @font-face descriptor prop")
        let pSlice := buf.extract off (off + plen)
        if pSlice.data.any (· == 0) then throw (.lpcssError "NUL byte in @font-face descriptor prop")
        let some prop := String.fromUTF8? pSlice
          | throw (.lpcssError "malformed UTF-8 in @font-face descriptor prop")
        off := off + plen
        if off + 4 > buf.size then throw (.lpcssError "truncated @font-face descriptor val len")
        let vlen := (readU32LE buf off).toNat
        off := off + 4
        if vlen > 32 * 1024 * 1024 || off + vlen > buf.size then
          throw (.lpcssError "invalid @font-face descriptor val")
        let vSlice := buf.extract off (off + vlen)
        if vSlice.data.any (· == 0) then throw (.lpcssError "NUL byte in @font-face descriptor val")
        let some value := String.fromUTF8? vSlice
          | throw (.lpcssError "malformed UTF-8 in @font-face descriptor val")
        off := off + vlen
        descs := descs.push { prop, value, important := false }
      fontFaces := fontFaces.push { media, supports := ops, descriptors := descs }

  let mut counterStyles : Array NativeCounterStyle := #[]
  let mut positionTries : Array NativePositionTry := #[]
  let mut fontFeatureValues : Array NativeFontFeatureValues := #[]
  let mut fontPaletteValues : Array NativeFontPaletteValues := #[]
  let mut viewTransitionRules : Array NativeViewTransitionRule := #[]
  if (flg &&& 0x8000) != 0 then
    if off + 4 > buf.size then throw (.lpcssError "truncated ext flags")
    let extFlags := readU32LE buf off
    off := off + 4
    if extFlags == 0 || (extFlags &&& ~~~extFlagsKnown) != 0 then
      throw (.lpcssError "invalid ext flags")
    if sawScrollState != ((extFlags &&& extFlagScrollState) != 0) then
      throw (.lpcssError "scroll-state container opcode / extFlagScrollState mismatch")
    if (extFlags &&& extFlagScope) != 0 then
      if off + 4 > buf.size then throw (.lpcssError "truncated scope pool count")
      let scopeCount := (readU32LE buf off).toNat
      off := off + 4
      if scopeCount * 2 > buf.size - off then
        throw (.lpcssError "impossible scope pool count")
      let mut scopePool : Array NativeScope := Array.mkEmpty scopeCount
      for si in [:scopeCount] do
        if off >= buf.size then throw (.lpcssError "truncated scope root count")
        let rcnt := (readU8 buf off).toNat
        off := off + 1
        if rcnt > NativeScope.maxBranches then throw (.lpcssError "scope root branch count out of range")
        let mut rootBranches : Array (Array ChainCompound) := Array.mkEmpty rcnt
        for _ in [:rcnt] do
          if off >= buf.size then throw (.lpcssError "truncated scope root chain len")
          let cl := (readU8 buf off).toNat
          off := off + 1
          let (ch, nextOff, _) ← decodeSelectorChain buf strings flg si cl off 1 false 0
          off := nextOff
          rootBranches := rootBranches.push ch
        if off >= buf.size then throw (.lpcssError "truncated scope limit count")
        let lcnt := (readU8 buf off).toNat
        off := off + 1
        if lcnt > NativeScope.maxBranches then throw (.lpcssError "scope limit branch count out of range")
        let mut limitBranches : Array (Array ChainCompound) := Array.mkEmpty lcnt
        for _ in [:lcnt] do
          if off >= buf.size then throw (.lpcssError "truncated scope limit chain len")
          let cl := (readU8 buf off).toNat
          off := off + 1
          let (ch, nextOff, _) ← decodeSelectorChain buf strings flg si cl off 1 false 0
          off := nextOff
          limitBranches := limitBranches.push ch
        let sc : NativeScope := { rootBranches, limitBranches }
        match sc.validate with
        | .error why => throw (.lpcssError why)
        | .ok _ => pure ()
        scopePool := scopePool.push sc
      if scopeCount > 0 then
        for i in [:rules.size] do
          if off >= buf.size then throw (.lpcssError "truncated rule scope count")
          let rsc := (readU8 buf off).toNat
          off := off + 1
          if rsc > NativeScope.maxDepth then throw (.lpcssError "scope nesting exceeds native bound")
          if rsc * 4 > buf.size - off then throw (.lpcssError "truncated rule scope indices")
          let mut rscopes : Array NativeScope := Array.mkEmpty rsc
          for _ in [:rsc] do
            let idx := (readU32LE buf off).toNat
            off := off + 4
            if idx >= scopeCount then throw (.lpcssError "scope pool index out of range")
            rscopes := rscopes.push scopePool[idx]!
          rules := rules.set! i { rules[i]! with scopes := rscopes }
    else
      if rules.any (fun r => NativeSelector.hasScope r.chain) then
        throw (.lpcssError ":scope predicate requires extFlagScope")
    if (extFlags &&& extFlagStartingStyle) != 0 then
      if off + 4 > buf.size then throw (.lpcssError "truncated starting-style count")
      let ssCount := (readU32LE buf off).toNat
      off := off + 4
      if ssCount == 0 || ssCount > rules.size || ssCount * 4 > buf.size - off then
        throw (.lpcssError "invalid starting-style count")
      let mut prevIdx : Nat := 0
      for si in [:ssCount] do
        let idx := (readU32LE buf off).toNat
        off := off + 4
        if idx >= rules.size || (si > 0 && idx <= prevIdx) then
          throw (.lpcssError "invalid starting-style rule index")
        rules := rules.set! idx { rules[idx]! with isStartingStyle := true }
        prevIdx := idx
    if (extFlags &&& extFlagCounterStyle) != 0 then
      if off + 4 > buf.size then throw (.lpcssError "truncated @counter-style count")
      let csc := (readU32LE buf off).toNat
      off := off + 4
      if csc == 0 || csc * 41 > buf.size - off then
        throw (.lpcssError "invalid @counter-style count")
      for _ in [:csc] do
        if off + 39 > buf.size then throw (.lpcssError "truncated @counter-style header")
        let ni := readU32LE buf off
        let name ← lookupStr strings ni
        if name.isEmpty then throw (.lpcssError "empty @counter-style name")
        let mf := readU8 buf (off + 4)
        let mn := readF32LE buf (off + 5)
        let mx := readF32LE buf (off + 9)
        let req := readU32LE buf (off + 13)
        let emask := readU32LE buf (off + 17)
        let minH := readF32LE buf (off + 21)
        let maxH := readF32LE buf (off + 25)
        let minA := readF32LE buf (off + 29)
        let maxA := readF32LE buf (off + 33)
        let scnt := (readU16LE buf (off + 37)).toNat
        off := off + 39
        if (mf &&& ~~~0x1F) != 0 || (req &&& ~~~MediaRequirements.known) != 0 || (emask &&& ~~~0xFFF) != 0 then
          throw (.lpcssError "invalid @counter-style media flags")
        let media : MediaCond := {
          min := if (mf &&& mediaMin) != 0 then some mn else none
          max := if (mf &&& mediaMax) != 0 then some mx else none
          dark := (mf &&& mediaDark) != 0
          light := (mf &&& mediaLight) != 0
          hover := (mf &&& mediaHover) != 0
          requirements := req
          minHeight := if (emask &&& 1) != 0 then some minH else none
          maxHeight := if (emask &&& 2) != 0 then some maxH else none
          portrait := (emask &&& 4) != 0
          landscape := (emask &&& 8) != 0
          minAspect := if (emask &&& 16) != 0 then some minA else none
          maxAspect := if (emask &&& 32) != 0 then some maxA else none
          minStrict := (emask &&& 64) != 0
          maxStrict := (emask &&& 128) != 0
          minHeightStrict := (emask &&& 256) != 0
          maxHeightStrict := (emask &&& 512) != 0
          minAspectStrict := (emask &&& 1024) != 0
          maxAspectStrict := (emask &&& 2048) != 0
        }
        validateMedia media
        if scnt > 256 then throw (.lpcssError "@counter-style supports exceeds 256 instructions")
        let mut ops : Array NativeSupportsOp := Array.mkEmpty scnt
        for _ in [:scnt] do
          if off >= buf.size then throw (.lpcssError "truncated @counter-style supports op")
          let opcode := readU8 buf off
          off := off + 1
          if opcode == 1 then
            if off + 8 > buf.size then throw (.lpcssError "truncated @counter-style supports decl")
            let pi := readU32LE buf off
            let vi := readU32LE buf (off + 4)
            off := off + 8
            let prop ← lookupStr strings pi
            let value ← lookupStr strings vi
            ops := ops.push (.declaration prop value)
          else if opcode == 2 then ops := ops.push .negate
          else if opcode == 3 then ops := ops.push .conjunction
          else if opcode == 4 then ops := ops.push .disjunction
          else if opcode == 5 || opcode == 6 then
            if off + 4 > buf.size then throw (.lpcssError "truncated @counter-style supports raw")
            let ri := readU32LE buf off
            off := off + 4
            let raw ← lookupStr strings ri
            ops := ops.push (if opcode == 5 then .opaque raw else .generalEnclosed raw)
          else throw (.lpcssError s!"unknown @counter-style supports opcode {opcode}")
        match NativeSupportsOp.validate ops with
        | .error why => throw (.lpcssError why)
        | .ok _ => pure ()
        if off + 2 > buf.size then throw (.lpcssError "truncated @counter-style descriptor count")
        let dcnt := (readU16LE buf off).toNat
        off := off + 2
        if dcnt * 8 > buf.size - off then throw (.lpcssError "truncated @counter-style descriptors")
        let mut descs : Array NativeDecl := Array.mkEmpty dcnt
        for _ in [:dcnt] do
          let pi := readU32LE buf off
          let vi := readU32LE buf (off + 4)
          off := off + 8
          let prop ← lookupStr strings pi
          let value ← lookupStr strings vi
          if prop.isEmpty then throw (.lpcssError "empty @counter-style descriptor prop")
          descs := descs.push { prop, value, important := false }
        counterStyles := counterStyles.push { name, media, supports := ops, descriptors := descs }
    if (extFlags &&& extFlagPositionTry) != 0 then
      if off + 4 > buf.size then throw (.lpcssError "truncated @position-try count")
      let ptc := (readU32LE buf off).toNat
      off := off + 4
      if ptc == 0 || ptc * 41 > buf.size - off then
        throw (.lpcssError "invalid @position-try count")
      for _ in [:ptc] do
        if off + 39 > buf.size then throw (.lpcssError "truncated @position-try header")
        let ni := readU32LE buf off
        let name ← lookupStr strings ni
        if !name.startsWith "--" || name.length < 3 then
          throw (.lpcssError "invalid @position-try dashed-ident name")
        let mf := readU8 buf (off + 4)
        let mn := readF32LE buf (off + 5)
        let mx := readF32LE buf (off + 9)
        let req := readU32LE buf (off + 13)
        let emask := readU32LE buf (off + 17)
        let minH := readF32LE buf (off + 21)
        let maxH := readF32LE buf (off + 25)
        let minA := readF32LE buf (off + 29)
        let maxA := readF32LE buf (off + 33)
        let scnt := (readU16LE buf (off + 37)).toNat
        off := off + 39
        if (mf &&& ~~~0x1F) != 0 || (req &&& ~~~MediaRequirements.known) != 0 || (emask &&& ~~~0xFFF) != 0 then
          throw (.lpcssError "invalid @position-try media flags")
        let media : MediaCond := {
          min := if (mf &&& mediaMin) != 0 then some mn else none
          max := if (mf &&& mediaMax) != 0 then some mx else none
          dark := (mf &&& mediaDark) != 0
          light := (mf &&& mediaLight) != 0
          hover := (mf &&& mediaHover) != 0
          requirements := req
          minHeight := if (emask &&& 1) != 0 then some minH else none
          maxHeight := if (emask &&& 2) != 0 then some maxH else none
          portrait := (emask &&& 4) != 0
          landscape := (emask &&& 8) != 0
          minAspect := if (emask &&& 16) != 0 then some minA else none
          maxAspect := if (emask &&& 32) != 0 then some maxA else none
          minStrict := (emask &&& 64) != 0
          maxStrict := (emask &&& 128) != 0
          minHeightStrict := (emask &&& 256) != 0
          maxHeightStrict := (emask &&& 512) != 0
          minAspectStrict := (emask &&& 1024) != 0
          maxAspectStrict := (emask &&& 2048) != 0
        }
        validateMedia media
        if scnt > 256 then throw (.lpcssError "@position-try supports exceeds 256 instructions")
        let mut ops : Array NativeSupportsOp := Array.mkEmpty scnt
        for _ in [:scnt] do
          if off >= buf.size then throw (.lpcssError "truncated @position-try supports op")
          let opcode := readU8 buf off
          off := off + 1
          if opcode == 1 then
            if off + 8 > buf.size then throw (.lpcssError "truncated @position-try supports decl")
            let pi := readU32LE buf off
            let vi := readU32LE buf (off + 4)
            off := off + 8
            let prop ← lookupStr strings pi
            let value ← lookupStr strings vi
            ops := ops.push (.declaration prop value)
          else if opcode == 2 then ops := ops.push .negate
          else if opcode == 3 then ops := ops.push .conjunction
          else if opcode == 4 then ops := ops.push .disjunction
          else if opcode == 5 || opcode == 6 then
            if off + 4 > buf.size then throw (.lpcssError "truncated @position-try supports raw")
            let ri := readU32LE buf off
            off := off + 4
            let raw ← lookupStr strings ri
            ops := ops.push (if opcode == 5 then .opaque raw else .generalEnclosed raw)
          else throw (.lpcssError s!"unknown @position-try supports opcode {opcode}")
        match NativeSupportsOp.validate ops with
        | .error why => throw (.lpcssError why)
        | .ok _ => pure ()
        if off + 2 > buf.size then throw (.lpcssError "truncated @position-try descriptor count")
        let dcnt := (readU16LE buf off).toNat
        off := off + 2
        if dcnt * 8 > buf.size - off then throw (.lpcssError "truncated @position-try descriptors")
        let mut descs : Array NativeDecl := Array.mkEmpty dcnt
        for _ in [:dcnt] do
          let pi := readU32LE buf off
          let vi := readU32LE buf (off + 4)
          off := off + 8
          let prop ← lookupStr strings pi
          let value ← lookupStr strings vi
          if prop.isEmpty then throw (.lpcssError "empty @position-try descriptor prop")
          descs := descs.push { prop, value, important := false }
        positionTries := positionTries.push { name, media, supports := ops, descriptors := descs }
    if (extFlags &&& extFlagFontFeatureValues) != 0 then
      if off + 4 > buf.size then throw (.lpcssError "truncated @font-feature-values count")
      let ffvc := (readU32LE buf off).toNat
      off := off + 4
      if ffvc == 0 || ffvc * 41 > buf.size - off then
        throw (.lpcssError "invalid @font-feature-values count")
      for _ in [:ffvc] do
        if off + 39 > buf.size then throw (.lpcssError "truncated @font-feature-values header")
        let fi := readU32LE buf off
        let families ← lookupStr strings fi
        if families.isEmpty then
          throw (.lpcssError "empty @font-feature-values font-family list")
        let mf := readU8 buf (off + 4)
        let mn := readF32LE buf (off + 5)
        let mx := readF32LE buf (off + 9)
        let req := readU32LE buf (off + 13)
        let emask := readU32LE buf (off + 17)
        let minH := readF32LE buf (off + 21)
        let maxH := readF32LE buf (off + 25)
        let minA := readF32LE buf (off + 29)
        let maxA := readF32LE buf (off + 33)
        let scnt := (readU16LE buf (off + 37)).toNat
        off := off + 39
        if (mf &&& ~~~0x1F) != 0 || (req &&& ~~~MediaRequirements.known) != 0 || (emask &&& ~~~0xFFF) != 0 then
          throw (.lpcssError "invalid @font-feature-values media flags")
        let media : MediaCond := {
          min := if (mf &&& mediaMin) != 0 then some mn else none
          max := if (mf &&& mediaMax) != 0 then some mx else none
          dark := (mf &&& mediaDark) != 0
          light := (mf &&& mediaLight) != 0
          hover := (mf &&& mediaHover) != 0
          requirements := req
          minHeight := if (emask &&& 1) != 0 then some minH else none
          maxHeight := if (emask &&& 2) != 0 then some maxH else none
          portrait := (emask &&& 4) != 0
          landscape := (emask &&& 8) != 0
          minAspect := if (emask &&& 16) != 0 then some minA else none
          maxAspect := if (emask &&& 32) != 0 then some maxA else none
          minStrict := (emask &&& 64) != 0
          maxStrict := (emask &&& 128) != 0
          minHeightStrict := (emask &&& 256) != 0
          maxHeightStrict := (emask &&& 512) != 0
          minAspectStrict := (emask &&& 1024) != 0
          maxAspectStrict := (emask &&& 2048) != 0
        }
        validateMedia media
        if scnt > 256 then throw (.lpcssError "@font-feature-values supports exceeds 256 instructions")
        let mut ops : Array NativeSupportsOp := Array.mkEmpty scnt
        for _ in [:scnt] do
          if off >= buf.size then throw (.lpcssError "truncated @font-feature-values supports op")
          let opcode := readU8 buf off
          off := off + 1
          if opcode == 1 then
            if off + 8 > buf.size then throw (.lpcssError "truncated @font-feature-values supports decl")
            let pi := readU32LE buf off
            let vi := readU32LE buf (off + 4)
            off := off + 8
            let prop ← lookupStr strings pi
            let value ← lookupStr strings vi
            ops := ops.push (.declaration prop value)
          else if opcode == 2 then ops := ops.push .negate
          else if opcode == 3 then ops := ops.push .conjunction
          else if opcode == 4 then ops := ops.push .disjunction
          else if opcode == 5 || opcode == 6 then
            if off + 4 > buf.size then throw (.lpcssError "truncated @font-feature-values supports raw")
            let ri := readU32LE buf off
            off := off + 4
            let raw ← lookupStr strings ri
            ops := ops.push (if opcode == 5 then .opaque raw else .generalEnclosed raw)
          else throw (.lpcssError s!"unknown @font-feature-values supports opcode {opcode}")
        match NativeSupportsOp.validate ops with
        | .error why => throw (.lpcssError why)
        | .ok _ => pure ()
        if off + 2 > buf.size then throw (.lpcssError "truncated @font-feature-values entry count")
        let ecnt := (readU16LE buf off).toNat
        off := off + 2
        if ecnt * 9 > buf.size - off then throw (.lpcssError "truncated @font-feature-values entries")
        let mut entries : Array NativeFontFeatureEntry := Array.mkEmpty ecnt
        for _ in [:ecnt] do
          let kind := readU8 buf off
          let ni := readU32LE buf (off + 1)
          let vi := readU32LE buf (off + 5)
          off := off + 9
          if kind < 1 || kind > 6 then throw (.lpcssError "invalid @font-feature-values entry kind")
          let name ← lookupStr strings ni
          let value ← lookupStr strings vi
          if name.isEmpty || value.isEmpty then throw (.lpcssError "empty @font-feature-values entry")
          entries := entries.push { kind, name, value }
        fontFeatureValues := fontFeatureValues.push { families, media, supports := ops, entries }
    if (extFlags &&& extFlagFontPaletteValues) != 0 then
      if off + 4 > buf.size then throw (.lpcssError "truncated @font-palette-values count")
      let fpvc := (readU32LE buf off).toNat
      off := off + 4
      if fpvc == 0 || fpvc * 41 > buf.size - off then
        throw (.lpcssError "invalid @font-palette-values count")
      for _ in [:fpvc] do
        if off + 39 > buf.size then throw (.lpcssError "truncated @font-palette-values header")
        let ni := readU32LE buf off
        let name ← lookupStr strings ni
        if !name.startsWith "--" || name.length < 3 then
          throw (.lpcssError "invalid @font-palette-values dashed-ident name")
        let mf := readU8 buf (off + 4)
        let mn := readF32LE buf (off + 5)
        let mx := readF32LE buf (off + 9)
        let req := readU32LE buf (off + 13)
        let emask := readU32LE buf (off + 17)
        let minH := readF32LE buf (off + 21)
        let maxH := readF32LE buf (off + 25)
        let minA := readF32LE buf (off + 29)
        let maxA := readF32LE buf (off + 33)
        let scnt := (readU16LE buf (off + 37)).toNat
        off := off + 39
        if (mf &&& ~~~0x1F) != 0 || (req &&& ~~~MediaRequirements.known) != 0 || (emask &&& ~~~0xFFF) != 0 then
          throw (.lpcssError "invalid @font-palette-values media flags")
        let media : MediaCond := {
          min := if (mf &&& mediaMin) != 0 then some mn else none
          max := if (mf &&& mediaMax) != 0 then some mx else none
          dark := (mf &&& mediaDark) != 0
          light := (mf &&& mediaLight) != 0
          hover := (mf &&& mediaHover) != 0
          requirements := req
          minHeight := if (emask &&& 1) != 0 then some minH else none
          maxHeight := if (emask &&& 2) != 0 then some maxH else none
          portrait := (emask &&& 4) != 0
          landscape := (emask &&& 8) != 0
          minAspect := if (emask &&& 16) != 0 then some minA else none
          maxAspect := if (emask &&& 32) != 0 then some maxA else none
          minStrict := (emask &&& 64) != 0
          maxStrict := (emask &&& 128) != 0
          minHeightStrict := (emask &&& 256) != 0
          maxHeightStrict := (emask &&& 512) != 0
          minAspectStrict := (emask &&& 1024) != 0
          maxAspectStrict := (emask &&& 2048) != 0
        }
        validateMedia media
        if scnt > 256 then throw (.lpcssError "@font-palette-values supports exceeds 256 instructions")
        let mut ops : Array NativeSupportsOp := Array.mkEmpty scnt
        for _ in [:scnt] do
          if off >= buf.size then throw (.lpcssError "truncated @font-palette-values supports op")
          let opcode := readU8 buf off
          off := off + 1
          if opcode == 1 then
            if off + 8 > buf.size then throw (.lpcssError "truncated @font-palette-values supports decl")
            let pi := readU32LE buf off
            let vi := readU32LE buf (off + 4)
            off := off + 8
            let prop ← lookupStr strings pi
            let value ← lookupStr strings vi
            ops := ops.push (.declaration prop value)
          else if opcode == 2 then ops := ops.push .negate
          else if opcode == 3 then ops := ops.push .conjunction
          else if opcode == 4 then ops := ops.push .disjunction
          else if opcode == 5 || opcode == 6 then
            if off + 4 > buf.size then throw (.lpcssError "truncated @font-palette-values supports raw")
            let ri := readU32LE buf off
            off := off + 4
            let raw ← lookupStr strings ri
            ops := ops.push (if opcode == 5 then .opaque raw else .generalEnclosed raw)
          else throw (.lpcssError s!"unknown @font-palette-values supports opcode {opcode}")
        match NativeSupportsOp.validate ops with
        | .error why => throw (.lpcssError why)
        | .ok _ => pure ()
        if off + 2 > buf.size then throw (.lpcssError "truncated @font-palette-values descriptor count")
        let dcnt := (readU16LE buf off).toNat
        off := off + 2
        if dcnt * 8 > buf.size - off then throw (.lpcssError "truncated @font-palette-values descriptors")
        let mut descs : Array NativeDecl := Array.mkEmpty dcnt
        for _ in [:dcnt] do
          let pi := readU32LE buf off
          let vi := readU32LE buf (off + 4)
          off := off + 8
          let prop ← lookupStr strings pi
          let value ← lookupStr strings vi
          if prop.isEmpty then throw (.lpcssError "empty @font-palette-values descriptor prop")
          descs := descs.push { prop, value, important := false }
        fontPaletteValues := fontPaletteValues.push { name, media, supports := ops, descriptors := descs }
    let sawViewTransition := rules.any (fun r =>
      NativeSelector.hasViewTransition r.chain ||
      r.scopes.any (fun sc => sc.rootBranches.any NativeSelector.hasViewTransition || sc.limitBranches.any NativeSelector.hasViewTransition))
    if (extFlags &&& extFlagViewTransition) != 0 then
      if off + 4 > buf.size then throw (.lpcssError "truncated @view-transition count")
      let vtc := (readU32LE buf off).toNat
      off := off + 4
      if vtc == 0 && !sawViewTransition then
        throw (.lpcssError "empty extFlagViewTransition section without view-transition selectors")
      if vtc * 37 > buf.size - off then throw (.lpcssError "impossible @view-transition count")
      viewTransitionRules := Array.mkEmpty vtc
      for _ in [:vtc] do
        if off + 35 > buf.size then throw (.lpcssError "truncated @view-transition header")
        let mf := readU8 buf off
        let mn := readF32LE buf (off + 1)
        let mx := readF32LE buf (off + 5)
        let req := readU32LE buf (off + 9)
        let emask := readU32LE buf (off + 13)
        let minH := readF32LE buf (off + 17)
        let maxH := readF32LE buf (off + 21)
        let minA := readF32LE buf (off + 25)
        let maxA := readF32LE buf (off + 29)
        let scnt := (readU16LE buf (off + 33)).toNat
        off := off + 35
        if (mf &&& ~~~0x1F) != 0 || (req &&& ~~~MediaRequirements.known) != 0 || (emask &&& ~~~0xFFF) != 0 then
          throw (.lpcssError "invalid @view-transition media flags")
        let media : MediaCond := {
          min := if (mf &&& mediaMin) != 0 then some mn else none
          max := if (mf &&& mediaMax) != 0 then some mx else none
          dark := (mf &&& mediaDark) != 0
          light := (mf &&& mediaLight) != 0
          hover := (mf &&& mediaHover) != 0
          requirements := req
          minHeight := if (emask &&& 1) != 0 then some minH else none
          maxHeight := if (emask &&& 2) != 0 then some maxH else none
          portrait := (emask &&& 4) != 0
          landscape := (emask &&& 8) != 0
          minAspect := if (emask &&& 16) != 0 then some minA else none
          maxAspect := if (emask &&& 32) != 0 then some maxA else none
          minStrict := (emask &&& 64) != 0
          maxStrict := (emask &&& 128) != 0
          minHeightStrict := (emask &&& 256) != 0
          maxHeightStrict := (emask &&& 512) != 0
          minAspectStrict := (emask &&& 1024) != 0
          maxAspectStrict := (emask &&& 2048) != 0
        }
        validateMedia media
        if scnt > 256 then throw (.lpcssError "@view-transition supports exceeds 256 instructions")
        let mut ops : Array NativeSupportsOp := Array.mkEmpty scnt
        for _ in [:scnt] do
          if off >= buf.size then throw (.lpcssError "truncated @view-transition supports op")
          let opcode := readU8 buf off
          off := off + 1
          if opcode == 1 then
            if off + 8 > buf.size then throw (.lpcssError "truncated @view-transition supports decl")
            let pi := readU32LE buf off
            let vi := readU32LE buf (off + 4)
            off := off + 8
            let prop ← lookupStr strings pi
            let value ← lookupStr strings vi
            ops := ops.push (.declaration prop value)
          else if opcode == 2 then ops := ops.push .negate
          else if opcode == 3 then ops := ops.push .conjunction
          else if opcode == 4 then ops := ops.push .disjunction
          else if opcode == 5 || opcode == 6 then
            if off + 4 > buf.size then throw (.lpcssError "truncated @view-transition supports raw")
            let ri := readU32LE buf off
            off := off + 4
            let raw ← lookupStr strings ri
            ops := ops.push (if opcode == 5 then .opaque raw else .generalEnclosed raw)
          else throw (.lpcssError s!"unknown @view-transition supports opcode {opcode}")
        match NativeSupportsOp.validate ops with
        | .error why => throw (.lpcssError why)
        | .ok _ => pure ()
        if off + 2 > buf.size then throw (.lpcssError "truncated @view-transition descriptor count")
        let dcnt := (readU16LE buf off).toNat
        off := off + 2
        if dcnt * 8 > buf.size - off then throw (.lpcssError "truncated @view-transition descriptors")
        let mut descs : Array NativeDecl := Array.mkEmpty dcnt
        for _ in [:dcnt] do
          let pi := readU32LE buf off
          let vi := readU32LE buf (off + 4)
          off := off + 8
          let prop ← lookupStr strings pi
          let value ← lookupStr strings vi
          if prop.isEmpty then throw (.lpcssError "empty @view-transition descriptor prop")
          descs := descs.push { prop, value, important := false }
        viewTransitionRules := viewTransitionRules.push { media, supports := ops, descriptors := descs }
    else if sawViewTransition then
      throw (.lpcssError "view-transition selector requires extFlagViewTransition")
    let sawLang := rules.any (fun r =>
      NativeSelector.hasLang r.chain ||
      r.scopes.any (fun sc => sc.rootBranches.any NativeSelector.hasLang || sc.limitBranches.any NativeSelector.hasLang))
    if sawLang != ((extFlags &&& extFlagLang) != 0) then
      throw (.lpcssError ":lang() selector / extFlagLang mismatch")

  if off != buf.size then
    throw (.lpcssError s!"{buf.size - off} trailing bytes")

  return {
    version := ver.toNat
    flags := flg.toNat
    rules
    keyframes
    strings
    registrations
    fontFaces
    counterStyles
    positionTries
    fontFeatureValues
    fontPaletteValues
    viewTransitionRules
  }

/-! ## Round-Trip Verifier (`verify`) -/

private partial def canonicalizeCompound (c : ChainCompound) : ChainCompound :=
  { c with
    attrs := c.attrs.map fun a =>
      if a.op > 0 then { a with val := some (a.val.getD "") } else { a with val := none }
    predicates := c.predicates.map fun p => { p with branches := p.branches.map fun b =>
      { b with chain := b.chain.map canonicalizeCompound } } }

private def canonicalizeScope (s : NativeScope) : NativeScope :=
  { rootBranches := s.rootBranches.map (fun ch => ch.map canonicalizeCompound)
    limitBranches := s.limitBranches.map (fun ch => ch.map canonicalizeCompound) }

private def optFloatEqF32 (a b : Option Float) : Bool :=
  match a, b with
  | none, none => true
  | some x, some y => Ffi.f32ToBits (Ffi.f32Round x) == Ffi.f32ToBits (Ffi.f32Round y)
  | _, _ => false

private def canonicalizeContainerOp : ContainerQueryOp → ContainerQueryOp
  | .atom a => .atom { a with value := Ffi.f32Round a.value }
  | op => op

private def rulesMatchCanonical (dec orig : NativeRule) : Bool :=
  dec.layerOrder == orig.layerOrder &&
  dec.sourceOrder == orig.sourceOrder &&
  dec.specificity == orig.specificity &&
  dec.media.dark == orig.media.dark &&
  dec.media.light == orig.media.light &&
  dec.media.hover == orig.media.hover &&
  dec.media.requirements == orig.media.requirements &&
  extendedMediaMask dec.media == extendedMediaMask orig.media &&
  optFloatEqF32 dec.media.minHeight orig.media.minHeight &&
  optFloatEqF32 dec.media.maxHeight orig.media.maxHeight &&
  optFloatEqF32 dec.media.minAspect orig.media.minAspect &&
  optFloatEqF32 dec.media.maxAspect orig.media.maxAspect &&
  optFloatEqF32 dec.media.min orig.media.min &&
  optFloatEqF32 dec.media.max orig.media.max &&
  dec.chain == orig.chain.map canonicalizeCompound &&
  dec.decls == orig.decls &&
  dec.supports == orig.supports &&
  dec.containers == orig.containers.map (fun q => { q with atoms := q.atoms.map fun a => { a with value := Ffi.f32Round a.value } }) &&
  dec.extContainers == orig.extContainers.map (fun g => { g with branches := g.branches.map fun b => { b with ops := b.ops.map canonicalizeContainerOp } }) &&
  dec.scopes == orig.scopes.map canonicalizeScope &&
  dec.isStartingStyle == orig.isStartingStyle

private def keyframesMatchCanonical (dec orig : NativeKeyframes) : Bool :=
  dec.name == orig.name &&
  dec.stops.size == orig.stops.size &&
  Id.run do
    for i in [0:dec.stops.size] do
      let ds := dec.stops[i]!
      let os := orig.stops[i]!
      if Ffi.f32ToBits ds.offset != Ffi.f32ToBits (Ffi.f32Round os.offset) || ds.decls != os.decls then
        return false
    return true

private def fontFacesMatchCanonical (dec orig : NativeFontFace) : Bool :=
  dec.media.dark == orig.media.dark &&
  dec.media.light == orig.media.light &&
  dec.media.hover == orig.media.hover &&
  dec.media.requirements == orig.media.requirements &&
  extendedMediaMask dec.media == extendedMediaMask orig.media &&
  optFloatEqF32 dec.media.minHeight orig.media.minHeight &&
  optFloatEqF32 dec.media.maxHeight orig.media.maxHeight &&
  optFloatEqF32 dec.media.minAspect orig.media.minAspect &&
  optFloatEqF32 dec.media.maxAspect orig.media.maxAspect &&
  optFloatEqF32 dec.media.min orig.media.min &&
  optFloatEqF32 dec.media.max orig.media.max &&
  dec.supports == orig.supports &&
  dec.descriptors == orig.descriptors.map (fun d => { d with important := false })

private def counterStylesMatchCanonical (dec orig : NativeCounterStyle) : Bool :=
  dec.name == orig.name &&
  dec.media.dark == orig.media.dark &&
  dec.media.light == orig.media.light &&
  dec.media.hover == orig.media.hover &&
  dec.media.requirements == orig.media.requirements &&
  extendedMediaMask dec.media == extendedMediaMask orig.media &&
  optFloatEqF32 dec.media.minHeight orig.media.minHeight &&
  optFloatEqF32 dec.media.maxHeight orig.media.maxHeight &&
  optFloatEqF32 dec.media.minAspect orig.media.minAspect &&
  optFloatEqF32 dec.media.maxAspect orig.media.maxAspect &&
  optFloatEqF32 dec.media.min orig.media.min &&
  optFloatEqF32 dec.media.max orig.media.max &&
  dec.supports == orig.supports &&
  dec.descriptors == orig.descriptors.map (fun d => { d with important := false })

private def positionTriesMatchCanonical (dec orig : NativePositionTry) : Bool :=
  dec.name == orig.name &&
  dec.media.dark == orig.media.dark &&
  dec.media.light == orig.media.light &&
  dec.media.hover == orig.media.hover &&
  dec.media.requirements == orig.media.requirements &&
  extendedMediaMask dec.media == extendedMediaMask orig.media &&
  optFloatEqF32 dec.media.minHeight orig.media.minHeight &&
  optFloatEqF32 dec.media.maxHeight orig.media.maxHeight &&
  optFloatEqF32 dec.media.minAspect orig.media.minAspect &&
  optFloatEqF32 dec.media.maxAspect orig.media.maxAspect &&
  optFloatEqF32 dec.media.min orig.media.min &&
  optFloatEqF32 dec.media.max orig.media.max &&
  dec.supports == orig.supports &&
  dec.descriptors == orig.descriptors.map (fun d => { d with important := false })

private def fontFeatureValuesMatchCanonical (dec orig : NativeFontFeatureValues) : Bool :=
  dec.families == orig.families &&
  dec.media.dark == orig.media.dark &&
  dec.media.light == orig.media.light &&
  dec.media.hover == orig.media.hover &&
  dec.media.requirements == orig.media.requirements &&
  extendedMediaMask dec.media == extendedMediaMask orig.media &&
  optFloatEqF32 dec.media.minHeight orig.media.minHeight &&
  optFloatEqF32 dec.media.maxHeight orig.media.maxHeight &&
  optFloatEqF32 dec.media.minAspect orig.media.minAspect &&
  optFloatEqF32 dec.media.maxAspect orig.media.maxAspect &&
  optFloatEqF32 dec.media.min orig.media.min &&
  optFloatEqF32 dec.media.max orig.media.max &&
  dec.supports == orig.supports &&
  dec.entries == orig.entries

private def fontPaletteValuesMatchCanonical (dec orig : NativeFontPaletteValues) : Bool :=
  dec.name == orig.name &&
  dec.media.dark == orig.media.dark &&
  dec.media.light == orig.media.light &&
  dec.media.hover == orig.media.hover &&
  dec.media.requirements == orig.media.requirements &&
  extendedMediaMask dec.media == extendedMediaMask orig.media &&
  optFloatEqF32 dec.media.minHeight orig.media.minHeight &&
  optFloatEqF32 dec.media.maxHeight orig.media.maxHeight &&
  optFloatEqF32 dec.media.minAspect orig.media.minAspect &&
  optFloatEqF32 dec.media.maxAspect orig.media.maxAspect &&
  optFloatEqF32 dec.media.min orig.media.min &&
  optFloatEqF32 dec.media.max orig.media.max &&
  dec.supports == orig.supports &&
  dec.descriptors == orig.descriptors.map (fun d => { d with important := false })

private def viewTransitionRulesMatchCanonical (dec orig : NativeViewTransitionRule) : Bool :=
  dec.media.dark == orig.media.dark &&
  dec.media.light == orig.media.light &&
  dec.media.hover == orig.media.hover &&
  dec.media.requirements == orig.media.requirements &&
  extendedMediaMask dec.media == extendedMediaMask orig.media &&
  optFloatEqF32 dec.media.minHeight orig.media.minHeight &&
  optFloatEqF32 dec.media.maxHeight orig.media.maxHeight &&
  optFloatEqF32 dec.media.minAspect orig.media.minAspect &&
  optFloatEqF32 dec.media.maxAspect orig.media.maxAspect &&
  optFloatEqF32 dec.media.min orig.media.min &&
  optFloatEqF32 dec.media.max orig.media.max &&
  dec.supports == orig.supports &&
  dec.descriptors == orig.descriptors.map (fun d => { d with important := false })

def verify (buf : ByteArray) (rules : Array NativeRule) (keyframes : Array NativeKeyframes := #[])
    (registrations : Array NativeRegistration := #[])
    (fontFaces : Array NativeFontFace := #[])
    (counterStyles : Array NativeCounterStyle := #[])
    (positionTries : Array NativePositionTry := #[])
    (fontFeatureValues : Array NativeFontFeatureValues := #[])
    (fontPaletteValues : Array NativeFontPaletteValues := #[])
    (viewTransitionRules : Array NativeViewTransitionRule := #[]) :
    Except CliError DecodedLpCss := do
  let d ← decode buf
  if d.rules.size != rules.size then
    throw (.lpcssError s!"rule count differs after round trip: {d.rules.size} vs {rules.size}")
  for k in [0:rules.size] do
    if !rulesMatchCanonical d.rules[k]! rules[k]! then
      throw (.lpcssError s!"rule {k} differs after round trip")
  if d.keyframes.size != keyframes.size then
    throw (.lpcssError s!"keyframes count differs after round trip: {d.keyframes.size} vs {keyframes.size}")
  for k in [0:keyframes.size] do
    if !keyframesMatchCanonical d.keyframes[k]! keyframes[k]! then
      throw (.lpcssError s!"keyframes {k} differs after round trip")
  if d.registrations != registrations then
    throw (.lpcssError "registrations differ after round trip")
  if d.fontFaces.size != fontFaces.size then
    throw (.lpcssError s!"fontFaces count differs after round trip: {d.fontFaces.size} vs {fontFaces.size}")
  for k in [0:fontFaces.size] do
    if !fontFacesMatchCanonical d.fontFaces[k]! fontFaces[k]! then
      throw (.lpcssError s!"fontFace {k} differs after round trip")
  if d.counterStyles.size != counterStyles.size then
    throw (.lpcssError s!"counterStyles count differs after round trip: {d.counterStyles.size} vs {counterStyles.size}")
  for k in [0:counterStyles.size] do
    if !counterStylesMatchCanonical d.counterStyles[k]! counterStyles[k]! then
      throw (.lpcssError s!"counterStyle {k} differs after round trip")
  if d.positionTries.size != positionTries.size then
    throw (.lpcssError s!"positionTries count differs after round trip: {d.positionTries.size} vs {positionTries.size}")
  for k in [0:positionTries.size] do
    if !positionTriesMatchCanonical d.positionTries[k]! positionTries[k]! then
      throw (.lpcssError s!"positionTry {k} differs after round trip")
  if d.fontFeatureValues.size != fontFeatureValues.size then
    throw (.lpcssError s!"fontFeatureValues count differs after round trip: {d.fontFeatureValues.size} vs {fontFeatureValues.size}")
  for k in [0:fontFeatureValues.size] do
    if !fontFeatureValuesMatchCanonical d.fontFeatureValues[k]! fontFeatureValues[k]! then
      throw (.lpcssError s!"fontFeatureValue {k} differs after round trip")
  if d.fontPaletteValues.size != fontPaletteValues.size then
    throw (.lpcssError s!"fontPaletteValues count differs after round trip: {d.fontPaletteValues.size} vs {fontPaletteValues.size}")
  for k in [0:fontPaletteValues.size] do
    if !fontPaletteValuesMatchCanonical d.fontPaletteValues[k]! fontPaletteValues[k]! then
      throw (.lpcssError s!"fontPaletteValue {k} differs after round trip")
  if d.viewTransitionRules.size != viewTransitionRules.size then
    throw (.lpcssError s!"viewTransitionRules count differs after round trip: {d.viewTransitionRules.size} vs {viewTransitionRules.size}")
  for k in [0:viewTransitionRules.size] do
    if !viewTransitionRulesMatchCanonical d.viewTransitionRules[k]! viewTransitionRules[k]! then
      throw (.lpcssError s!"viewTransitionRule {k} differs after round trip")
  let reencoded ← encode d.rules d.keyframes d.registrations d.fontFaces d.counterStyles d.positionTries d.fontFeatureValues d.fontPaletteValues d.viewTransitionRules
  if reencoded != buf then
    throw (.lpcssError "re-encoding decoded model is not byte-identical")
  let reencodedOrig ← encode rules keyframes registrations fontFaces counterStyles positionTries fontFeatureValues fontPaletteValues viewTransitionRules
  if reencodedOrig != buf then
    throw (.lpcssError "re-encoding compiler model is not byte-identical")
  return d

/-! ## Disk I/O (`write`, `read`) & JSON Inspector (`inspect`) -/

def write (path : System.FilePath) (rules : Array NativeRule)
    (keyframes : Array NativeKeyframes := #[])
    (registrations : Array NativeRegistration := #[])
    (fontFaces : Array NativeFontFace := #[])
    (counterStyles : Array NativeCounterStyle := #[])
    (positionTries : Array NativePositionTry := #[])
    (fontFeatureValues : Array NativeFontFeatureValues := #[])
    (fontPaletteValues : Array NativeFontPaletteValues := #[])
    (viewTransitionRules : Array NativeViewTransitionRule := #[]) : IO (Except CliError DecodedLpCss) := do
  match encode rules keyframes registrations fontFaces counterStyles positionTries fontFeatureValues fontPaletteValues viewTransitionRules with
  | .error e => return .error e
  | .ok buf =>
    match verify buf rules keyframes registrations fontFaces counterStyles positionTries fontFeatureValues fontPaletteValues viewTransitionRules with
    | .error e => return .error e
    | .ok dec =>
      try
        if let some par := path.parent then
          IO.FS.createDirAll par
        IO.FS.writeBinFile path buf
        return .ok dec
      catch e =>
        return .error (.lpcssError e.toString)

def read (path : System.FilePath) : IO (Except CliError DecodedLpCss) := do
  try
    let buf ← IO.FS.readBinFile path
    return decode buf
  catch e =>
    return .error (.lpcssError e.toString)

private def floatToJson (x : Float) : Lean.Json :=
  Lean.toJson x

private def declToJson (d : NativeDecl) : Lean.Json :=
  .arr #[.str d.prop, .str d.value, .num (if d.important then 1 else 0)]

def supportsOpToJson : NativeSupportsOp → Lean.Json
  | .declaration property value => Lean.Json.mkObj [("opcode", .num 1), ("property", .str property), ("value", .str value)]
  | .negate => Lean.Json.mkObj [("opcode", .num 2)]
  | .conjunction => Lean.Json.mkObj [("opcode", .num 3)]
  | .disjunction => Lean.Json.mkObj [("opcode", .num 4)]
  | .opaque raw => Lean.Json.mkObj [("opcode", .num 5), ("raw", .str raw), ("evaluation", .str "unknown")]
  | .generalEnclosed raw => Lean.Json.mkObj [("opcode", .num 6), ("raw", .str raw), ("evaluation", .str "false")]

/-- Recursive selector JSON retains the legacy attribute triple and adds
    parallel attribute metadata plus independent predicate branch chains. -/
partial def selectorCompoundToJson (c : ChainCompound) : Lean.Json :=
  let attrsJson := c.attrs.map fun a =>
    .arr #[.str a.name, .num a.op.toNat, if a.op > 0 then .str (a.val.getD "") else .null]
  let baseFields : List (String × Lean.Json) := [
    ("comb", .num c.combinator.toNat),
    ("combinator", .num c.combinator.toNat),
    ("tag", .num c.tag.toNat),
    ("pseudo", .num c.pseudo.toNat),
    ("classes", .arr (c.classes.map .str)),
    ("attrs", .arr attrsJson),
    ("attrFlags", .arr (c.attrs.map fun a => .num a.flags.toNat)),
    ("attrNamespaces", .arr (c.attrs.map fun a => .num a.namespaceId.toNat)),
    ("tests", .arr (c.tests.map fun t => Lean.Json.mkObj [
      ("kind", .num t.kind.toNat), ("negated", .bool t.negated),
      ("a", Lean.toJson t.a), ("b", Lean.toJson t.b)])),
    ("predicates", .arr (c.predicates.map fun p =>
      let pf : List (String × Lean.Json) := [
        ("kind", .num p.kind.toNat),
        ("branches", .arr (p.branches.map fun b => Lean.Json.mkObj [
          ("leadingCombinator", .num b.leadingCombinator.toNat),
          ("chain", .arr (b.chain.map selectorCompoundToJson))]))
      ]
      Lean.Json.mkObj (if p.vtTypes.isEmpty then pf else pf ++ [("vtTypes", .arr (p.vtTypes.map .str))])))
  ]
  let extFields :=
    (if c.extPseudo != 0 then [("extPseudo", .num c.extPseudo.toNat)] else []) ++
    (match c.vtName with | some nm => [("vtName", .str nm)] | none => []) ++
    (if c.vtClasses.isEmpty then [] else [("vtClasses", .arr (c.vtClasses.map .str))])
  Lean.Json.mkObj (baseFields ++ extFields)

def extendedMediaJsonFields (m : MediaCond) : List (String × Lean.Json) := [
  ("extendedMediaFlags", .num (extendedMediaMask m).toNat),
  ("minHeightPx", floatToJson (Ffi.f32Round (m.minHeight.getD 0))),
  ("maxHeightPx", floatToJson (Ffi.f32Round (m.maxHeight.getD 0))),
  ("minAspectRatio", floatToJson (Ffi.f32Round (m.minAspect.getD 0))),
  ("maxAspectRatio", floatToJson (Ffi.f32Round (m.maxAspect.getD 0))) ]

def containerQueryToJson (q : ContainerQuery) : Lean.Json :=
  Lean.Json.mkObj [
    ("name", match q.name with | some n => .str n | none => .null),
    ("atoms", .arr (q.atoms.map fun a => Lean.Json.mkObj [
      ("axis", .num a.axis.toNat), ("op", .num a.op.toNat), ("unit", .num a.unit.toNat),
      ("value", floatToJson (Ffi.f32Round a.value))])) ]

def containerQueryOpToJson : ContainerQueryOp → Lean.Json
  | .atom a => Lean.Json.mkObj [
      ("opcode", .num 1), ("axis", .num a.axis.toNat), ("op", .num a.op.toNat),
      ("unit", .num a.unit.toNat), ("value", floatToJson (Ffi.f32Round a.value))]
  | .negate => Lean.Json.mkObj [("opcode", .num 2)]
  | .conjunction => Lean.Json.mkObj [("opcode", .num 3)]
  | .disjunction => Lean.Json.mkObj [("opcode", .num 4)]
  | .styleAtom prop val => Lean.Json.mkObj [
      ("opcode", .num 5), ("property", .str prop),
      ("value", match val with | some v => .str v | none => .null)]
  | .scrollStateAtom feat val => Lean.Json.mkObj [
      ("opcode", .num 6), ("feature", .num feat.toNat), ("value", .num val.toNat)]

def containerQueryGroupToJson (g : ContainerQueryGroup) : Lean.Json :=
  Lean.Json.mkObj [
    ("branches", .arr (g.branches.map fun b => Lean.Json.mkObj [
      ("name", match b.name with | some n => .str n | none => .null),
      ("ops", .arr (b.ops.map containerQueryOpToJson))])) ]

def scopeToJson (s : NativeScope) : Lean.Json :=
  Lean.Json.mkObj [
    ("roots", .arr (s.rootBranches.map fun ch => .arr (ch.map selectorCompoundToJson))),
    ("limits", .arr (s.limitBranches.map fun ch => .arr (ch.map selectorCompoundToJson)))
  ]

/-- Present only for container/scope-conditioned rules, so existing sidecars stay byte-stable. -/
def containersJsonFields (r : NativeRule) : List (String × Lean.Json) :=
  (if r.containers.isEmpty then [] else [("containers", .arr (r.containers.map containerQueryToJson))]) ++
  (if r.extContainers.isEmpty then [] else [("extContainers", .arr (r.extContainers.map containerQueryGroupToJson))]) ++
  (if r.scopes.isEmpty then [] else [("scopes", .arr (r.scopes.map scopeToJson))])

private def ruleToJson (r : NativeRule) : Lean.Json :=
  let mf := mediaFlags r.media
  let mn := r.media.min.map Ffi.f32Round |>.getD 0.0
  let mx := r.media.max.map Ffi.f32Round |>.getD 0.0
  let chainJson := r.chain.map selectorCompoundToJson
  Lean.Json.mkObj ([
    ("layerOrder", .num r.layerOrder.toNat),
    ("sourceOrder", .num r.sourceOrder.toNat),
    ("specificity", .num r.specificity.toNat),
    ("mediaFlags", .num mf.toNat),
    ("mediaRequirements", .num r.media.requirements.toNat),
    ("supports", .arr (r.supports.map supportsOpToJson)),
    ("minWidthPx", floatToJson mn),
    ("maxWidthPx", floatToJson mx),
    ("chain", .arr chainJson),
    ("decls", .arr (r.decls.map declToJson))
  ] ++ extendedMediaJsonFields r.media ++ containersJsonFields r)

private def keyframesToJson (kf : NativeKeyframes) : Lean.Json :=
  let stopsJson := kf.stops.map fun s =>
    Lean.Json.mkObj [
      ("offset", floatToJson (Ffi.f32Round s.offset)),
      ("decls", .arr (s.decls.map declToJson))
    ]
  Lean.Json.mkObj [
    ("name", .str kf.name),
    ("stops", .arr stopsJson)
  ]

def registrationToJson (r : NativeRegistration) : Lean.Json :=
  Lean.Json.mkObj [
      ("name", .str r.name), ("syntax", .str r.syntax),
      ("inherits", .bool r.inherits),
      ("initialValue", r.initialValue.map .str |>.getD .null),
      ("descriptors", r.descriptors.map (fun ds => .arr (ds.map declToJson)) |>.getD .null)]

def fontFaceToJson (ff : NativeFontFace) : Lean.Json :=
  let mf := mediaFlags ff.media
  let mn := ff.media.min.map Ffi.f32Round |>.getD 0.0
  let mx := ff.media.max.map Ffi.f32Round |>.getD 0.0
  Lean.Json.mkObj ([
    ("mediaFlags", .num mf.toNat),
    ("mediaRequirements", .num ff.media.requirements.toNat),
    ("minWidthPx", floatToJson mn),
    ("maxWidthPx", floatToJson mx),
    ("supports", .arr (ff.supports.map supportsOpToJson)),
    ("descriptors", .arr (ff.descriptors.map declToJson))
  ] ++ extendedMediaJsonFields ff.media)

def counterStyleToJson (cs : NativeCounterStyle) : Lean.Json :=
  let mf := mediaFlags cs.media
  let mn := cs.media.min.map Ffi.f32Round |>.getD 0.0
  let mx := cs.media.max.map Ffi.f32Round |>.getD 0.0
  Lean.Json.mkObj ([
    ("name", .str cs.name),
    ("mediaFlags", .num mf.toNat),
    ("mediaRequirements", .num cs.media.requirements.toNat),
    ("minWidthPx", floatToJson mn),
    ("maxWidthPx", floatToJson mx),
    ("supports", .arr (cs.supports.map supportsOpToJson)),
    ("descriptors", .arr (cs.descriptors.map declToJson))
  ] ++ extendedMediaJsonFields cs.media)

def positionTryToJson (pt : NativePositionTry) : Lean.Json :=
  let mf := mediaFlags pt.media
  let mn := pt.media.min.map Ffi.f32Round |>.getD 0.0
  let mx := pt.media.max.map Ffi.f32Round |>.getD 0.0
  Lean.Json.mkObj ([
    ("name", .str pt.name),
    ("mediaFlags", .num mf.toNat),
    ("mediaRequirements", .num pt.media.requirements.toNat),
    ("minWidthPx", floatToJson mn),
    ("maxWidthPx", floatToJson mx),
    ("supports", .arr (pt.supports.map supportsOpToJson)),
    ("descriptors", .arr (pt.descriptors.map declToJson))
  ] ++ extendedMediaJsonFields pt.media)

def fontFeatureEntryToJson (e : NativeFontFeatureEntry) : Lean.Json :=
  Lean.Json.mkObj [
    ("kind", .num e.kind.toNat),
    ("name", .str e.name),
    ("value", .str e.value)
  ]

def fontFeatureValuesToJson (ffv : NativeFontFeatureValues) : Lean.Json :=
  let mf := mediaFlags ffv.media
  let mn := ffv.media.min.map Ffi.f32Round |>.getD 0.0
  let mx := ffv.media.max.map Ffi.f32Round |>.getD 0.0
  Lean.Json.mkObj ([
    ("families", .str ffv.families),
    ("mediaFlags", .num mf.toNat),
    ("mediaRequirements", .num ffv.media.requirements.toNat),
    ("minWidthPx", floatToJson mn),
    ("maxWidthPx", floatToJson mx),
    ("supports", .arr (ffv.supports.map supportsOpToJson)),
    ("entries", .arr (ffv.entries.map fontFeatureEntryToJson))
  ] ++ extendedMediaJsonFields ffv.media)

def fontPaletteValuesToJson (fpv : NativeFontPaletteValues) : Lean.Json :=
  let mf := mediaFlags fpv.media
  let mn := fpv.media.min.map Ffi.f32Round |>.getD 0.0
  let mx := fpv.media.max.map Ffi.f32Round |>.getD 0.0
  Lean.Json.mkObj ([
    ("name", .str fpv.name),
    ("mediaFlags", .num mf.toNat),
    ("mediaRequirements", .num fpv.media.requirements.toNat),
    ("minWidthPx", floatToJson mn),
    ("maxWidthPx", floatToJson mx),
    ("supports", .arr (fpv.supports.map supportsOpToJson)),
    ("descriptors", .arr (fpv.descriptors.map declToJson))
  ] ++ extendedMediaJsonFields fpv.media)

def viewTransitionRuleToJson (vt : NativeViewTransitionRule) : Lean.Json :=
  let mf := mediaFlags vt.media
  let mn := vt.media.min.map Ffi.f32Round |>.getD 0.0
  let mx := vt.media.max.map Ffi.f32Round |>.getD 0.0
  Lean.Json.mkObj ([
    ("mediaFlags", .num mf.toNat),
    ("mediaRequirements", .num vt.media.requirements.toNat),
    ("minWidthPx", floatToJson mn),
    ("maxWidthPx", floatToJson mx),
    ("supports", .arr (vt.supports.map supportsOpToJson)),
    ("descriptors", .arr (vt.descriptors.map declToJson))
  ] ++ extendedMediaJsonFields vt.media)

def inspectBytes (buf : ByteArray) : Except CliError Lean.Json := do
  let d ← decode buf
  let headerObj := Lean.Json.mkObj [
    ("magic", .str "LPCS"),
    ("version", .num d.version),
    ("flags", .num d.flags),
    ("stringCount", .num d.strings.size),
    ("ruleCount", .num d.rules.size),
    ("keyframesCount", .num d.keyframes.size),
    ("reserved", .num d.registrations.size)
  ]
  return Lean.Json.mkObj [
    ("version", .num d.version),
    ("flags", .num d.flags),
    ("byte_length", .num buf.size),
    ("string_count", .num d.strings.size),
    ("rule_count", .num d.rules.size),
    ("keyframes_count", .num d.keyframes.size),
    ("font_faces_count", .num d.fontFaces.size),
    ("counter_styles_count", .num d.counterStyles.size),
    ("position_tries_count", .num d.positionTries.size),
    ("font_feature_values_count", .num d.fontFeatureValues.size),
    ("font_palette_values_count", .num d.fontPaletteValues.size),
    ("view_transition_rules_count", .num d.viewTransitionRules.size),
    ("header", headerObj),
    ("strings", .arr (d.strings.map .str)),
    ("rules", .arr (d.rules.map ruleToJson)),
    ("keyframes", .arr (d.keyframes.map keyframesToJson)),
    ("registrations", .arr (d.registrations.map registrationToJson)),
    ("font_faces", .arr (d.fontFaces.map fontFaceToJson)),
    ("counter_styles", .arr (d.counterStyles.map counterStyleToJson)),
    ("position_tries", .arr (d.positionTries.map positionTryToJson)),
    ("font_feature_values", .arr (d.fontFeatureValues.map fontFeatureValuesToJson)),
    ("font_palette_values", .arr (d.fontPaletteValues.map fontPaletteValuesToJson)),
    ("view_transition_rules", .arr (d.viewTransitionRules.map viewTransitionRuleToJson))
  ]

def inspect (path : System.FilePath) : IO (Except CliError Lean.Json) := do
  try
    let buf ← IO.FS.readBinFile path
    return inspectBytes buf
  catch e =>
    return .error (.lpcssError e.toString)

end LakeportCli.LpCss
