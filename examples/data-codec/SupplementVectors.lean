import LakeportDataCodec.Payload
open Lakeport.DataCodec Lakeport.Signals
namespace DataCodecSupplement
 def limits (bytes depth width : Nat) : Limits := ⟨min bytes (2^31-1),depth,width,Nat.min_le_right _ _⟩
 def fails (x : Except Error α) (e : Error) : Bool := match x with | .error a => decide (a = e) | _ => false
-- nested-code-exact
#eval (match parseCode (limits 4096 3 64) (cursor [8,8,2]) with | .ok (v,r) => decide (v = (DataCode.list (DataCode.list (DataCode.nat)))) && r.remaining == 0 | _ => false)
-- nested-code-one-less
#eval (fails (parseCode (limits 4096 2 64) (cursor [8,8,2])) .tooDeep)
-- nested-term-exact
#eval (match parseTerm (limits 4096 3 64) (cursor [14,14,0]) with | .ok (v,r) => decide (v = (Term.some (Term.some (Term.unit)))) && r.remaining == 0 | _ => false)
-- nested-term-one-less
#eval (fails (parseTerm (limits 4096 2 64) (cursor [14,14,0])) .tooDeep)
-- handle-code-exact
#eval (match parseTerm (limits 4096 3 64) (cursor [15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,8,2]) with | .ok (v,r) => decide (v = (Term.handle ⟨0,0,0,0,0,0,(DataCode.list (DataCode.nat))⟩)) && r.remaining == 0 | _ => false)
-- handle-code-one-less
#eval (fails (parseTerm (limits 4096 2 64) (cursor [15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,8,2])) .tooDeep)
-- nested-width-exact
#eval (match parseTerm (limits 4096 64 2) (cursor [14,3,2,0,0,0,1,1]) with | .ok (v,r) => decide (v = (Term.some (Term.nat 257))) && r.remaining == 0 | _ => false)
-- nested-width-one-less
#eval (fails (parseTerm (limits 4096 64 1) (cursor [14,3,2,0,0,0,1,1])) .natTooWide)
-- valid-payload-byte-cap
#eval (fails (decodePayload (limits 12 64 64) [76,80,68,84,1,0,0,0,0,0,0,0,0,0]) .tooLarge)
-- malformed-payload-byte-cap
#eval (fails (decodePayload (limits 12 64 64) [0,0,0,0,0,0,0,0,0,0,0,0,0]) .tooLarge)
-- handle-output-width-exact
#eval (match parseTerm (limits 4096 2 2) (cursor [15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,11,2,0,0,0,1,1]) with | .ok (v,r) => decide (v = (Term.handle ⟨0,0,0,0,0,0,(DataCode.named 257)⟩)) && r.remaining == 0 | _ => false)
-- handle-output-width-one-less
#eval (fails (parseTerm (limits 4096 2 1) (cursor [15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,11,2,0,0,0,1,1])) .natTooWide)
-- handle-field-width-exact
#eval (match parseTerm (limits 4096 2 2) (cursor [15,2,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]) with | .ok (v,r) => decide (v = (Term.handle ⟨257,0,0,0,0,0,(DataCode.unit)⟩)) && r.remaining == 0 | _ => false)
-- handle-field-width-one-less
#eval (fails (parseTerm (limits 4096 2 1) (cursor [15,2,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])) .natTooWide)
-- code-named-width-exact
#eval (match parseCode (limits 4096 2 2) (cursor [8,11,2,0,0,0,1,1]) with | .ok (v,r) => decide (v = (DataCode.list (DataCode.named 257))) && r.remaining == 0 | _ => false)
-- code-named-width-one-less
#eval (fails (parseCode (limits 4096 2 1) (cursor [8,11,2,0,0,0,1,1])) .natTooWide)
-- code-byte-exact
#eval (match parseCode (limits 3 3 64) (cursor [8,8,2]) with | .ok (v,r) => decide (v = (DataCode.list (DataCode.list (DataCode.nat)))) && r.remaining == 0 | _ => false)
-- code-byte-one-less
#eval (fails (parseCode (limits 2 3 64) (cursor [8,8,2])) .tooLarge)
-- term-byte-exact
#eval (match parseTerm (limits 3 3 64) (cursor [14,14,0]) with | .ok (v,r) => decide (v = (Term.some (Term.some (Term.unit)))) && r.remaining == 0 | _ => false)
-- term-byte-one-less
#eval (fails (parseTerm (limits 2 3 64) (cursor [14,14,0])) .tooLarge)
-- malformed-code-byte-first
#eval (fails (parseCode (limits 0 64 64) (cursor [255])) .tooLarge)
-- malformed-term-byte-first
#eval (fails (parseTerm (limits 6 64 64) (cursor [6,2,0,0,0,192,128])) .tooLarge)
end DataCodecSupplement
