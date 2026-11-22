import Lakeport.Context.Canon

open Lakeport.Context.Canon Lean

private def check (label : String) (actual expected : String) : IO Unit := do
  if actual != expected then throw <| IO.userError s!"{label}: expected {expected}, got {actual}"

private def mustFail (label : String) (r : Except String α) : IO Unit := do
  match r with
  | .error _ => pure ()
  | .ok _ => throw <| IO.userError s!"{label}: unexpectedly accepted"

def main : IO Unit := do
  check "sha empty" (sha256 ByteArray.empty)
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
  check "sha abc" (sha256 "abc".toUTF8)
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
  check "sha long" (sha256 (String.ofList (List.replicate 1000 'a')).toUTF8)
    "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3"
  check "canonical" ((encode <| Json.mkObj [("z", Json.str "é\n\t"), ("a", Json.arr #[Json.bool true, Json.null])]).toOption.getD "error")
    "{\"a\":[true,null],\"z\":\"é\\u000a\\u0009\"}"
  check "escaped key canonical" ((parse " { \"\\u0061\" : true } " |>.toOption.bind (fun j => (encode j).toOption)).getD "error")
    "{\"a\":true}"
  mustFail "stored whitespace" (parseCanonicalBytes " {\"a\":true}".toUTF8)
  mustFail "invalid UTF-8" (parseBytes (ByteArray.mk #[0xff]))
  check "stored canonical" ((parseCanonicalBytes "{\"a\":true}".toUTF8 |>.toOption.bind (fun j => (encode j).toOption)).getD "error")
    "{\"a\":true}"
  for (label, s) in [
    ("duplicate", "{\"a\":1,\"a\":2}"),
    ("duplicate escaped", "{\"a\":true,\"\\u0061\":false}"),
    ("nested duplicate", "{\"a\":{\"z\":null,\"z\":false}}"),
    ("number", "[1]"),
    ("nonascii key", "{\"é\":null}"),
    ("low surrogate", "\"\\udc00\""),
    ("high surrogate", "\"\\ud800\""),
    ("high with wrong low", "\"\\ud800\\u0041\""),
    ("trailing", "null true"),
    ("trailing comma", "[true,]"),
    ("control", "\"x\nx\"")
  ] do mustFail label (parse s)
  let goodPair := parse "\"\\ud83d\\ude00\""
  check "surrogate pair" ((goodPair.toOption.bind (fun j => (encode j).toOption)).getD "error") "\"😀\""
  let name := Json.arr #[Json.str "str", Json.arr #[Json.str "anonymous"], Json.str "Lakeport"]
  check "domain identity" ((hashJson "name" name).toOption.getD "error")
    "e1600c055a740ea8a6579b949356b2b7591777dc9679e76c868ff1bc97f23b9f"
  check "nat zero" (toString ((natString "0").toOption.getD 999)) "0"
  check "nat large" (toString ((natString "123456789012345678901234567890").toOption.getD 0))
    "123456789012345678901234567890"
  for s in ["", "00", "01", "-1", "+1", " 1", "1.0", "1a"] do
    mustFail s (natString s)
  IO.println "CanonTest: 3 SHA vectors, domain identity, canonical JSON, strict parsing, Nat strings passed"
