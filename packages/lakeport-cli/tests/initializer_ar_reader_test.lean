import LakeportCli.Toolchain

open LakeportCli

def main (args : List String) : IO Unit := do
  unless args.length == 1 do throw <| IO.userError "requires fixture directory"
  let root := System.FilePath.mk args[0]!
  for name in ["short", "gnu", "bsd", "duplicate"] do
    let members ← Toolchain.readAr (root / (name ++ ".a"))
    let expected := if name == "duplicate" then 2 else 1
    unless members.size == expected do throw <| IO.userError s!"{name}: incorrect member count"
    for (member, bytes) in members do
      unless member == (if name == "short" then "short.o" else "ProvenanceProbe.o") && bytes == "payload".toUTF8 do
        throw <| IO.userError s!"{name}: incorrect member decoding"
  for name in ["trailing", "truncated", "bad-size", "missing-pad", "bad-pad",
      "bsd-overflow", "bsd-empty", "gnu-offset", "gnu-unterminated", "empty-name"] do
    let refused ← try
      let _ ← Toolchain.readAr (root / (name ++ ".a"))
      pure false
    catch _ => pure true
    unless refused do throw <| IO.userError s!"{name}: malformed archive admitted"
  IO.println "AR_READER_14_CASES_PASSED"
