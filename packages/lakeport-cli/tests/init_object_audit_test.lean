import LakeportCli.InitObjectAudit

open LakeportCli.InitObjectAudit

private def bytes (xs : List Nat) : ByteArray := ByteArray.mk (xs.map UInt8.ofNat).toArray
private def wasm (body : List Nat) : ByteArray := bytes ([0, 97, 115, 109, 1, 0, 0, 0] ++ body)
private def rejected {α : Type} : Except String α → Bool
  | .error _ => true
  | .ok _ => false
private def check (yes : Bool) (why : String) : IO Unit :=
  unless yes do throw <| IO.userError why

def main (args : List String) : IO Unit := do
  -- Custom section `linking`, version 2, subsection 6, one constructor entry.
  let name := [7, 108, 105, 110, 107, 105, 110, 103]
  check (rejected (inspectWasm (wasm [8, 1, 0]))) "Wasm start admitted"
  check (rejected (inspectWasm (wasm ([0, 14] ++ name ++ [2, 6, 3, 1, 0, 0]))))
    "nested Wasm linking constructor admitted"
  check (!(rejected (inspectWasm (wasm ([0, 12] ++ name ++ [2, 6, 1, 0])))))
    "empty linking constructor list refused"
  check (rejected (inspectWasm (wasm ([0, 12] ++ name ++ [3, 6, 1, 0]))))
    "unknown linking version admitted"
  check (rejected (inspectWasm (wasm ([0, 12] ++ name ++ [2, 9, 1, 0]))))
    "unknown linking subsection admitted"
  check (rejected (inspectWasm (wasm ([0, 12] ++ name ++ [2, 6, 1, 0] ++
      [0, 12] ++ name ++ [2, 6, 1, 0])))) "duplicate linking admitted"
  check (rejected (inspectWasm (wasm [14, 0]))) "unknown section admitted"
  check (rejected (inspectWasm (wasm [1, 128, 128, 128, 128, 16]))) "u32 overflow admitted"
  check (rejected (inspectWasm (wasm [1, 5, 0]))) "truncation admitted"
  check (rejected (inspectWasm (wasm []))) "missing linking metadata admitted"
  check (rejected (inspectElf (bytes [127, 69, 76, 70]))) "truncated ELF admitted"
  check (forbiddenSection ".init_array.00001" && forbiddenSection ".init" &&
      forbiddenSection ".fini_array" && !forbiddenSection ".text") "section policy"
  check (args.length % 3 == 0 && !args.isEmpty) "requires format/path/expectation triples"
  for i in [:args.length / 3] do
    let format := args[i * 3]!
    let path := args[i * 3 + 1]!
    let expected := args[i * 3 + 2]!
    check (["pass", "refuse"].contains expected) "unknown expected outcome"
    let b ← IO.FS.readBinFile (System.FilePath.mk path)
    let result ← match format with
      | "elf" => pure (inspectElf b)
      | "wasm" => pure (inspectWasm b)
      | _ => throw <| IO.userError "unknown format"
    check ((expected == "refuse") == rejected result) s!"wrong object decision: {path}: {reprStr result}"
    if format == "elf" && expected == "refuse" then
      -- Preserve SHT_INIT_ARRAY while hiding its usual name. Name-only checks fail here.
      let patternBytes := ".init_array".toUTF8
      let replacement := ".safe_array".toUTF8
      let mut renamed := b
      for j in [:b.size] do
        if j + patternBytes.size <= b.size && b.extract j (j + patternBytes.size) == patternBytes then
          for k in [:replacement.size] do renamed := renamed.set! (j + k) replacement[k]!
      check (rejected (inspectElf renamed)) "renamed typed ELF constructor admitted"
    IO.println s!"OBJECT_AUDIT|{format}|{expected}|{path}"
  IO.println "OBJECT_AUDIT_TESTS_PASSED"
