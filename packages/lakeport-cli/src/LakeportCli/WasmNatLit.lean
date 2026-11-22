import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain

namespace LakeportCli.WasmNatLit

/-! ## Thresholds & Constants (Doc 132 §2, `wasm32_natlit_persist.py`) -/

/-- Minimum Nat literal requiring persistent heap once-cell lowering on 32-bit `wasm32` (`2^31`). -/
def MIN_PERSIST : Nat := 2147483648

/-- Maximum Nat literal emitted un-hoisted by 64-bit host `lean -c` (`2^63 - 1`). -/
def MAX_PERSIST : Nat := 9223372036854775807

/-- Sanity upper bound on decimal Nat literal parsing (`2^1024 - 1`). -/
def MAX_DECIMAL : Nat := (2 ^ 1024) - 1

/-- Inclusive lower bound `2^31`. -/
def loBound : Nat := MIN_PERSIST

/-- Exclusive upper bound `2^63`. -/
def hiBound : Nat := 9223372036854775808

/-- Canonical Lean C header include anchor line. -/
def includeAnchor : String := "#include <lean/lean.h>"

/-! ## Lossless 1-Byte-Per-Char (`latin-1`) & Raw `ByteArray` Line Helpers -/

/-- Decode arbitrary bytes 1-to-1 as ISO-8859-1 (`latin-1`) codepoints `U+0000..U+00FF`. -/
def bytesToLatin1 (b : ByteArray) : String := Id.run do
  let mut cs : Array Char := Array.mkEmpty b.size
  for i in [0:b.size] do
    cs := cs.push (Char.ofNat (b.get! i).toNat)
  return String.ofList cs.toList

/-- Encode ISO-8859-1 (`latin-1`) codepoints `U+0000..U+00FF` 1-to-1 back into a `ByteArray`. -/
def latin1ToBytes (s : String) : ByteArray := Id.run do
  let cs := s.toList
  let mut out : Array UInt8 := Array.mkEmpty cs.length
  for c in cs do
    out := out.push (UInt8.ofNat (c.toNat % 256))
  return ByteArray.mk out

/-- Split a `ByteArray` on `0x0A` (`'\n'`), preserving exact byte sequences on every line. -/
def splitLinesBytes (b : ByteArray) : Array ByteArray := Id.run do
  let n := b.size
  let mut lines : Array ByteArray := #[]
  let mut start : Nat := 0
  for i in [0:n] do
    if b.get! i == 0x0A then
      lines := lines.push (b.extract start i)
      start := i + 1
  lines := lines.push (b.extract start n)
  return lines

/-- Join an array of line `ByteArray`s with `0x0A` (`'\n'`). Inverse of `splitLinesBytes`. -/
def joinLinesBytes (lines : Array ByteArray) : ByteArray := Id.run do
  if lines.isEmpty then return ByteArray.empty
  let mut total : Nat := lines.size - 1
  for ln in lines do
    total := total + ln.size
  let mut out : Array UInt8 := Array.mkEmpty total
  for idx in [0:lines.size] do
    if idx > 0 then
      out := out.push 0x0A
    let ln := lines[idx]!
    for k in [0:ln.size] do
      out := out.push (ln.get! k)
  return ByteArray.mk out

/-! ## Helper Block & Rewritten Call-Site Generators -/

/-- Exact C initializer expression for `(n, form)` (`"u"` or `"s"`). -/
def callText (n : Nat) (form : String) : String :=
  if form == "u" then
    "lean_unsigned_to_nat(" ++ toString n ++ "u)"
  else
    "lean_cstr_to_nat(\"" ++ toString n ++ "\")"

/-- Exact helper lines inserted immediately after `#include <lean/lean.h>` for sorted `(N, form)` pairs. -/
def blockFor (values : Array (Nat × String)) : Array String := Id.run do
  let mut out : Array String := #[
    "/* LP2 Stage 3b wasm32 persistent-Nat lowering (wasm32_natlit_persist.py, Report 132): Nat literals in",
    "   [2^31, 2^63) are heap bignums on wasm32 but were emitted untracked by the 64-bit host compiler. */"
  ]
  for (n, form) in values do
    let ns := toString n
    out := out.push ("static lean_object* __lp2_w32_nat_" ++ ns ++ " = NULL;")
    out := out.push ("static lean_once_cell_t __lp2_w32_nat_" ++ ns ++ "_once = LEAN_ONCE_CELL_INITIALIZER;")
    out := out.push ("static lean_object* _init___lp2_w32_nat_" ++ ns ++ "(void) {")
    out := out.push ("    return " ++ callText n form ++ ";")
    out := out.push "}"
  return out

/-- Exact rewritten standalone assignment line for `(indent, lhs, n)`. -/
def onceLine (indent lhs : String) (n : Nat) : String :=
  let ns := toString n
  indent ++ lhs ++ " = lean_obj_once(&__lp2_w32_nat_" ++ ns ++
    ", &__lp2_w32_nat_" ++ ns ++ "_once, _init___lp2_w32_nat_" ++ ns ++ ");"

/-! ## Low-Level `ByteArray` Pattern Matchers -/

@[inline] private def isDigitByte (b : UInt8) : Bool :=
  0x30 <= b && b <= 0x39

@[inline] private def isIdentStartByte (b : UInt8) : Bool :=
  (0x41 <= b && b <= 0x5A) || (0x61 <= b && b <= 0x7A) || b == 0x5F

@[inline] private def isIdentContByte (b : UInt8) : Bool :=
  isIdentStartByte b || isDigitByte b

private def bytesMatchAt (hay : ByteArray) (offset : Nat) (pat : ByteArray) : Bool := Id.run do
  if offset + pat.size > hay.size then return false
  for k in [0:pat.size] do
    if hay.get! (offset + k) != pat.get! k then return false
  return true

private def patUnsigned : ByteArray := "lean_unsigned_to_nat(".toUTF8
private def patCstr : ByteArray := "lean_cstr_to_nat(\"".toUTF8
private def patStatic : ByteArray := "static ".toUTF8
private def patLeanExport : ByteArray := "LEAN_EXPORT ".toUTF8
private def patIncludeBytes : ByteArray := includeAnchor.toUTF8
private def patIfdefCpp : ByteArray := "#ifdef __cplusplus".toUTF8
private def patExternC : ByteArray := "extern \"C\" {".toUTF8
private def patEndif : ByteArray := "#endif".toUTF8

private def parseDecimalSlice? (b : ByteArray) (start stop : Nat) : Option Nat := Id.run do
  if stop <= start || stop > b.size then return none
  if stop - start > 320 then return none
  let mut acc : Nat := 0
  for i in [start:stop] do
    let d := b.get! i
    if !isDigitByte d then return none
    acc := acc * 10 + (d.toNat - 0x30)
  if acc > MAX_DECIMAL then return none
  return some acc

private structure RawNatCall where
  offset : Nat
  endOffset : Nat
  value : Nat
  digits : String
  form : String

/-- Try matching `lean_unsigned_to_nat(<digits>[u])` or `lean_cstr_to_nat("<digits>")` at `offset`. -/
private def matchNatCallAt? (b : ByteArray) (offset : Nat) : Option RawNatCall := Id.run do
  let n := b.size
  if bytesMatchAt b offset patUnsigned then
    let dStart := offset + patUnsigned.size
    let mut dEnd := dStart
    while dEnd < n && isDigitByte (b.get! dEnd) do
      dEnd := dEnd + 1
    if dEnd > dStart then
      let endPos? : Option Nat :=
        if dEnd + 1 < n && b.get! dEnd == 0x75 && b.get! (dEnd + 1) == 0x29 then
          some (dEnd + 2)
        else if dEnd < n && b.get! dEnd == 0x29 then
          some (dEnd + 1)
        else
          none
      if let some endPos := endPos? then
        if let some val := parseDecimalSlice? b dStart dEnd then
          let digStr := bytesToLatin1 (b.extract dStart dEnd)
          return some { offset, endOffset := endPos, value := val, digits := digStr, form := "u" }
  if bytesMatchAt b offset patCstr then
    let dStart := offset + patCstr.size
    let mut dEnd := dStart
    while dEnd < n && isDigitByte (b.get! dEnd) do
      dEnd := dEnd + 1
    if dEnd > dStart && dEnd + 1 < n && b.get! dEnd == 0x22 && b.get! (dEnd + 1) == 0x29 then
      if let some val := parseDecimalSlice? b dStart dEnd then
        let digStr := bytesToLatin1 (b.extract dStart dEnd)
        return some { offset, endOffset := dEnd + 2, value := val, digits := digStr, form := "s" }
  return none

/-- Scan all `lean_unsigned_to_nat` / `lean_cstr_to_nat` decimal literal calls in `b`. -/
private def scanAllNatCalls (b : ByteArray) : Array RawNatCall := Id.run do
  let n := b.size
  let mut out : Array RawNatCall := #[]
  let mut i : Nat := 0
  while i < n do
    let ch := b.get! i
    if ch == 0x6C then -- 'l'
      match matchNatCallAt? b i with
      | some call =>
        out := out.push call
        i := call.endOffset
      | none =>
        i := i + 1
    else
      i := i + 1
  return out

/-- Return all in-range `[2^31, 2^63)` calls as `(byteOffset, value, form)`. -/
def inRangeCalls (b : ByteArray) : Array (Nat × Nat × String) := Id.run do
  let mut out : Array (Nat × Nat × String) := #[]
  for c in scanAllNatCalls b do
    if MIN_PERSIST <= c.value && c.value <= MAX_PERSIST then
      out := out.push (c.offset, c.value, c.form)
  return out

/-- Return all Nat literal values `>= 2^63` in `b` (recorded in manifests for audit). -/
def ge2Pow63Literals (b : ByteArray) : Array Nat := Id.run do
  let mut out : Array Nat := #[]
  for c in scanAllNatCalls b do
    if c.value >= hiBound then
      out := out.push c.value
  return out

/-- Match C function header `^(?:static |LEAN_EXPORT )*[A-Za-z_][A-Za-z0-9_]*\*? (?P<name>[A-Za-z_][A-Za-z0-9_]*)\([^;]*\) ?\{$`. -/
private def matchFuncHeader? (ln : ByteArray) : Option String := Id.run do
  let n := ln.size
  let mut i : Nat := 0
  while true do
    if bytesMatchAt ln i patStatic then
      i := i + patStatic.size
    else if bytesMatchAt ln i patLeanExport then
      i := i + patLeanExport.size
    else
      break
  if i >= n || !isIdentStartByte (ln.get! i) then return none
  i := i + 1
  while i < n && isIdentContByte (ln.get! i) do
    i := i + 1
  if i < n && ln.get! i == 0x2A then -- '*'
    i := i + 1
  if i >= n || ln.get! i != 0x20 then return none -- ' '
  i := i + 1
  if i >= n || !isIdentStartByte (ln.get! i) then return none
  let nameStart := i
  i := i + 1
  while i < n && isIdentContByte (ln.get! i) do
    i := i + 1
  let nameEnd := i
  if i >= n || ln.get! i != 0x28 then return none -- '('
  let paramStart := i + 1
  -- Must end with `) {` or `){`
  let paramEnd? : Option Nat :=
    if n >= paramStart + 3 &&
        ln.get! (n - 3) == 0x29 && ln.get! (n - 2) == 0x20 && ln.get! (n - 1) == 0x7B then
      some (n - 3)
    else if n >= paramStart + 2 &&
        ln.get! (n - 2) == 0x29 && ln.get! (n - 1) == 0x7B then
      some (n - 2)
    else
      none
  match paramEnd? with
  | none => return none
  | some paramEnd =>
    for k in [paramStart:paramEnd] do
      if ln.get! k == 0x3B then return none -- ';'
    return some (bytesToLatin1 (ln.extract nameStart nameEnd))

private structure StandaloneMatch where
  indent : String
  lhs : String
  callRelOffset : Nat
  call : RawNatCall

/-- Match `^(?P<indent>[ \t]*)(?P<lhs>[A-Za-z_][A-Za-z0-9_]*) = <nat_call>;$`. -/
private def matchAssignmentLine? (ln : ByteArray) : Option StandaloneMatch := Id.run do
  let n := ln.size
  let mut i : Nat := 0
  while i < n && (ln.get! i == 0x20 || ln.get! i == 0x09) do
    i := i + 1
  let indentEnd := i
  if i >= n || !isIdentStartByte (ln.get! i) then return none
  i := i + 1
  while i < n && isIdentContByte (ln.get! i) do
    i := i + 1
  let lhsEnd := i
  -- Expect `" = "`
  if i + 3 > n || ln.get! i != 0x20 || ln.get! (i + 1) != 0x3D || ln.get! (i + 2) != 0x20 then
    return none
  let callStart := i + 3
  match matchNatCallAt? ln callStart with
  | none => return none
  | some call =>
    if call.endOffset + 1 != n || ln.get! call.endOffset != 0x3B then -- ';'
      return none
    return some {
      indent := bytesToLatin1 (ln.extract 0 indentEnd)
      lhs := bytesToLatin1 (ln.extract indentEnd lhsEnd)
      callRelOffset := callStart
      call := call
    }

private def countSubbytes (hay needle : ByteArray) : Nat := Id.run do
  if needle.isEmpty || needle.size > hay.size then return 0
  let mut cnt : Nat := 0
  let mut i : Nat := 0
  while i + needle.size <= hay.size do
    if bytesMatchAt hay i needle then
      cnt := cnt + 1
      i := i + needle.size
    else
      i := i + 1
  return cnt

private def replaceFirstSubbytes? (hay needle : ByteArray) : Option ByteArray := Id.run do
  if needle.isEmpty || needle.size > hay.size then return none
  let limit := hay.size - needle.size
  for i in [0 : limit + 1] do
    if bytesMatchAt hay i needle then
      let pre := hay.extract 0 i
      let post := hay.extract (i + needle.size) hay.size
      return some (pre ++ post)
  return none

private def collectSortedValues (occs : Array NatLitOcc) : Except String (Array (Nat × String)) := do
  let mut forms : Array (Nat × String) := #[]
  for o in occs do
    match forms.find? (fun (v, _) => v == o.value) with
    | some (_, prevForm) =>
      if prevForm != o.form then
        .error s!"inconsistent Nat literal form for {o.value}: {prevForm} vs {o.form}"
    | none =>
      forms := forms.push (o.value, o.form)
  return forms.qsort (fun a b => a.1 < b.1)

/-! ## Core Lowering, Inverse Transform & Self-Audit -/

/-- Lower a C translation unit `ByteArray`. Returns `(rewrittenBytes, occurrences)`.
    When no literal in `[2^31, 2^63)` occurs, returns `(before, #[])` untouched. -/
def lowerBytes (before : ByteArray) : Except String (ByteArray × Array NatLitOcc) := do
  let calls := inRangeCalls before
  if calls.isEmpty then
    return (before, #[])

  let lines := splitLinesBytes before
  let mut offsets : Array Nat := Array.mkEmpty lines.size
  let mut pos : Nat := 0
  for ln in lines do
    offsets := offsets.push pos
    pos := pos + ln.size + 1

  let mut occs : Array NatLitOcc := #[]
  let mut forms : Array (Nat × String) := #[]
  let mut curFunc : Option String := none
  let mut covered : Array Nat := #[]
  let mut firstFuncIdx : Option Nat := none
  let mut incIndices : Array Nat := #[]

  for i in [0:lines.size] do
    let ln := lines[i]!
    if ln == patIncludeBytes then
      incIndices := incIndices.push i
    if let some fnName := matchFuncHeader? ln then
      if firstFuncIdx.isNone then
        firstFuncIdx := some i
      curFunc := some fnName
    if let some m := matchAssignmentLine? ln then
      let n := m.call.value
      if MIN_PERSIST <= n && n <= MAX_PERSIST then
        if m.call.digits != toString n then
          throw s!"non-canonical Nat literal digits '{m.call.digits}'"
        match forms.find? (fun (v, _) => v == n) with
        | some (_, prevForm) =>
          if prevForm != m.call.form then
            throw s!"inconsistent Nat literal form for {n}: {prevForm} vs {m.call.form}"
        | none =>
          forms := forms.push (n, m.call.form)
        covered := covered.push (offsets[i]! + m.callRelOffset)
        let origStr := bytesToLatin1 ln
        let rewStr := onceLine m.indent m.lhs n
        occs := occs.push {
          line := i + 1
          function := curFunc
          lhs := m.lhs
          value := n
          form := m.call.form
          original := origStr
          rewritten := rewStr
        }

  -- Verify 100% of in-range calls sit on standalone assignment lines
  let mut strayCount : Nat := 0
  for (off, _, _) in calls do
    if !covered.contains off then
      strayCount := strayCount + 1
  if strayCount != 0 || occs.size != calls.size then
    throw s!"non-statement in-range Nat literal occurrences: {strayCount} stray (matched {occs.size} of {calls.size})"

  -- Determine insertion line index (primary: right after `#include <lean/lean.h>`)
  let insertAfterIdx : Nat ←
    if incIndices.size == 1 then
      let inc0 := incIndices[0]!
      if let some ff := firstFuncIdx then
        if !(inc0 < ff) then
          throw s!"#include <lean/lean.h> at line {inc0 + 1} appears after first function at line {ff + 1}"
      for o in occs do
        if !(o.line - 1 > inc0) then
          throw s!"Nat literal occurrence at line {o.line} precedes #include <lean/lean.h>"
      pure (inc0 + 1)
    else if incIndices.size > 1 then
      throw s!"expected at most one #include <lean/lean.h> line, found {incIndices.size}"
    else
      -- Fallback for synthetic test snippets without `#include <lean/lean.h>`: look for `extern "C"` block
      let mut cppAnchor : Option Nat := none
      if lines.size >= 3 then
        for k in [0 : lines.size - 2] do
          if lines[k]! == patIfdefCpp && lines[k + 1]! == patExternC && lines[k + 2]! == patEndif then
            if cppAnchor.isNone then
              cppAnchor := some (k + 3)
      let posIdx := cppAnchor.getD 0
      for o in occs do
        if !(o.line - 1 >= posIdx) then
          throw s!"Nat literal occurrence at line {o.line} precedes header anchor"
      pure posIdx

  let values := forms.qsort (fun a b => a.1 < b.1)
  let mut newLines := lines
  for o in occs do
    newLines := newLines.set! (o.line - 1) (latin1ToBytes o.rewritten)

  let blkLines := (blockFor values).map latin1ToBytes
  let pre := newLines.extract 0 insertAfterIdx
  let post := newLines.extract insertAfterIdx newLines.size
  let finalLines := pre ++ blkLines ++ post
  return (joinLinesBytes finalLines, occs)

/-- Independent post-audit of `(before, after, occs)` including exact byte-for-byte inverse transform check. -/
def auditBytes (before after : ByteArray) (occs : Array NatLitOcc) : NatLitAudit := Id.run do
  if occs.isEmpty then
    let rem := (inRangeCalls after).size
    return {
      remainingInRangeCallsOutsideHelpers := rem
      helpers := 0
      onceCallSites := 0
      inverseTransformReproducesInput := (rem == 0 && before == after)
    }

  let values ← match collectSortedValues occs with
    | .ok vs => pure vs
    | .error _ =>
      return {
        remainingInRangeCallsOutsideHelpers := (inRangeCalls after).size
        helpers := 0
        onceCallSites := 0
        inverseTransformReproducesInput := false
      }

  let blkLines := blockFor values
  let blkText := "\n".intercalate blkLines.toList ++ "\n"
  let blkBytes := latin1ToBytes blkText

  let blkCount := countSubbytes after blkBytes
  if blkCount != 1 then
    return {
      remainingInRangeCallsOutsideHelpers := (inRangeCalls after).size
      helpers := values.size
      onceCallSites := 0
      inverseTransformReproducesInput := false
    }

  let rest ← match replaceFirstSubbytes? after blkBytes with
    | some r => pure r
    | none =>
      return {
        remainingInRangeCallsOutsideHelpers := (inRangeCalls after).size
        helpers := values.size
        onceCallSites := 0
        inverseTransformReproducesInput := false
      }

  let rem := (inRangeCalls rest).size
  let mut checksOk := (rem == 0)

  for (n, form) in values do
    let ns := toString n
    let expectedHelper :=
      latin1ToBytes ("static lean_object* _init___lp2_w32_nat_" ++ ns ++ "(void) {\n    return " ++
        callText n form ++ ";\n}")
    if countSubbytes after expectedHelper != 1 then
      checksOk := false
    let refNeedle := latin1ToBytes ("&__lp2_w32_nat_" ++ ns ++ ",")
    let expectedSites := (occs.filter (fun o => o.value == n)).size
    if countSubbytes rest refNeedle != expectedSites then
      checksOk := false

  let oncePrefix := latin1ToBytes "lean_obj_once(&__lp2_w32_nat_"
  let totalOnceSites := countSubbytes rest oncePrefix
  if totalOnceSites != occs.size then
    checksOk := false

  let beforeLines := splitLinesBytes before
  let afterLines := splitLinesBytes after
  if afterLines.size != beforeLines.size + blkLines.size then
    checksOk := false

  let mut invLines := splitLinesBytes rest
  let mut restoreOk := true
  for o in occs do
    if o.line == 0 || o.line > invLines.size then
      restoreOk := false
    else
      let idx := o.line - 1
      if invLines[idx]! != latin1ToBytes o.rewritten then
        restoreOk := false
      else
        invLines := invLines.set! idx (latin1ToBytes o.original)

  let reconstructed := joinLinesBytes invLines
  let invReproduces := checksOk && restoreOk && (reconstructed == before)
  return {
    remainingInRangeCallsOutsideHelpers := rem
    helpers := values.size
    onceCallSites := totalOnceSites
    inverseTransformReproducesInput := invReproduces
  }

/-- Read `cIn`, lower & self-audit in-memory, assert audit invariants, write `cOut`, and return `(occs, audit)`. -/
def lowerFile (cIn cOut : System.FilePath) : IO (Array NatLitOcc × NatLitAudit) := do
  let before ← IO.FS.readBinFile cIn
  let (after, occs) ← match lowerBytes before with
    | .ok res => pure res
    | .error msg => throw <| IO.userError s!"wasm32 Nat literal lowering failed for {cIn}: {msg}"
  let audit := auditBytes before after occs
  if !audit.inverseTransformReproducesInput || audit.remainingInRangeCallsOutsideHelpers != 0 then
    throw <| IO.userError
      s!"wasm32 Nat literal self-audit failed for {cIn}: remaining={audit.remainingInRangeCallsOutsideHelpers}, inverse={audit.inverseTransformReproducesInput}"
  if let some par := cOut.parent then
    IO.FS.createDirAll par
  let needWrite ←
    if ← cOut.pathExists then
      let existing ← IO.FS.readBinFile cOut
      pure (existing != after)
    else
      pure true
  if needWrite then
    IO.FS.writeBinFile cOut after
  return (occs, audit)

/-! ## Stage 3b Manifest Verification (`wasm32_natlit_persist.py --check`) -/

private partial def collectCFilesRelSorted (base : System.FilePath) : IO (Array String) := do
  let baseStr := base.toString
  let pfx := if baseStr.endsWith "/" then baseStr else baseStr ++ "/"
  let rec walk (dir : System.FilePath) (acc : Array String) : IO (Array String) := do
    if !(← dir.pathExists) then return acc
    let entries ← dir.readDir
    let mut cur := acc
    for e in entries do
      let p := e.path
      if ← p.isDir then
        cur ← walk p cur
      else
        let pStr := p.toString
        if pStr.endsWith ".c" && pStr.startsWith pfx then
          cur := cur.push (strDrop pStr pfx.length)
    return cur
  let rels ← walk base #[]
  return rels.qsort Toolchain.byteLt

private partial def jsonEq (a b : Lean.Json) : Bool :=
  match a, b with
  | .null, .null => true
  | .bool x, .bool y => x == y
  | .num x, .num y => x == y
  | .str x, .str y => x == y
  | .arr xs, .arr ys =>
    if xs.size != ys.size then false
    else Id.run do
      for i in [0:xs.size] do
        if !jsonEq xs[i]! ys[i]! then return false
      return true
  | .obj _, .obj _ =>
    let kvsA := (jsonObjToArray a).qsort (fun x y => Toolchain.byteLt x.1 y.1)
    let kvsB := (jsonObjToArray b).qsort (fun x y => Toolchain.byteLt x.1 y.1)
    if kvsA.size != kvsB.size then false
    else Id.run do
      for i in [0:kvsA.size] do
        let (ka, va) := kvsA[i]!
        let (kb, vb) := kvsB[i]!
        if ka != kb || !jsonEq va vb then return false
      return true
  | _, _ => false

private def jsonObjStringMap (j : Lean.Json) : Except String (Array (String × String)) := do
  match j with
  | .obj _ =>
    let mut out : Array (String × String) := #[]
    for (k, v) in jsonObjToArray j do
      match v with
      | .str s => out := out.push (k, s)
      | _ => .error s!"expected string value for key '{k}'"
    return out
  | _ => .error "expected JSON object"

private def lookupStrMap? (m : Array (String × String)) (k : String) : Option String :=
  match m.find? (fun ( key, _ ) => key == k) with
  | some (_, v) => some v
  | none => none

/-- Verify Stage 3b `natlit-manifest.json` against the pinned Stage 3 receipt chain, all 840 C inputs,
    all 27 rewritten C outputs on disk, and all 83 occurrences. Returns `#[]` when everything matches. -/
def checkStage3bManifest (manifestPath : System.FilePath := Toolchain.s3bTaskCache / "natlit-manifest.json") :
    IO (Array String) := do
  let mut errs : Array String := #[]
  if !(← manifestPath.pathExists) then
    return #[s!"manifest not found: {manifestPath}"]

  let old ← try
      Toolchain.loadJson manifestPath
    catch e =>
      return #[s!"failed to parse manifest {manifestPath}: {e}"]

  -- 1. Verify Stage 3 receipt pin
  let s3ReceiptPath := Toolchain.s3Dir / "stage3-5-wasm-receipt-v1.json"
  let s3Expected := match Toolchain.historicalStage3bPins.find? (fun (p, _) => p == s3ReceiptPath.toString) with
    | some (_, h) => h
    | none => "73d44645573af833120ef1e4b8ffc1c60d03c958f122f2a9901ae5a603a6a27c"
  try
    let _ ← Toolchain.checkPins #[(s3ReceiptPath.toString, s3Expected)] "Stage 3 receipt"
  catch e =>
    return #[toString e]

  let recJson ← try
      Toolchain.loadJson s3ReceiptPath
    catch e =>
      return #[s!"failed to read Stage 3 receipt: {e}"]

  let exceptStrEq (r : Except String String) (want : String) : Bool :=
    match r with
    | .ok s => s == want
    | .error _ => false
  let exceptStrShow (r : Except String String) : String :=
    match r with
    | .ok s => s
    | .error e => s!"<error: {e}>"

  let wiJson := match recJson.getObjVal? "watched_inputs" with | .ok v => v | .error _ => .null
  let s2r := Toolchain.s2Dir / "stage2-native-receipt-v1.json"
  if !(← s2r.pathExists) then
    return #[s!"missing Stage 2 receipt: {s2r}"]
  let s2rSha ← Ffi.sha256File s2r.toString
  if !exceptStrEq (wiJson.getObjValAs? String s2r.toString) s2rSha then
    errs := errs.push "Stage 2 receipt SHA-256 does not match Stage 3 watched_inputs"

  let ev := Toolchain.s2Dir / "evidence/stage1-c-comparison-v1.json"
  if !(← ev.pathExists) then
    return #[s!"missing stage1-c-comparison: {ev}"]
  let s2Json ← Toolchain.loadJson s2r
  let evSha ← Ffi.sha256File ev.toString
  let evCopies := match s2Json.getObjVal? "evidence_copies" with | .ok v => v | .error _ => .null
  if !exceptStrEq (evCopies.getObjValAs? String ev.toString) evSha then
    errs := errs.push "stage1-c-comparison-v1.json SHA-256 does not match Stage 2 evidence_copies"

  let evJson ← Toolchain.loadJson ev
  let mut e2bTable : Array (String × String) := #[]
  match evJson.getObjVal? "rows" with
  | .ok (.arr rows) =>
    for r in rows do
      match r.getObjValAs? String "module", r.getObjValAs? String "fresh_c_sha256" with
      | .ok modName, .ok sha => e2bTable := e2bTable.push (modName ++ ".c", sha)
      | _, _ => errs := errs.push "malformed row in stage1-c-comparison-v1.json"
  | _ => errs := errs.push "missing rows array in stage1-c-comparison-v1.json"

  let cer := Toolchain.ce2Dir / "entry2-root-receipt-v1.json"
  if !(← cer.pathExists) then
    return #[s!"missing entry2-root receipt: {cer}"]
  let cerSha ← Ffi.sha256File cer.toString
  if !exceptStrEq (wiJson.getObjValAs? String cer.toString) cerSha then
    errs := errs.push "entry2-root receipt SHA-256 does not match Stage 3 watched_inputs"

  let cerJson ← Toolchain.loadJson cer
  let ce2Table ← match cerJson.getObjVal? "closure_C" >>= jsonObjStringMap with
    | .ok m => pure m
    | .error e =>
      errs := errs.push s!"entry2-root closure_C error: {e}"
      pure #[]

  let stdTable ← match (recJson.getObjVal? "libStd" >>= fun j => j.getObjVal? "generated_c_sha256") >>= jsonObjStringMap with
    | .ok m => pure m
    | .error e =>
      errs := errs.push s!"Stage 3 libStd.generated_c_sha256 error: {e}"
      pure #[]

  let e2bBase := Toolchain.stage2AttemptDir / "closure/c"
  let ce2Base := Toolchain.ce2Dir / "closure-c"
  let stdBase := Toolchain.s3TaskCache / "std-c"

  let closuresJson := match recJson.getObjVal? "closures" with | .ok v => v | .error _ => .null
  let e2bCDir := closuresJson.getObjVal? "Entry2BringupRoot" >>= fun j => j.getObjValAs? String "c_dir"
  let ce2CDir := closuresJson.getObjVal? "ComponentEntry2Root" >>= fun j => j.getObjValAs? String "c_dir"
  if !exceptStrEq e2bCDir e2bBase.toString then
    errs := errs.push s!"Entry2BringupRoot c_dir mismatch: {exceptStrShow e2bCDir}"
  if !exceptStrEq ce2CDir ce2Base.toString then
    errs := errs.push s!"ComponentEntry2Root c_dir mismatch: {exceptStrShow ce2CDir}"

  -- 2. Verify tool path & tool_sha256 (supporting retired Python manifest via `allowRetiredPy := true`)
  let expectedToolPath := (Toolchain.s3bDir / "build/wasm32_natlit_persist.py").toString
  let oldTool := match old.getObjValAs? String "tool" with | .ok s => s | .error _ => ""
  let oldToolSha := match old.getObjValAs? String "tool_sha256" with | .ok s => s | .error _ => ""
  if oldTool != expectedToolPath then
    errs := errs.push s!"manifest tool mismatch: got '{oldTool}', expected '{expectedToolPath}'"
  if oldToolSha.isEmpty then
    errs := errs.push "manifest missing tool_sha256"
  else
    try
      let _ ← Toolchain.checkPins #[(expectedToolPath, oldToolSha)] "wasm32_natlit_persist.py" (allowRetiredPy := true)
    catch e =>
      errs := errs.push (toString e)

  if !errs.isEmpty then
    return errs

  -- 3. Recompute all 3 trees (840 files) and compare with both disk `rewritten-c` and `old`
  let rewrittenRoot := (manifestPath.parent.getD Toolchain.s3bTaskCache) / "rewritten-c"
  let specs : Array (String × System.FilePath × Array (String × String) × (Nat × Nat × Nat)) := #[
    ("e2b", e2bBase, e2bTable, (168, 9, 33)),
    ("ce2", ce2Base, ce2Table, (178, 9, 33)),
    ("std", stdBase, stdTable, (494, 9, 17))
  ]

  let mut treesPairs : List (String × Lean.Json) := []
  let mut totFiles : Nat := 0
  let mut totAff : Nat := 0
  let mut totOcc : Nat := 0

  for (treeName, baseDir, boundMap, (expFiles, expAff, expOcc)) in specs do
    let onDisk ← collectCFilesRelSorted baseDir
    let boundKeys := (boundMap.map (·.1)).qsort Toolchain.byteLt
    if onDisk != boundKeys then
      errs := errs.push s!"{treeName}: on-disk C file list ({onDisk.size}) differs from receipt-bound set ({boundKeys.size})"
    else
      let mut affectedJson : Array Lean.Json := #[]
      let mut unchangedPairs : List (String × Lean.Json) := []
      let mut verifiedCount : Nat := 0
      let mut histCounts : Array (String × Nat) := #[]
      let mut ge63Json : Array Lean.Json := #[]
      let mut treeOccCount : Nat := 0

      for rel in onDisk do
        let fullIn := baseDir / rel
        let boundSha := (lookupStrMap? boundMap rel).getD ""
        let raw ← IO.FS.readBinFile fullIn
        let actualSha := Ffi.sha256Bytes raw
        if actualSha != boundSha then
          errs := errs.push s!"{treeName}/{rel}: input SHA-256 {actualSha} != bound {boundSha}"
        verifiedCount := verifiedCount + 1

        let member : String :=
          if treeName == "std" then
            (strTake rel (rel.length - 2)).replace "/" "_" ++ ".o"
          else
            ((System.FilePath.mk rel).fileStem.getD rel) ++ ".o"

        for bigVal in ge2Pow63Literals raw do
          ge63Json := ge63Json.push (Lean.Json.mkObj [
            ("file", .str rel),
            ("value", .num bigVal)
          ])

        match lowerBytes raw with
        | .error msg =>
          errs := errs.push s!"{treeName}/{rel}: lowerBytes error: {msg}"
        | .ok (afterBytes, occs) =>
          if occs.isEmpty then
            unchangedPairs := unchangedPairs ++ [(rel, Lean.Json.mkObj [
              ("member", .str member),
              ("sha256", .str boundSha)
            ])]
          else
            let audit := auditBytes raw afterBytes occs
            if !audit.inverseTransformReproducesInput || audit.remainingInRangeCallsOutsideHelpers != 0 then
              errs := errs.push s!"{treeName}/{rel}: auditBytes failed"
            let outPath := rewrittenRoot / treeName / rel
            let rewSha := Ffi.sha256Bytes afterBytes
            if !(← outPath.pathExists) then
              errs := errs.push s!"{treeName}/{rel}: missing rewritten file on disk: {outPath}"
            else
              let diskRewSha ← Ffi.sha256File outPath.toString
              if diskRewSha != rewSha then
                errs := errs.push s!"{treeName}/{rel}: rewritten file on disk SHA-256 {diskRewSha} != {rewSha}"

            for o in occs do
              let k := toString o.value
              match histCounts.findIdx? (fun ( key, _ ) => key == k) with
              | some idx =>
                let (_, prev) := histCounts[idx]!
                histCounts := histCounts.set! idx (k, prev + 1)
              | none =>
                histCounts := histCounts.push (k, 1)

            let distinctVals :=
              match collectSortedValues occs with
              | .ok vs => vs.map (fun (v, _) => Lean.Json.num v)
              | .error _ => #[]

            treeOccCount := treeOccCount + occs.size
            affectedJson := affectedJson.push (Lean.Json.mkObj [
              ("file", .str rel),
              ("member", .str member),
              ("input", .str fullIn.toString),
              ("input_sha256", .str boundSha),
              ("rewritten", .str outPath.toString),
              ("rewritten_sha256", .str rewSha),
              ("rewritten_bytes", .num afterBytes.size),
              ("distinct_values", .arr distinctVals),
              ("occurrences", .num occs.size),
              ("rewrites", .arr (occs.map NatLitOcc.toJson)),
              ("post_checks", audit.toJson)
            ])

      let gotTuple := (onDisk.size, affectedJson.size, treeOccCount)
      if gotTuple != (expFiles, expAff, expOcc) then
        errs := errs.push s!"{treeName}: got (files, affected, occurrences) = {gotTuple}, expected {(expFiles, expAff, expOcc)}"

      let histObj := Lean.Json.mkObj (histCounts.toList.map fun (k, cnt) => (k, Lean.Json.num cnt))
      let treeObj := Lean.Json.mkObj [
        ("files", .num onDisk.size),
        ("affected", .arr affectedJson),
        ("unchanged", Lean.Json.mkObj unchangedPairs),
        ("input_sha256_verified", .num verifiedCount),
        ("values_histogram", histObj),
        ("ge_2_63_literals", .arr ge63Json),
        ("unchanged_count", .num unchangedPairs.length),
        ("occurrences", .num treeOccCount)
      ]
      treesPairs := treesPairs ++ [(treeName, treeObj)]
      totFiles := totFiles + onDisk.size
      totAff := totAff + affectedJson.size
      totOcc := totOcc + treeOccCount

  if (totFiles, totAff, totOcc) != (840, 27, 83) then
    errs := errs.push s!"totals mismatch: got {(totFiles, totAff, totOcc)}, expected (840, 27, 83)"

  let faultC := Toolchain.stage2AttemptDir / "extra/c/Lp2FaultRoot.c"
  if !(← faultC.pathExists) then
    errs := errs.push s!"missing scratch fault root C file: {faultC}"
  else
    let faultBytes ← IO.FS.readBinFile faultC
    let faultSha ← Ffi.sha256File faultC.toString
    let faultInRange := (inRangeCalls faultBytes).size
    let recomputed := Lean.Json.mkObj [
      ("tool", .str expectedToolPath),
      ("tool_sha256", .str oldToolSha),
      ("range", .str "[2^31, 2^63)"),
      ("lo", .num loBound),
      ("hi", .num hiBound),
      ("trees", Lean.Json.mkObj treesPairs),
      ("totals", Lean.Json.mkObj [
        ("files", .num totFiles),
        ("affected_files", .num totAff),
        ("unchanged_files", .num (totFiles - totAff)),
        ("occurrences", .num totOcc),
        ("non_statement_occurrences", .num 0),
        ("remaining_in_range_calls_outside_helpers", .num 0)
      ]),
      ("scratch_only_Lp2FaultRoot_c", Lean.Json.mkObj [
        ("path", .str faultC.toString),
        ("sha256", .str faultSha),
        ("in_range_calls", .num faultInRange),
        ("rewritten", .bool false)
      ])
    ]
    if !jsonEq recomputed old then
      errs := errs.push "recomputed Stage 3b natlit manifest JSON differs from recorded manifest"

  return errs

end LakeportCli.WasmNatLit
