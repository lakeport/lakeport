import Lean.Data.Json.Parser
import Init.System.IO

/- External activation policy for inspected context bundles. Intentionally conservative:
   current M7 bundles have unknown source/current/fidelity/execution evidence. -/
namespace ContextActivation
open Lean

def fail (s : String) : IO α := throw (IO.userError s)
def get (j : Json) (k : String) : IO Json :=
  match j.getObjVal? k with
  | .ok x => pure x
  | .error _ => fail s!"missing policy field {k}"
def getString (j : Json) : IO String :=
  match j.getStr? with | .ok s => pure s | .error _ => fail "string required"
def getArray (j : Json) : IO (Array Json) :=
  match j.getArr? with | .ok a => pure a | .error _ => fail "array required"

def hex64 (s : String) : Bool :=
  s.length == 64 && s.toList.all (fun c => (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))

def hexDigit (n : Nat) : Char :=
  if n < 10 then Char.ofNat (48+n) else Char.ofNat (87+n)

def emit (a : ByteArray) (s : String) : ByteArray := a ++ s.toUTF8

def emitQuoted (a : ByteArray) (s : String) : ByteArray := Id.run do
  let mut out := a.push 34
  for c in s.toList do
    if c == '"' then out := emit out "\\\""
    else if c == '\\' then out := emit out "\\\\"
    else if c.toNat < 32 then
      out := emit out ("\\u00" ++ String.singleton (hexDigit (c.toNat / 16)) ++
        String.singleton (hexDigit (c.toNat % 16)))
    else out := emit out (String.singleton c)
  return out.push 34

partial def encode (j : Json) (a : ByteArray := ByteArray.empty) : ByteArray := Id.run do
  match j with
  | .null => return emit a "null"
  | .bool true => return emit a "true"
  | .bool false => return emit a "false"
  | .str s => return emitQuoted a s
  | .num _ => return emit a "#INVALID-NUMBER#"
  | .arr xs =>
    let mut out := a.push 91
    let mut first := true
    for x in xs do
      if !first then out := out.push 44
      first := false
      out := encode x out
    return out.push 93
  | .obj o =>
    let mut out := a.push 123
    let mut first := true
    for (k,v) in o.toList do
      if !first then out := out.push 44
      first := false
      out := emitQuoted out k
      out := out.push 58
      out := encode v out
    return out.push 125

def canonical (j : Json) : String := String.fromUTF8! (encode j)


def hashText (text : String) : IO String :=
  IO.FS.withTempFile fun handle path => do
    handle.write text.toUTF8
    handle.flush
    let output ← IO.Process.output { cmd := "/usr/bin/sha256sum", args := #[path.toString], inheritEnv := false }
    unless output.exitCode == 0 do fail "sha256sum failed"
    return (output.stdout.splitOn " ").head!

def activate (consumer bundle expected policyPath : String) : IO Unit := do
  let verified ← IO.Process.output { cmd := consumer, args := #["verify", "--bundle", bundle, "--expect", expected], inheritEnv := false }
  unless verified.exitCode == 0 do fail s!"bundle verification failed: {verified.stderr}"
  let policyText ← IO.FS.readFile policyPath
  let .ok policy := Json.parse policyText | fail "invalid policy JSON"
  let .ok policyObj := policy.getObj? | fail "policy object required"
  unless policyObj.toList.map Prod.fst == ["allowedAxioms","schema"] do
    fail "unknown or missing policy fields"
  let schema ← getString (← get policy "schema")
  unless schema == "lakeport.context.activation-policy.v1" do fail "unknown policy schema"
  let allow ← getArray (← get policy "allowedAxioms")
  for item in allow do
    let .ok itemObj := item.getObj? | fail "allowlist item object required"
    unless itemObj.toList.map Prod.fst == ["name","typeHash"] do
      fail "unknown or missing allowlist fields"
    let _ ← get item "name"
    let typeHash ← getString (← get item "typeHash")
    unless hex64 typeHash do fail "allowlist requires explicit name and lowercase typeHash"
  let axiomPath := bundle ++ "/dimensions/axioms.json"
  let axiomExists ← System.FilePath.pathExists axiomPath
  unless axiomExists do fail "activation refused: axiom dimension absent"
  let axiomText ← IO.FS.readFile axiomPath
  let .ok axiomDimension := Json.parse axiomText | fail "invalid axiom dimension"
  let genuine ← getArray (← get axiomDimension "axioms")
  unless genuine.size == allow.size do fail "axiom allowlist count differs from closure"
  for axName in genuine do
    let mut matchCount : Nat := 0
    for item in allow do
      if (← get item "name") == axName then
        matchCount := matchCount + 1
        let mut foundType : Option Json := none
        for recordFile in (← (System.FilePath.mk (bundle ++ "/records")).readDir) do
          let recordText ← IO.FS.readFile recordFile.path
          let .ok record := Json.parse recordText | fail "invalid verified record"
          if (← get record "name") == axName then
            foundType := some (← get (← get record "statement") "type")
        let some typeJson := foundType | fail "allowed axiom record absent"
        let actualHash ← hashText (canonical typeJson)
        unless (← getString (← get item "typeHash")) == actualHash do
          fail "axiom type hash differs from explicit allowlist"
    unless matchCount == 1 do fail "axiom name absent or duplicated in allowlist"
  let manifestText ← IO.FS.readFile (bundle ++ "/manifest.json")
  let .ok manifest := Json.parse manifestText | fail "invalid verified manifest"
  let exporter ← get manifest "exporter"
  let env ← get exporter "environmentIdentity"
  let sourceBinding ← getString (← get env "sourceBinding")
  if sourceBinding == "unknown" then fail "activation refused: source binding unknown"
  let extPath := bundle ++ "/ext/execution.v1.json"
  let extExists ← System.FilePath.pathExists extPath
  unless extExists do fail "activation refused: execution evidence absent"
  let extText ← IO.FS.readFile extPath
  let .ok ext := Json.parse extText | fail "invalid execution extension"
  for key in ["freshness","coverage","foreignCorrespondence","kernelReplay"] do
    let v ← getString (← get ext key)
    if v == "unknown" || v == "notPerformed" then
      fail s!"activation refused: {key} evidence unknown"
  fail "activation refused: independent edge fidelity and currentness receipts unavailable"

end ContextActivation

open ContextActivation

def main (args : List String) : IO UInt32 := do
  try
    match args with
    | ["--consumer",c,"--bundle",b,"--expect",e,"--policy",p] =>
      activate c b e p
      return 0
    | _ =>
      IO.eprintln "usage: context-activation --consumer BIN --bundle B --expect ENV_ID --policy POLICY.json"
      return 2
  catch e =>
    IO.eprintln s!"REFUSE: {e}"
    return 1
