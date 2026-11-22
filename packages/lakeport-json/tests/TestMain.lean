import LakeportJson
/-!
# `LakeportJson` Comprehensive Native Test & Multi-Megabyte Benchmark Suite
-/

open LakeportJson

structure TestStats where
  passed : Nat := 0
  failed : Nat := 0

def assertTrue (stats : IO.Ref TestStats) (label : String) (cond : Bool) : IO Unit := do
  if cond then
    stats.modify fun s => { s with passed := s.passed + 1 }
  else
    IO.eprintln s!"[FAIL] {label}"
    stats.modify fun s => { s with failed := s.failed + 1 }

def assertEq {α : Type} [BEq α] [Repr α] (stats : IO.Ref TestStats) (label : String) (actual expected : α) : IO Unit := do
  if actual == expected then
    stats.modify fun s => { s with passed := s.passed + 1 }
  else
    IO.eprintln s!"[FAIL] {label}\n  actual:   {reprStr actual}\n  expected: {reprStr expected}"
    stats.modify fun s => { s with failed := s.failed + 1 }

/-- Build nested `[[[...]]]` of given `depth`. -/
def mkDeepArrayText (depth : Nat) : String := Id.run do
  let mut b := ByteArray.emptyWithCapacity (depth * 2 + 4)
  for _ in [0:depth] do
    b := b.push 0x5B
  b := (b.push 0x34).push 0x32
  for _ in [0:depth] do
    b := b.push 0x5D
  return (String.fromUTF8? b).getD ""

/-- Build nested `{"a":{"a":...}}` of given `depth`. -/
def mkDeepObjectText (depth : Nat) : String := Id.run do
  let prefixBytes := "{\"a\":".toUTF8
  let mut b := ByteArray.emptyWithCapacity (depth * 6 + 8)
  for _ in [0:depth] do
    b := ByteArray.copySlice prefixBytes 0 b b.size prefixBytes.size false
  b := (((b.push 0x74).push 0x72).push 0x75).push 0x65
  for _ in [0:depth] do
    b := b.push 0x7D
  return (String.fromUTF8? b).getD ""

def testRfc8259EdgeCases (stats : IO.Ref TestStats) : IO Unit := do
  -- 1. All standard & hex escapes + NUL + surrogate pairs
  let rawEsc := "\"\\\"\\\\\\/\\b\\f\\n\\r\\t\\u0000\\u001F\\uD83D\\uDE80\\uD834\\uDD1E\""
  let expectedStr := "\"\\/\x08\x0C\n\r\t\x00\x1F🚀𝄞"
  assertEq stats "RFC8259 all escapes + surrogates" (Json.parse rawEsc) (.ok (.str expectedStr))

  -- Round-trip with embedded NUL & control chars & emoji
  match Json.parse rawEsc with
  | .ok j =>
    let encoded := j.stringify
    assertEq stats "Round-trip NUL + controls + surrogates" (Json.parse encoded) (.ok j)
  | .error e =>
    assertTrue stats s!"Unexpected error: {e}" false

  -- 2. Lone surrogate rejections
  match Json.parse "\"\\uD83D\"" with
  | .error e => assertEq stats "Lone high surrogate EOF" e.kind .loneSurrogate
  | .ok _ => assertTrue stats "Should reject lone high surrogate" false

  match Json.parse "\"\\uD83Dabc\"" with
  | .error e => assertEq stats "High surrogate + non-escape" e.kind .loneSurrogate
  | .ok _ => assertTrue stats "Should reject high surrogate + text" false

  match Json.parse "\"\\uD83D\\u0041\"" with
  | .error e => assertEq stats "High surrogate + BMP escape" e.kind .loneSurrogate
  | .ok _ => assertTrue stats "Should reject high surrogate + non-low surrogate" false

  match Json.parse "\"\\uDE80\"" with
  | .error e => assertEq stats "Lone low surrogate" e.kind .loneSurrogate
  | .ok _ => assertTrue stats "Should reject lone low surrogate" false

  -- 3. Deep nesting depth 500 (arrays & objects) without stack overflow
  let deepArr500 := mkDeepArrayText 500
  match Json.parse deepArr500 with
  | .ok j =>
    assertEq stats "Depth-500 array stringify roundtrip" j.stringify deepArr500
  | .error e =>
    assertTrue stats s!"Depth-500 array failed: {e}" false

  let deepObj500 := mkDeepObjectText 500
  match Json.parse deepObj500 with
  | .ok j =>
    assertEq stats "Depth-500 object stringify roundtrip" j.stringify deepObj500
  | .error e =>
    assertTrue stats s!"Depth-500 object failed: {e}" false

  match JsonTape.index deepArr500.toUTF8 with
  | .ok tape =>
    assertEq stats "Depth-500 tape toJson roundtrip" tape.root.toJson.stringify deepArr500
  | .error e =>
    assertTrue stats s!"Depth-500 tape failed: {e}" false

  -- Depth > 1024 cleanly rejected with maxDepthExceeded
  let deepArr1100 := mkDeepArrayText 1100
  match Json.parse deepArr1100 with
  | .error e => assertEq stats "Depth-1100 rejected cleanly" e.kind .maxDepthExceeded
  | .ok _ => assertTrue stats "Should reject depth > 1024" false

  -- 4. Lossless numbers (arbitrary precision, negative, decimals, scientific notation)
  assertEq stats "Parse 0" (Json.parse "0") (.ok (Json.nat 0))
  assertEq stats "Parse -0" (Json.parse "-0") (.ok (Json.nat 0))
  assertEq stats "Parse 128-bit integer"
    (Json.parse "-123456789012345678901234567890")
    (.ok (.num { mantissa := -123456789012345678901234567890, exponent := 0 }))
  assertEq stats "Parse decimal"
    (Json.parse "-0.00420")
    (.ok (.num { mantissa := -420, exponent := 5 }))
  assertEq stats "Parse positive sci exponent"
    (Json.parse "1.5e3")
    (.ok (Json.int 1500))
  assertEq stats "Parse negative sci exponent"
    (Json.parse "-25e-4")
    (.ok (.num { mantissa := -25, exponent := 4 }))

  -- Invalid numbers
  for badNum in ["01", "-01", ".5", "1.", "+1", "-", "1e", "1e+", "1e-"] do
    assertTrue stats s!"Reject malformed number '{badNum}'" !(Json.parse badNum).isOk
  match Json.parse "1e25000" with
  | .error e => assertEq stats "Reject huge scientific exponent DoS" e.kind .numberOutOfRange
  | .ok _ => assertTrue stats "Should reject 1e25000" false

  -- 5. Exact `(offset, line, col)` error reporting
  let multiLineTrailingComma := "{\n  \"ok\": true,\n  \"bad\": [10, 20, ]\n}"
  match Json.parse multiLineTrailingComma with
  | .error e =>
    assertEq stats "Trailing comma kind" e.kind .unexpectedToken
    assertEq stats "Trailing comma line" e.line 3
    assertEq stats "Trailing comma col" e.col 19
  | .ok _ => assertTrue stats "Should reject trailing comma" false

  let multiLineControl := "{\n  \"msg\": \"hi\tthere\"\n}"
  match Json.parse multiLineControl with
  | .error e =>
    assertEq stats "Unescaped tab kind" e.kind .unescapedControlChar
    assertEq stats "Unescaped tab line" e.line 2
    assertEq stats "Unescaped tab col" e.col 13
  | .ok _ => assertTrue stats "Should reject unescaped tab in string" false

  let multiLineUnclosed := "[\n  \"hello\",\n  \"unclosed"
  match Json.parse multiLineUnclosed with
  | .error e =>
    assertEq stats "Unclosed string kind" e.kind .unexpectedEof
    assertEq stats "Unclosed string line" e.line 3
    assertEq stats "Unclosed string col" e.col 12
  | .ok _ => assertTrue stats "Should reject unclosed string" false

  let multiLineGarbage := "{\"a\": 1}\n\n  extra"
  match Json.parse multiLineGarbage with
  | .error e =>
    assertEq stats "Trailing garbage kind" e.kind .trailingBytes
    assertEq stats "Trailing garbage line" e.line 3
    assertEq stats "Trailing garbage col" e.col 3
  | .ok _ => assertTrue stats "Should reject trailing bytes" false

  -- Invalid UTF-8 bytes: raw 0xFF and CESU-8 surrogate `ED A0 80`
  let badUtf8 := ByteArray.mk #[0x7B, 0x0A, 0x22, 0xFF, 0x22, 0x3A, 0x31, 0x7D]
  match Json.parseBytes badUtf8 with
  | .error e =>
    assertEq stats "Invalid UTF-8 0xFF kind" e.kind .invalidUtf8
    assertEq stats "Invalid UTF-8 0xFF offset" e.offset 3
    assertEq stats "Invalid UTF-8 0xFF line" e.line 2
    assertEq stats "Invalid UTF-8 0xFF col" e.col 2
  | .ok _ => assertTrue stats "Should reject invalid UTF-8 0xFF" false

  let cesuSurrogate := ByteArray.mk #[0x22, 0xED, 0xA0, 0x80, 0x22]
  match Json.parseBytes cesuSurrogate with
  | .error e =>
    assertEq stats "CESU-8 surrogate rejected" e.kind .invalidUtf8
    assertEq stats "CESU-8 surrogate offset" e.offset 1
  | .ok _ => assertTrue stats "Should reject CESU-8 UTF-8 surrogate" false

def testParallelTapeAndStreamParity (stats : IO.Ref TestStats) : IO Unit := do
  -- Rich document full of tricky boundary tokens: `\"`, `\\`, `\uD83D\uDE80`, `-987.65e-3`, nested `{}`/`[]`
  let trickyDoc :=
    "{\n" ++
    "  \"title\": \"Lakeport \\\"SWAR\\\" \\\\ Monoid \\uD83D\\uDE80 Engine\",\n" ++
    "  \"flags\": [true, false, null, true],\n" ++
    "  \"metrics\": {\"count\": 42, \"delta\": -987.65e-2, \"zero\": 0},\n" ++
    "  \"records\": [\n" ++
    "    {\"id\": 1, \"tag\": \"alpha\\nline2\", \"vals\": [10, 20, 30]},\n" ++
    "    {\"id\": 2, \"tag\": \"\\uD83D\\uDE80\\uD83D\\uDD25\", \"vals\": []},\n" ++
    "    {\"id\": 3, \"tag\": \"end\\\\quote\\\"ok\", \"vals\": [-1, 0, 999999]}\n" ++
    "  ]\n" ++
    "}"
  let bytes := trickyDoc.toUTF8
  let seqRes := Json.parseBytes bytes
  assertTrue stats "Sequential parseBytes succeeds on trickyDoc" seqRes.isOk

  -- Forced parallel parse across tiny prime/awkward chunk sizes cutting through escapes & surrogates
  for chunkSz in [1, 2, 5, 7, 13, 17, 19, 31, 64] do
    let parRes := Json.parseParallel chunkSz bytes
    assertEq stats s!"parseParallel(chunk={chunkSz}) == parseBytes" parRes seqRes

  -- Error parity between `parseParallel 17` and `parseBytes`
  for badDoc in [
    "{\"a\": [1, 2, ]}",
    "{\"s\": \"\\uD83D\"}",
    "{\"n\": 0123}",
    "{\"x\": 123abc}",
    "{\"u\": \"unclosed",
    "{\"a\": 1} trailing"
  ] do
    let b := badDoc.toUTF8
    assertEq stats s!"Error parity on '{badDoc}'" (Json.parseParallel 17 b) (Json.parseBytes b)

  -- `JsonTape` & zero-copy `JsonCursor` navigation
  match JsonTape.indexParallel 17 bytes, seqRes with
  | .ok tape, .ok expectedAst =>
    let root := tape.root
    assertEq stats "JsonCursor root.toJson == AST" root.toJson expectedAst
    assertEq stats "JsonCursor field? title"
      ((root.field? "title").bind JsonCursor.asString?)
      (some "Lakeport \"SWAR\" \\ Monoid 🚀 Engine")
    assertEq stats "JsonCursor nested metrics.count"
      (((root.field? "metrics").bind (·.field? "count")).bind JsonCursor.asInt?)
      (some 42)
    assertEq stats "JsonCursor flags[0] bool"
      (((root.field? "flags").bind (·.at? 0)).bind JsonCursor.asBool?)
      (some true)
    assertEq stats "JsonCursor flags[2] isNull"
      (((root.field? "flags").bind (·.at? 2)).map JsonCursor.isNull)
      (some true)
    assertEq stats "JsonCursor records[1].tag surrogates"
      ((((root.field? "records").bind (·.at? 1)).bind (·.field? "tag")).bind JsonCursor.asString?)
      (some "🚀🔥")
    assertEq stats "JsonCursor records[2].vals[2]"
      (((((root.field? "records").bind (·.at? 2)).bind (·.field? "vals")).bind (·.at? 2)).bind JsonCursor.asInt?)
      (some 999999)
    assertEq stats "JsonCursor out-of-bounds at?"
      ((root.field? "flags").bind (·.at? 99)).isSome
      false
  | _, _ =>
    assertTrue stats "JsonTape indexParallel 17 failed unexpectedly" false

  -- Incremental 13-byte-chunk `JsonStream` across multiple NDJSON + concatenated frames
  let ndjsonText :=
    trickyDoc ++ "\n" ++
    "{\"event\":\"ping\",\"seq\":1,\"emoji\":\"\\uD83D\\uDE80\"}\n" ++
    "[100, 200, {\"nested\": \"ok\"}]\n" ++
    "\"standalone_string_\\n_ok\"\n" ++
    "-42"
  let streamBytes := ndjsonText.toUTF8
  let mut stream := JsonStream.empty
  let mut collected : Array Json := #[]
  let stepSz := 13
  let numSlices := (streamBytes.size + stepSz - 1) / stepSz
  for i in [0:numSlices] do
    let s := i * stepSz
    let e := Nat.min (s + stepSz) streamBytes.size
    match stream.pushBytes (streamBytes.extract s e) with
    | .ok (stream', emitted) =>
      stream := stream'
      collected := collected ++ emitted
    | .error err =>
      assertTrue stats s!"13-byte JsonStream push error: {err}" false
  match stream.finish with
  | .ok tail => collected := collected ++ tail
  | .error err => assertTrue stats s!"13-byte JsonStream finish error: {err}" false

  assertEq stats "13-byte JsonStream frame count" collected.size 5
  if h0 : 0 < collected.size then
    assertEq stats "13-byte JsonStream frame[0] == trickyDoc AST" (.ok collected[0]) seqRes
  if h4 : 4 < collected.size then
    assertEq stats "13-byte JsonStream frame[4] == -42" collected[4] (Json.int (-42))

  -- Cooperative `JsonChunkParser` with 19-byte budget
  let mut coop := JsonChunkParser.init streamBytes
  let mut coopFrames : Array Json := #[]
  for _ in [0 : streamBytes.size + 4] do
    if coop.isDone then break
    match coop.step 19 with
    | .ok (coop', batch, _) =>
      coop := coop'
      coopFrames := coopFrames ++ batch
    | .error err =>
      assertTrue stats s!"JsonChunkParser error: {err}" false
  assertEq stats "Cooperative JsonChunkParser == 13-byte JsonStream" coopFrames collected

  -- Parallel NDJSON `Json.parseLinesParallel`
  let mut ndLines := ""
  for k in [0:50] do
    ndLines := ndLines ++ s!"\{\"idx\":{k},\"msg\":\"item_{k}_\\uD83D\\uDE80\",\"ok\":{k % 2 == 0}}\n"
  match Json.parseLinesParallel ndLines.toUTF8 64 with
  | .ok rows =>
    assertEq stats "parseLinesParallel row count" rows.size 50
    if h49 : 49 < rows.size then
      assertEq stats "parseLinesParallel row[49].idx"
        (rows[49].fieldAs Nat "idx") (.ok 49)
      assertEq stats "parseLinesParallel row[49].msg"
        (rows[49].fieldAs String "msg") (.ok "item_49_🚀")
    else
      assertTrue stats "parseLinesParallel row[49] present" false
  | .error err =>
    assertTrue stats s!"parseLinesParallel failed: {err}" false

def testErgonomicApiAndCodecs (stats : IO.Ref TestStats) : IO Unit := do
  let obj := Json.mkObj [
    ("name", .str "agent"),
    ("retries", Json.nat 3),
    ("offset", Json.int (-12)),
    ("nullable", .null),
    ("tags", toJson #["lean4", "wasm32"])
  ]
  assertEq stats "field? hit" (obj.field? "name") (some (.str "agent"))
  assertEq stats "field? miss" (obj.field? "missing") none
  assertEq stats "getObjVal? alias" (obj.getObjVal? "retries") (.ok (Json.nat 3))
  assertEq stats "fieldAs String" (obj.fieldAs String "name") (.ok "agent")
  assertEq stats "getObjValAs? Int" (obj.getObjValAs? Int "offset") (.ok (-12))
  assertEq stats "fieldOpt present non-null" (obj.fieldOpt Nat "retries") (.ok (some 3))
  assertEq stats "fieldOpt present null -> none" (obj.fieldOpt Nat "nullable") (.ok none)
  assertEq stats "fieldOpt missing -> none" (obj.fieldOpt Nat "absent") (.ok none)
  assertEq stats "fieldD fallback on missing" (obj.fieldD Nat "absent" 99) (.ok 99)
  assertEq stats "fieldD fallback on null" (obj.fieldD Nat "nullable" 77) (.ok 77)
  assertEq stats "fieldD present value" (obj.fieldD Nat "retries" 99) (.ok 3)

  -- Round-trip `encodeJson` / `decodeJson` across composite algebraic types
  let payload : (UInt8 × UInt64) × List (Sum String (Option (Option Nat))) :=
    ((255, ((123456 : UInt64) <<< 20) + 789), [.inl "hello\n🚀", .inr none, .inr (some none), .inr (some (some 42))])
  let wire := encodeJson payload
  let decoded : Except JsonError ((UInt8 × UInt64) × List (Sum String (Option (Option Nat)))) :=
    decodeJson wire
  assertTrue stats "Composite encodeJson/decodeJson roundtrip" (decide (decoded = .ok payload))

  let prettyStr := obj.pretty 2
  assertEq stats "Json.pretty parses back to identical AST" (Json.parse prettyStr) (.ok obj)

/-- Build an ~4.2 MB synthetic JSON document for throughput benchmarking. -/
def buildBenchmarkDocument (numItems : Nat) : Json := Id.run do
  let mut items : Array Json := Array.mkEmpty numItems
  for i in [0:numItems] do
    let item := Json.obj #[
      ("id", Json.nat i),
      ("uuid", .str s!"550e8400-e29b-41d4-a716-44665544{1000 + (i % 8999)}"),
      ("active", .bool (i % 2 == 0)),
      ("score", .num { mantissa := Int.ofNat (i * 31415 + 7), exponent := 3 }),
      ("delta", Json.int (Int.ofNat (i % 1000) - 500)),
      ("note", .str s!"Lakeport benchmark record #{i} with \"quotes\" and 🚀 UTF-8 payload data"),
      ("tags", .arr #[.str "lakeport", .str "json", .str "swar", .str "parallel"]),
      ("meta", if i % 5 == 0 then .null else Json.obj #[
        ("shard", Json.nat (i % 16)),
        ("region", .str "us-west-2")
      ])
    ]
    items := items.push item
  return Json.obj #[
    ("dataset", .str "lakeport-json-4mb-bench"),
    ("count", Json.nat numItems),
    ("records", .arr items)
  ]

def formatThroughput (bytes : Nat) (elapsedNs : Nat) : String :=
  if elapsedNs == 0 then "inf MB/s"
  else
    -- MB/s (10^6 bytes/sec) * 100 for 2 decimal places: `(bytes * 100000) / elapsedNs`
    let hundredths := (bytes * 100000) / elapsedNs
    let whole := hundredths / 100
    let frac := hundredths % 100
    let fracPad := if frac < 10 then s!"0{frac}" else s!"{frac}"
    s!"{whole}.{fracPad} MB/s"

@[noinline] def blackbox {α : Type} (x : α) : IO α :=
  pure x

def runBenchmark (stats : IO.Ref TestStats) : IO Unit := do
  let doc := buildBenchmarkDocument 16500
  let utf8 := doc.toUTF8
  let sizeBytes := utf8.size
  let sizeKb := sizeBytes / 1024
  IO.println s!"\n=== Multi-Megabyte Benchmark (Document Size: {sizeBytes} bytes / {sizeKb} KB) ==="

  -- Genuine warmup via blackbox barrier
  let _ ← blackbox (← blackbox doc).toUTF8
  let _ ← blackbox (Json.parseBytes (← blackbox utf8))
  let _ ← blackbox (JsonTape.indexSequential (← blackbox utf8))
  let _ ← blackbox (JsonTape.index (← blackbox utf8))

  let iters := 5

  -- 1. Serialize (`Json.toUTF8`)
  let t0 ← IO.monoNanosNow
  let mut serBytesSum := 0
  for _ in [0:iters] do
    let d ← blackbox doc
    let b ← blackbox d.toUTF8
    serBytesSum := serBytesSum + b.size
  let t1 ← IO.monoNanosNow
  assertEq stats "Benchmark serialize size invariant" serBytesSum (sizeBytes * iters)
  IO.println s!"  Serialize (Json.toUTF8 SWAR):          {formatThroughput (sizeBytes * iters) (t1 - t0)}"

  -- 2. Single-thread AST parse (`Json.parseBytes`)
  let t2 ← IO.monoNanosNow
  for _ in [0:iters] do
    let inp ← blackbox utf8
    match ← blackbox (Json.parseBytes inp) with
    | .ok _ => pure ()
    | .error e => assertTrue stats s!"Bench parseBytes err: {e}" false
  let t3 ← IO.monoNanosNow
  IO.println s!"  Single-thread AST (Json.parseBytes):   {formatThroughput (sizeBytes * iters) (t3 - t2)}"

  -- 3. Single-thread Tape Index (`JsonTape.indexSequential`)
  let t4 ← IO.monoNanosNow
  let mut seqNodes := 0
  for _ in [0:iters] do
    let inp ← blackbox utf8
    match ← blackbox (JsonTape.indexSequential inp) with
    | .ok tape => seqNodes := tape.nodes.size
    | .error e => assertTrue stats s!"Bench indexSequential err: {e}" false
  let t5 ← IO.monoNanosNow
  IO.println s!"  Single-thread Tape (indexSequential):  {formatThroughput (sizeBytes * iters) (t5 - t4)}"

  -- 4. Parallel 2-pass `Task.spawn` Tape Index (`JsonTape.index`)
  let t6 ← IO.monoNanosNow
  let mut parNodes := 0
  for _ in [0:iters] do
    let inp ← blackbox utf8
    match ← blackbox (JsonTape.index inp) with
    | .ok tape => parNodes := tape.nodes.size
    | .error e => assertTrue stats s!"Bench parallel JsonTape.index err: {e}" false
  let t7 ← IO.monoNanosNow
  assertEq stats "Parallel vs Sequential tape node count parity" parNodes seqNodes
  IO.println s!"  Parallel Task.spawn Tape (index):      {formatThroughput (sizeBytes * iters) (t7 - t6)}"

  -- 5. Verify 4 MB parallel AST == sequential AST on actual benchmark payload
  match Json.parseBytes utf8, Json.parseAuto utf8 with
  | .ok a, .ok b => assertTrue stats "4 MB parseAuto == parseBytes exact AST equality" (a == b)
  | _, _ => assertTrue stats "4 MB parity check failed" false

/-- Exhaustive differential parity suite: directly compares every `@[implemented_by]` fast path
    against its pure kernel-reducible `*Spec` counterpart across valid, Unicode/surrogate,
    boundary-size, deep-nesting, and malformed inputs. -/
def testImplementedByDifferentialParity (stats : IO.Ref TestStats) : IO Unit := do
  let validDocs : List String := [
    "null", "true", "false", "0", "-0", "1", "-1", "16", "-16", "17", "-17",
    "1023", "1024", "99999999999999999999999999", "-99999999999999999999999999",
    "0.0", "-0.00125", "1.5e3", "-25e-4", "1e+10", "3.14159265358979323846",
    "\"\"", "\"a\"", "\"hello world 0123456789abcdef\"",
    "\"\\\"\\\\\\/\\b\\f\\n\\r\\t\\u0000\\u001F\\uD83D\\uDE80\\uD834\\uDD1E\"",
    "[]", "{}", "[[]]", "[{}]", "{\"a\":[]}", "{\"a\":{}}",
    "[null,true,false,0,-1,1023,1024,\"x\",\"🚀\"]",
    "{\"k1\":1,\"k2\":2,\"k1\":3,\"long_key_exceeding_64_bytes_0123456789012345678901234567890123456789\":true}",
    "  \n\t\r  { \n \"arr\" : [ 1 , 2 , { \"nested\" : \"esc\\n\\\"\\\\\\uD83D\\uDE80\" } ] } \r\n ",
    mkDeepArrayText 40,
    mkDeepObjectText 40
  ]
  let invalidDocs : List String := [
    "", "   \n\t ", "[", "]", "{", "}", "[1,]", "{\"a\":1,}", "{\"a\"}",
    "{1:2}", "tru", "fals", "nul", "True", "01", "-01", ".5", "1.", "+1",
    "1e", "1e+", "1e-", "1e25000", "\"unclosed", "\"\t\"", "\"\\x\"",
    "\"\\u123\"", "\"\\uD83D\"", "\"\\uDE80\"", "\"\\uD83D\\u0041\"",
    "1 2", "{\"a\":1} trailing", mkDeepArrayText 1100
  ]
  -- 1. Parser fast vs spec (bytes & string)
  for doc in validDocs ++ invalidDocs do
    let bs := doc.toUTF8
    let specBytes := Parser.parseBytesCoreSpec bs Parser.defaultMaxDepth false
    let fastBytes := Parser.FastDom.parseBytesCoreFast bs Parser.defaultMaxDepth false
    assertEq stats s!"Parser.parseBytesCoreFast == Spec ({doc.take 24})" fastBytes specBytes
    let specStr := Parser.parseBytesCoreSpec bs Parser.defaultMaxDepth true
    let fastStr := Parser.FastDom.parseStringFast doc
    assertEq stats s!"Parser.parseStringFast == Spec ({doc.take 24})" fastStr specStr
    -- 2. Tape indexSequentialFast vs indexSequentialSpec
    let seqSpec := JsonTape.indexSequentialSpec bs
    let seqFast := JsonTape.indexSequentialFast bs
    assertEq stats s!"Tape.indexSequentialFast == Spec ({doc.take 24})"
      (seqFast.map (·.nodes)) (seqSpec.map (·.nodes))
    -- 3. Tape scanChunkFast vs scanChunkSpec & assembleTapeFast vs assembleTapeSpec
    for chunkSz in [3, 7, 17, 64] do
      let (spans, _) := resolveChunksParallel bs chunkSz
      let mut fastChunks : Array TapeInternal.ChunkScanResult := #[]
      let mut specChunks : Array TapeInternal.ChunkScanResult := #[]
      for sp in spans do
        let fc := TapeInternal.scanChunkFast bs sp
        let sc := TapeInternal.scanChunkSpec bs sp
        assertEq stats s!"Tape.scanChunkFast == Spec (chunk={chunkSz})"
          (fc.tokens, fc.stackSum, fc.firstErr) (sc.tokens, sc.stackSum, sc.firstErr)
        fastChunks := fastChunks.push fc
        specChunks := specChunks.push sc
      let asmFast := TapeInternal.assembleTapeFast bs fastChunks
      let asmSpec := TapeInternal.assembleTapeSpec bs specChunks
      assertEq stats s!"Tape.assembleTapeFast == Spec (chunk={chunkSz})" asmFast asmSpec
    -- 4. Tape toJsonFast vs toJsonSpec & Serializer fast vs spec
    match seqSpec with
    | .ok tape =>
      let jFast := JsonCursor.toJsonFast tape.root
      let jSpec := JsonCursor.toJsonSpec tape.root
      assertEq stats s!"Tape.toJsonFast == Spec ({doc.take 24})" jFast jSpec
      assertEq stats s!"Serializer.toUTF8Fast == Spec ({doc.take 24})"
        (Serializer.FastSer.toUTF8Fast jSpec).data (Serializer.toUTF8Spec jSpec).data
      assertEq stats s!"Serializer.stringifyFast == Spec ({doc.take 24})"
        (Serializer.FastSer.stringifyFast jSpec) (Serializer.stringifySpec jSpec)
    | .error _ => pure ()
  -- 5. Invalid raw UTF-8 parity between fast & spec
  let badRaw : List ByteArray := [
    ByteArray.mk #[0x22, 0xFF, 0x22],
    ByteArray.mk #[0x22, 0xED, 0xA0, 0x80, 0x22],
    ByteArray.mk #[0x22, 0xC0, 0xAF, 0x22],
    ByteArray.mk #[0x22, 0xF4, 0x90, 0x80, 0x80, 0x22]
  ]
  for bs in badRaw do
    assertEq stats "Parser invalid UTF-8 fast == spec"
      (Parser.FastDom.parseBytesCoreFast bs) (Parser.parseBytesCoreSpec bs)
    assertEq stats "Tape invalid UTF-8 fast == spec"
      ((JsonTape.indexSequentialFast bs).map (·.nodes))
      ((JsonTape.indexSequentialSpec bs).map (·.nodes))
    assertEq stats "Swar.validateUtf8Fast == Spec"
      (Swar.validateUtf8Fast bs) (Swar.validateUtf8Slice bs 0 bs.size)

def main : IO UInt32 := do
  let stats ← IO.mkRef ({} : TestStats)
  IO.println "Running LakeportJson RFC 8259 + Parallel Monoid/SWAR Test Suite..."
  testRfc8259EdgeCases stats
  testParallelTapeAndStreamParity stats
  testErgonomicApiAndCodecs stats
  testImplementedByDifferentialParity stats
  runBenchmark stats
  let final ← stats.get
  IO.println s!"\nTest Summary: {final.passed} passed, {final.failed} failed."
  return if final.failed == 0 then 0 else 1
