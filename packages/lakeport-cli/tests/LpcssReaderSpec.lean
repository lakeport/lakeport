import LakeportCli.LpCss

open LakeportCli
open LakeportCli.LpCss

def must (condition : Bool) (label : String) : IO Unit :=
  unless condition do throw <| IO.userError label

def decoded (bytes : ByteArray) : IO DecodedLpCss :=
  match decode bytes with
  | .ok d => pure d
  | .error error => throw <| IO.userError (toString error)

def rejected {α : Type} {ε : Type} : Except ε α → Bool
  | .error _ => true
  | .ok _ => false

partial def modernRoot (chain : Array ChainCompound) : Bool :=
  chain.any fun compound => compound.tag == 0xFC || compound.tag == 0xFD ||
    compound.predicates.any (fun predicate => predicate.branches.any (fun branch => modernRoot branch.chain))

def main (args : List String) : IO UInt32 := do
  let mut checks := 0
  for path in args do
    let bytes ← IO.FS.readBinFile path
    let d ← decoded bytes
    must (d.rules.all (fun rule => rule.requiresDistinctRootContext == (d.flags &&& 256 != 0))) s!"root context metadata {path}"
    must (d.registrations.all (fun r => r.requiresDescriptorAdmission == (d.flags &&& 128 != 0))) s!"registration admission metadata {path}"
    checks := checks + 2
    if (d.flags &&& 384 != 0) && (!d.rules.isEmpty || !d.registrations.isEmpty) then
      must (encode d.rules d.keyframes d.registrations |> rejected) s!"feature loss blocked {path}"
    else
      let encoded ← match encode d.rules d.keyframes d.registrations with
        | .ok b => pure b
        | .error e => throw <| IO.userError (toString e)
      must (encoded == bytes) s!"legacy bytes unchanged {path}"
    checks := checks + 1
    for length in [0:bytes.size] do
      if length < 24 || length + 16 >= bytes.size then
        must (decode (bytes.extract 0 length) |> rejected) s!"truncation {path}:{length}"
        checks := checks + 1
    must (decode (bytes.set! 7 (bytes[7]! ||| 2)) |> rejected) s!"unknown header bit {path}"
    checks := checks + 1
    if d.rules.any (fun rule => modernRoot rule.chain) then
      must (decode (bytes.set! 7 (bytes[7]! &&& 254)) |> rejected) s!"distinct root tags require flag256 {path}"
      checks := checks + 1
  let legacy : NativeRegistration := {name := "--legacy", «syntax» := "*", inherits := false}
  let bytes ← match encode #[] #[] #[legacy] with
    | .ok b => pure b
    | .error e => throw <| IO.userError (toString e)
  let extended := (bytes.set! 6 (bytes[6]! ||| 128)) ++ ByteArray.mk #[255,255]
  let d ← decoded extended
  must (d.registrations.size == 1 && d.registrations[0]!.descriptors.isNone && d.registrations[0]!.requiresDescriptorAdmission) "sentinel descriptor admission retained"
  must (encode d.rules d.keyframes d.registrations |> rejected) "sentinel cannot erase ordered-admission requirement"
  checks := checks + 2
  let rawDescriptor := ByteArray.mk #[1,0,0,0,0,0,1,0,0,0,0]
  let rawBytes := (bytes.set! 6 (bytes[6]! ||| 128)) ++ rawDescriptor
  let raw ← decoded rawBytes
  let want : NativeDecl := {prop := "--legacy", value := "*", important := false}
  must (raw.registrations[0]!.descriptors == some #[want]) "raw descriptor strings/order retained for native admission"
  must (decode (rawBytes.set! (rawBytes.size-1) 2) |> rejected) "invalid descriptor important byte refuses"
  must (decode (rawBytes.set! (rawBytes.size-5) 255) |> rejected) "invalid descriptor value index refuses"
  must (decode (extended.set! 6 128) |> rejected) "descriptor flag requires registration flag"
  must (decode (extended.set! 20 0) |> rejected) "descriptor flag requires registration entries"
  let duplicateBytes ← match encode #[] #[] #[legacy,legacy] with
    | .ok b => pure b
    | .error e => throw <| IO.userError (toString e)
  must (decode duplicateBytes |> rejected) "legacy duplicate registrations remain refused"
  let duplicateExtended := (duplicateBytes.set! 6 (duplicateBytes[6]! ||| 128)) ++ ByteArray.mk #[0,0,0,0]
  let duplicate ← decoded duplicateExtended
  must (duplicate.registrations.size == 2 && duplicate.registrations.all (fun r => r.name == "--legacy" && r.descriptors == some #[] && r.requiresDescriptorAdmission)) "ordered duplicate entries retained, not prematurely admitted or deduplicated"
  must (encode duplicate.rules duplicate.keyframes duplicate.registrations |> rejected) "ordered duplicates cannot reenter legacy encoder"
  checks := checks + 8
  IO.println s!"PASS {checks} reader/metadata/truncation/emission-gate checks across {args.length} compiled fixtures"
  pure 0
