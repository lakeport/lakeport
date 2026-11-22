import Init.System.IO

/-!
# `RetirePython` — Pure Lean 4.35 Python Ledger & Retirement Tool

Generates and maintains the deterministic SHA-256 retirement ledger at
`docs/implementation/140-python-retirement-manifest.json` and performs safe,
two-phase retirement of `.py`, `.pyc`, and `__pycache__` artifacts with zero Python.
-/

namespace RetirePython

@[extern "lv_sha256_bytes"]
opaque sha256Bytes (b : @& ByteArray) : String

@[extern "lv_sha256_file"]
opaque sha256FileRaw (path : @& String) : IO String

@[extern "lv_getpid"]
opaque getPid : IO UInt32

@[extern "lv_lstat_kind"]
opaque lstatKind (path : @& String) : IO UInt8

@[extern "lv_list_dir"]
opaque listDir (path : @& String) : IO (Array String)

@[extern "lv_unlink_file"]
opaque unlinkFile (path : @& String) : IO Unit

@[extern "lv_rmdir_recursive"]
opaque rmdirRecursive (path : @& String) : IO Unit

@[extern "lv_atomic_write"]
opaque atomicWrite (tmpPath : @& String) (finalPath : @& String) (content : @& ByteArray) : IO Unit


def manifestRelPath : String := "docs/implementation/140-python-retirement-manifest.json"
def manifestSchema : String := "lakeport.python-retirement-manifest/v1"
def manifestDate : String := "2026-11-12"
def governanceRule : String :=
  "AGENTS.md: Existing receipts retain their historical paths; record relocation/retirement separately with hashes rather than rewriting accepted evidence."

/-- Exact Phase 1 safe retirement directory prefixes (repo-relative, trailing `/`). -/
def phase1Prefixes : Array String := #[
  "experiments/",
  "examples/command-bytes/",
  "examples/context-consumer/",
  "examples/context-display/",
  "examples/context-display-consumer/",
  "examples/data-codec/",
  "examples/session2-app/",
  "examples/wire2-app/",
  "packages/lakeport-core/",
  "packages/lakeport-codec/",
  "packages/lakeport-signals/",
  "packages/lakeport-memo/",
  "packages/lakeport-context/",
  "packages/lakeport-producer/",
  "packages/lakeport-data-codec/",
  "packages/lakeport-command-bytes/",
  "packages/lakeport-host/",
  "packages/lakeport-app/",
  "packages/lakeport-app-memo/",
  "packages/lakeport-session/",
  "packages/lakeport-web/"
]

def isPhase1Path (relPath : String) : Bool :=
  phase1Prefixes.any (fun pfx => relPath.startsWith pfx)

def phaseLabel (relPath : String) : String :=
  if isPhase1Path relPath then "phase1-initial" else "phase2-sweep-remaining"

/-- Strict C-locale (`memcmp` over UTF-8 `ByteArray`) ordering. -/
def byteLt (a b : String) : Bool :=
  let ba := a.toUTF8
  let bb := b.toUTF8
  let minLen := Nat.min ba.size bb.size
  let rec loop (i : Nat) : Bool :=
    if i >= minLen then
      ba.size < bb.size
    else
      let xa := ba.get! i
      let xb := bb.get! i
      if xa < xb then true
      else if xa > xb then false
      else loop (i + 1)
  loop 0

partial def stripTrailingSlash (s : String) : String :=
  if s.length > 1 && s.endsWith "/" then stripTrailingSlash (s.dropEnd 1).toString else s

def sha256File (path : String) : IO (Nat × String) := do
  let raw ← sha256FileRaw path
  match raw.splitOn ":" with
  | [szStr, hex] =>
    match szStr.toNat? with
    | some sz =>
      if hex.length == 64 then
        return (sz, hex)
      else
        throw <| IO.userError s!"malformed SHA-256 digest length for {path}: {raw}"
    | none =>
      throw <| IO.userError s!"malformed byte size for {path}: {raw}"
  | _ =>
    throw <| IO.userError s!"malformed lv_sha256_file output for {path}: {raw}"

/-! ## Minimal RFC 8259 JSON Value, Escape Printer & Parser -/

inductive JVal where
  | null
  | bool (b : Bool)
  | num (n : Nat)
  | str (s : String)
  | arr (xs : Array JVal)
  | obj (fields : Array (String × JVal))
  deriving Repr, BEq

private def hexDigit (n : Nat) : Char :=
  if n < 10 then Char.ofNat (48 + n) else Char.ofNat (87 + n)

def jsonEscapeString (s : String) : String := Id.run do
  let mut chars : Array Char := #['"']
  for c in s.toList do
    let n := c.toNat
    if c == '"' then
      chars := chars.push '\\' |>.push '"'
    else if c == '\\' then
      chars := chars.push '\\' |>.push '\\'
    else if c == '\n' then
      chars := chars.push '\\' |>.push 'n'
    else if c == '\r' then
      chars := chars.push '\\' |>.push 'r'
    else if c == '\t' then
      chars := chars.push '\\' |>.push 't'
    else if n < 32 then
      chars := chars.push '\\' |>.push 'u' |>.push '0' |>.push '0'
        |>.push (hexDigit (n / 16)) |>.push (hexDigit (n % 16))
    else
      chars := chars.push c
  chars := chars.push '"'
  return String.ofList chars.toList

private def isJsonWs (b : UInt8) : Bool :=
  b == 32 || b == 9 || b == 10 || b == 13

private def hexVal? (b : UInt8) : Option Nat :=
  let n := b.toNat
  if 48 ≤ n && n ≤ 57 then some (n - 48)
  else if 65 ≤ n && n ≤ 70 then some (n - 55)
  else if 97 ≤ n && n ≤ 102 then some (n - 87)
  else none

partial def parseJsonBytes (bytes : ByteArray) : Except String JVal := do
  let len := bytes.size
  let rec skipWs (i : Nat) : Nat :=
    if i < len && isJsonWs (bytes.get! i) then skipWs (i + 1) else i

  let parseHex4 (i : Nat) : Except String Nat := do
    if i + 4 > len then throw "JSON short \\uXXXX escape"
    let some h0 := hexVal? (bytes.get! i) | throw "JSON invalid hex escape"
    let some h1 := hexVal? (bytes.get! (i + 1)) | throw "JSON invalid hex escape"
    let some h2 := hexVal? (bytes.get! (i + 2)) | throw "JSON invalid hex escape"
    let some h3 := hexVal? (bytes.get! (i + 3)) | throw "JSON invalid hex escape"
    return (((h0 * 16 + h1) * 16 + h2) * 16 + h3)

  let rec parseStr (i : Nat) (acc : ByteArray) : Except String (String × Nat) := do
    if i >= len then throw "JSON unterminated string"
    let b := bytes.get! i
    if b == 34 then
      match String.fromUTF8? acc with
      | some s => return (s, i + 1)
      | none => throw "JSON invalid UTF-8 string"
    else if b == 92 then
      if i + 1 >= len then throw "JSON unterminated string escape"
      let esc := bytes.get! (i + 1)
      if esc == 34 then parseStr (i + 2) (acc.push 34)
      else if esc == 92 then parseStr (i + 2) (acc.push 92)
      else if esc == 47 then parseStr (i + 2) (acc.push 47)
      else if esc == 98 then parseStr (i + 2) (acc.push 8)
      else if esc == 102 then parseStr (i + 2) (acc.push 12)
      else if esc == 110 then parseStr (i + 2) (acc.push 10)
      else if esc == 114 then parseStr (i + 2) (acc.push 13)
      else if esc == 116 then parseStr (i + 2) (acc.push 9)
      else if esc == 117 then
        let cp ← parseHex4 (i + 2)
        let encoded := (String.singleton (Char.ofNat cp)).toUTF8
        parseStr (i + 6) (acc ++ encoded)
      else throw s!"JSON unsupported escape byte {esc}"
    else if b < 32 then
      throw "JSON unescaped control char in string"
    else
      parseStr (i + 1) (acc.push b)

  let rec parseNat (i : Nat) (acc : Nat) (digits : Nat) : Except String (Nat × Nat) :=
    if i < len then
      let b := bytes.get! i
      if 48 ≤ b && b ≤ 57 then
        parseNat (i + 1) (acc * 10 + (b.toNat - 48)) (digits + 1)
      else if digits == 0 then
        .error "JSON expected digit"
      else
        .ok (acc, i)
    else if digits == 0 then
      .error "JSON expected digit at EOF"
    else
      .ok (acc, i)

  let matchLit (i : Nat) (lit : String) : Except String Nat := do
    let lb := lit.toUTF8
    if i + lb.size > len then throw s!"JSON expected `{lit}`"
    for k in [:lb.size] do
      if bytes.get! (i + k) != lb.get! k then
        throw s!"JSON expected `{lit}`"
    return i + lb.size

  let rec parseVal (i0 : Nat) : Except String (JVal × Nat) := do
    let i := skipWs i0
    if i >= len then throw "JSON unexpected EOF"
    let b := bytes.get! i
    if b == 34 then
      let (s, j) ← parseStr (i + 1) ByteArray.empty
      return (.str s, j)
    else if b == 123 then -- '{'
      let j0 := skipWs (i + 1)
      if j0 < len && bytes.get! j0 == 125 then
        return (.obj #[], j0 + 1)
      let rec parseFields (pos : Nat) (acc : Array (String × JVal)) :
          Except String (Array (String × JVal) × Nat) := do
        let p := skipWs pos
        if p >= len || bytes.get! p != 34 then
          throw "JSON expected object key string"
        let (key, pAfterKey) ← parseStr (p + 1) ByteArray.empty
        let pColon := skipWs pAfterKey
        if pColon >= len || bytes.get! pColon != 58 then
          throw "JSON expected ':' after object key"
        let (val, pAfterVal) ← parseVal (pColon + 1)
        let acc' := acc.push (key, val)
        let pNext := skipWs pAfterVal
        if pNext >= len then throw "JSON unterminated object"
        let sep := bytes.get! pNext
        if sep == 44 then -- ','
          parseFields (pNext + 1) acc'
        else if sep == 125 then -- '}'
          return (acc', pNext + 1)
        else
          throw "JSON expected ',' or '}' in object"
      let (fields, jEnd) ← parseFields j0 #[]
      return (.obj fields, jEnd)
    else if b == 91 then -- '['
      let j0 := skipWs (i + 1)
      if j0 < len && bytes.get! j0 == 93 then
        return (.arr #[], j0 + 1)
      let rec parseElems (pos : Nat) (acc : Array JVal) : Except String (Array JVal × Nat) := do
        let (val, pAfterVal) ← parseVal pos
        let acc' := acc.push val
        let pNext := skipWs pAfterVal
        if pNext >= len then throw "JSON unterminated array"
        let sep := bytes.get! pNext
        if sep == 44 then -- ','
          parseElems (pNext + 1) acc'
        else if sep == 93 then -- ']'
          return (acc', pNext + 1)
        else
          throw "JSON expected ',' or ']' in array"
      let (elems, jEnd) ← parseElems j0 #[]
      return (.arr elems, jEnd)
    else if b == 116 then -- 'true'
      let j ← matchLit i "true"
      return (.bool true, j)
    else if b == 102 then -- 'false'
      let j ← matchLit i "false"
      return (.bool false, j)
    else if b == 110 then -- 'null'
      let j ← matchLit i "null"
      return (.null, j)
    else if 48 ≤ b && b ≤ 57 then
      let (n, j) ← parseNat i 0 0
      return (.num n, j)
    else
      throw s!"JSON unexpected byte {b} at offset {i}"

  let (root, endPos) ← parseVal 0
  let finalPos := skipWs endPos
  if finalPos != len then
    throw s!"JSON trailing garbage at offset {finalPos}"
  return root

def JVal.getField? (v : JVal) (key : String) : Except String JVal :=
  match v with
  | .obj fields =>
    match fields.find? (fun (k, _) => k == key) with
    | some (_, fv) => .ok fv
    | none => .error s!"missing JSON field `{key}`"
  | _ => .error s!"expected JSON object when looking up `{key}`"

def JVal.asStr (v : JVal) : Except String String :=
  match v with
  | .str s => .ok s
  | _ => .error "expected JSON string"

def JVal.asNat (v : JVal) : Except String Nat :=
  match v with
  | .num n => .ok n
  | _ => .error "expected JSON non-negative integer"

def JVal.asArr (v : JVal) : Except String (Array JVal) :=
  match v with
  | .arr xs => .ok xs
  | _ => .error "expected JSON array"

/-! ## Ledger Data Model, Snapshot Loading, Disk Walk & Sorted Merge -/

structure FileRecord where
  path : String
  bytes : Nat
  sha256 : String
  deriving Repr, BEq, Inhabited

structure ManifestEntry where
  path : String
  bytes : Nat
  sha256 : String
  phase : String
  status : String
  deriving Repr, BEq, Inhabited

/-- Deduplicate sorted `Array FileRecord` (when keys match, later element wins). -/
def dedupSortedRecords (sorted : Array FileRecord) : Array FileRecord := Id.run do
  let mut out : Array FileRecord := #[]
  for r in sorted do
    if out.isEmpty then
      out := out.push r
    else
      let last := out[out.size - 1]!
      if last.path == r.path then
        out := out.set! (out.size - 1) r
      else
        out := out.push r
  return out

def sortAndDedupRecords (records : Array FileRecord) : Array FileRecord :=
  let sorted := records.qsort (fun a b => byteLt a.path b.path)
  dedupSortedRecords sorted

/-- Parse pre-snapshot `py_sha256.txt` (`<sha256>  <path>`) and `py_sizes.txt` (`<bytes> <path>`). -/
def loadPreSnapshotRecords (repoRoot : String) (snapshotDir : String) : IO (Array FileRecord) := do
  let shaPath := s!"{snapshotDir}/py_sha256.txt"
  let sizePath := s!"{snapshotDir}/py_sizes.txt"
  let shaKind ← lstatKind shaPath
  let sizeKind ← lstatKind sizePath
  if shaKind != 1 || sizeKind != 1 then
    return #[]

  let rootPrefix := stripTrailingSlash repoRoot ++ "/"
  let normalizePath (rawPath : String) : Except String String :=
    if rawPath.startsWith rootPrefix then
      .ok (rawPath.drop rootPrefix.length).toString
    else if !rawPath.startsWith "/" then
      .ok rawPath
    else
      .error s!"snapshot path `{rawPath}` is outside repo root `{repoRoot}`"

  let shaContent ← IO.FS.readFile shaPath
  let mut shaPairs : Array (String × String) := #[]
  for line in shaContent.splitOn "\n" do
    if !line.isEmpty then
      match line.splitOn "  " with
      | [hex, rawP] =>
        let rel ← match normalizePath rawP with
          | .ok r => pure r
          | .error e => throw <| IO.userError e
        if hex.length != 64 then
          throw <| IO.userError s!"invalid SHA-256 in {shaPath}: `{line}`"
        shaPairs := shaPairs.push (rel, hex)
      | _ =>
        throw <| IO.userError s!"malformed line in {shaPath}: `{line}`"

  let sizeContent ← IO.FS.readFile sizePath
  let mut sizePairs : Array (String × Nat) := #[]
  for line in sizeContent.splitOn "\n" do
    if !line.isEmpty then
      let trimmedChars := line.toList.dropWhile (· == ' ')
      let numStr := String.ofList (trimmedChars.takeWhile (· != ' '))
      let rest := String.ofList ((trimmedChars.dropWhile (· != ' ')).dropWhile (· == ' '))
      match numStr.toNat? with
      | some sz =>
        if rest.isEmpty then
          throw <| IO.userError s!"missing path in {sizePath}: `{line}`"
        let rel ← match normalizePath rest with
          | .ok r => pure r
          | .error e => throw <| IO.userError e
        sizePairs := sizePairs.push (rel, sz)
      | none =>
        throw <| IO.userError s!"malformed size in {sizePath}: `{line}`"

  let shaSorted := shaPairs.qsort (fun a b => byteLt a.1 b.1)
  let sizeSorted := sizePairs.qsort (fun a b => byteLt a.1 b.1)
  if shaSorted.size != sizeSorted.size then
    throw <| IO.userError
      s!"snapshot count mismatch: {shaPath} has {shaSorted.size} rows, {sizePath} has {sizeSorted.size} rows"

  let mut out : Array FileRecord := #[]
  for idx in [:shaSorted.size] do
    let (p1, hex) := shaSorted[idx]!
    let (p2, sz) := sizeSorted[idx]!
    if p1 != p2 then
      throw <| IO.userError s!"snapshot path mismatch at sorted index {idx}: `{p1}` vs `{p2}`"
    out := out.push { path := p1, bytes := sz, sha256 := hex }
  return out

/-- Load existing entries from `140-python-retirement-manifest.json` if present. -/
def loadExistingManifestRecords (manifestPath : String) : IO (Array FileRecord) := do
  let kind ← lstatKind manifestPath
  if kind != 1 then
    return #[]
  let bytes ← IO.FS.readBinFile manifestPath
  let root ← match parseJsonBytes bytes with
    | .ok v => pure v
    | .error e => throw <| IO.userError s!"failed to parse existing manifest {manifestPath}: {e}"
  let entriesArr ← match root.getField? "entries" >>= JVal.asArr with
    | .ok a => pure a
    | .error e => throw <| IO.userError s!"invalid existing manifest {manifestPath}: {e}"
  let mut records : Array FileRecord := #[]
  for item in entriesArr do
    let parsed : Except String FileRecord := do
      let p ← item.getField? "path" >>= JVal.asStr
      let sz ← item.getField? "bytes" >>= JVal.asNat
      let sha ← item.getField? "sha256" >>= JVal.asStr
      if sha.length != 64 then
        throw s!"invalid sha256 length for `{p}`"
      return { path := p, bytes := sz, sha256 := sha }
    match parsed with
    | .ok r => records := records.push r
    | .error e => throw <| IO.userError s!"invalid entry in {manifestPath}: {e}"
  return sortAndDedupRecords records

/-- Symlink-safe recursive scan of `<repoRoot>` (skipping `.git`) for live `.py` regular files. -/
partial def scanLivePyFiles (repoRoot : String) : IO (Array FileRecord) := do
  let rootClean := stripTrailingSlash repoRoot
  let rec walk (relDir : String) (acc : Array FileRecord) : IO (Array FileRecord) := do
    let fullDir := if relDir.isEmpty then rootClean else s!"{rootClean}/{relDir}"
    let names ← listDir fullDir
    let sortedNames := names.qsort byteLt
    let mut cur := acc
    for name in sortedNames do
      if relDir.isEmpty && name == ".git" then
        pure ()
      else
        let childRel := if relDir.isEmpty then name else s!"{relDir}/{name}"
        let childFull := s!"{rootClean}/{childRel}"
        let kind ← lstatKind childFull
        if kind == 1 then
          if name.endsWith ".py" then
            let (sz, hex) ← sha256File childFull
            cur := cur.push { path := childRel, bytes := sz, sha256 := hex }
        else if kind == 2 then
          cur ← walk childRel cur
        else
          -- Never traverse symlinks (`kind == 3`) or special files (`kind == 4`)
          pure ()
    return cur
  let found ← walk "" #[]
  return sortAndDedupRecords found

/-- Two-pointer C-locale merge of sorted `historical` and `live` file records.
    Live disk measurements take precedence and mark `"present"`; absent historical
    records are preserved intact and marked `"retired"`. -/
def mergeLedger (historicalSorted : Array FileRecord) (liveSorted : Array FileRecord) :
    Array ManifestEntry := Id.run do
  let mut i : Nat := 0
  let mut j : Nat := 0
  let nHist := historicalSorted.size
  let nLive := liveSorted.size
  let mut out : Array ManifestEntry := #[]
  while i < nHist || j < nLive do
    if i < nHist && j < nLive then
      let h := historicalSorted[i]!
      let l := liveSorted[j]!
      if h.path == l.path then
        out := out.push {
          path := l.path
          bytes := l.bytes
          sha256 := l.sha256
          phase := phaseLabel l.path
          status := "present"
        }
        i := i + 1
        j := j + 1
      else if byteLt h.path l.path then
        out := out.push {
          path := h.path
          bytes := h.bytes
          sha256 := h.sha256
          phase := phaseLabel h.path
          status := "retired"
        }
        i := i + 1
      else
        out := out.push {
          path := l.path
          bytes := l.bytes
          sha256 := l.sha256
          phase := phaseLabel l.path
          status := "present"
        }
        j := j + 1
    else if i < nHist then
      let h := historicalSorted[i]!
      out := out.push {
        path := h.path
        bytes := h.bytes
        sha256 := h.sha256
        phase := phaseLabel h.path
        status := "retired"
      }
      i := i + 1
    else
      let l := liveSorted[j]!
      out := out.push {
        path := l.path
        bytes := l.bytes
        sha256 := l.sha256
        phase := phaseLabel l.path
        status := "present"
      }
      j := j + 1
  return out

/-! ## Deterministic JSON Serialization & Self-Test Canary -/

def renderManifestJson (entries : Array ManifestEntry) : String × Nat × Nat × Nat × Nat × String := Id.run do
  let mut totalBytes : Nat := 0
  let mut phase1Count : Nat := 0
  let mut phase2Count : Nat := 0
  let mut presentCount : Nat := 0
  let mut canonicalLines : Array String := #[]
  let mut entryJsonBlocks : Array String := #[]

  for e in entries do
    totalBytes := totalBytes + e.bytes
    if e.phase == "phase1-initial" then
      phase1Count := phase1Count + 1
    else
      phase2Count := phase2Count + 1
    if e.status == "present" then
      presentCount := presentCount + 1
    canonicalLines := canonicalLines.push s!"{e.sha256}  {e.bytes}  {e.path}\n"
    let block :=
      "    {\n" ++
      s!"      \"path\": {jsonEscapeString e.path},\n" ++
      s!"      \"bytes\": {e.bytes},\n" ++
      s!"      \"sha256\": {jsonEscapeString e.sha256},\n" ++
      s!"      \"phase\": {jsonEscapeString e.phase},\n" ++
      s!"      \"status\": {jsonEscapeString e.status}\n" ++
      "    }"
    entryJsonBlocks := entryJsonBlocks.push block

  let canonicalBlob := String.intercalate "" canonicalLines.toList
  let listDigest := sha256Bytes canonicalBlob.toUTF8
  let entriesSection :=
    if entryJsonBlocks.isEmpty then
      "  \"entries\": []\n"
    else
      "  \"entries\": [\n" ++ String.intercalate ",\n" entryJsonBlocks.toList ++ "\n  ]\n"

  let fullJson :=
    "{\n" ++
    s!"  \"schema\": {jsonEscapeString manifestSchema},\n" ++
    s!"  \"date\": {jsonEscapeString manifestDate},\n" ++
    s!"  \"governance_rule\": {jsonEscapeString governanceRule},\n" ++
    "  \"summary\": {\n" ++
    s!"    \"total_recorded_py_files\": {entries.size},\n" ++
    s!"    \"total_recorded_bytes\": {totalBytes},\n" ++
    s!"    \"phase1_scope_files\": {phase1Count},\n" ++
    s!"    \"phase2_deferred_scope_files\": {phase2Count},\n" ++
    s!"    \"remaining_py_files_on_disk\": {presentCount},\n" ++
    s!"    \"entries_merkle_or_list_sha256\": {jsonEscapeString listDigest}\n" ++
    "  },\n" ++
    entriesSection ++
    "}\n"

  return (fullJson, totalBytes, phase1Count, phase2Count, presentCount, listDigest)

def runSelfTestCanary : IO Unit := do
  let emptySha := sha256Bytes ByteArray.empty
  if emptySha != "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" then
    throw <| IO.userError "FIPS 180-4 SHA-256 self-test failed"
  let sampleEntries : Array ManifestEntry := #[
    { path := "examples/command-bytes/independent.py"
      bytes := 1513
      sha256 := "abbdeba4cc3a20df57a219cfe8ecb7d9ae6c5a322ff1d0c17c49b22dc704ab36"
      phase := "phase1-initial"
      status := "present" },
    { path := "packages/lakeport-cli/check.py"
      bytes := 42
      sha256 := "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
      phase := "phase2-sweep-remaining"
      status := "retired" }
  ]
  let (jsonText, _, p1, p2, rem, _) := renderManifestJson sampleEntries
  if p1 != 1 || p2 != 1 || rem != 1 then
    throw <| IO.userError "manifest summary self-test count mismatch"
  match parseJsonBytes jsonText.toUTF8 with
  | .error e => throw <| IO.userError s!"JSON roundtrip self-test failed: {e}"
  | .ok parsed =>
    match parsed.getField? "schema" >>= JVal.asStr with
    | .ok s =>
      if s != manifestSchema then
        throw <| IO.userError "JSON schema roundtrip mismatch"
    | .error e => throw <| IO.userError e

/-! ## Safe Scoped Deletion Sweep (`.py`, `.pyc`, `__pycache__`) -/

structure SweepStats where
  deletedPy : Nat := 0
  deletedPyc : Nat := 0
  deletedPycacheDirs : Nat := 0

/-- Walks `<repoRoot>` (skipping `.git`, never following symlinks) and removes
    `.py` files, `.pyc` files, and `__pycache__` directories strictly inside the
    selected scope (`sweepAll == false` -> Phase 1 safe scopes only; `sweepAll == true` -> entire repo). -/
partial def deletePythonArtifacts (repoRoot : String) (sweepAll : Bool) : IO SweepStats := do
  let rootClean := stripTrailingSlash repoRoot
  let allowed (relPath : String) : Bool :=
    sweepAll || isPhase1Path relPath

  let rec walk (relDir : String) (stats : SweepStats) : IO SweepStats := do
    let fullDir := if relDir.isEmpty then rootClean else s!"{rootClean}/{relDir}"
    let names ← listDir fullDir
    let sortedNames := names.qsort byteLt
    let mut cur := stats
    for name in sortedNames do
      if relDir.isEmpty && name == ".git" then
        pure ()
      else
        let childRel := if relDir.isEmpty then name else s!"{relDir}/{name}"
        let childFull := s!"{rootClean}/{childRel}"
        let kind ← lstatKind childFull
        if kind == 2 then
          if name == "__pycache__" then
            if allowed childRel then
              rmdirRecursive childFull
              cur := { cur with deletedPycacheDirs := cur.deletedPycacheDirs + 1 }
          else
            cur ← walk childRel cur
        else if kind == 1 then
          if name.endsWith ".py" then
            if allowed childRel then
              unlinkFile childFull
              cur := { cur with deletedPy := cur.deletedPy + 1 }
          else if name.endsWith ".pyc" then
            if allowed childRel then
              unlinkFile childFull
              cur := { cur with deletedPyc := cur.deletedPyc + 1 }
        else
          -- Never touch symlinks or non-Python files
          pure ()
    return cur
  walk "" {}

/-! ## Atomic Manifest Write & CLI Execution -/

private def parentDir (path : String) : String :=
  match (System.FilePath.mk path).parent with
  | some p => p.toString
  | none => "."

def writeManifestAtomically (manifestPath : String) (jsonText : String) : IO Unit := do
  IO.FS.createDirAll (parentDir manifestPath)
  let pid ← getPid
  let tmpPath := s!"{manifestPath}.tmp.{pid}"
  atomicWrite tmpPath manifestPath jsonText.toUTF8

inductive RunMode where
  | manifestOnly
  | phase1Default
  | sweepRemaining
  deriving BEq, Repr

structure CliConfig where
  mode : RunMode := .phase1Default
  repoRoot : String := ""
  snapshotDirOverride : Option String := none
  showHelp : Bool := false
  selfTest : Bool := false

partial def parseArgs (args : List String) (cfg : CliConfig := {}) : Except String CliConfig :=
  match args with
  | [] => .ok cfg
  | "--help" :: _ | "-h" :: _ => .ok { cfg with showHelp := true }
  | "--self-test" :: rest => parseArgs rest { cfg with selfTest := true }
  | "--manifest-only" :: rest => parseArgs rest { cfg with mode := .manifestOnly }
  | "--sweep-remaining" :: rest => parseArgs rest { cfg with mode := .sweepRemaining }
  | "--repo-root" :: dir :: rest => parseArgs rest { cfg with repoRoot := stripTrailingSlash dir }
  | "--repo-root" :: [] => .error "missing directory after `--repo-root`"
  | "--snapshot-dir" :: dir :: rest => parseArgs rest { cfg with snapshotDirOverride := some (stripTrailingSlash dir) }
  | "--snapshot-dir" :: [] => .error "missing directory after `--snapshot-dir`"
  | flag :: _ => .error s!"unrecognized CLI argument: `{flag}`"

def usageText : String :=
  "Usage: retire-python [--manifest-only | --sweep-remaining] [--repo-root <dir>] [--snapshot-dir <dir>]\n" ++
  "  --manifest-only     Record SHA-256 ledger to docs/implementation/140-python-retirement-manifest.json without deleting files\n" ++
  "  (no mode flag)      Record ledger and retire Phase 1 safe scopes (.py, .pyc, __pycache__), preserving Phase 2 scopes\n" ++
  "  --sweep-remaining   Record ledger and retire ALL remaining .py, .pyc, and __pycache__ across the repository\n" ++
  "  --self-test         Read-only SHA and ledger-rendering canaries\n"

def execute (cfg : CliConfig) : IO Unit := do
  runSelfTestCanary

  let selected ← if cfg.repoRoot.isEmpty then pure ((← IO.getEnv "LAKEPORT_REPO_ROOT").getD (← IO.currentDir).toString) else pure cfg.repoRoot
  let repoRoot := stripTrailingSlash selected
  let rootKind ← lstatKind repoRoot
  if rootKind != 2 then
    throw <| IO.userError s!"repository root is not a directory: {repoRoot}"

  let manifestPath := s!"{repoRoot}/{manifestRelPath}"

  -- Load historical baseline only from explicit --snapshot-dir
  -- overlaid with any existing `140-python-retirement-manifest.json` entries.
  let snapshotRecords ← match cfg.snapshotDirOverride with
    | some sdir => loadPreSnapshotRecords repoRoot sdir
    | none => pure #[]
  let existingManifestRecords ← loadExistingManifestRecords manifestPath
  let historicalBaseline := sortAndDedupRecords (snapshotRecords ++ existingManifestRecords)

  -- Scan live `.py` files currently on disk before any deletion
  let preLive ← scanLivePyFiles repoRoot
  let preEntries := mergeLedger historicalBaseline preLive
  let (preJson, preBytes, preP1, preP2, preRem, preDigest) := renderManifestJson preEntries

  -- Always write pre-operation ledger atomically before deleting anything
  writeManifestAtomically manifestPath preJson

  match cfg.mode with
  | .manifestOnly =>
    IO.println s!"[retire-python] Mode: --manifest-only (zero files deleted)"
    IO.println s!"[retire-python] Wrote {manifestPath}"
    IO.println s!"  total_recorded_py_files:       {preEntries.size}"
    IO.println s!"  total_recorded_bytes:          {preBytes}"
    IO.println s!"  phase1_scope_files:            {preP1}"
    IO.println s!"  phase2_deferred_scope_files:   {preP2}"
    IO.println s!"  remaining_py_files_on_disk:    {preRem}"
    IO.println s!"  entries_merkle_or_list_sha256: {preDigest}"

  | .phase1Default =>
    let preAsHistorical := sortAndDedupRecords (preEntries.map fun e =>
      { path := e.path, bytes := e.bytes, sha256 := e.sha256 })
    let stats ← deletePythonArtifacts repoRoot false
    let postLive ← scanLivePyFiles repoRoot
    let postEntries := mergeLedger preAsHistorical postLive
    let (postJson, postBytes, postP1, postP2, postRem, postDigest) := renderManifestJson postEntries
    writeManifestAtomically manifestPath postJson
    IO.println s!"[retire-python] Mode: Phase 1 retirement (Phase 2 deferred scopes untouched)"
    IO.println s!"  deleted: {stats.deletedPy} .py, {stats.deletedPyc} .pyc, {stats.deletedPycacheDirs} __pycache__ dirs"
    IO.println s!"  wrote:   {manifestPath}"
    IO.println s!"  total_recorded_py_files:       {postEntries.size} ({postBytes} bytes)"
    IO.println s!"  phase1 / phase2 scope files:   {postP1} / {postP2}"
    IO.println s!"  remaining_py_files_on_disk:    {postRem}"
    IO.println s!"  entries_merkle_or_list_sha256: {postDigest}"

  | .sweepRemaining =>
    let preAsHistorical := sortAndDedupRecords (preEntries.map fun e =>
      { path := e.path, bytes := e.bytes, sha256 := e.sha256 })
    let stats ← deletePythonArtifacts repoRoot true
    let postLive ← scanLivePyFiles repoRoot
    if !postLive.isEmpty then
      throw <| IO.userError
        s!"--sweep-remaining left {postLive.size} `.py` files on disk (first: {postLive[0]!.path})"
    let postEntries := mergeLedger preAsHistorical postLive
    let (postJson, postBytes, postP1, postP2, postRem, postDigest) := renderManifestJson postEntries
    if postRem != 0 then
      throw <| IO.userError s!"internal invariant violation: remaining_py_files_on_disk={postRem} != 0"
    writeManifestAtomically manifestPath postJson
    IO.println s!"[retire-python] Mode: --sweep-remaining (full repository Python sweep)"
    IO.println s!"  deleted: {stats.deletedPy} .py, {stats.deletedPyc} .pyc, {stats.deletedPycacheDirs} __pycache__ dirs"
    IO.println s!"  wrote:   {manifestPath}"
    IO.println s!"  total_recorded_py_files:       {postEntries.size} ({postBytes} bytes)"
    IO.println s!"  phase1 / phase2 scope files:   {postP1} / {postP2}"
    IO.println s!"  remaining_py_files_on_disk:    {postRem}"
    IO.println s!"  entries_merkle_or_list_sha256: {postDigest}"

end RetirePython

def main (args : List String) : IO UInt32 := do
  match RetirePython.parseArgs args with
  | .error msg =>
    IO.eprintln s!"[retire-python] CLI error: {msg}"
    IO.eprintln RetirePython.usageText
    return 2
  | .ok cfg =>
    if cfg.showHelp then
      IO.println RetirePython.usageText
      return 0
    try
      if cfg.selfTest then
        RetirePython.runSelfTestCanary
        IO.println "[retire-python] self-tests passed (read-only)"
        return 0
      RetirePython.execute cfg
      return 0
    catch e =>
      IO.eprintln s!"[retire-python] FAIL: {e}"
      return 1
