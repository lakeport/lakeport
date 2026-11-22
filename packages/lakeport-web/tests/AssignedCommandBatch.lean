import LakeportWeb.Session2.Spec
namespace Lakeport.Web.Session2.AssignedCommandBatch
open Host.Protocol DataCodec

-- Repeated opaque values must still receive distinct zero-based assigned IDs.
def image (pair : CommandId × Unit) : Except Nat Bytes :=
  if pair.1.commitId > 255 then .error pair.1.commitId
  else .ok [UInt8.ofNat pair.1.commitId, UInt8.ofNat pair.1.index]
def batch (commit count total : Nat) :=
  encodeBatch image ⟨count,total⟩ (assignedTerms commit [(),(),()])

example : batch 7 3 6 = Except.ok [[7,0],[7,1],[7,2]] := rfl
example : batch 8 3 6 = Except.ok [[8,0],[8,1],[8,2]] := rfl
example : batch 7 2 6 = Except.error .tooMany := rfl
example : batch 7 3 5 = Except.error .totalTooLarge := rfl
example : batch 256 3 6 = Except.error (.command 0 256) := rfl

-- A positional failure is attributed to the same assigned index, including duplicates.
def failSecond (pair : CommandId × Unit) : Except Nat Bytes :=
  if pair.1.index = 1 then .error pair.1.commitId else .ok [0]
example : encodeBatch failSecond ⟨3,3⟩ (assignedTerms 17 [(),(),()]) =
    .error (.command 1 17) := rfl

def same : Except (BatchFailure Nat) (List Bytes) → Except (BatchFailure Nat) (List Bytes) → Bool
  | .ok a, .ok b => a == b
  | .error a, .error b => decide (a = b)
  | _, _ => false

#eval (do
  let cases := [same (batch 7 3 6) (.ok [[7,0],[7,1],[7,2]]),
    same (batch 8 3 6) (.ok [[8,0],[8,1],[8,2]]),
    same (batch 7 2 6) (.error .tooMany),
    same (batch 7 3 5) (.error .totalTooLarge),
    same (batch 256 3 6) (.error (.command 0 256)),
    same (encodeBatch failSecond ⟨3,3⟩ (assignedTerms 17 [(),(),()])) (.error (.command 1 17))]
  unless cases.all id do throw (IO.userError "assigned command batch failed")
  IO.println "assigned command batch: 6 cases passed" : IO Unit)
end Lakeport.Web.Session2.AssignedCommandBatch
