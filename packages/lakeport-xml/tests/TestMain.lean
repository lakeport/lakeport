import LakeportXml
/-!
# `LakeportXml` Native Conformance, Security, Parallel Parity & Throughput Suite
-/
open LakeportXml

private instance [BEq ε] [BEq α] : BEq (Except ε α) where
  beq
    | .ok a, .ok b => a == b
    | .error e1, .error e2 => e1 == e2
    | _, _ => false

private def isOk : Except ε α → Bool
  | .ok _ => true
  | .error _ => false

private structure SuiteState where
  passed : Nat := 0
  failed : Nat := 0

private def check (st : IO.Ref SuiteState) (label : String) (ok : Bool) : IO Unit := do
  if ok then
    st.modify fun s => { s with passed := s.passed + 1 }
  else
    st.modify fun s => { s with failed := s.failed + 1 }
    IO.eprintln s!"[FAIL] {label}"

private def checkEq [BEq α] [Repr α] (st : IO.Ref SuiteState) (label : String) (actual expected : α) : IO Unit := do
  if actual == expected then
    st.modify fun s => { s with passed := s.passed + 1 }
  else
    st.modify fun s => { s with failed := s.failed + 1 }
    IO.eprintln s!"[FAIL] {label}\n  actual:   {reprStr actual}\n  expected: {reprStr expected}"

private def buildDeepXml (depth : Nat) : String :=
  Id.run do
    let mut buf := ByteArray.emptyWithCapacity (depth * 16 + 16)
    for i in [0 : depth] do
      let tag := s!"<n{i}>".toUTF8
      buf := ByteArray.copySlice tag 0 buf buf.size tag.size false
    let leaf := "leaf-payload".toUTF8
    buf := ByteArray.copySlice leaf 0 buf buf.size leaf.size false
    for k in [0 : depth] do
      let i := depth - 1 - k
      let tag := s!"</n{i}>".toUTF8
      buf := ByteArray.copySlice tag 0 buf buf.size tag.size false
    return String.fromUTF8! buf

private def feedStreamChunks (raw : ByteArray) (chunkSz : Nat) (unbounded : Bool := false) :
    Except XmlError (Option XmlDocument × Array XmlNode) := do
  let mut stream := if unbounded then XmlStream.unbounded else XmlStream.empty
  let mut items : Array XmlNode := #[]
  let mut pos : Nat := 0
  let step := if chunkSz == 0 then 1 else chunkSz
  let iters := (raw.size + step - 1) / step + 1
  for _ in [0 : iters] do
    if pos < raw.size then
      let stop := if pos + step ≤ raw.size then pos + step else raw.size
      let slice := raw.extract pos stop
      let (s', batch) ← stream.pushBytes slice
      stream := s'
      items := items ++ batch
      pos := stop
  if unbounded then
    let doc ← stream.finish
    return (some doc, items)
  else
    let doc ← stream.finish
    return (some doc, items)

private def formatMbPerSec (bytes : Nat) (elapsedNs : Nat) : String :=
  if elapsedNs == 0 then "inf MB/s"
  else
    -- tenths of MB/s = (bytes * 10_000_000_000) / (1_048_576 * elapsedNs)
    let tenths := (bytes * 10000000000) / (1048576 * elapsedNs)
    let whole := tenths / 10
    let frac := tenths % 10
    s!"{whole}.{frac} MB/s"

private def buildBenchDocument (numEntries : Nat) : XmlDocument :=
  let entries := Id.run do
    let mut arr : Array XmlNode := Array.emptyWithCapacity numEntries
    for i in [0 : numEntries] do
      let entry :=
        Xml.el "atom:entry"
          #[ ("id", s!"urn:lakeport:item:{i}")
           , ("index", toString i)
           , ("category", if i % 2 == 0 then "kernel-verified" else "parallel-swar") ]
          #[ Xml.el "atom:title" #[("xml:lang", "en")]
               #[Xml.txt s!"Lakeport XML Release #{i} — Fast & Total <Lean 4>"]
           , Xml.el "atom:summary" #[]
               #[Xml.txt "Zero-copy 64-bit SWAR scanning with associative 22-state lexical monoid."]
           , Xml.el "atom:payload" #[("encoding", "raw")]
               #[Xml.cdata s!"<metrics idx=\"{i}\">throughput & safety 🚀</metrics>"]
           , Xml.el "atom:link" #[("href", s!"https://lakeport.dev/items/{i}"), ("rel", "alternate")] #[] ]
      arr := arr.push entry
    return arr
  { prolog := some { version := "1.0", encoding := some "UTF-8", standalone := some true }
    root := Xml.el "atom:feed"
      #[ ("xmlns:atom", "http://www.w3.org/2005/Atom")
       , ("version", "2.0") ]
      entries }

def main : IO UInt32 := do
  let st ← IO.mkRef ({} : SuiteState)
  IO.println "=== LakeportXml Conformance, Security & Parallel Parity Suite ==="

  -- 1. Prolog, Namespaces, Entities, Numeric/Hex CharRefs, CDATA, Comments, PIs
  let richInput :=
    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" ++
    "<!-- leading top-level comment -->\n" ++
    "<?xml-stylesheet type=\"text/xsl\"?>\n" ++
    "<atom:feed xmlns:atom=\"http://www.w3.org/2005/Atom\" xml:lang='en-US'>\n" ++
    "  <atom:title>Lean &amp; XML &lt;4.35&gt; &quot;ok&quot; &apos;fine&apos;</atom:title>\n" ++
    "  <atom:emoji dec=\"&#128640;\" hex=\"&#x1F680;\">🚀</atom:emoji>\n" ++
    "  <atom:raw><![CDATA[<unparsed attr=\"1\">&notAnEntity;]]></atom:raw>\n" ++
    "  <!-- inner comment -->\n" ++
    "  <atom:empty a=\"1\" b='2'/>\n" ++
    "</atom:feed>\n"

  match Xml.parse richInput with
  | .error e =>
    check st s!"richInput parse failed: {e}" false
  | .ok doc =>
    checkEq st "prolog version" (doc.prolog.map (·.version)) (some "1.0")
    checkEq st "prolog encoding" (doc.prolog.bind (·.encoding)) (some "UTF-8")
    checkEq st "prolog standalone" (doc.prolog.bind (·.standalone)) (some true)
    checkEq st "root qname" doc.tag? (some "atom:feed")
    checkEq st "root localName" doc.localName? (some "feed")
    checkEq st "root prefix" doc.prefix? (some "atom")
    checkEq st "root attr exact qname" (doc.attr? "xml:lang") (some "en-US")
    checkEq st "root attr localName fallback" (doc.attr? "lang") (some "en-US")
    checkEq st "title unescaped text" ((doc.child? "title").map (·.textContent))
      (some "Lean & XML <4.35> \"ok\" 'fine'")
    let emojiNode? := doc.child? "atom:emoji"
    checkEq st "decimal charRef &#128640;" (emojiNode?.bind (·.attr? "dec")) (some "🚀")
    checkEq st "hex charRef &#x1F680;" (emojiNode?.bind (·.attr? "hex")) (some "🚀")
    checkEq st "utf8 emoji body" (emojiNode?.map (·.textContent)) (some "🚀")
    checkEq st "CDATA raw content" ((doc.child? "raw").map (·.textContent))
      (some "<unparsed attr=\"1\">&notAnEntity;")
    let emptyNode? := doc.child? "empty"
    checkEq st "typed attrAs Nat" (emptyNode?.map (fun n => n.attrAs Nat "a")) (some (.ok 1))
    checkEq st "typed attrOpt Nat present" (emptyNode?.map (fun n => n.attrOpt Nat "b")) (some (.ok (some 2)))
    checkEq st "typed attrOpt Nat absent" (emptyNode?.map (fun n => n.attrOpt Nat "missing")) (some (.ok none))

    -- Round-trip stringify -> parse
    let compact := Xml.stringify doc
    checkEq st "stringify -> parse roundtrip" (Xml.parse compact) (.ok doc)

    -- Pretty-print produces well-formed parseable XML with preserved structure
    let prettyStr := Xml.pretty doc 2
    check st "Xml.pretty parses cleanly" (isOk (Xml.parse prettyStr))

  -- 2. CDATA containing `]]>` split & round-trip (`]]]]><![CDATA[>`)
  let cdataSplitNode := Xml.el "box" #[] #[Xml.cdata "alpha ]]> beta"]
  match Xml.parseNode (Xml.stringifyNode cdataSplitNode) with
  | .error e => check st s!"CDATA ]]> split roundtrip failed: {e}" false
  | .ok parsedBox =>
    checkEq st "CDATA ]]> split textContent preserved" parsedBox.textContent "alpha ]]> beta"

  -- 3. UTF-8 BOM (`EF BB BF`) across Parser, Tape, and 1-byte-chunked Stream
  let bomPrefix : ByteArray := ByteArray.mk #[0xEF, 0xBB, 0xBF]
  let bomXml := bomPrefix ++ "<root ok=\"true\">hello</root>".toUTF8
  check st "BOM Xml.parseBytes" (isOk (Xml.parseBytes bomXml))
  check st "BOM XmlTape.indexSequential" (isOk (XmlTape.indexSequential bomXml))
  check st "BOM XmlTape.indexParallel(chunk=5)" (isOk (XmlTape.indexParallel bomXml 5))
  checkEq st "BOM XmlStream 1-byte chunks matches parseBytes"
    (Except.map (·.1) (feedStreamChunks bomXml 1))
    (Except.map some (Xml.parseBytes bomXml))

  -- 4. Forced-Parallel Micro-Chunk Parity (`chunkSize = 19, 7, 1`) + `XmlCursor` + `XmlStream`
  let parityDoc : XmlDocument :=
    { prolog := some { version := "1.0", encoding := some "UTF-8", standalone := none }
      root := Xml.el "ns:catalog" #[("xmlns:ns", "urn:test"), ("rev", "42")]
        #[ Xml.comment "comment straddling 19-byte chunks!"
         , Xml.el "ns:book" #[("id", "b1"), ("quote", "A & B \"C\" 'D'")]
             #[ Xml.el "ns:title" #[] #[Xml.txt "Parallel Monoid 🚀 XML"]
              , Xml.el "ns:code" #[] #[Xml.cdata "if (a < b && c > d) { return a & b; }"] ]
         , Xml.el "ns:book" #[("id", "b2")]
             #[ Xml.el "ns:title" #[] #[Xml.txt "Second Item"]
              , Xml.el "ns:flag" #[("enabled", "true")] #[] ] ] }
  let parityBytes := Xml.toUTF8 parityDoc
  let expectedDom := Xml.parseBytes parityBytes
  checkEq st "parityDom equals original doc" expectedDom (.ok parityDoc)
  checkEq st "indexSequential == parseBytes"
    (XmlTape.indexSequential parityBytes >>= XmlTape.toDocument) expectedDom
  checkEq st "indexParallel(chunkSize=19) == parseBytes"
    (XmlTape.indexParallel parityBytes 19 >>= XmlTape.toDocument) expectedDom
  checkEq st "indexParallel(chunkSize=7) == parseBytes"
    (XmlTape.indexParallel parityBytes 7 >>= XmlTape.toDocument) expectedDom
  checkEq st "indexParallel(chunkSize=1) == parseBytes"
    (XmlTape.indexParallel parityBytes 1 >>= XmlTape.toDocument) expectedDom

  -- Stream fed 5 bytes at a time (splits 4-byte 🚀 UTF-8 scalar & entity refs across chunks!)
  match feedStreamChunks parityBytes 5 false with
  | .error e => check st s!"XmlStream 5-byte chunks failed: {e}" false
  | .ok (streamDoc?, emittedItems) =>
    checkEq st "XmlStream 5-byte chunks full document == parseBytes" streamDoc? (some parityDoc)
    checkEq st "XmlStream emitted 2 top-level <ns:book> elements incrementally" emittedItems.size 2

  -- Unbounded stream emits same 2 items without retaining children on root
  match feedStreamChunks parityBytes 11 true with
  | .error e => check st s!"XmlStream.unbounded failed: {e}" false
  | .ok (unboundedDoc?, unboundedItems) =>
    checkEq st "XmlStream.unbounded emitted 2 items" unboundedItems.size 2
    checkEq st "XmlStream.unbounded root retained 0 children"
      (unboundedDoc?.map (fun d => d.children.size)) (some 0)

  -- 5. Zero-Copy `XmlCursor` O(1) Navigation Parity
  match XmlTape.indexParallel parityBytes 19 with
  | .error e => check st s!"cursor tape index failed: {e}" false
  | .ok tape =>
    let rootCur := tape.rootCursor
    checkEq st "cursor root tag?" rootCur.tag? (some "ns:catalog")
    checkEq st "cursor root localName?" rootCur.localName? (some "catalog")
    checkEq st "cursor root prefix?" rootCur.prefix? (some "ns")
    checkEq st "cursor root attr? rev" (rootCur.attr? "rev") (some "42")
    let bookCursors := rootCur.elements
    checkEq st "cursor elements count" bookCursors.size 2
    match bookCursors[0]?, bookCursors[1]? with
    | some b1, some b2 =>
      checkEq st "cursor b1 attr quote unescaped" (b1.attr? "quote") (some "A & B \"C\" 'D'")
      checkEq st "cursor b1 child title textContent"
        ((b1.child? "title").map (·.textContent)) (some "Parallel Monoid 🚀 XML")
      checkEq st "cursor O(1) nextSibling? jumps from b1 subtree to b2"
        (b1.nextSibling?.bind (·.attr? "id")) (some "b2")
      let expectedB2 : Except XmlError XmlNode :=
        match (parityDoc.childrenNamed "book")[1]? with
        | some n => .ok n
        | none => .error (XmlError.mkSimple .missingChild "")
      checkEq st "cursor b2 toNode matches DOM" b2.toNode expectedB2
    | _, _ =>
      check st "expected 2 book cursors" false

  -- 6. Deterministic XXE / Billion Laughs & Malformed Input Diagnostics (with Line/Col)
  let xxeLaughs :=
    "<?xml version=\"1.0\"?>\n" ++
    "  <!DOCTYPE lolz [\n" ++
    "    <!ENTITY lol \"lol\">\n" ++
    "  ]>\n" ++
    "<lolz/>"
  match Xml.parse xxeLaughs with
  | .ok _ => check st "Billion Laughs DOCTYPE must be rejected" false
  | .error e =>
    checkEq st "Billion Laughs error kind" e.kind .forbiddenDtd
    checkEq st "Billion Laughs line" e.line 2
    checkEq st "Billion Laughs column" e.column 3

  match XmlTape.indexParallel xxeLaughs.toUTF8 13 with
  | .ok _ => check st "Parallel tape must reject DOCTYPE" false
  | .error e => checkEq st "Parallel tape DOCTYPE error kind" e.kind .forbiddenDtd

  match XmlStream.empty.push xxeLaughs with
  | .ok _ => check st "XmlStream must reject DOCTYPE" false
  | .error e =>
    checkEq st "XmlStream DOCTYPE error kind" e.kind .forbiddenDtd
    checkEq st "XmlStream DOCTYPE line" e.line 2
    checkEq st "XmlStream DOCTYPE column" e.column 3

  let mismatchedXml := "<root>\n  <alpha>ok</beta>\n</root>"
  match Xml.parse mismatchedXml with
  | .ok _ => check st "mismatched close tag must fail" false
  | .error e =>
    checkEq st "mismatched close tag kind" e.kind .mismatchedCloseTag
    checkEq st "mismatched close tag line" e.line 2
    checkEq st "mismatched close tag column" e.column 12

  match Xml.parse "<root a=\"1\" a=\"2\"/>" with
  | .ok _ => check st "duplicate attribute must fail" false
  | .error e => checkEq st "duplicate attribute kind" e.kind .duplicateAttribute

  match Xml.parse "<root><unclosed></root>" with
  | .ok _ => check st "unclosed/mismatched tag must fail" false
  | .error e => checkEq st "unclosed/mismatched kind" e.kind .mismatchedCloseTag

  match Xml.parse "<root><open>" with
  | .ok _ => check st "EOF unclosed tag must fail" false
  | .error e => checkEq st "EOF unclosed tag kind" e.kind .unclosedTag

  match Xml.parse "<root><!-- illegal -- double dash --></root>" with
  | .ok _ => check st "'--' in comment must fail" false
  | .error e => checkEq st "'--' in comment kind" e.kind .invalidComment

  match Xml.parse "<root attr=\"a < b\"/>" with
  | .ok _ => check st "raw '<' in attribute must fail" false
  | .error e => checkEq st "raw '<' in attribute kind" e.kind .invalidSyntax

  match Xml.parse "<one/><two/>" with
  | .ok _ => check st "multiple roots must fail" false
  | .error e => checkEq st "multiple roots kind" e.kind .multipleRoots

  match Xml.parseBytes (ByteArray.mk #[0x3C, 0x61, 0x3E, 0xFF, 0x3C, 0x2F, 0x61, 0x3E]) with
  | .ok _ => check st "invalid UTF-8 0xFF must fail" false
  | .error e => checkEq st "invalid UTF-8 kind" e.kind .invalidUtf8

  -- 7. Depth-500 Stack-Safe Iterative Nesting
  let deep500 := buildDeepXml 500
  check st "depth-500 Xml.parse succeeds without stack overflow" (isOk (Xml.parse deep500))
  check st "depth-500 XmlTape.indexSequential succeeds" (isOk (XmlTape.indexSequential deep500.toUTF8))
  check st "depth-500 XmlTape.indexParallel succeeds" (isOk (XmlTape.indexParallel deep500.toUTF8 1024))
  check st "depth-500 XmlStream succeeds" (isOk (feedStreamChunks deep500.toUTF8 512))

  -- 8. Typed `ToXml` / `FromXml` / `XmlCodec` Round-Trips (AST + Wire String)
  checkEq st "codec Bool true" (decodeXml (encodeXml true)) (.ok true)
  checkEq st "codec Bool false" (decodeXml (encodeXml false)) (.ok false)
  checkEq st "codec Nat 0" (decodeXml (encodeXml (0 : Nat))) (.ok (0 : Nat))
  checkEq st "codec Nat large" (decodeXml (encodeXml (9876543210123456789 : Nat))) (.ok (9876543210123456789 : Nat))
  checkEq st "codec Int neg" (decodeXml (encodeXml (-42000 : Int))) (.ok (-42000 : Int))
  checkEq st "codec Int zero" (decodeXml (encodeXml (0 : Int))) (.ok (0 : Int))
  checkEq st "codec Int pos" (decodeXml (encodeXml (42000 : Int))) (.ok (42000 : Int))
  checkEq st "codec UInt8" (decodeXml (encodeXml (255 : UInt8))) (.ok (255 : UInt8))
  checkEq st "codec UInt16" (decodeXml (encodeXml (65535 : UInt16))) (.ok (65535 : UInt16))
  checkEq st "codec UInt32" (decodeXml (encodeXml (123456789 : UInt32))) (.ok (123456789 : UInt32))
  checkEq st "codec UInt64" (decodeXml (encodeXml (987654321 : UInt64))) (.ok (987654321 : UInt64))
  checkEq st "codec String empty" (decodeXml (encodeXml "")) (.ok "")
  checkEq st "codec String special" (decodeXml (encodeXml "a < b & c > \"d\" 'e' 🚀")) (.ok "a < b & c > \"d\" 'e' 🚀")
  let complexVal : Option (Array (String × List Int)) :=
    some #[("alpha & <beta>", [-10, 0, 25]), ("empty", [])]
  checkEq st "codec nested Option/Array/Prod/List/Int" (decodeXml (encodeXml complexVal)) (.ok complexVal)
  checkEq st "codec XmlDocument AST" (fromXml (toXml parityDoc)) (.ok parityDoc)

  -- 9. Multi-Megabyte (~4.3 MB) Native Throughput Benchmark
  IO.println "\n=== Multi-Megabyte (~4.3 MB) XML Throughput Benchmark ==="
  let benchDoc := buildBenchDocument 12000
  let iters := 5

  -- Warmup & serialize measurement
  let ser0 ← IO.monoNanosNow
  let mut wireBytes := ByteArray.empty
  for _ in [0 : iters] do
    wireBytes := Xml.toUTF8 benchDoc
  let ser1 ← IO.monoNanosNow
  let totalBytes := wireBytes.size * iters
  IO.println s!"Payload size: {wireBytes.size} bytes ({wireBytes.size / 1024} KB, 12,000 <atom:entry> subtrees)"
  IO.println s!"1. Xml.toUTF8 (SWAR + copySlice serialize):       {formatMbPerSec totalBytes (ser1 - ser0)}"

  -- Single-threaded SWAR tape indexer
  let seq0 ← IO.monoNanosNow
  let mut seqTape? : Except XmlError XmlTape := .error (XmlError.mkSimple .missingRoot "")
  for _ in [0 : iters] do
    seqTape? := XmlTape.indexSequential wireBytes
  let seq1 ← IO.monoNanosNow
  IO.println s!"2. XmlTape.indexSequential (1-thread SWAR tape):  {formatMbPerSec totalBytes (seq1 - seq0)}"

  -- Multi-core parallel `Task.spawn` 2-pass monoid tape indexer
  let par0 ← IO.monoNanosNow
  let mut parTape? : Except XmlError XmlTape := .error (XmlError.mkSimple .missingRoot "")
  for _ in [0 : iters] do
    parTape? := XmlTape.index wireBytes
  let par1 ← IO.monoNanosNow
  IO.println s!"3. XmlTape.index (Task.spawn parallel SWAR tape): {formatMbPerSec totalBytes (par1 - par0)}"

  -- Full DOM parser (`Xml.parseBytes`)
  let dom0 ← IO.monoNanosNow
  let mut domDoc? : Except XmlError XmlDocument := .error (XmlError.mkSimple .missingRoot "")
  for _ in [0 : iters] do
    domDoc? := Xml.parseBytes wireBytes
  let dom1 ← IO.monoNanosNow
  IO.println s!"4. Xml.parseBytes (full DOM materialization):     {formatMbPerSec totalBytes (dom1 - dom0)}"

  -- Verify 4.3 MB benchmark outputs agree completely
  match seqTape?, parTape?, domDoc? with
  | .ok seqT, .ok parT, .ok domD =>
    checkEq st "4.3 MB seqTape record count == parTape record count" seqT.size parT.size
    checkEq st "4.3 MB parTape root cursor elements == 12000" parT.rootCursor.elements.size 12000
    checkEq st "4.3 MB domDoc elements == 12000" domD.elements.size 12000
  | _, _, _ =>
    check st "4.3 MB benchmark runs all succeeded" false

  let final ← st.get
  IO.println s!"\n=== Summary: {final.passed} passed, {final.failed} failed ==="
  return if final.failed == 0 then 0 else 1
