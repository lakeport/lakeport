import Std.Data.HashMap
import Std.Data.HashSet
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.WasmCache
import LakeportCli.SizeReport

namespace LakeportCli.WasmSplit

/-! ## Progressive Hydration Manifest & Real Binaryen `wasm-split` Code-Splitting

Implements real Binaryen `wasm-split` multi-chunk emission and deterministic
`dist/web/hydration-manifest.json` generation:
- Inspects the linked Wasm module (imports, exports, defined functions, `name` section,
  and `.symbols` map) together with the Lean module dependency DAG (`moduleOrder`, `moduleDeps`).
- When splitting is enabled (`--split`, `[lakeport.web].split = true`, or multi-route deferred
  config when `--no-split` is not set) and Binaryen `wasm-split` is available:
  - Computes the deferred function set (excluding runtime exports, initializers, and C host glue).
  - Invokes `wasm-split --split --split-funcs=@...` with Emscripten/Lean EH flags
    (`--enable-exception-handling --enable-sign-ext --enable-mutable-globals`),
    `--placeholder-namespace=lakeport_placeholders`, `--import-namespace=lakeport_primary`,
    `--export-prefix=lp_split_`, and `--placeholdermap`.
  - Emits real `wasm/core.wasm`, `wasm/chunk-deferred.wasm`, and `wasm/core.wasm.placeholders`
    (plus pre-compressed `.gz` / `.br` variants) with exact SHA-256 digests and sizes recorded in
    `hydration-manifest.json` (`"splitting_mode": "wasm-split-deferred"`).
- Falls back cleanly and honestly to `"splitting_mode": "eager-core"` when single-route without
  `--split`, explicitly disabled via `--no-split`, or when `wasm-split` is absent. -/

structure RouteHydrationEntry where
  route : String
  htmlFile : String
  staticOnly : Bool
  strategy : String -- "eager" | "visible" | "interaction" | "idle" | "static-only"
  deriving Repr, Inhabited

structure SplitOptions where
  /-- `some true` forces splitting (`--split`), `some false` disables (`--no-split`), `none` = auto. -/
  splitOverride : Option Bool := none
  /-- Explicitly deferred Lean module names (from `[lakeport.web].deferredModules`). -/
  deferredModules : Array String := #[]
  /-- Explicitly deferred route paths (from `[lakeport.web].deferredRoutes`). -/
  deferredRoutes : Array String := #[]
  /-- Optional explicit Binaryen function IDs/names to split (primarily for deterministic testing). -/
  explicitSplitFuncs : Array String := #[]
  /-- When true, also validates emitted primary + secondary chunks with Node `WebAssembly.compile`. -/
  verifyWithNode : Bool := false
  /-- Host epoch `[owner, lifetime, reload]` for core-only full `mount()` startup verification. -/
  hostEpoch : Array Nat := #[42, 1, 1]
  deriving Repr, Inhabited

structure WasmFuncTable where
  numFuncImports : Nat
  numDefinedFuncs : Nat
  exportedFuncIdxs : Std.HashSet Nat
  coreExportedFuncIdxs : Std.HashSet Nat := {}
  exportedFuncNames : Std.HashMap Nat String := {}
  nameSectionFuncs : Std.HashMap Nat String
  symbolMapFuncs : Std.HashMap Nat String
  hasNameSection : Bool
  startFuncIdx : Option Nat := none
  elemFuncIdxs : Std.HashSet Nat := {}
  elemSlotFuncs : Std.HashMap Nat Nat := {}
  dataSlotFuncIdxs : Std.HashSet Nat := {}
  closureDataSlotFuncIdxs : Std.HashSet Nat := {}
  globalFuncRefs : Std.HashSet Nat := {}
  directCalls : Std.HashMap Nat (Array Nat) := {}
  indirectSlotCalls : Std.HashMap Nat (Array Nat) := {}
  callGraphComplete : Bool := false
  deriving Inhabited

structure SplitExecutionResult where
  coreWasmPath : System.FilePath
  deferredWasmPath : System.FilePath
  placeholderMapPath : System.FilePath
  placeholderCount : Nat
  splitFuncCount : Nat
  deferredModules : Array String
  nodeVerified : Bool
  argv : Array String
  loadingMode : String := "verified-eager-joint"
  progressiveAdmitted : Bool := false
  deriving Repr, Inhabited

private def readUleb128 (bs : ByteArray) (pos0 : Nat) : Nat × Nat := Id.run do
  let mut result : Nat := 0
  let mut shift : Nat := 0
  let mut pos := pos0
  while pos < bs.size do
    let b := (bs.get! pos).toNat
    pos := pos + 1
    result := result ||| ((b &&& 0x7f) <<< shift)
    if (b &&& 0x80) == 0 then break
    shift := shift + 7
    if shift >= 63 then break
  return (result, pos)

private def readSleb128 (bs : ByteArray) (pos0 secEnd : Nat) : (Int × Nat × Bool) := Id.run do
  let mut result : Nat := 0
  let mut shift : Nat := 0
  let mut pos := pos0
  let mut count : Nat := 0
  let mut lastByte : Nat := 0
  let mut terminated := false
  while pos < secEnd && count < 10 do
    let b := (bs.get! pos).toNat
    pos := pos + 1
    count := count + 1
    lastByte := b
    result := result ||| ((b &&& 0x7f) <<< shift)
    shift := shift + 7
    if (b &&& 0x80) == 0 then
      terminated := true
      break
  if !terminated then
    return (0, pos, false)
  if shift < 64 && (lastByte &&& 0x40) != 0 then
    let signBit : Int := Int.ofNat (1 <<< shift)
    return (Int.ofNat result - signBit, pos, true)
  else
    return (Int.ofNat result, pos, true)

private def skipSleb128 (bs : ByteArray) (pos0 secEnd : Nat) : Nat :=
  (readSleb128 bs pos0 secEnd).2.1

private def skipBlockType (bs : ByteArray) (pos0 secEnd : Nat) : Nat :=
  if pos0 >= secEnd then secEnd
  else
    let b := (bs.get! pos0).toNat
    if b == 0x40 || b == 0x7f || b == 0x7e || b == 0x7d || b == 0x7c || b == 0x7b || b == 0x70 || b == 0x6f then
      pos0 + 1
    else
      skipSleb128 bs pos0 secEnd

private def readWasmStr (bs : ByteArray) (pos0 : Nat) : String × Nat :=
  let (len, p1) := readUleb128 bs pos0
  let p2 := min bs.size (p1 + len)
  ((String.fromUTF8? (bs.extract p1 p2)).getD "", p2)

private def parseConstExprRefs (bs : ByteArray) (pos0 secEnd : Nat) : (Array Nat × Nat × Bool) := Id.run do
  let mut pos := pos0
  let mut refs : Array Nat := #[]
  let mut ok := false
  while pos < secEnd do
    let op := (bs.get! pos).toNat
    pos := pos + 1
    if op == 0x0b then
      ok := true
      break
    else if op == 0x41 || op == 0x42 then
      pos := skipSleb128 bs pos secEnd
    else if op == 0x43 then
      pos := min secEnd (pos + 4)
    else if op == 0x44 then
      pos := min secEnd (pos + 8)
    else if op == 0x23 then
      let (_, p1) := readUleb128 bs pos; pos := min secEnd p1
    else if op == 0xd0 then
      pos := skipSleb128 bs pos secEnd
    else if op == 0xd2 then
      let (fIdx, p1) := readUleb128 bs pos
      refs := refs.push fIdx
      pos := min secEnd p1
    else if op == 0x6a || op == 0x6b || op == 0x6c || op == 0x7c || op == 0x7d || op == 0x7e then
      pure ()
    else if op == 0xfd then
      let (subOp, p1) := readUleb128 bs pos
      pos := min secEnd p1
      if subOp == 12 then
        pos := min secEnd (pos + 16)
      else
        return (refs, secEnd, false)
    else
      return (refs, secEnd, false)
  return (refs, pos, ok)

private def parseConstI32Offset (bs : ByteArray) (pos0 secEnd : Nat) : (Option Nat × Array Nat × Nat × Bool) :=
  if pos0 < secEnd && (bs.get! pos0).toNat == 0x41 then
    let (val, p1, okSleb) := readSleb128 bs (pos0 + 1) secEnd
    if okSleb && p1 < secEnd && (bs.get! p1).toNat == 0x0b then
      (if val >= 0 then some val.toNat else none, #[], p1 + 1, true)
    else
      let (refs, pEnd, ok) := parseConstExprRefs bs pos0 secEnd
      (none, refs, pEnd, ok)
  else
    let (refs, pEnd, ok) := parseConstExprRefs bs pos0 secEnd
    (none, refs, pEnd, ok)

private def parseElemItemFuncOpt (bs : ByteArray) (pos0 secEnd : Nat) : (Option (Option Nat) × Array Nat × Nat × Bool) :=
  if pos0 < secEnd && (bs.get! pos0).toNat == 0xd2 then
    let (fIdx, p1) := readUleb128 bs (pos0 + 1)
    if p1 < secEnd && (bs.get! p1).toNat == 0x0b then
      (some (some fIdx), #[fIdx], p1 + 1, true)
    else
      let (refs, pEnd, ok) := parseConstExprRefs bs pos0 secEnd
      (none, refs, pEnd, ok)
  else if pos0 < secEnd && (bs.get! pos0).toNat == 0xd0 then
    let (_, p1, okSleb) := readSleb128 bs (pos0 + 1) secEnd
    if okSleb && p1 < secEnd && (bs.get! p1).toNat == 0x0b then
      (some none, #[], p1 + 1, true)
    else
      let (refs, pEnd, ok) := parseConstExprRefs bs pos0 secEnd
      (none, refs, pEnd, ok)
  else
    let (refs, pEnd, ok) := parseConstExprRefs bs pos0 secEnd
    (none, refs, pEnd, ok)

private def parseElementSection (bs : ByteArray) (secStart secEnd : Nat) :
    (Std.HashSet Nat × Std.HashMap Nat Nat × Bool) := Id.run do
  let mut elemFuncs : Std.HashSet Nat := {}
  let mut slotMap : Std.HashMap Nat Nat := {}
  let (cnt, p0) := readUleb128 bs secStart
  let mut pos := p0
  let mut complete := true
  for _ in [0:cnt] do
    if pos >= secEnd then
      complete := false
      break
    let (flags, p1) := readUleb128 bs pos
    pos := p1
    if flags == 0 then
      let (offOpt, exprRefs, p2, ok) := parseConstI32Offset bs pos secEnd
      if !ok then complete := false; break
      for r in exprRefs do elemFuncs := elemFuncs.insert r
      if offOpt.isNone then complete := false
      pos := p2
      let (n, p3) := readUleb128 bs pos
      pos := p3
      for j in [0:n] do
        if pos >= secEnd then complete := false; break
        let (fIdx, p4) := readUleb128 bs pos
        elemFuncs := elemFuncs.insert fIdx
        if let some baseOff := offOpt then
          slotMap := slotMap.insert (baseOff + j) fIdx
        pos := p4
    else if flags == 1 || flags == 3 then
      if pos >= secEnd then complete := false; break
      pos := pos + 1 -- elemkind
      let (n, p2) := readUleb128 bs pos
      pos := p2
      if n > 0 && flags == 1 then complete := false
      for _ in [0:n] do
        if pos >= secEnd then complete := false; break
        let (fIdx, p3) := readUleb128 bs pos
        elemFuncs := elemFuncs.insert fIdx
        pos := p3
    else if flags == 2 then
      let (tblIdx, p2) := readUleb128 bs pos -- tableidx
      let (offOpt, exprRefs, p3, ok) := parseConstI32Offset bs p2 secEnd
      if !ok then complete := false; break
      for r in exprRefs do elemFuncs := elemFuncs.insert r
      if tblIdx != 0 || offOpt.isNone then complete := false
      pos := p3
      if pos >= secEnd then complete := false; break
      let elemKind := (bs.get! pos).toNat
      if elemKind != 0 then complete := false
      pos := pos + 1 -- elemkind
      let (n, p4) := readUleb128 bs pos
      pos := p4
      for j in [0:n] do
        if pos >= secEnd then complete := false; break
        let (fIdx, p5) := readUleb128 bs pos
        elemFuncs := elemFuncs.insert fIdx
        if tblIdx == 0 then
          if let some baseOff := offOpt then
            slotMap := slotMap.insert (baseOff + j) fIdx
        pos := p5
    else if flags == 4 then
      let (offOpt, exprRefs, p2, ok) := parseConstI32Offset bs pos secEnd
      if !ok then complete := false; break
      for r in exprRefs do elemFuncs := elemFuncs.insert r
      if offOpt.isNone then complete := false
      pos := p2
      let (n, p3) := readUleb128 bs pos
      pos := p3
      for j in [0:n] do
        let (itemOpt, itemRefs, p4, ok2) := parseElemItemFuncOpt bs pos secEnd
        if !ok2 then complete := false; break
        for r in itemRefs do elemFuncs := elemFuncs.insert r
        match offOpt, itemOpt with
        | some baseOff, some (some fIdx) => slotMap := slotMap.insert (baseOff + j) fIdx
        | some _, some none => pure ()
        | _, _ => complete := false
        pos := p4
    else if flags == 5 || flags == 7 then
      if pos >= secEnd then complete := false; break
      pos := pos + 1 -- reftype
      let (n, p2) := readUleb128 bs pos
      pos := p2
      if n > 0 && flags == 5 then complete := false
      for _ in [0:n] do
        let (itemRefs, p3, ok2) := parseConstExprRefs bs pos secEnd
        if !ok2 then complete := false; break
        for r in itemRefs do elemFuncs := elemFuncs.insert r
        pos := p3
    else if flags == 6 then
      let (tblIdx, p2) := readUleb128 bs pos -- tableidx
      let (offOpt, exprRefs, p3, ok) := parseConstI32Offset bs p2 secEnd
      if !ok then complete := false; break
      for r in exprRefs do elemFuncs := elemFuncs.insert r
      if tblIdx != 0 || offOpt.isNone then complete := false
      pos := p3
      if pos >= secEnd then complete := false; break
      pos := pos + 1 -- reftype
      let (n, p4) := readUleb128 bs pos
      pos := p4
      for j in [0:n] do
        let (itemOpt, itemRefs, p5, ok2) := parseElemItemFuncOpt bs pos secEnd
        if !ok2 then complete := false; break
        for r in itemRefs do elemFuncs := elemFuncs.insert r
        match offOpt, itemOpt with
        | some baseOff, some (some fIdx) =>
          if tblIdx == 0 then slotMap := slotMap.insert (baseOff + j) fIdx
        | some _, some none => pure ()
        | _, _ => complete := false
        pos := p5
    else
      complete := false
      break
  return (elemFuncs, slotMap, complete)

private def parseGlobalSection (bs : ByteArray) (secStart secEnd : Nat) :
    (Array Nat × Std.HashSet Nat × Bool) := Id.run do
  let mut constInts : Array Nat := #[]
  let mut funcRefs : Std.HashSet Nat := {}
  let (cnt, p0) := readUleb128 bs secStart
  let mut pos := p0
  let mut complete := true
  for _ in [0:cnt] do
    if pos + 2 > secEnd then
      complete := false
      break
    pos := pos + 2 -- valtype + mutability
    let mut exprOk := false
    while pos < secEnd do
      let op := (bs.get! pos).toNat
      pos := pos + 1
      if op == 0x0b then
        exprOk := true
        break
      else if op == 0x41 || op == 0x42 then
        let (val, p1, okSleb) := readSleb128 bs pos secEnd
        pos := min secEnd p1
        if !okSleb then complete := false; break
        if val >= 0 then constInts := constInts.push val.toNat
      else if op == 0x43 then
        pos := min secEnd (pos + 4)
      else if op == 0x44 then
        pos := min secEnd (pos + 8)
      else if op == 0x23 then
        let (_, p1) := readUleb128 bs pos
        pos := min secEnd p1
      else if op == 0xd0 then
        pos := skipSleb128 bs pos secEnd
      else if op == 0xd2 then
        let (fIdx, p1) := readUleb128 bs pos
        funcRefs := funcRefs.insert fIdx
        pos := min secEnd p1
      else if op == 0x6a || op == 0x6b || op == 0x6c || op == 0x7c || op == 0x7d || op == 0x7e then
        pure ()
      else if op == 0xfd then
        let (subOp, p1) := readUleb128 bs pos
        pos := min secEnd p1
        if subOp == 12 then
          pos := min secEnd (pos + 16)
        else
          complete := false
          break
      else
        complete := false
        break
    if !exprOk || !complete then
      complete := false
      break
  return (constInts, funcRefs, complete)

private def parseDataSection (bs : ByteArray) (secStart secEnd : Nat)
    (elemSlotFuncs : Std.HashMap Nat Nat) : (Std.HashSet Nat × Std.HashSet Nat × Bool) := Id.run do
  let mut slotFuncs : Std.HashSet Nat := {}
  let mut closureFuncs : Std.HashSet Nat := {}
  let (cnt, p0) := readUleb128 bs secStart
  let mut pos := p0
  let mut complete := true
  for _ in [0:cnt] do
    if pos >= secEnd then
      complete := false
      break
    let (flags, p1) := readUleb128 bs pos
    pos := p1
    if flags == 0 then
      let (exprRefs, p2, ok) := parseConstExprRefs bs pos secEnd
      if !ok then complete := false; break
      for r in exprRefs do
        slotFuncs := slotFuncs.insert r
        closureFuncs := closureFuncs.insert r
      pos := p2
    else if flags == 1 then
      pure ()
    else if flags == 2 then
      let (_, p2) := readUleb128 bs pos -- memidx
      let (exprRefs, p3, ok) := parseConstExprRefs bs p2 secEnd
      if !ok then complete := false; break
      for r in exprRefs do
        slotFuncs := slotFuncs.insert r
        closureFuncs := closureFuncs.insert r
      pos := p3
    else
      complete := false
      break
    if pos >= secEnd then
      complete := false
      break
    let (dlen, pData) := readUleb128 bs pos
    if pData + dlen > secEnd then
      complete := false
      break
    if !elemSlotFuncs.isEmpty && dlen >= 4 then
      let limit := dlen - 3
      for off in [0:limit] do
        let base := pData + off
        let b0 := (bs.get! base).toNat
        let b1 := (bs.get! (base + 1)).toNat
        let b2 := (bs.get! (base + 2)).toNat
        let b3 := (bs.get! (base + 3)).toNat
        let w := b0 ||| (b1 <<< 8) ||| (b2 <<< 16) ||| (b3 <<< 24)
        if let some fIdx := elemSlotFuncs.get? w then
          slotFuncs := slotFuncs.insert fIdx
      if dlen >= 16 then
        let climit := dlen - 15
        for off in [0:climit] do
          let base := pData + off
          let rc0 := (bs.get! base).toNat
          let rc1 := (bs.get! (base + 1)).toNat
          let rc2 := (bs.get! (base + 2)).toNat
          let rc3 := (bs.get! (base + 3)).toNat
          let other := (bs.get! (base + 6)).toNat
          let tag := (bs.get! (base + 7)).toNat
          if rc0 == 0 && rc1 == 0 && rc2 == 0 && rc3 == 0 && other == 0 && tag == 245 then
            let csSz := (bs.get! (base + 4)).toNat ||| ((bs.get! (base + 5)).toNat <<< 8)
            let mFun := (bs.get! (base + 8)).toNat ||| ((bs.get! (base + 9)).toNat <<< 8) |||
              ((bs.get! (base + 10)).toNat <<< 16) ||| ((bs.get! (base + 11)).toNat <<< 24)
            let arity := (bs.get! (base + 12)).toNat ||| ((bs.get! (base + 13)).toNat <<< 8)
            let nfixed := (bs.get! (base + 14)).toNat ||| ((bs.get! (base + 15)).toNat <<< 8)
            if csSz >= 16 && arity >= 1 && arity <= 64 && nfixed < arity then
              if let some fIdx := elemSlotFuncs.get? mFun then
                closureFuncs := closureFuncs.insert fIdx
    pos := pData + dlen
  return (slotFuncs, closureFuncs, complete)

private def parseCodeBodyCalls (bs : ByteArray) (bodyStart bodyEnd : Nat)
    (elemSlotFuncs : Std.HashMap Nat Nat) : (Array Nat × Array Nat × Bool) := Id.run do
  let mut pos := bodyStart
  let (localDeclCnt, p1) := readUleb128 bs pos
  pos := p1
  for _ in [0:localDeclCnt] do
    if pos >= bodyEnd then return (#[], #[], false)
    let (_, p2) := readUleb128 bs pos
    if p2 >= bodyEnd then return (#[], #[], false)
    pos := p2 + 1 -- valtype
  let mut calls : Array Nat := #[]
  let mut seen : Std.HashSet Nat := {}
  let mut indirectCalls : Array Nat := #[]
  let mut seenIndirect : Std.HashSet Nat := {}
  let mut complete := true
  while pos < bodyEnd do
    let op := (bs.get! pos).toNat
    pos := pos + 1
    if op == 0x00 || op == 0x01 || op == 0x05 || op == 0x07 || op == 0x0a || op == 0x0b ||
        op == 0x0f || op == 0x1a || op == 0x1b || op == 0xd1 || (op >= 0x45 && op <= 0xc4) then
      pure ()
    else if op == 0x02 || op == 0x03 || op == 0x04 || op == 0x06 then
      pos := skipBlockType bs pos bodyEnd
    else if op == 0x26 then
      -- Dynamic `table.set` can install arbitrary funcrefs; fail closed.
      let (_, p2) := readUleb128 bs pos
      pos := min bodyEnd p2
      complete := false
      break
    else if op == 0x08 || op == 0x09 || op == 0x0c || op == 0x0d || op == 0x18 || op == 0x19 ||
        (op >= 0x20 && op <= 0x25) then
      let (_, p2) := readUleb128 bs pos
      pos := min bodyEnd p2
    else if op == 0xd0 then
      pos := skipSleb128 bs pos bodyEnd
    else if op == 0x10 || op == 0x12 || op == 0xd2 then
      let (fIdx, p2) := readUleb128 bs pos
      pos := min bodyEnd p2
      if !seen.contains fIdx then
        seen := seen.insert fIdx
        calls := calls.push fIdx
    else if op == 0x11 || op == 0x13 then
      let (_, p2) := readUleb128 bs pos
      let (_, p3) := readUleb128 bs p2
      pos := min bodyEnd p3
    else if op == 0x0e then
      let (n, p2) := readUleb128 bs pos
      pos := p2
      for _ in [0 : n + 1] do
        if pos >= bodyEnd then complete := false; break
        let (_, p3) := readUleb128 bs pos
        pos := min bodyEnd p3
    else if op == 0x1c then
      let (n, p2) := readUleb128 bs pos
      pos := min bodyEnd (p2 + n)
    else if op == 0x1f then
      pos := skipBlockType bs pos bodyEnd
      let (nCatches, p2) := readUleb128 bs pos
      pos := p2
      for _ in [0:nCatches] do
        if pos >= bodyEnd then complete := false; break
        let ckind := (bs.get! pos).toNat
        pos := pos + 1
        if ckind == 0x00 || ckind == 0x01 then
          let (_, p3) := readUleb128 bs pos
          let (_, p4) := readUleb128 bs p3
          pos := min bodyEnd p4
        else if ckind == 0x02 || ckind == 0x03 then
          let (_, p3) := readUleb128 bs pos
          pos := min bodyEnd p3
        else
          complete := false
          break
    else if op >= 0x28 && op <= 0x3e then
      let (align, p2) := readUleb128 bs pos
      let p3 := if (align &&& 0x40) != 0 then (readUleb128 bs p2).2 else p2
      let (_, p4) := readUleb128 bs p3
      pos := min bodyEnd p4
    else if op == 0x3f || op == 0x40 then
      let (_, p2) := readUleb128 bs pos
      pos := min bodyEnd p2
    else if op == 0x41 || op == 0x42 then
      let (val, p2, okSleb) := readSleb128 bs pos bodyEnd
      pos := min bodyEnd p2
      if !okSleb then
        complete := false
        break
      if val >= 0 then
        let slot := val.toNat
        if let some targetIdx := elemSlotFuncs.get? slot then
          if !seenIndirect.contains targetIdx then
            seenIndirect := seenIndirect.insert targetIdx
            indirectCalls := indirectCalls.push targetIdx
    else if op == 0x43 then
      pos := min bodyEnd (pos + 4)
    else if op == 0x44 then
      pos := min bodyEnd (pos + 8)
    else if op == 0xfc then
      let (subOp, p2) := readUleb128 bs pos
      pos := p2
      if subOp <= 7 then
        pure ()
      else if subOp == 12 || subOp == 14 || subOp == 15 || subOp == 17 then
        -- Dynamic `table.init`, `table.copy`, `table.grow`, or `table.fill` fail closed.
        complete := false
        break
      else if subOp == 8 || subOp == 10 then
        let (_, p3) := readUleb128 bs pos
        let (_, p4) := readUleb128 bs p3
        pos := min bodyEnd p4
      else if subOp == 9 || subOp == 11 || subOp == 13 || subOp == 16 then
        let (_, p3) := readUleb128 bs pos
        pos := min bodyEnd p3
      else
        complete := false
        break
    else if op == 0xfd then
      let (subOp, p2) := readUleb128 bs pos
      pos := p2
      if subOp <= 11 || (subOp >= 92 && subOp <= 93) then
        let (align, p3) := readUleb128 bs pos
        let p4 := if (align &&& 0x40) != 0 then (readUleb128 bs p3).2 else p3
        let (_, p5) := readUleb128 bs p4
        pos := min bodyEnd p5
      else if subOp >= 84 && subOp <= 91 then
        let (align, p3) := readUleb128 bs pos
        let p4 := if (align &&& 0x40) != 0 then (readUleb128 bs p3).2 else p3
        let (_, p5) := readUleb128 bs p4
        pos := min bodyEnd (p5 + 1)
      else if subOp == 12 || subOp == 13 then
        pos := min bodyEnd (pos + 16)
      else if subOp >= 21 && subOp <= 34 then
        pos := min bodyEnd (pos + 1)
      else if (subOp >= 14 && subOp <= 20) || (subOp >= 35 && subOp <= 83) || (subOp >= 94 && subOp <= 255) then
        pure ()
      else
        complete := false
        break
    else if op == 0xfe then
      let (subOp, p2) := readUleb128 bs pos
      pos := p2
      if subOp == 0x03 then
        pos := min bodyEnd (pos + 1)
      else if subOp <= 0x02 || (subOp >= 0x10 && subOp <= 0x4e) then
        let (align, p3) := readUleb128 bs pos
        let p4 := if (align &&& 0x40) != 0 then (readUleb128 bs p3).2 else p3
        let (_, p5) := readUleb128 bs p4
        pos := min bodyEnd p5
      else
        complete := false
        break
    else
      complete := false
      break
  return (calls, indirectCalls, complete)

private def parseCodeSection
    (bs : ByteArray) (secStart secEnd numFuncImports numDefinedFuncs : Nat)
    (elemSlotFuncs : Std.HashMap Nat Nat) :
    (Std.HashMap Nat (Array Nat) × Std.HashMap Nat (Array Nat) × Bool) := Id.run do
  let mut callsMap : Std.HashMap Nat (Array Nat) := {}
  let mut indirectMap : Std.HashMap Nat (Array Nat) := {}
  let (cnt, p0) := readUleb128 bs secStart
  if cnt != numDefinedFuncs then
    return (callsMap, indirectMap, false)
  let mut pos := p0
  let mut complete := true
  for i in [0:cnt] do
    if pos >= secEnd then
      complete := false
      break
    let (bodySize, p1) := readUleb128 bs pos
    let bodyEnd := min secEnd (p1 + bodySize)
    if p1 + bodySize > secEnd then
      complete := false
      break
    let (calls, indCalls, bodyOk) := parseCodeBodyCalls bs p1 bodyEnd elemSlotFuncs
    if !bodyOk then complete := false
    callsMap := callsMap.insert (numFuncImports + i) calls
    indirectMap := indirectMap.insert (numFuncImports + i) indCalls
    pos := bodyEnd
  return (callsMap, indirectMap, complete)

private def parseNameSection (bs : ByteArray) (secStart secEnd : Nat) : Std.HashMap Nat String := Id.run do
  let mut m : Std.HashMap Nat String := {}
  let mut pos := secStart
  while pos < secEnd do
    let subId := (bs.get! pos).toNat
    pos := pos + 1
    let (subLen, p1) := readUleb128 bs pos
    let subEnd := min secEnd (p1 + subLen)
    if subId == 1 then
      let (cnt, p2) := readUleb128 bs p1
      let mut fp := p2
      for _ in [0:cnt] do
        if fp >= subEnd then break
        let (idx, p3) := readUleb128 bs fp
        let (nm, p4) := readWasmStr bs p3
        m := m.insert idx nm
        fp := p4
    pos := subEnd
  return m

private def loadSymbolsFile (symPath? : Option System.FilePath) (wasmPath : System.FilePath) : IO (Std.HashMap Nat String) := do
  let mut cands : Array System.FilePath := #[]
  if let some p := symPath? then cands := cands.push p
  cands := cands.push (System.FilePath.mk (wasmPath.toString ++ ".symbols"))
  let mut m : Std.HashMap Nat String := {}
  for sp in cands do
    if ← sp.pathExists then
      let text ← IO.FS.readFile sp
      for line in text.splitOn "\n" do
        let t := strTrim line
        if t.isEmpty then continue
        match t.splitOn ":" with
        | idxStr :: rest =>
          if let some idx := idxStr.toNat? then
            if !m.contains idx then
              m := m.insert idx (":".intercalate rest)
        | _ => pure ()
      if !m.isEmpty then break
  pure m

/-- True iff `sym` names an explicit deferred-activation entry point invoked strictly
    after `chunk-deferred.wasm` has been fetched, SHA-256 verified, and instantiated. -/
private def isDeferredEntrySymbol (sym : String) : Bool :=
  let s := if sym.startsWith "_" then strDrop sym 1 else sym
  s == "lp_activate_deferred" ||
  s == "lakeport_activate_deferred" ||
  s.startsWith "lp_deferred_" ||
  s.startsWith "lakeport_deferred_"

/-- Inspect a `.wasm` binary to extract imported function count, defined function count,
    exported function indices/names, start function, element-table function/slot mappings,
    global/data table-slot escapes, direct + indirect-slot bytecode call graphs, custom `name`
    section entries, and optional `.symbols` map. -/
def inspectWasmFuncs (wasmPath : System.FilePath) (extraSymPath : Option System.FilePath := none) :
    IO (Except String WasmFuncTable) := do
  if !(← wasmPath.pathExists) then
    return .error s!"Wasm file not found: {wasmPath}"
  let bs ← IO.FS.readBinFile wasmPath
  if bs.size < 8 || bs.get! 0 != 0x00 || bs.get! 1 != 0x61 || bs.get! 2 != 0x73 || bs.get! 3 != 0x6d then
    return .error s!"Not a valid Wasm binary: {wasmPath}"
  let mut numFuncImports : Nat := 0
  let mut numDefinedFuncs : Nat := 0
  let mut exportedFuncIdxs : Std.HashSet Nat := {}
  let mut coreExportedFuncIdxs : Std.HashSet Nat := {}
  let mut exportedFuncNames : Std.HashMap Nat String := {}
  let mut nameSectionFuncs : Std.HashMap Nat String := {}
  let mut hasNameSection : Bool := false
  let mut startFuncIdx : Option Nat := none
  let mut elemFuncIdxs : Std.HashSet Nat := {}
  let mut elemSlotFuncs : Std.HashMap Nat Nat := {}
  let mut globalConstInts : Array Nat := #[]
  let mut globalFuncRefs : Std.HashSet Nat := {}
  let mut dataSlotFuncIdxs : Std.HashSet Nat := {}
  let mut closureDataSlotFuncIdxs : Std.HashSet Nat := {}
  let mut directCalls : Std.HashMap Nat (Array Nat) := {}
  let mut indirectSlotCalls : Std.HashMap Nat (Array Nat) := {}
  let mut globalComplete : Bool := true
  let mut elemComplete : Bool := true
  let mut dataComplete : Bool := true
  let mut codeComplete : Bool := false
  let mut sawCodeSection : Bool := false

  let mut pos : Nat := 8
  while pos < bs.size do
    let secId := (bs.get! pos).toNat
    pos := pos + 1
    let (secLen, payloadStart) := readUleb128 bs pos
    let payloadEnd := min bs.size (payloadStart + secLen)
    if secId == 0 then
      let (cname, pAfter) := readWasmStr bs payloadStart
      if cname == "name" then
        hasNameSection := true
        nameSectionFuncs := parseNameSection bs pAfter payloadEnd
    else if secId == 2 then
      let (cnt, p1) := readUleb128 bs payloadStart
      let mut ip := p1
      for _ in [0:cnt] do
        if ip >= payloadEnd then break
        let (_, p2) := readWasmStr bs ip
        let (_, p3) := readWasmStr bs p2
        if p3 >= payloadEnd then break
        let kind := (bs.get! p3).toNat
        ip := p3 + 1
        if kind == 0 then
          numFuncImports := numFuncImports + 1
          let (_, p4) := readUleb128 bs ip; ip := p4
        else if kind == 1 then
          ip := ip + 1
          if ip < payloadEnd then
            let flags := (bs.get! ip).toNat; ip := ip + 1
            let (_, p4) := readUleb128 bs ip; ip := p4
            if (flags &&& 1) != 0 then
              let (_, p5) := readUleb128 bs ip; ip := p5
        else if kind == 2 then
          if ip < payloadEnd then
            let flags := (bs.get! ip).toNat; ip := ip + 1
            let (_, p4) := readUleb128 bs ip; ip := p4
            if (flags &&& 1) != 0 then
              let (_, p5) := readUleb128 bs ip; ip := p5
        else if kind == 3 then
          ip := ip + 2
        else if kind == 4 then
          ip := ip + 1
          let (_, p4) := readUleb128 bs ip; ip := p4
        else
          break
    else if secId == 3 then
      let (cnt, _) := readUleb128 bs payloadStart
      numDefinedFuncs := cnt
    else if secId == 6 then
      let (gConsts, gRefs, ok) := parseGlobalSection bs payloadStart payloadEnd
      globalConstInts := globalConstInts ++ gConsts
      for r in gRefs.toList do globalFuncRefs := globalFuncRefs.insert r
      if !ok then globalComplete := false
    else if secId == 7 then
      let (cnt, p1) := readUleb128 bs payloadStart
      let mut ep := p1
      for _ in [0:cnt] do
        if ep >= payloadEnd then break
        let (expName, p2) := readWasmStr bs ep
        if p2 >= payloadEnd then break
        let kind := (bs.get! p2).toNat
        let (idx, p3) := readUleb128 bs (p2 + 1)
        if kind == 0 then
          exportedFuncIdxs := exportedFuncIdxs.insert idx
          if !isDeferredEntrySymbol expName then
            coreExportedFuncIdxs := coreExportedFuncIdxs.insert idx
          if !exportedFuncNames.contains idx then
            exportedFuncNames := exportedFuncNames.insert idx expName
        ep := p3
    else if secId == 8 then
      let (sIdx, _) := readUleb128 bs payloadStart
      startFuncIdx := some sIdx
    else if secId == 9 then
      let (parsedElems, parsedSlots, ok) := parseElementSection bs payloadStart payloadEnd
      for fIdx in parsedElems.toList do
        elemFuncIdxs := elemFuncIdxs.insert fIdx
      for (slot, fIdx) in parsedSlots.toList do
        elemSlotFuncs := elemSlotFuncs.insert slot fIdx
      if !ok then elemComplete := false
    else if secId == 10 then
      sawCodeSection := true
      let (parsedCalls, parsedIndCalls, ok) :=
        parseCodeSection bs payloadStart payloadEnd numFuncImports numDefinedFuncs elemSlotFuncs
      directCalls := parsedCalls
      indirectSlotCalls := parsedIndCalls
      codeComplete := ok
    else if secId == 11 then
      let (parsedDataSlots, parsedClosureSlots, ok) := parseDataSection bs payloadStart payloadEnd elemSlotFuncs
      for fIdx in parsedDataSlots.toList do
        dataSlotFuncIdxs := dataSlotFuncIdxs.insert fIdx
      for fIdx in parsedClosureSlots.toList do
        closureDataSlotFuncIdxs := closureDataSlotFuncIdxs.insert fIdx
      if !ok then dataComplete := false
    pos := payloadEnd

  for gVal in globalConstInts do
    if let some fIdx := elemSlotFuncs.get? gVal then
      dataSlotFuncIdxs := dataSlotFuncIdxs.insert fIdx
      closureDataSlotFuncIdxs := closureDataSlotFuncIdxs.insert fIdx

  let symbolMapFuncs ← loadSymbolsFile extraSymPath wasmPath
  let callGraphComplete :=
    globalComplete && elemComplete && dataComplete && (numDefinedFuncs == 0 || (sawCodeSection && codeComplete))
  return .ok {
    numFuncImports, numDefinedFuncs, exportedFuncIdxs, coreExportedFuncIdxs, exportedFuncNames,
    nameSectionFuncs, symbolMapFuncs, hasNameSection,
    startFuncIdx, elemFuncIdxs, elemSlotFuncs, dataSlotFuncIdxs, closureDataSlotFuncIdxs, globalFuncRefs,
    directCalls, indirectSlotCalls, callGraphComplete
  }

/-- Probe whether Binaryen `wasm-split` is present in the configured Emscripten toolchain. -/
def probeWasmSplit : IO (Bool × String) := do
  let bin := Toolchain.wasmSplitBin
  if !(← bin.pathExists) then
    return (false, "not-installed")
  let r ← try IO.Process.output { cmd := bin.toString, args := #["--version"] }
    catch _ => pure { exitCode := 1, stdout := "", stderr := "" }
  if r.exitCode == 0 then
    return (true, strTrim r.stdout)
  else
    return (true, bin.toString)

private def isCoreRuntimeModule (modName : String) : Bool :=
  modName == "LakeportAppRoot" ||
  modName == "Init" || modName.startsWith "Init." ||
  modName == "Std" || modName.startsWith "Std." ||
  modName == "Lakeport" || modName.startsWith "Lakeport." ||
  modName == "LakeportStyle" || modName.startsWith "LakeportStyle." ||
  modName == "LakeportWeb" || modName.startsWith "LakeportWeb." ||
  modName == "LakeportHost" || modName.startsWith "LakeportHost." ||
  modName == "LakeportRouter" || modName.startsWith "LakeportRouter." ||
  modName == "LakeportEffects" || modName.startsWith "LakeportEffects." ||
  modName == "LakeportSignals" || modName.startsWith "LakeportSignals." ||
  modName == "LakeportCodec" || modName.startsWith "LakeportCodec." ||
  modName == "LakeportDataCodec" || modName.startsWith "LakeportDataCodec." ||
  modName == "LakeportJson" || modName.startsWith "LakeportJson." ||
  modName == "LakeportXml" || modName.startsWith "LakeportXml."

/-- Mangle a Lean module name (`Foo.Bar`) to its Lean C symbol prefix (`l_Foo_Bar_`). -/
def leanModuleSymbolPrefix (modName : String) : String :=
  "l_" ++ (modName.replace "." "_") ++ "_"

/-- Match a Wasm symbol against a Lean module (`Foo.Bar`), covering public definitions
    (`l_Foo_Bar_...`), private helpers (`l___private_Foo_Bar_0__...`), and closed-constant
    initializers (`_init_l_Foo_Bar_...`, `_init_l___private_Foo_Bar_0__...`). -/
private def symbolMatchesModule (sym modName : String) : Bool :=
  let modU := modName.replace "." "_"
  let pfx := "l_" ++ modU ++ "_"
  let initPfx := "_init_l_" ++ modU ++ "_"
  let privPfx := "l___private_" ++ modU ++ "_0__"
  let initPrivPfx := "_init_l___private_" ++ modU ++ "_0__"
  let s :=
    if sym.startsWith "__" then sym
    else if sym.startsWith "_" && !sym.startsWith "_init_" then strDrop sym 1
    else sym
  s.startsWith pfx || s.startsWith initPfx || s.startsWith privPfx || s.startsWith initPrivPfx

private def isProtectedSymbol (sym : String) : Bool :=
  let s := if sym.startsWith "_" then strDrop sym 1 else sym
  s.isEmpty ||
  s.startsWith "lp_" ||
  s == "lakeport_create" ||
  s == "lakeport_step" ||
  s == "lakeport_checkpoint" ||
  s == "lakeport_restore" ||
  s == "lakeport_activate_deferred" ||
  s.startsWith "lean_" ||
  s.startsWith "__" ||
  s.startsWith "initialize_" ||
  s.startsWith "runtime_initialize_" ||
  s.startsWith "builtin_initialize_" ||
  s.startsWith "l_LakeportAppRoot_" ||
  s.startsWith "_start" ||
  s == "main" ||
  s.startsWith "emscripten_" ||
  s.startsWith "dlmalloc" || s.startsWith "dlfree" ||
  s.startsWith "malloc" || s.startsWith "free" ||
  s.startsWith "stackSave" || s.startsWith "stackRestore" || s.startsWith "stackAlloc"

/-- Refine raw integer-scan indirect-table edges using the verified Lean module import DAG
    when symbol metadata and `moduleOrder` are present:
    - A known C/SDK/Std runtime function outside `moduleOrder` cannot hold a relocation to an
      internal symbol (`l_<Mod>_...` / `_init_l_<Mod>_...`) of a project module `Mod`.
    - A function in project module `M_caller` can hold a relocation to `M_target` only when
      `M_target` lies in the reflexive-transitive import closure of `M_caller`.
    - In `.data`, an internal Lean module symbol's table slot is only stored inside a static
      `lean_closure_object` (`m_tag = 245`) or Wasm `global`, eliminating false string-length
      collisions on low table slot numbers (`1..255`).
    When `moduleOrder` is empty (synthetic WAT modules), `ft` is returned unchanged. -/
private def refineWasmTableByModuleGraph
    (ft : WasmFuncTable)
    (moduleOrder : Array String)
    (moduleDeps : Std.HashMap String (Array String)) : WasmFuncTable := Id.run do
  if moduleOrder.isEmpty || (ft.symbolMapFuncs.isEmpty && ft.nameSectionFuncs.isEmpty) then
    return ft

  let mut transDeps : Std.HashMap String (Std.HashSet String) := {}
  for m in moduleOrder do
    let mut vis : Std.HashSet String := {}
    let mut front : Array String := #[m]
    vis := vis.insert m
    for _ in [0 : moduleOrder.size + 1] do
      if front.isEmpty then break
      let mut nxt : Array String := #[]
      for cur in front do
        for dep in moduleDeps.getD cur #[] do
          if !vis.contains dep then
            vis := vis.insert dep
            nxt := nxt.push dep
      front := nxt
    transDeps := transDeps.insert m vis

  let ownerMod? (funcIdx : Nat) : Option String := Id.run do
    let sym := ft.symbolMapFuncs.getD funcIdx (ft.nameSectionFuncs.getD funcIdx "")
    if sym.isEmpty then return none
    let mut best : Option String := none
    for m in moduleOrder do
      if symbolMatchesModule sym m then
        match best with
        | none => best := some m
        | some prev => if m.length > prev.length then best := some m
    return best

  let mut refinedIndirect : Std.HashMap Nat (Array Nat) := {}
  for (caller, callees) in ft.indirectSlotCalls.toList do
    let callerSym := ft.symbolMapFuncs.getD caller (ft.nameSectionFuncs.getD caller "")
    let callerMod? := ownerMod? caller
    let mut kept : Array Nat := #[]
    for target in callees do
      let targetSym := ft.symbolMapFuncs.getD target (ft.nameSectionFuncs.getD target "")
      match ownerMod? target with
      | none =>
        if isDeferredEntrySymbol targetSym then
          if callerSym.isEmpty || isDeferredEntrySymbol callerSym then
            kept := kept.push target
        else
          kept := kept.push target
      | some targetMod =>
        let isInternalLean := symbolMatchesModule targetSym targetMod
        if !isInternalLean || callerSym.isEmpty then
          kept := kept.push target
        else
          match callerMod? with
          | some callerMod =>
            if (transDeps.getD callerMod {}).contains targetMod then
              kept := kept.push target
          | none => pure ()
    refinedIndirect := refinedIndirect.insert caller kept

  let mut refinedDataSlots : Std.HashSet Nat := {}
  for target in ft.dataSlotFuncIdxs.toList do
    let targetSym := ft.symbolMapFuncs.getD target (ft.nameSectionFuncs.getD target "")
    match ownerMod? target with
    | none =>
      if !isDeferredEntrySymbol targetSym || ft.closureDataSlotFuncIdxs.contains target then
        refinedDataSlots := refinedDataSlots.insert target
    | some targetMod =>
      if !symbolMatchesModule targetSym targetMod || ft.closureDataSlotFuncIdxs.contains target then
        refinedDataSlots := refinedDataSlots.insert target

  return { ft with indirectSlotCalls := refinedIndirect, dataSlotFuncIdxs := refinedDataSlots }

/-- Seed roots that may execute before `chunk-deferred.wasm` is loaded:
    the optional `start` function, all non-deferred Wasm exports, all indirect-table
    functions referenced from linear-memory `data` or `global` sections, and all
    protected C/Lean runtime & module-initializer symbols (excluding deferred-activation hooks). -/
def computeInitRoots (ft : WasmFuncTable) : Array Nat := Id.run do
  let totalFuncs := ft.numFuncImports + ft.numDefinedFuncs
  let mut seen : Std.HashSet Nat := {}
  let mut roots : Array Nat := #[]
  let pushRoot (vis : Std.HashSet Nat) (arr : Array Nat) (idx : Nat) : (Std.HashSet Nat × Array Nat) :=
    if vis.contains idx then (vis, arr) else (vis.insert idx, arr.push idx)
  if let some sIdx := ft.startFuncIdx then
    let (v1, r1) := pushRoot seen roots sIdx
    seen := v1; roots := r1
  for idx in ft.coreExportedFuncIdxs.toList do
    let sym := ft.symbolMapFuncs.getD idx (ft.nameSectionFuncs.getD idx "")
    if !isDeferredEntrySymbol sym then
      let (v1, r1) := pushRoot seen roots idx
      seen := v1; roots := r1
  for idx in ft.globalFuncRefs.toList do
    let (v1, r1) := pushRoot seen roots idx
    seen := v1; roots := r1
  for idx in ft.dataSlotFuncIdxs.toList do
    let (v1, r1) := pushRoot seen roots idx
    seen := v1; roots := r1
  for funcIdx in [ft.numFuncImports : totalFuncs] do
    let sym := ft.symbolMapFuncs.getD funcIdx (ft.nameSectionFuncs.getD funcIdx "")
    if !sym.isEmpty && isProtectedSymbol sym && !isDeferredEntrySymbol sym then
      let (v1, r1) := pushRoot seen roots funcIdx
      seen := v1; roots := r1
  return roots

/-- Compute the transitive closure of Wasm function indices reachable during startup and
    core pre-deferred execution: `computeInitRoots ft` closed over BOTH direct bytecode calls
    (`ft.directCalls`) AND indirect table-slot materializations (`ft.indirectSlotCalls`). -/
def computeInitReachable (ft : WasmFuncTable) : Std.HashSet Nat := Id.run do
  let totalFuncs := ft.numFuncImports + ft.numDefinedFuncs
  let roots := computeInitRoots ft
  let mut visited : Std.HashSet Nat := {}
  let mut frontier : Array Nat := #[]
  for idx in roots do
    if !visited.contains idx then
      visited := visited.insert idx
      frontier := frontier.push idx
  -- Bounded BFS guarantees totality and termination in at most `totalFuncs + 1` waves.
  for _ in [0 : totalFuncs + 1] do
    if frontier.isEmpty then break
    let mut nextFrontier : Array Nat := #[]
    for caller in frontier do
      for callee in ft.directCalls.getD caller #[] do
        if !visited.contains callee then
          visited := visited.insert callee
          nextFrontier := nextFrontier.push callee
      for indCallee in ft.indirectSlotCalls.getD caller #[] do
        if !visited.contains indCallee then
          visited := visited.insert indCallee
          nextFrontier := nextFrontier.push indCallee
    frontier := nextFrontier
  return visited

/-- Pure specification of a candidate progressive split plan over Wasm function indices. -/
structure SplitPlanSpec where
  /-- Total number of functions (imports + defined). -/
  totalFuncs : Nat
  /-- Whether bytecode call-graph, indirect-table, data-section, and placeholder resolution succeeded completely. -/
  callGraphComplete : Bool
  /-- Core startup & pre-deferred entry roots (start, core exports, data/global table slots, initializers). -/
  initRoots : List Nat := []
  /-- Function indices reachable during startup/core execution before deferred activation. -/
  initReachable : List Nat
  /-- Function indices selected to move into `chunk-deferred.wasm`. -/
  deferredFuncs : List Nat
  /-- Function indices targeted by emitted Binaryen placeholder slots. -/
  placeholderTargets : List Nat
  /-- Direct call edges `(caller, callee)` extracted from the Wasm code section. -/
  callEdges : List (Nat × Nat)
  /-- Indirect table-slot escape edges `(caller, callee)` where `caller` materializes `slot` and `elem[slot] = callee`. -/
  indirectEdges : List (Nat × Nat) := []
  deriving Repr, Inhabited

/-- Kernel-reducible membership check over `List Nat`. -/
def natListMem (x : Nat) : List Nat → Bool
  | [] => false
  | y :: ys => (x == y) || natListMem x ys

/-- Kernel-reducible universal check over `List α`. -/
def listAll {α : Type} (p : α → Bool) : List α → Bool
  | [] => true
  | x :: xs => p x && listAll p xs

private theorem and_eq_true_left {a b : Bool} (h : (a && b) = true) : a = true := by
  cases a with
  | true => rfl
  | false => cases h

private theorem and_eq_true_right {a b : Bool} (h : (a && b) = true) : b = true := by
  cases a with
  | true => exact h
  | false => cases h

private theorem listAll_mem {α : Type} {p : α → Bool} :
    ∀ {xs : List α}, listAll p xs = true → ∀ {x : α}, x ∈ xs → p x = true
  | [], _, _, h => nomatch h
  | y :: ys, hall, _, hmem => by
    unfold listAll at hall
    cases hpy : p y with
    | false =>
      rw [hpy] at hall
      cases hall
    | true =>
      rw [hpy] at hall
      cases hmem with
      | head => exact hpy
      | tail _ htail => exact listAll_mem hall htail

/-- Fail-closed admission predicate certifying that a split plan is safe for
    true progressive (non-eager) startup where only `core.wasm` boots initially:
    1. Call-graph, indirect-table, data-section, and placeholder resolution were complete.
    2. At least one function is deferred.
    3. Every startup/core root in `initRoots` belongs to `initReachable`.
    4. Every deferred function is disjoint from `initReachable`.
    5. `initReachable` is closed under every direct call edge `(caller, callee)`.
    6. `initReachable` is closed under every indirect table-slot escape edge `(caller, callee)`.
    7. Every emitted placeholder target lies inside `deferredFuncs`. -/
def admitSplitPlan (plan : SplitPlanSpec) : Bool :=
  plan.callGraphComplete &&
  ((!plan.deferredFuncs.isEmpty) &&
  ((listAll (fun r => natListMem r plan.initReachable) plan.initRoots) &&
  ((listAll (fun f => !natListMem f plan.initReachable) plan.deferredFuncs) &&
  ((listAll (fun edge => (!natListMem edge.1 plan.initReachable) || natListMem edge.2 plan.initReachable) plan.callEdges) &&
  ((listAll (fun edge => (!natListMem edge.1 plan.initReachable) || natListMem edge.2 plan.initReachable) plan.indirectEdges) &&
   (listAll (fun f => natListMem f plan.deferredFuncs) plan.placeholderTargets))))))

/-- Soundness Theorem 0 (Root coverage): Every startup/core entry root belongs to `initReachable`. -/
theorem admitSplitPlan_sound_roots_covered (plan : SplitPlanSpec) (r : Nat)
    (hadmit : admitSplitPlan plan = true)
    (hroot : r ∈ plan.initRoots) :
    natListMem r plan.initReachable = true := by
  unfold admitSplitPlan at hadmit
  have h1 := and_eq_true_right hadmit
  have h2 := and_eq_true_right h1
  have hroots := and_eq_true_left h2
  exact listAll_mem hroots hroot

/-- Soundness Theorem 1 (Disjointness): An admitted progressive split plan never
    places any init-reachable function into the deferred chunk. -/
theorem admitSplitPlan_sound_disjoint (plan : SplitPlanSpec) (f : Nat)
    (hadmit : admitSplitPlan plan = true)
    (hdef : f ∈ plan.deferredFuncs) :
    natListMem f plan.initReachable = false := by
  unfold admitSplitPlan at hadmit
  have h1 := and_eq_true_right hadmit
  have h2 := and_eq_true_right h1
  have h3 := and_eq_true_right h2
  have hdisj := and_eq_true_left h3
  have hf := listAll_mem hdisj hdef
  cases hmem : natListMem f plan.initReachable with
  | false => rfl
  | true =>
    rw [hmem] at hf
    cases hf

/-- Soundness Theorem 2 (Init-closure): In an admitted progressive split plan, every
    direct call target of an init-reachable function is itself init-reachable. -/
theorem admitSplitPlan_sound_init_closed (plan : SplitPlanSpec) (caller callee : Nat)
    (hadmit : admitSplitPlan plan = true)
    (hedge : (caller, callee) ∈ plan.callEdges)
    (hcaller : natListMem caller plan.initReachable = true) :
    natListMem callee plan.initReachable = true := by
  unfold admitSplitPlan at hadmit
  have h1 := and_eq_true_right hadmit
  have h2 := and_eq_true_right h1
  have h3 := and_eq_true_right h2
  have h4 := and_eq_true_right h3
  have hclosed := and_eq_true_left h4
  have he := listAll_mem hclosed hedge
  dsimp at he
  rw [hcaller] at he
  exact he

/-- Soundness Theorem 2b (Indirect-slot escape closure): Every indirect table-slot target
    materialized by an init-reachable function is itself init-reachable. -/
theorem admitSplitPlan_sound_indirect_closed (plan : SplitPlanSpec) (caller callee : Nat)
    (hadmit : admitSplitPlan plan = true)
    (hedge : (caller, callee) ∈ plan.indirectEdges)
    (hcaller : natListMem caller plan.initReachable = true) :
    natListMem callee plan.initReachable = true := by
  unfold admitSplitPlan at hadmit
  have h1 := and_eq_true_right hadmit
  have h2 := and_eq_true_right h1
  have h3 := and_eq_true_right h2
  have h4 := and_eq_true_right h3
  have h5 := and_eq_true_right h4
  have hind := and_eq_true_left h5
  have he := listAll_mem hind hedge
  dsimp at he
  rw [hcaller] at he
  exact he

/-- Inductive multi-step startup execution reachability from `plan.initRoots` across arbitrary
    interleavings of direct calls (`callEdges`) and indirect table-slot escapes (`indirectEdges`). -/
inductive ReachableFromInit (plan : SplitPlanSpec) : Nat → Prop where
  | root {r : Nat} : r ∈ plan.initRoots → ReachableFromInit plan r
  | directCall {u v : Nat} : ReachableFromInit plan u → (u, v) ∈ plan.callEdges → ReachableFromInit plan v
  | indirectCall {u v : Nat} : ReachableFromInit plan u → (u, v) ∈ plan.indirectEdges → ReachableFromInit plan v

/-- Every function reachable in zero or more direct/indirect steps from `initRoots` is in `initReachable`. -/
theorem admitSplitPlan_sound_reachable_mem (plan : SplitPlanSpec) {f : Nat}
    (hadmit : admitSplitPlan plan = true)
    (hreach : ReachableFromInit plan f) :
    natListMem f plan.initReachable = true := by
  induction hreach with
  | root hr => exact admitSplitPlan_sound_roots_covered plan _ hadmit hr
  | directCall _ hedge ih => exact admitSplitPlan_sound_init_closed plan _ _ hadmit hedge ih
  | indirectCall _ hedge ih => exact admitSplitPlan_sound_indirect_closed plan _ _ hadmit hedge ih

/-- Soundness Theorem 2c (End-to-end multi-step startup isolation): No function reachable
    along any direct + indirect-slot path from `initRoots` can ever lie in `deferredFuncs`. -/
theorem admitSplitPlan_sound_no_deferred_reachable (plan : SplitPlanSpec) (f : Nat)
    (hadmit : admitSplitPlan plan = true)
    (hreach : ReachableFromInit plan f)
    (hdef : f ∈ plan.deferredFuncs) :
    False := by
  have hmem := admitSplitPlan_sound_reachable_mem plan hadmit hreach
  have hnot := admitSplitPlan_sound_disjoint plan f hadmit hdef
  rw [hmem] at hnot
  cases hnot

/-- Soundness Theorem 3 (Placeholder safety): Every placeholder slot target in an
    admitted progressive split plan belongs to `deferredFuncs` and is never init-reachable. -/
theorem admitSplitPlan_sound_placeholder_safe (plan : SplitPlanSpec) (f : Nat)
    (hadmit : admitSplitPlan plan = true)
    (hph : f ∈ plan.placeholderTargets) :
    natListMem f plan.deferredFuncs = true ∧ natListMem f plan.initReachable = false := by
  unfold admitSplitPlan at hadmit
  have h1 := and_eq_true_right hadmit
  have h2 := and_eq_true_right h1
  have h3 := and_eq_true_right h2
  have h4 := and_eq_true_right h3
  have h5 := and_eq_true_right h4
  have hphAll := and_eq_true_right h5
  have hmemDef := listAll_mem hphAll hph
  have hdisj := and_eq_true_left h3
  have hNotInit : ∀ {xs : List Nat},
      listAll (fun x => !natListMem x plan.initReachable) xs = true →
      natListMem f xs = true →
      natListMem f plan.initReachable = false := by
    intro xs
    induction xs with
    | nil =>
      intro _ hnil
      cases hnil
    | cons y ys ih =>
      intro hall hmem
      unfold listAll at hall
      have hy := and_eq_true_left hall
      have hys := and_eq_true_right hall
      unfold natListMem at hmem
      cases hfy : (f == y) with
      | true =>
        have heq : f = y := beq_iff_eq.mp hfy
        rw [heq]
        cases hiy : natListMem y plan.initReachable with
        | false => rfl
        | true =>
          rw [hiy] at hy
          cases hy
      | false =>
        rw [hfy] at hmem
        exact ih hys hmem
  exact ⟨hmemDef, hNotInit hdisj hmemDef⟩

private def formatBinaryenFuncId (ft : WasmFuncTable) (funcIdx : Nat) : String :=
  let defIdxStr := toString (funcIdx - ft.numFuncImports)
  if ft.hasNameSection then
    match ft.nameSectionFuncs.get? funcIdx with
    | some nm => if nm.isEmpty then defIdxStr else nm
    | none => defIdxStr
  else
    defIdxStr

private def resolveFuncIdToIdx (ft : WasmFuncTable) (binId : String) : Option Nat := Id.run do
  let t := strTrim binId
  if t.isEmpty then return none
  if ft.hasNameSection then
    for (idx, nm) in ft.nameSectionFuncs.toList do
      if nm == t then return some idx
  if let some defIdx := t.toNat? then
    if defIdx < ft.numDefinedFuncs then
      return some (ft.numFuncImports + defIdx)
  for (idx, nm) in ft.nameSectionFuncs.toList do
    if nm == t then return some idx
  for (idx, nm) in ft.symbolMapFuncs.toList do
    if nm == t then return some idx
  for (idx, nm) in ft.exportedFuncNames.toList do
    if nm == t then return some idx
  return none

private def parsePlaceholderTargets (ft : WasmFuncTable) (mapPath : System.FilePath) :
    IO (List Nat × Bool) := do
  if !(← mapPath.pathExists) then
    return ([], false)
  let txt ← IO.FS.readFile mapPath
  let totalFuncs := ft.numFuncImports + ft.numDefinedFuncs
  let sentinel := totalFuncs + 1
  let mut targets : Array Nat := #[]
  let mut allOk := true
  for rawLine in txt.splitOn "\n" do
    let line := strTrim rawLine
    if line.isEmpty then continue
    match line.splitOn ":" with
    | _ :: rest =>
      let targetStr := ":".intercalate rest
      match resolveFuncIdToIdx ft targetStr with
      | some idx => targets := targets.push idx
      | none =>
        allOk := false
        targets := targets.push sentinel
    | _ =>
      allOk := false
      targets := targets.push sentinel
  return (targets.toList, allOk && !targets.isEmpty)

/-- Determine which Lean modules and Wasm function identifiers should be moved to the deferred chunk.
    Prefers functions proven non-init-reachable via the Wasm call graph so progressive startup can be
    admitted; when explicit modules or `--split` find only init-reachable functions, emits those for
    honest `verified-eager-joint` splitting (never falsely certifying progressive startup). -/
def computeDeferredTargets
    (ft : WasmFuncTable)
    (moduleOrder : Array String)
    (moduleDeps : Std.HashMap String (Array String))
    (routes : Array RouteHydrationEntry)
    (opts : SplitOptions) : Array String × Array String := Id.run do
  -- 1. Explicit function list override (used for deterministic tests or CLI overrides)
  if !opts.explicitSplitFuncs.isEmpty then
    return (opts.deferredModules, opts.explicitSplitFuncs)

  -- 2. Select candidate deferred Lean modules from DAG
  let userMods := moduleOrder.filter fun m => !isCoreRuntimeModule m
  let routeHints : Array String := (opts.deferredRoutes ++ (routes.filter (fun r => !r.staticOnly && r.route != "/")).map (·.route)).filterMap fun r =>
    let seg := strTrim (strDropWhile r (· == '/'))
    let head := (seg.splitOn "/")[0]?.getD ""
    if head.isEmpty then none else some head.toLower

  let mut deferredMods : Array String := #[]
  for m in opts.deferredModules do
    if moduleOrder.contains m && !isCoreRuntimeModule m && !deferredMods.contains m then
      deferredMods := deferredMods.push m

  if deferredMods.isEmpty && !routeHints.isEmpty then
    for m in userMods do
      let low := m.toLower
      if routeHints.any (fun h => (low.splitOn h).length > 1) then
        if !deferredMods.contains m then
          deferredMods := deferredMods.push m

  -- If forced (`--split`) and still no route-matched modules, pick leaf user modules
  -- (not depended on by other non-root core modules) or all user modules.
  if deferredMods.isEmpty && opts.splitOverride == some true then
    let mut reverseDepCount : Std.HashMap String Nat := {}
    for m in userMods do
      for dep in moduleDeps.getD m #[] do
        if userMods.contains dep then
          reverseDepCount := reverseDepCount.insert dep (reverseDepCount.getD dep 0 + 1)
    let leaves := userMods.filter fun m => reverseDepCount.getD m 0 == 0
    deferredMods := if !leaves.isEmpty then leaves else userMods

  -- 3. Map deferred modules -> Binaryen `--split-funcs` identifiers using call-graph init-reachability
  let initReachable := computeInitReachable ft
  let mut splitIds : Array String := #[]
  let mut seen : Std.HashSet String := {}
  let totalFuncs := ft.numFuncImports + ft.numDefinedFuncs

  let pushFunc (curIds : Array String) (curSeen : Std.HashSet String) (funcIdx : Nat) :
      (Array String × Std.HashSet String) :=
    let binId := formatBinaryenFuncId ft funcIdx
    if curSeen.contains binId then (curIds, curSeen)
    else (curIds.push binId, curSeen.insert binId)

  -- Pass 3a: strictly non-init-reachable functions matching deferred modules (progressive-safe)
  for funcIdx in [ft.numFuncImports : totalFuncs] do
    if ft.exportedFuncIdxs.contains funcIdx || initReachable.contains funcIdx then continue
    let sym := ft.symbolMapFuncs.getD funcIdx (ft.nameSectionFuncs.getD funcIdx "")
    if isProtectedSymbol sym then continue
    let matchesMod := deferredMods.any fun modName => symbolMatchesModule sym modName
    if matchesMod then
      let (ids1, seen1) := pushFunc splitIds seen funcIdx
      splitIds := ids1; seen := seen1

  -- Pass 3b: if deferred modules matched only init-reachable functions, allow eager-joint splitting
  -- (admitSplitPlan will reject progressive mode and emit loading_mode = "verified-eager-joint").
  if splitIds.isEmpty && !deferredMods.isEmpty then
    for funcIdx in [ft.numFuncImports : totalFuncs] do
      if ft.exportedFuncIdxs.contains funcIdx then continue
      let sym := ft.symbolMapFuncs.getD funcIdx (ft.nameSectionFuncs.getD funcIdx "")
      if isProtectedSymbol sym then continue
      let matchesMod := deferredMods.any fun modName => symbolMatchesModule sym modName
      if matchesMod then
        let (ids1, seen1) := pushFunc splitIds seen funcIdx
        splitIds := ids1; seen := seen1

  -- 4. Call-graph-driven selection when `--split` is forced without module-prefixed hits:
  -- prefer non-init-reachable User App symbols, then any non-init-reachable defined functions.
  if splitIds.isEmpty && opts.splitOverride == some true && ft.numDefinedFuncs >= 4 then
    for funcIdx in [ft.numFuncImports : totalFuncs] do
      if ft.exportedFuncIdxs.contains funcIdx || initReachable.contains funcIdx then continue
      let sym := ft.symbolMapFuncs.getD funcIdx (ft.nameSectionFuncs.getD funcIdx "")
      if !sym.isEmpty && !isProtectedSymbol sym && SizeReport.classifySymbol sym == "User App (Lean)" then
        let (ids1, seen1) := pushFunc splitIds seen funcIdx
        splitIds := ids1; seen := seen1

  if splitIds.isEmpty && opts.splitOverride == some true && ft.numDefinedFuncs >= 4 then
    let mut picked : Nat := 0
    for funcIdx in [ft.numFuncImports : totalFuncs] do
      if picked >= 64 then break
      if ft.exportedFuncIdxs.contains funcIdx || initReachable.contains funcIdx then continue
      let sym := ft.symbolMapFuncs.getD funcIdx (ft.nameSectionFuncs.getD funcIdx "")
      if !sym.isEmpty && isProtectedSymbol sym then continue
      let (ids1, seen1) := pushFunc splitIds seen funcIdx
      if ids1.size > splitIds.size then picked := picked + 1
      splitIds := ids1; seen := seen1

  -- 5. Final forced `--split` fallback when every defined function is init-reachable:
  -- emit eager-joint split of non-exported, non-protected functions (never claims progressive).
  if splitIds.isEmpty && opts.splitOverride == some true && ft.numDefinedFuncs >= 4 then
    let mut picked : Nat := 0
    for funcIdx in [ft.numFuncImports : totalFuncs] do
      if picked >= 16 then break
      if ft.exportedFuncIdxs.contains funcIdx then continue
      let sym := ft.symbolMapFuncs.getD funcIdx (ft.nameSectionFuncs.getD funcIdx "")
      if !sym.isEmpty && isProtectedSymbol sym then continue
      let (ids1, seen1) := pushFunc splitIds seen funcIdx
      if ids1.size > splitIds.size then picked := picked + 1
      splitIds := ids1; seen := seen1

  return (deferredMods, splitIds)

private def isValidWasmMagic (p : System.FilePath) : IO Bool := do
  if !(← p.pathExists) then return false
  let bs ← IO.FS.readBinFile p
  return bs.size >= 8 && bs.get! 0 == 0x00 && bs.get! 1 == 0x61 && bs.get! 2 == 0x73 && bs.get! 3 == 0x6d

/-- Empirically execute `core.wasm` through `boot.mjs` `mount()` (`_lp_open` + `_lp_init` +
    Wire2 `Initialize` frame + initial `/` `StyledView` render) in Node/V8 with trapping
    `lakeport_placeholders` stubs and ZERO `chunk-deferred.wasm` bytes before certifying
    `progressive-deferred`. -/
def verifyCoreOnlyStartupInNode (jsPath corePath : System.FilePath) (hostEpoch : Array Nat := #[42, 1, 1]) :
    IO (Except String Unit) := do
  let nodeCmd := ((← IO.getEnv "LAKEPORT_NODE").filter (fun s => !(strTrim s).isEmpty)).getD "node"
  let bootMjs := Toolchain.webRuntimeDir / "boot.mjs"
  let ssgMjs := Toolchain.webRuntimeDir / "ssg-prerender.mjs"
  let ep0 := hostEpoch[0]?.getD 42
  let ep1 := hostEpoch[1]?.getD 1
  let ep2 := hostEpoch[2]?.getD 1
  let script :=
    "const fs=require('fs'),{pathToFileURL}=require('url');" ++
    "(async()=>{" ++
    "const mod=await import(pathToFileURL(process.argv[1]).href);" ++
    "const create=mod.default||mod.createLakeportRuntime;" ++
    "const coreBytes=fs.readFileSync(process.argv[2]);" ++
    "const coreMod=await WebAssembly.compile(coreBytes);" ++
    "const ph={};" ++
    "for(const imp of WebAssembly.Module.imports(coreMod)){" ++
    "if(imp.module==='lakeport_placeholders'&&imp.kind==='function'){" ++
    "ph[imp.name]=()=>{throw new Error('unpatched_placeholder:'+imp.name);};}}" ++
    "const bootPath=process.argv[3],ssgPath=process.argv[4];" ++
    "if(fs.existsSync(bootPath)&&fs.existsSync(ssgPath)){" ++
    "const {mount,unmount}=await import(pathToFileURL(bootPath).href);" ++
    "const {loadPage}=await import(pathToFileURL(ssgPath).href);" ++
    "const doc=loadPage('<html><head></head><body><div id=\"lakeport-root\"></div><div id=\"lakeport-status\"></div></body></html>',{url:'https://app.example/'});" ++
    "const errs=[];" ++
    s!"const s=await mount(\{app:'core-smoke',hostEpoch:\{owner:{ep0},lifetime:{ep1},reload:{ep2}},caps:\{publicCap:262144,heldCap:262144},hmr:false,manageHistory:false,wasmFactory:create,document:doc,logError:false,onError:e=>errs.push(e.message||String(e)),instantiateWasm(imports,cb)\{" ++
    "const merged={...imports,lakeport_placeholders:{...(imports.lakeport_placeholders||{}),...ph}};" ++
    "WebAssembly.instantiate(coreMod,merged).then(inst=>cb(inst,coreMod)).catch(e=>{console.error(e);process.exit(2);});" ++
    "return {};}});" ++
    "if(!s||errs.length>0)throw new Error('core_mount_failed:'+errs.join(';'));" ++
    "unmount(doc.getElementById('lakeport-root'));" ++
    "}else{" ++
    "const rt=await create({instantiateWasm(imports,cb){" ++
    "const merged={...imports,lakeport_placeholders:{...(imports.lakeport_placeholders||{}),...ph}};" ++
    "WebAssembly.instantiate(coreMod,merged).then(inst=>cb(inst,coreMod)).catch(e=>{console.error(e);process.exit(2);});" ++
    "return {};}});" ++
    "if(typeof rt._lp_open==='function'&&typeof rt._lp_init==='function'){" ++
    "const id=rt._lp_open(65536,262144,262144);const rc=rt._lp_init(id);" ++
    "if(typeof rt._lp_dispose==='function')rt._lp_dispose(id);" ++
    "if(typeof rt._lp_release==='function')rt._lp_release(id);" ++
    "if(rc<0)throw new Error('core_init_failed:'+rc);}}" ++
    "console.log('ok');" ++
    "})().catch(e=>{console.error(e.message||String(e));process.exit(1);});"
  let r ← try
      IO.Process.output { cmd := nodeCmd, args := #["-e", script, jsPath.toString, corePath.toString, bootMjs.toString, ssgMjs.toString] }
    catch e =>
      return .error s!"node core-only smoke invocation failed: {e}"
  if r.exitCode != 0 then
    return .error s!"core-only startup failed without deferred chunk: {strTrim r.stderr}"
  return .ok ()

/-- Verify that both split Wasm chunks (`core.wasm` and `chunk-deferred.wasm`) pass V8/Node
    `WebAssembly.compile` structural & type validation. -/
def verifySplitModulesInNode (corePath deferredPath : System.FilePath) : IO (Except String Unit) := do
  let nodeCmd := ((← IO.getEnv "LAKEPORT_NODE").filter (fun s => !(strTrim s).isEmpty)).getD "node"
  let script :=
    "const fs=require('fs');" ++
    "(async()=>{" ++
    "const c=await WebAssembly.compile(fs.readFileSync(process.argv[1]));" ++
    "const d=await WebAssembly.compile(fs.readFileSync(process.argv[2]));" ++
    "const ph=WebAssembly.Module.imports(c).filter(i=>i.module==='lakeport_placeholders').length;" ++
    "const di=WebAssembly.Module.imports(d).length;" ++
    "console.log(JSON.stringify({ok:true,placeholderImports:ph,deferredImports:di}));" ++
    "})().catch(e=>{console.error(e.message||String(e));process.exit(1);});"
  let r ← try
      IO.Process.output { cmd := nodeCmd, args := #["-e", script, corePath.toString, deferredPath.toString] }
    catch e =>
      return .error s!"node WebAssembly.compile invocation failed: {e}"
  if r.exitCode != 0 then
    return .error s!"Node WebAssembly.compile validation failed: {strTrim r.stderr}"
  return .ok ()

/-- Invoke Binaryen `wasm-split` on `inputWasm` to emit real `coreWasmPath` + `deferredWasmPath`
    plus `placeholderMapPath`. -/
def runBinaryenWasmSplit
    (inputWasm : System.FilePath)
    (coreWasmPath : System.FilePath)
    (deferredWasmPath : System.FilePath)
    (splitFuncs : Array String)
    (deferredModules : Array String := #[])
    (verifyWithNode : Bool := false) : IO (Except String SplitExecutionResult) := do
  let bin := Toolchain.wasmSplitBin
  if !(← bin.pathExists) then
    return .error s!"Binaryen wasm-split not found at {bin}"
  if splitFuncs.isEmpty then
    return .error "empty split function list"
  if let some par := coreWasmPath.parent then IO.FS.createDirAll par
  if let some par := deferredWasmPath.parent then IO.FS.createDirAll par

  let listFile := System.FilePath.mk (coreWasmPath.toString ++ ".split-funcs.txt")
  IO.FS.writeFile listFile ("\n".intercalate splitFuncs.toList ++ "\n")

  let splitArgs : Array String := #[
    "--split",
    s!"--split-funcs=@{listFile}",
    "--placeholder-namespace=lakeport_placeholders",
    "--import-namespace=lakeport_primary",
    "--export-prefix=lp_split_",
    "--placeholdermap",
    "-o1", coreWasmPath.toString,
    "-o2", deferredWasmPath.toString
  ] ++ Toolchain.wasmOptFeatureFlags ++ #[inputWasm.toString]

  let r ← try
      IO.Process.output { cmd := bin.toString, args := splitArgs }
    catch e =>
      try IO.FS.removeFile listFile catch _ => pure ()
      return .error s!"wasm-split spawn failed: {e}"
  try IO.FS.removeFile listFile catch _ => pure ()

  if r.exitCode != 0 then
    return .error s!"wasm-split failed (exit {r.exitCode}): {strTrim r.stderr}"
  if !(← isValidWasmMagic coreWasmPath) || !(← isValidWasmMagic deferredWasmPath) then
    return .error "wasm-split did not produce valid primary and secondary Wasm binaries"

  let placeholderMapPath := System.FilePath.mk (coreWasmPath.toString ++ ".placeholders")
  let placeholderCount ←
    if ← placeholderMapPath.pathExists then
      let txt ← IO.FS.readFile placeholderMapPath
      pure ((txt.splitOn "\n").filter (fun l => !(strTrim l).isEmpty)).length
    else
      pure 0

  let mut nodeVerified := false
  if verifyWithNode then
    match ← verifySplitModulesInNode coreWasmPath deferredWasmPath with
    | .ok () => nodeVerified := true
    | .error e => return .error e

  return .ok {
    coreWasmPath, deferredWasmPath, placeholderMapPath,
    placeholderCount,
    splitFuncCount := splitFuncs.size,
    deferredModules,
    nodeVerified,
    argv := #[bin.toString] ++ splitArgs
  }

private def compressChunkArtifacts (p : System.FilePath) (release : Bool) : IO Unit := do
  let brQ : Nat := if release then 11 else 4
  let _ ← IO.Process.output { cmd := "sh", args := #["-c", "gzip -c -9 \"$1\" > \"$1.gz\"", "_", p.toString] }
  let _ ← WasmCache.brotliKeep p brQ

private def shouldEnableSplitting (routes : Array RouteHydrationEntry) (opts : SplitOptions) : Bool :=
  match opts.splitOverride with
  | some true => true
  | some false => false
  | none =>
    !opts.explicitSplitFuncs.isEmpty ||
    !opts.deferredModules.isEmpty ||
    !opts.deferredRoutes.isEmpty ||
    (routes.filter fun r => !r.staticOnly && r.strategy != "eager").size > 0 ||
    (routes.filter fun r => !r.staticOnly).size > 1

/-- An explicit split request succeeds only when a real split was produced. -/
def admitSplitOutcome (requested : Option Bool) (produced : Bool) (status : String) : Except String Unit :=
  if requested == some true && !produced then
    .error s!"required Wasm split was not produced: {status}"
  else .ok ()

theorem admitSplitOutcome_required_failure (status : String) :
    admitSplitOutcome (some true) false status =
      .error s!"required Wasm split was not produced: {status}" := by rfl

theorem admitSplitOutcome_required_success (status : String) :
    admitSplitOutcome (some true) true status = .ok () := by rfl

theorem admitSplitOutcome_auto (produced : Bool) (status : String) :
    admitSplitOutcome none produced status = .ok () := by
  cases produced <;> rfl

def validSplitManifestDigest (value : String) : Bool :=
  value.length == 64 && value.toList.all (fun c => ('0' ≤ c && c ≤ '9') || ('a' ≤ c && c ≤ 'f'))

/-- Decode the shared, data-only ESM contract. The admitted mode installs the
    entire split pair before initialization; this never certifies lazy roots. -/
def makeSplitStartupDescriptor (contractText manifestSha : String) : Except String Lean.Json := do
  if !validSplitManifestDigest manifestSha then
    throw "invalid split startup manifest digest"
  let raw := strTrim contractText
  let contractPrefix := "export default Object.freeze("
  if !raw.startsWith contractPrefix || !raw.endsWith ");" then
    throw "invalid split startup contract encoding"
  let contract ← Lean.Json.parse (strTake (strDrop raw contractPrefix.length) (raw.length - contractPrefix.length - 2))
  let schema ← contract.getObjValAs? String "schema"
  let mode ← contract.getObjValAs? String "mode"
  let manifestSchema ← contract.getObjValAs? String "manifestSchema"
  let chunks ← contract.getObjVal? "initializationChunks"
  let progressive ← contract.getObjValAs? Bool "progressive"
  if schema != "lakeport-split-startup/1" || mode != "verified-eager" ||
      manifestSchema != "lakeport-hydration-manifest/1" || progressive ||
      chunks != Lean.Json.arr #[.str "core", .str "deferred"] then
    throw "unsupported split startup contract"
  return Lean.Json.mkObj [
    ("schema", .str schema), ("mode", .str mode),
    ("url", .str s!"/hydration-manifest-{manifestSha}.json"), ("sha256", .str manifestSha),
    ("initializationChunks", chunks), ("progressive", .bool false)]

theorem makeSplitStartupDescriptor_rejects_bad_digest (contractText manifestSha : String)
    (h : validSplitManifestDigest manifestSha = false) :
    makeSplitStartupDescriptor contractText manifestSha = .error "invalid split startup manifest digest" := by
  unfold makeSplitStartupDescriptor
  rw [h]
  rfl

/-- Emit a pinned split startup descriptor aligned with the formally proven manifest
    `loadingMode`. Fail-closed: upgrades to `"progressive-deferred"` (`initializationChunks: ["core"]`,
    `progressive: true`) strictly when `loadingMode == "progressive-deferred"` AND the base
    contract + digest validate; otherwise emits the conservative `"verified-eager"` descriptor. -/
def makeSplitStartupDescriptorForMode
    (contractText manifestSha loadingMode : String) : Except String Lean.Json := do
  let eagerDesc ← makeSplitStartupDescriptor contractText manifestSha
  if loadingMode == "progressive-deferred" then
    return Lean.Json.mkObj [
      ("schema", .str "lakeport-split-startup/1"),
      ("mode", .str "progressive-deferred"),
      ("url", .str s!"/hydration-manifest-{manifestSha}.json"),
      ("sha256", .str manifestSha),
      ("initializationChunks", .arr #[.str "core"]),
      ("progressive", .bool true)
    ]
  else
    return eagerDesc

theorem makeSplitStartupDescriptorForMode_rejects_bad_digest
    (contractText manifestSha loadingMode : String)
    (h : validSplitManifestDigest manifestSha = false) :
    makeSplitStartupDescriptorForMode contractText manifestSha loadingMode =
      .error "invalid split startup manifest digest" := by
  unfold makeSplitStartupDescriptorForMode
  rw [makeSplitStartupDescriptor_rejects_bad_digest contractText manifestSha h]
  rfl

/-- Final transport bytes remain pinned after bundle hooks have settled. -/
def verifySplitStartupArtifacts (webDir : System.FilePath) (manifestSha : String) : IO (Except String Unit) := do
  if !validSplitManifestDigest manifestSha then
    return .error "invalid final split manifest digest"
  let pinned := webDir / s!"hydration-manifest-{manifestSha}.json"
  if !(← pinned.pathExists) || (← Ffi.sha256File pinned.toString) != manifestSha then
    return .error "pinned split manifest changed after emission"
  if (← Ffi.sha256File (webDir / "hydration-manifest.json").toString) != manifestSha then
    return .error "split manifest alias changed after emission"
  let manifest ← match Lean.Json.parse (← IO.FS.readFile pinned) with
    | .ok value => pure value
    | .error err => return .error err
  let entries : Except String (Array (String × String)) := do
    let core ← manifest.getObjVal? "core_chunk"
    let secondary ← manifest.getObjValAs? (Array Lean.Json) "deferred_chunks"
    if secondary.size != 1 then throw "unsupported final split partition count"
    let deferred := secondary[0]!
    let mut pins := #[]
    for (entry, pathKey, shaKey) in #[(core, "wasm", "wasm_sha256"),
        (core, "js", "js_sha256"), (core, "monolithic_fallback_wasm", "monolithic_fallback_sha256"),
        (deferred, "wasm", "wasm_sha256"), (deferred, "placeholder_map", "placeholder_map_sha256")] do
      pins := pins.push (← entry.getObjValAs? String pathKey, ← entry.getObjValAs? String shaKey)
    pins := pins.push ("/wasm/app_lp2.js", ← core.getObjValAs? String "js_sha256")
    return pins
  let pins ← match entries with
    | .ok value => pure value
    | .error err => return .error err
  for (path, expected) in pins do
    if !validSplitManifestDigest expected then
      return .error "invalid final split artifact digest"
    if !path.startsWith "/wasm/" ||
        !(path.splitOn "/" |>.drop 1).all (fun part => !part.isEmpty && part != "." && part != "..") then
      return .error "noncanonical final split artifact path"
    let file := webDir / strDrop path 1
    if !(← file.pathExists) || (← Ffi.sha256File file.toString) != expected then
      return .error s!"split artifact changed after emission: {path}"
  return .ok ()

/-- Emit deterministic `dist/web/hydration-manifest.json` and, when code-splitting is enabled and
    Binaryen `wasm-split` is available, execute real Wasm splitting into `wasm/core.wasm` and
    `wasm/chunk-deferred.wasm` with full SHA-256 digests and compressed sizes. -/
def emitHydrationManifest
    (webDir : System.FilePath)
    (appName : String)
    (webMode : String)
    (release : Bool)
    (moduleOrder : Array String)
    (moduleDeps : Std.HashMap String (Array String))
    (routes : Array RouteHydrationEntry)
    (extraSymPath : Option System.FilePath := none)
    (splitOpts : SplitOptions := {})
    (contentAddressed : Bool := false)
    : IO (Except String (System.FilePath × Lean.Json)) := do
  let wasmPath ← do
    if ← (webDir / "wasm/app_lp2.wasm").pathExists then pure (webDir / "wasm/app_lp2.wasm")
    else pure (webDir / "app_lp2.wasm")
  let jsPath ← do
    if ← (webDir / "wasm/app_lp2.js").pathExists then pure (webDir / "wasm/app_lp2.js")
    else pure (webDir / "app_lp2.js")
  if !(← wasmPath.pathExists) then
    return .error s!"Wasm artifact missing for hydration manifest: {wasmPath}"
  let wasmDir := wasmPath.parent.getD webDir

  let jsSha ← if ← jsPath.pathExists then Ffi.sha256File jsPath.toString else pure ""
  let (jsRaw, jsGz, jsBr) ← if ← jsPath.pathExists then SizeReport.measureCompressedSizes jsPath else pure (0, 0, 0)
  let (wasmSplitAvail, wasmSplitVer) ← probeWasmSplit

  let wantSplit := shouldEnableSplitting routes splitOpts
  let mut splitStatus : String :=
    if splitOpts.splitOverride == some false then "disabled-by-flag"
    else if !wantSplit then "eager-single-route"
    else if !wasmSplitAvail then "wasm-split-not-installed"
    else "pending"

  let mut splitResOpt : Option SplitExecutionResult := none
  if wantSplit && wasmSplitAvail then
    match ← inspectWasmFuncs wasmPath extraSymPath with
    | .error err =>
      splitStatus := s!"inspect-failed: {err}"
    | .ok ftRaw =>
      let ft := refineWasmTableByModuleGraph ftRaw moduleOrder moduleDeps
      let (defMods, splitFuncs) := computeDeferredTargets ft moduleOrder moduleDeps routes splitOpts
      if splitFuncs.isEmpty then
        splitStatus := "no-splittable-deferred-functions"
      else
        let coreOut := wasmDir / "core.wasm"
        let defOut := wasmDir / "chunk-deferred.wasm"
        match ← runBinaryenWasmSplit wasmPath coreOut defOut splitFuncs defMods splitOpts.verifyWithNode with
        | .ok sr =>
          let initRoots := computeInitRoots ft
          let initReachable := computeInitReachable ft
          let totalFuncs := ft.numFuncImports + ft.numDefinedFuncs
          let mut defIdxs : Array Nat := #[]
          let mut allDefResolved := true
          for binId in splitFuncs do
            match resolveFuncIdToIdx ft binId with
            | some idx => defIdxs := defIdxs.push idx
            | none => allDefResolved := false
          let (phTargets, phOk) ← parsePlaceholderTargets ft sr.placeholderMapPath
          let mut callEdges : Array (Nat × Nat) := #[]
          for (caller, callees) in ft.directCalls.toList do
            for callee in callees do
              callEdges := callEdges.push (caller, callee)
          let mut indirectEdges : Array (Nat × Nat) := #[]
          for (caller, callees) in ft.indirectSlotCalls.toList do
            for callee in callees do
              indirectEdges := indirectEdges.push (caller, callee)
          let planSpec : SplitPlanSpec := {
            totalFuncs
            callGraphComplete := ft.callGraphComplete && allDefResolved && phOk
            initRoots := initRoots.toList
            initReachable := initReachable.toList
            deferredFuncs := defIdxs.toList
            placeholderTargets := phTargets
            callEdges := callEdges.toList
            indirectEdges := indirectEdges.toList
          }
          let staticAdmitted := admitSplitPlan planSpec
          let hasLpOpen := ft.coreExportedFuncIdxs.toList.any fun idx =>
            let nm := ft.exportedFuncNames.getD idx ""
            nm == "lp_open" || nm == "_lp_open"
          let runtimeCoreOk ←
            if staticAdmitted && splitOpts.verifyWithNode && hasLpOpen && (← jsPath.pathExists) then
              match ← verifyCoreOnlyStartupInNode jsPath sr.coreWasmPath splitOpts.hostEpoch with
              | .ok () => pure true
              | .error _ => pure false
            else
              pure true
          let progressiveAdmitted := staticAdmitted && runtimeCoreOk
          let loadingMode := if progressiveAdmitted then "progressive-deferred" else "verified-eager-joint"
          let srValidated : SplitExecutionResult := { sr with loadingMode, progressiveAdmitted }
          compressChunkArtifacts srValidated.coreWasmPath release
          compressChunkArtifacts srValidated.deferredWasmPath release
          splitResOpt := some srValidated
          splitStatus := "split-active"
        | .error err =>
          splitStatus := s!"split-failed: {err}"

  match admitSplitOutcome splitOpts.splitOverride splitResOpt.isSome splitStatus with
  | .error err => return .error err
  | .ok () => pure ()

  let analyzeStructureJson (p : System.FilePath) (sym? : Option System.FilePath) : IO Lean.Json := do
    match ← SizeReport.analyzeWasm p 0 sym? with
    | .ok wb =>
      pure <| Lean.Json.mkObj [
        ("defined_functions", .num wb.numDefinedFuncs),
        ("imports", .num wb.numImports),
        ("exports", .num wb.numExports),
        ("indirect_table_size", .num wb.tableMaxOrInit),
        ("elem_segments", .num wb.elemCount),
        ("subsystems", .arr (wb.subsystems.map fun (nm, cnt, b) => Lean.Json.mkObj [
          ("name", .str nm), ("functions", .num cnt), ("code_bytes", .num b)
        ]))
      ]
    | .error _ =>
      pure <| Lean.Json.mkObj []

  let (splittingMode, manifestLoadingMode, splitPlanAdmitted, coreChunkJson, deferredChunksJson, deferredModSet) ← match splitResOpt with
    | some sr =>
      let coreSha ← Ffi.sha256File sr.coreWasmPath.toString
      let (coreRaw, coreGz, coreBr) ← SizeReport.measureCompressedSizes sr.coreWasmPath
      let coreMeta ← analyzeStructureJson sr.coreWasmPath none
      let defSha ← Ffi.sha256File sr.deferredWasmPath.toString
      let (defRaw, defGz, defBr) ← SizeReport.measureCompressedSizes sr.deferredWasmPath
      let defMeta ← analyzeStructureJson sr.deferredWasmPath none
      let monoSha ← Ffi.sha256File wasmPath.toString
      let phSha ← if ← sr.placeholderMapPath.pathExists then Ffi.sha256File sr.placeholderMapPath.toString else pure ""
      let coreRel := if contentAddressed then s!"/wasm/core-{coreSha}.wasm" else "/wasm/core.wasm"
      let defRel := if contentAddressed then s!"/wasm/deferred-{defSha}.wasm" else "/wasm/chunk-deferred.wasm"
      let jsRel := if contentAddressed then s!"/wasm/factory-{jsSha}.mjs" else "/wasm/app_lp2.js"
      let mapRel := if contentAddressed then s!"/wasm/placeholders-{phSha}.map" else "/wasm/core.wasm.placeholders"
      if contentAddressed then
        for (src, rel) in #[(sr.coreWasmPath, coreRel), (sr.deferredWasmPath, defRel),
            (jsPath, jsRel), (sr.placeholderMapPath, mapRel)] do
          let dest := webDir / strDrop rel 1
          for suffix in #["", ".gz", ".br"] do
            let artifactSource := System.FilePath.mk (src.toString ++ suffix)
            if ← artifactSource.pathExists then
              Toolchain.copyFileVerified artifactSource (System.FilePath.mk (dest.toString ++ suffix))
      let coreObj := Lean.Json.mkObj [
        ("id", .str "core"),
        ("wasm", .str coreRel),
        ("wasm_sha256", .str coreSha),
        ("wasm_raw_bytes", .num coreRaw),
        ("wasm_gzip_bytes", .num coreGz),
        ("wasm_brotli_bytes", .num coreBr),
        ("monolithic_fallback_wasm", .str "/wasm/app_lp2.wasm"),
        ("monolithic_fallback_sha256", .str monoSha),
        ("js", .str jsRel),
        ("js_sha256", .str jsSha),
        ("js_raw_bytes", .num jsRaw),
        ("js_gzip_bytes", .num jsGz),
        ("js_brotli_bytes", .num jsBr),
        ("wasm_structure", coreMeta)
      ]
      let defObj := Lean.Json.mkObj [
        ("id", .str "deferred"),
        ("wasm", .str defRel),
        ("wasm_sha256", .str defSha),
        ("wasm_raw_bytes", .num defRaw),
        ("wasm_gzip_bytes", .num defGz),
        ("wasm_brotli_bytes", .num defBr),
        ("placeholder_map", .str mapRel),
        ("placeholder_map_sha256", .str phSha),
        ("placeholder_count", .num sr.placeholderCount),
        ("placeholder_namespace", .str "lakeport_placeholders"),
        ("import_namespace", .str "lakeport_primary"),
        ("export_prefix", .str "lp_split_"),
        ("split_function_count", .num sr.splitFuncCount),
        ("node_wasm_validated", .bool sr.nodeVerified),
        ("modules", .arr (sr.deferredModules.map Lean.Json.str)),
        ("wasm_structure", defMeta)
      ]
      pure ("wasm-split-deferred", sr.loadingMode, sr.progressiveAdmitted, coreObj, Lean.Json.arr #[defObj], sr.deferredModules)
    | none =>
      let wasmSha ← Ffi.sha256File wasmPath.toString
      let (wasmRaw, wasmGz, wasmBr) ← SizeReport.measureCompressedSizes wasmPath
      let wasmMetaJson ← analyzeStructureJson wasmPath extraSymPath
      let coreObj := Lean.Json.mkObj [
        ("id", .str "core"),
        ("wasm", .str "/wasm/app_lp2.wasm"),
        ("wasm_sha256", .str wasmSha),
        ("wasm_raw_bytes", .num wasmRaw),
        ("wasm_gzip_bytes", .num wasmGz),
        ("wasm_brotli_bytes", .num wasmBr),
        ("js", .str "/wasm/app_lp2.js"),
        ("js_sha256", .str jsSha),
        ("js_raw_bytes", .num jsRaw),
        ("js_gzip_bytes", .num jsGz),
        ("js_brotli_bytes", .num jsBr),
        ("wasm_structure", wasmMetaJson)
      ]
      pure ("eager-core", "eager-core", false, coreObj, Lean.Json.arr #[], #[])

  let hasDeferredChunk := splitResOpt.isSome
  let modEntries : Array Lean.Json := moduleOrder.map fun m =>
    let deps := Toolchain.sortByteOrder (moduleDeps.getD m #[])
    let chunkId := if hasDeferredChunk && deferredModSet.contains m then "deferred" else "core"
    Lean.Json.mkObj [
      ("module", .str m),
      ("chunk", .str chunkId),
      ("deps", .arr (deps.map Lean.Json.str))
    ]

  let routeEntries : Array Lean.Json := routes.map fun r =>
    let isDeferredRoute := hasDeferredChunk && !r.staticOnly &&
      (if splitPlanAdmitted then
         splitOpts.deferredRoutes.contains r.route || r.strategy == "deferred" ||
         (splitOpts.deferredRoutes.isEmpty && r.route != "/")
       else
         splitOpts.deferredRoutes.contains r.route || r.route != "/" || splitOpts.splitOverride == some true)
    let chunksJson : Lean.Json :=
      if r.staticOnly then .arr #[]
      else if isDeferredRoute then .arr #[.str "core", .str "deferred"]
      else .arr #[.str "core"]
    Lean.Json.mkObj [
      ("route", .str r.route),
      ("html", .str r.htmlFile),
      ("static_only", .bool r.staticOnly),
      ("strategy", .str r.strategy),
      ("chunks", chunksJson)
    ]

  let manifest := Lean.Json.mkObj [
    ("schema", .str "lakeport-hydration-manifest/1"),
    ("app", .str appName),
    ("web_mode", .str webMode),
    ("release", .bool release),
    ("splitting_mode", .str splittingMode),
    ("loading_mode", .str manifestLoadingMode),
    ("split_plan_admitted", .bool splitPlanAdmitted),
    ("streaming_instantiation", .bool true),
    ("scheduler", Lean.Json.mkObj [
      ("module", .str "/runtime/hydration-scheduler.mjs"),
      ("priorities", .arr #[.str "interaction", .str "visible", .str "nearby", .str "below-fold", .str "idle"]),
      ("root_margin", .str "200px 0px"),
      ("proactive_drain_budget_ms", .num 8)
    ]),
    ("core_chunk", coreChunkJson),
    ("deferred_chunks", deferredChunksJson),
    ("toolchain_capabilities", Lean.Json.mkObj [
      ("wasm_split_available", .bool wasmSplitAvail),
      ("wasm_split_version", .str wasmSplitVer),
      ("secondary_module_split_status", .str splitStatus)
    ]),
    ("modules", .arr modEntries),
    ("routes", .arr routeEntries)
  ]

  let outPath := webDir / "hydration-manifest.json"
  Toolchain.saveJson outPath manifest
  return .ok (outPath, manifest)

end LakeportCli.WasmSplit
