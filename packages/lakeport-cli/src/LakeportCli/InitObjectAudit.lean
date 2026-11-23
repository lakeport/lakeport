import LakeportCli.InitSemanticSpec

namespace LakeportCli.InitObjectAudit

private def readLE (b : ByteArray) (startOffset count : Nat) : Except String Nat := do
  unless startOffset + count <= b.size do throw "truncated integer"
  let mut value := 0
  for i in [:count] do value := value + (b[startOffset + i]!.toNat <<< (8 * i))
  return value

private def cString (b : ByteArray) (startOffset limit : Nat) : Except String String := do
  unless startOffset < limit && limit <= b.size do throw "string outside table"
  for i in [startOffset:limit] do
    if b[i]! == 0 then
      match String.fromUTF8? (b.extract startOffset i) with
      | some s => return s
      | none => throw "non-UTF8 section name"
  throw "unterminated section name"

def forbiddenSection (name : String) : Bool :=
  InitSemanticSpec.isForbiddenInitSectionName name || name == ".init" || name == ".fini"

def admitInventory (sections : List String) : Except String (List String) :=
  if sections.any forbiddenSection then .error "forbidden initialization metadata"
  else .ok sections

theorem admitInventory_sound (sections accepted : List String)
    (h : admitInventory sections = .ok accepted) :
    accepted = sections ∧ sections.any forbiddenSection = false := by
  unfold admitInventory at h
  split at h <;> simp_all

def admitInitFunctions (count : Nat) (consumed : Bool) : Except String Unit :=
  if count == 0 && consumed then .ok ()
  else .error "Wasm linking init_funcs present"

theorem admitInitFunctions_sound (count : Nat) (consumed : Bool)
    (h : admitInitFunctions count consumed = .ok ()) : count = 0 ∧ consumed = true := by
  unfold admitInitFunctions at h
  split at h <;> simp_all

def admitElfSection (kind : Nat) (name : String) : Except String Unit :=
  if [14, 15, 16].contains kind || forbiddenSection name then
    .error s!"ELF initialization section: type={kind} name={name}"
  else .ok ()

theorem admitElfSection_sound (kind : Nat) (name : String)
    (h : admitElfSection kind name = .ok ()) :
    [14, 15, 16].contains kind = false ∧ forbiddenSection name = false := by
  unfold admitElfSection at h
  split at h <;> simp_all

private def appendSection (sections : Array String) (name : String) : Except String (Array String) :=
  if forbiddenSection name then .error s!"object initialization section: {name}"
  else .ok (sections.push name)

/-- Inspect the actual ELF64 little-endian AMD64 relocatable section table.
Extended numbering and malformed/truncated tables refuse. This is initialization
metadata inspection, not complete ELF validation or a native-code sandbox. -/
def inspectElf (b : ByteArray) : Except String (List String) := do
  unless b.size >= 64 && (b.extract 0 7).data.toList == [127, 69, 76, 70, 2, 1, 1] do
    throw "not an ELF64 little-endian object"
  unless (← readLE b 16 2) == 1 && (← readLE b 18 2) == 62 &&
      (← readLE b 20 4) == 1 && (← readLE b 52 2) == 64 do
    throw "unsupported ELF type, target or header"
  let table ← readLE b 40 8
  let entry ← readLE b 58 2
  let count ← readLE b 60 2
  let namesIndex ← readLE b 62 2
  unless entry == 64 && count > 0 && namesIndex > 0 && namesIndex < count &&
      table >= 64 && table + entry * count <= b.size do
    throw "unsupported or truncated ELF section table"
  let namesHeader := table + namesIndex * entry
  unless (← readLE b (namesHeader + 4) 4) == 3 do throw "ELF section names are not STRTAB"
  let names ← readLE b (namesHeader + 24) 8
  let namesSize ← readLE b (namesHeader + 32) 8
  unless namesSize > 0 && names + namesSize <= b.size do throw "truncated ELF name table"
  let mut sections := #[]
  for i in [:count] do
    let header := table + i * entry
    let nameOffset ← readLE b header 4
    let kind ← readLE b (header + 4) 4
    let offset ← readLE b (header + 24) 8
    let size ← readLE b (header + 32) 8
    unless nameOffset < namesSize do throw "ELF section name outside table"
    unless kind == 8 || offset + size <= b.size do throw "truncated ELF section payload"
    let name ← cString b (names + nameOffset) (names + namesSize)
    if i == 0 then
      unless name.isEmpty && kind == 0 do throw "invalid ELF null section"
    else
      unless !name.isEmpty do throw "unnamed ELF section"
      admitElfSection kind name
      sections := sections.push name
  unless !sections.isEmpty do throw "empty ELF section inventory"
  admitInventory sections.toList

private def uleb (b : ByteArray) (startOffset limit : Nat) : Except String (Nat × Nat) := do
  let mut value := 0
  for i in [:5] do
    unless startOffset + i < limit && limit <= b.size do throw "truncated Wasm u32 LEB"
    let byte := b[startOffset + i]!.toNat
    if i == 4 && byte > 15 then throw "Wasm u32 LEB overflow"
    value := value + ((byte % 128) <<< (7 * i))
    if byte < 128 then return (value, startOffset + i + 1)
  throw "unterminated Wasm u32 LEB"

private def wasmName (b : ByteArray) (startOffset limit : Nat) : Except String (String × Nat) := do
  let (length, start) ← uleb b startOffset limit
  unless start + length <= limit do throw "truncated Wasm name"
  let some name := String.fromUTF8? (b.extract start (start + length)) | throw "non-UTF8 Wasm name"
  unless !name.toList.contains '\x00' do throw "NUL in Wasm metadata name"
  return (name, start + length)

private def linkingSegments (b : ByteArray) (startOffset limit : Nat) : Except String Unit := do
  let (count, start) ← uleb b startOffset limit
  unless count <= limit - start do throw "impossible Wasm segment count"
  let mut pos := start
  for _ in [:count] do
    let (name, afterName) ← wasmName b pos limit
    if forbiddenSection name then throw s!"Wasm initialization segment: {name}"
    let (_, afterAlign) ← uleb b afterName limit
    let (_, afterFlags) ← uleb b afterAlign limit
    pos := afterFlags
  unless pos == limit do throw "trailing Wasm segment metadata"

/-- Linking subsection 6 contains constructor entries, not a top-level custom
section named `init_funcs`. Inspect it rather than relying on section names. -/
private def linking (b : ByteArray) (startOffset limit : Nat) : Except String Unit := do
  let (version, start) ← uleb b startOffset limit
  unless version == 2 do throw "unsupported Wasm linking metadata version"
  let mut pos := start
  let mut seen : Array Nat := #[]
  for _ in [:limit - start + 1] do
    if pos == limit then return
    unless pos < limit do throw "linking cursor outside section"
    let kind := b[pos]!.toNat
    unless [5, 6, 7, 8].contains kind && !seen.contains kind do
      throw "unknown or duplicate Wasm linking subsection"
    seen := seen.push kind
    let (length, body) ← uleb b (pos + 1) limit
    let ending := body + length
    unless ending <= limit do throw "truncated Wasm linking subsection"
    if kind == 6 then
      let (count, afterCount) ← uleb b body ending
      admitInitFunctions count (afterCount == ending)
    if kind == 5 then linkingSegments b body ending
    pos := ending
  throw "Wasm linking scan exhausted"

/-- Inspect actual Wasm section framing and linking constructor/segment metadata.
It refuses start sections, init arrays and linking init functions. It does not
validate function bodies, relocations, imports or arbitrary executable behavior. -/
def inspectWasm (b : ByteArray) : Except String (List String) := do
  unless b.size >= 8 && (b.extract 0 8).data.toList == [0, 97, 115, 109, 1, 0, 0, 0] do
    throw "not a Wasm v1 object"
  let mut pos := 8
  let mut sections := #[]
  let mut seen : Array Nat := #[]
  let mut sawLinking := false
  for _ in [:b.size + 1] do
    if pos == b.size then
      unless sawLinking do throw "Wasm object lacks linking metadata"
      return ← admitInventory sections.toList
    unless pos < b.size do throw "Wasm cursor outside object"
    let kind := b[pos]!.toNat
    unless kind <= 13 && (kind == 0 || !seen.contains kind) do
      throw "unknown or duplicate Wasm section"
    if kind == 8 then throw "Wasm start section present"
    if kind != 0 then seen := seen.push kind
    let (length, body) ← uleb b (pos + 1) b.size
    let ending := body + length
    unless ending <= b.size do throw "truncated Wasm section"
    if kind == 0 then
      let (name, afterName) ← wasmName b body ending
      sections ← appendSection sections name
      if name == "init_funcs" then throw "Wasm custom init_funcs present"
      if name == "linking" then
        if sawLinking then throw "duplicate Wasm linking metadata"
        linking b afterName ending
        sawLinking := true
    else sections := sections.push s!"wasm.section.{kind}"
    pos := ending
  throw "Wasm section scan exhausted"

end LakeportCli.InitObjectAudit
