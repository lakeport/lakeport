import Lakeport.Producer.CommandBytes
import AppEvidenceFixtures
open Lakeport Lakeport.App Lakeport.Producer Lakeport.Producer.CommandBytes Lakeport.Signals Lakeport.DataCodec
namespace CommandByteWitnesses
def limits (b d w : Nat) : Limits := ⟨min b (2^31-1),d,w,Nat.min_le_right _ _⟩
def same [DecidableEq α] [DecidableEq ε] : Except ε α → Except ε α → Bool
  | .ok a, .ok b => decide (a = b)
  | .error a, .error b => decide (a = b)
  | _,_ => false
def fails [DecidableEq ε] (x : Except ε α) (e : ε) : Bool := match x with | .error a => decide (a = e) | _ => false
def appLimits := limits 512 32 16
def term0 : Term := (Term.pair (Term.nat 7) (Term.pair (Term.nat 0) (Term.pair (Term.nat 0) (Term.pair (Term.nat 1) (Term.string (String.ofList []))))))
def bytes0 : Bytes := [76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0]
def term1 : Term := (Term.pair (Term.nat 7) (Term.pair (Term.nat 0) (Term.pair (Term.nat 0) (Term.pair (Term.nat 2) (Term.string (String.ofList []))))))
def bytes1 : Bytes := [76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0]
def term2 : Term := (Term.right (Term.pair (Term.pair (Term.nat 7) (Term.pair (Term.nat 0) (Term.pair (Term.nat 0) (Term.pair (Term.nat 2) (Term.nat 3))))) (Term.string (String.ofList [Char.ofNat 84,Char.ofNat 119,Char.ofNat 111]))))
def bytes2 : Bytes := [76,80,68,84,1,0,0,0,0,0,0,0,7,6,2,6,2,6,2,6,2,4,6,6,2,6,2,6,2,6,2,2,4,10,8,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,3,1,0,0,0,3,6,3,0,0,0,84,119,111]
def term3 : Term := (Term.pair (Term.nat 7) (Term.pair (Term.nat 11) (Term.pair (Term.nat 13) (Term.pair (Term.nat 17) (Term.string (String.ofList [Char.ofNat 955,Char.ofNat 0,Char.ofNat 65279]))))))
def bytes3 : Bytes := [76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,1,0,0,0,11,8,3,1,0,0,0,13,8,3,1,0,0,0,17,6,6,0,0,0,206,187,0,239,187,191]
def alternativeTerm : Term := ReactiveApp.commandEncode (.fetch ⟨AppSlice.initial.epoch,2⟩ "")
def alternativeRepr : UserTypeRepr [] Unit ReactiveApp.commandCode where
  toTerm := fun _ => alternativeTerm
  ofTerm := fun term => if term = alternativeTerm then some () else none
  roundtrip := by intro u; cases u; simp
  wellTyped := fun _ => ReactiveApp.commandRepresentation.wellTyped (.fetch ⟨AppSlice.initial.epoch,2⟩ "")
def alternativeSchema : Schema := {ReactiveApp.schema with
  Command := Unit, commandRepr := alternativeRepr, prepare := fun domain _ => .ok ⟨domain,[]⟩}
def nilRepr : UserTypeRepr [] Unit (.list (.named 99)) where
  toTerm := fun _ => .nil
  ofTerm := fun term => match term with | .nil => some () | _ => none
  roundtrip := fun _ => rfl
  wellTyped := fun _ => .nil
def unknownSchema : Schema := {ReactiveApp.schema with
  Command := Unit,commandCode := .list (.named 99),commandRepr := nilRepr,
  prepare := fun domain _ => .ok ⟨domain,[]⟩}
def realInitial : Bool := (AppEvidence.initial 0).toOption.any (fun old =>
  let r := stepExternal _ _ old true (AppEvidence.send .request) 128
  match r.commands with
  | [term] => decide (term = term0) && (mount ReactiveApp.schema appLimits).toOption.any (fun m =>
    same (encodeCommand m term) (.ok bytes0) &&
    (decodeCommand m bytes0).toOption.any (fun pair => decide (pair.1 = term0) &&
      decide (pair.2 = .fetch ⟨AppSlice.initial.epoch,1⟩ "")))
  | _ => false)
def realRow : Bool := ReactiveApp.Rows.initialResult.toOption.any (fun old =>
  let program : TxnM ReactiveApp.Rows.schema Unit :=
    .dispatch (ReactiveApp.Rows.send (.request 1)) (.dispatch (ReactiveApp.Rows.send (.request 1))
      (.dispatch (ReactiveApp.Rows.send (.request 2)) (.pure ())))
  let r := stepExternal _ _ old true program 128
  decide (r.commands.getLast? = some term2) && r.commands.length == 3 &&
    (mount ReactiveApp.Rows.schema appLimits).toOption.any (fun m => same (encodeCommand m term2) (.ok bytes2)))
def cfg0 : Configuration := ({moduleEpoch := 0, declarations := [], commandCode := (DataCode.prod (DataCode.nat) (DataCode.prod (DataCode.nat) (DataCode.prod (DataCode.nat) (DataCode.prod (DataCode.nat) (DataCode.string))))), limits := limits 52 5 1} : Configuration)
def desc0 : Bytes := [8,6,25,0,0,0,76,97,107,101,112,111,114,116,46,67,111,109,109,97,110,100,83,99,104,101,109,97,46,118,49,8,3,1,0,0,0,1,8,3,0,0,0,0,8,11,8,7,9,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,52,8,3,1,0,0,0,5,3,1,0,0,0,1]
def cfg1 : Configuration := ({moduleEpoch := 0, declarations := [⟨9,[[(DataCode.nat),(DataCode.named 9)],[]]⟩,⟨3,[[(DataCode.bool)]]⟩], commandCode := (DataCode.prod (DataCode.nat) (DataCode.prod (DataCode.nat) (DataCode.prod (DataCode.nat) (DataCode.prod (DataCode.nat) (DataCode.string))))), limits := limits 52 5 1} : Configuration)
def desc1 : Bytes := [8,6,25,0,0,0,76,97,107,101,112,111,114,116,46,67,111,109,109,97,110,100,83,99,104,101,109,97,46,118,49,8,3,1,0,0,0,1,8,3,0,0,0,0,8,12,8,3,1,0,0,0,9,12,12,7,1,0,0,0,2,12,7,6,0,0,0,11,1,0,0,0,9,11,12,11,11,12,8,3,1,0,0,0,3,12,12,7,1,0,0,0,1,11,11,11,8,7,9,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,52,8,3,1,0,0,0,5,3,1,0,0,0,1]
def cfg2 : Configuration := ({moduleEpoch := 0, declarations := [⟨3,[[(DataCode.bool)]]⟩,⟨9,[[(DataCode.nat),(DataCode.named 9)],[]]⟩], commandCode := (DataCode.prod (DataCode.nat) (DataCode.prod (DataCode.nat) (DataCode.prod (DataCode.nat) (DataCode.prod (DataCode.nat) (DataCode.string))))), limits := limits 52 5 1} : Configuration)
def desc2 : Bytes := [8,6,25,0,0,0,76,97,107,101,112,111,114,116,46,67,111,109,109,97,110,100,83,99,104,101,109,97,46,118,49,8,3,1,0,0,0,1,8,3,0,0,0,0,8,12,8,3,1,0,0,0,3,12,12,7,1,0,0,0,1,11,11,12,8,3,1,0,0,0,9,12,12,7,1,0,0,0,2,12,7,6,0,0,0,11,1,0,0,0,9,11,12,11,11,11,8,7,9,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,52,8,3,1,0,0,0,5,3,1,0,0,0,1]
-- real-initial-driver-command
#eval (realInitial)
-- real-row-driver-command
#eval (realRow)
-- real-initial-literal
#eval ((mount ReactiveApp.schema appLimits).toOption.any (fun m => same (encodeCommand m term0) (.ok bytes0) && (decodeCommand m bytes0).toOption.any (fun pair => decide (pair.1 = term0))))
-- real-second-literal
#eval ((mount ReactiveApp.schema appLimits).toOption.any (fun m => same (encodeCommand m term1) (.ok bytes1) && (decodeCommand m bytes1).toOption.any (fun pair => decide (pair.1 = term1))))
-- real-row-third-literal
#eval ((mount ReactiveApp.Rows.schema appLimits).toOption.any (fun m => same (encodeCommand m term2) (.ok bytes2) && (decodeCommand m bytes2).toOption.any (fun pair => decide (pair.1 = term2))))
-- typed-unequal-unicode-literal
#eval ((mount ReactiveApp.schema appLimits).toOption.any (fun m => same (encodeCommand m term3) (.ok bytes3) && (decodeCommand m bytes3).toOption.any (fun pair => decide (pair.1 = term3))))
-- command-exact
#eval ((mount ReactiveApp.schema (limits 52 5 1)).toOption.any (fun m => same (encodeCommand m term0) (.ok bytes0)))
-- command-byte-one-less
#eval ((mount ReactiveApp.schema (limits 51 5 1)).toOption.any (fun m => fails (encodeCommand m term0) (.codec .tooLarge)))
-- command-width-one-less
#eval ((mount ReactiveApp.schema (limits 52 5 0)).toOption.any (fun m => fails (encodeCommand m term0) (.codec .natTooWide)))
-- command-depth-impossible-mount
#eval (fails (mount ReactiveApp.schema (limits 52 4 1)) (.envelope .tooDeep))
-- minimal-exact
#eval ((mount ReactiveApp.schema (limits 22 5 0)).isOk)
-- minimal-byte-one-less
#eval (fails (mount ReactiveApp.schema (limits 21 5 0)) (.envelope .tooLarge))
-- minimal-depth-one-less
#eval (fails (mount ReactiveApp.schema (limits 22 4 0)) (.envelope .tooDeep))
-- minimal-epoch256-24-2
#eval ((checkConfiguration ({moduleEpoch := 256, declarations := [], commandCode := (DataCode.prod (DataCode.nat) (DataCode.prod (DataCode.nat) (DataCode.prod (DataCode.nat) (DataCode.prod (DataCode.nat) (DataCode.string))))), limits := limits 24 5 2} : Configuration)).isOk)
-- minimal-epoch256-23-2
#eval (fails (checkConfiguration ({moduleEpoch := 256, declarations := [], commandCode := (DataCode.prod (DataCode.nat) (DataCode.prod (DataCode.nat) (DataCode.prod (DataCode.nat) (DataCode.prod (DataCode.nat) (DataCode.string))))), limits := limits 23 5 2} : Configuration)) (.envelope .tooLarge))
-- minimal-epoch256-24-1
#eval (fails (checkConfiguration ({moduleEpoch := 256, declarations := [], commandCode := (DataCode.prod (DataCode.nat) (DataCode.prod (DataCode.nat) (DataCode.prod (DataCode.nat) (DataCode.prod (DataCode.nat) (DataCode.string))))), limits := limits 24 5 1} : Configuration)) (.envelope .natTooWide))
-- duplicate-before-field
#eval (fails (checkConfiguration ({moduleEpoch := 0, declarations := [⟨0,[]⟩,⟨0,[[(DataCode.named 99)]]⟩], commandCode := (DataCode.named 99), limits := limits 0 0 0} : Configuration)) .nonuniqueDeclarations)
-- field-before-command
#eval (fails (checkConfiguration ({moduleEpoch := 0, declarations := [⟨0,[[(DataCode.named 99)]]⟩], commandCode := (DataCode.named 99), limits := limits 0 0 0} : Configuration)) .unknownFieldReference)
-- reference-before-envelope
#eval (fails (checkConfiguration ({moduleEpoch := 0, declarations := [], commandCode := (DataCode.list (DataCode.named 99)), limits := limits 0 0 0} : Configuration)) .unknownCommandReference)
-- nil-WT-unknown-not-mountable
#eval ((checkCommand unknownSchema unknownSchema.commandCode .nil).isSome && fails (mount unknownSchema (limits 0 0 0)) .unknownCommandReference)
-- wrong-epoch
#eval ((mount ReactiveApp.schema appLimits).toOption.any (fun m => fails (decodeCommand m [76,80,68,84,1,0,0,0,1,0,0,0,1,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0]) .wrongEpoch))
-- wrong-code
#eval ((mount ReactiveApp.schema appLimits).toOption.any (fun m => fails (decodeCommand m [76,80,68,84,1,0,0,0,0,0,0,0,2,0]) .wrongCode))
-- not-command
#eval ((mount ReactiveApp.schema appLimits).toOption.any (fun m => fails (decodeCommand m [76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,0]) .notCommand))
-- epoch-before-code
#eval ((mount ReactiveApp.schema appLimits).toOption.any (fun m => fails (decodeCommand m [76,80,68,84,1,0,0,0,1,0,0,0,1,2,0]) .wrongEpoch))
-- malformed-tail-before-epoch
#eval ((mount ReactiveApp.schema appLimits).toOption.any (fun m => fails (decodeCommand m [76,80,68,84,1,0,0,0,1,0,0,0,1,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,255]) (.codec .trailingBytes)))
-- batch-empty
#eval ((mount ReactiveApp.schema appLimits).toOption.any (fun m => same (encodeBatch m ⟨0,0⟩ []) (.ok [])))
-- batch-ordered-exact
#eval ((mount ReactiveApp.schema appLimits).toOption.any (fun m => same (encodeBatch m ⟨2,104⟩ [term0,term1]) (.ok [bytes0,bytes1])))
-- batch-count-before-command
#eval ((mount ReactiveApp.schema appLimits).toOption.any (fun m => fails (encodeBatch m ⟨0,0⟩ [Term.unit]) (BatchError.tooMany)))
-- batch-sum-before-later-invalid
#eval ((mount ReactiveApp.schema appLimits).toOption.any (fun m => fails (encodeBatch m ⟨2,51⟩ [term0,Term.unit]) (BatchError.totalTooLarge)))
-- batch-later-invalid-before-sum
#eval ((mount ReactiveApp.schema appLimits).toOption.any (fun m => fails (encodeBatch m ⟨2,52⟩ [term0,Term.unit]) (BatchError.command 1 .notCommand)))
-- batch-first-invalid-before-sum
#eval ((mount ReactiveApp.schema appLimits).toOption.any (fun m => fails (encodeBatch m ⟨2,0⟩ [Term.unit,term0]) (BatchError.command 0 .notCommand)))
-- batch-sum-one-less
#eval ((mount ReactiveApp.schema appLimits).toOption.any (fun m => fails (encodeBatch m ⟨2,103⟩ [term0,term1]) (BatchError.totalTooLarge)))
-- batch-individual-codec-error
#eval ((mount ReactiveApp.schema (limits 22 5 0)).toOption.any (fun m => fails (encodeBatch m ⟨1,1000⟩ [term0]) (.command 0 (.codec .natTooWide))))
-- descriptor-base-marker-version
#eval (same (encodeDescriptor (limits 4096 64 64) cfg0) (.ok desc0))
-- descriptor-same-epoch-extra-declarations
#eval (same (encodeDescriptor (limits 4096 64 64) cfg1) (.ok desc1))
-- descriptor-permuted-declarations
#eval (same (encodeDescriptor (limits 4096 64 64) cfg2) (.ok desc2))
-- descriptor-different-schema-same-epoch
#eval (!(desc0 == desc1))
-- descriptor-order-not-sorted
#eval (!(desc1 == desc2))
-- descriptor-separate-framing-limits
#eval (same (encodeDescriptor (limits 81 8 1) cfg0) (encodeDescriptor (limits 4096 64 64) cfg0))
-- descriptor-one-less-byte
#eval (fails (encodeDescriptor (limits 80 8 1) cfg0) .tooLarge)
-- descriptor-not-command-repr-identity
#eval (same (encodeDescriptor (limits 4096 64 64) (configurationOf ReactiveApp.schema appLimits)) (encodeDescriptor (limits 4096 64 64) (configurationOf alternativeSchema appLimits)) && (checkCommand ReactiveApp.schema ReactiveApp.commandCode term0).isSome && (checkCommand alternativeSchema alternativeSchema.commandCode term0).isNone)
end CommandByteWitnesses
