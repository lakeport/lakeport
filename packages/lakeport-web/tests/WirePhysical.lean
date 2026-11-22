import LakeportWeb.Wire2.Productivity
import LakeportWeb.Wire2.RejectX
open Lakeport.Web
private def same [DecidableEq α] [DecidableEq ε] : Except ε α → Except ε α → Bool
  | .ok a, .ok b => decide (a = b)
  | .error a, .error b => decide (a = b)
  | _, _ => false
private def check (b : Bool) (label : String) : IO Unit :=
  unless b do throw (IO.userError label)
def main : IO Unit := do
  for reason in [Wire2.RejectX.Reason.base (.refused .legacyUnsupportedEvent), .base (.requestDecode .rawMalformedPayload)] do
    match Wire2.RejectX.encode reason with
    | .error e => throw (IO.userError s!"new reason: {repr e}")
    | .ok bytes => check (same (Wire2.RejectX.decode bytes) (.ok reason)) "new reason roundtrip"
  let reason := Wire2.RejectX.Reason.legacyInbound .malformed
  match Wire2.RejectX.encode reason with
  | .error e => throw (IO.userError s!"reject: {repr e}")
  | .ok bytes =>
    check (bytes.length == 56) "reject size"
    check (same (Wire2.RejectX.decode bytes) (.ok reason)) "reject roundtrip"
  check (same (Wire2.RejectX.parseRecord {Wire2.RejectX.record reason with payload := some .unit}) (.error .invalidRecord)) "reject hidden payload"
  let binding : Wire2.Snapshot.Binding := ⟨⟨1,2,3⟩,4,5,6,7,2,5⟩
  let message : Wire2.Snapshot.Message := ⟨binding,[[0,1,255],[3,4]]⟩
  match Wire2.Snapshot.encode message with
  | .error e => throw (IO.userError s!"snapshot: {repr e}")
  | .ok bytes => check (same (Wire2.Snapshot.decode bytes) (.ok message)) "held snapshot roundtrip"
  check (same (Wire2.Snapshot.parseHeader {Wire2.Snapshot.headerRecord binding with payload := some .unit}) (.error .invalidRecord)) "snapshot header hidden payload"
  check (same (Wire2.Snapshot.parseImage ⟨0x2701,[0],[],some .unit⟩) (.error .invalidRecord)) "snapshot image hidden payload"
  IO.println "Wire physical reject/held vectors passed"
