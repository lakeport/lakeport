import LakeportDataCodec.Payload
open Lakeport.DataCodec Lakeport.Signals
def limits (bytes depth width : Nat) : Limits := ⟨min bytes (2^31-1),depth,width,Nat.min_le_right _ _⟩
def same [DecidableEq α] : Except Error α → Except Error α → Bool
  | .ok a, .ok b => decide (a = b)
  | .error a, .error b => decide (a = b)
  | _,_ => false
def fails (x : Except Error α) (error : Error) : Bool := match x with
  | .error actual => decide (actual = error)
  | _ => false
-- Code-0-literal
#eval (same (encodeCode (limits 1 1 0) (DataCode.unit)) (.ok ([0] : Bytes)))
-- Code-0-prefix
#eval (match parseCode (limits 3 1 0) (cursor (([0] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (DataCode.unit)) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Code-0-byte-cap
#eval (fails (encodeCode (limits 0 1 0) (DataCode.unit)) .tooLarge)
-- Code-0-depth-cap
#eval (fails (encodeCode (limits 1 0 0) (DataCode.unit)) .tooDeep)
-- Code-0-self-roundtrip
#eval (match encodeCode (limits 1 1 0) (DataCode.unit) with | .ok b => (match parseCode (limits 1 1 0) (cursor b) with | .ok (v,r) => decide (v = (DataCode.unit)) && r.remaining == 0 | _ => false) | _ => false)
-- Code-1-literal
#eval (same (encodeCode (limits 1 1 0) (DataCode.bool)) (.ok ([1] : Bytes)))
-- Code-1-prefix
#eval (match parseCode (limits 3 1 0) (cursor (([1] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (DataCode.bool)) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Code-1-byte-cap
#eval (fails (encodeCode (limits 0 1 0) (DataCode.bool)) .tooLarge)
-- Code-1-depth-cap
#eval (fails (encodeCode (limits 1 0 0) (DataCode.bool)) .tooDeep)
-- Code-1-self-roundtrip
#eval (match encodeCode (limits 1 1 0) (DataCode.bool) with | .ok b => (match parseCode (limits 1 1 0) (cursor b) with | .ok (v,r) => decide (v = (DataCode.bool)) && r.remaining == 0 | _ => false) | _ => false)
-- Code-2-literal
#eval (same (encodeCode (limits 1 1 0) (DataCode.nat)) (.ok ([2] : Bytes)))
-- Code-2-prefix
#eval (match parseCode (limits 3 1 0) (cursor (([2] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (DataCode.nat)) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Code-2-byte-cap
#eval (fails (encodeCode (limits 0 1 0) (DataCode.nat)) .tooLarge)
-- Code-2-depth-cap
#eval (fails (encodeCode (limits 1 0 0) (DataCode.nat)) .tooDeep)
-- Code-2-self-roundtrip
#eval (match encodeCode (limits 1 1 0) (DataCode.nat) with | .ok b => (match parseCode (limits 1 1 0) (cursor b) with | .ok (v,r) => decide (v = (DataCode.nat)) && r.remaining == 0 | _ => false) | _ => false)
-- Code-3-literal
#eval (same (encodeCode (limits 1 1 0) (DataCode.int)) (.ok ([3] : Bytes)))
-- Code-3-prefix
#eval (match parseCode (limits 3 1 0) (cursor (([3] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (DataCode.int)) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Code-3-byte-cap
#eval (fails (encodeCode (limits 0 1 0) (DataCode.int)) .tooLarge)
-- Code-3-depth-cap
#eval (fails (encodeCode (limits 1 0 0) (DataCode.int)) .tooDeep)
-- Code-3-self-roundtrip
#eval (match encodeCode (limits 1 1 0) (DataCode.int) with | .ok b => (match parseCode (limits 1 1 0) (cursor b) with | .ok (v,r) => decide (v = (DataCode.int)) && r.remaining == 0 | _ => false) | _ => false)
-- Code-4-literal
#eval (same (encodeCode (limits 1 1 0) (DataCode.string)) (.ok ([4] : Bytes)))
-- Code-4-prefix
#eval (match parseCode (limits 3 1 0) (cursor (([4] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (DataCode.string)) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Code-4-byte-cap
#eval (fails (encodeCode (limits 0 1 0) (DataCode.string)) .tooLarge)
-- Code-4-depth-cap
#eval (fails (encodeCode (limits 1 0 0) (DataCode.string)) .tooDeep)
-- Code-4-self-roundtrip
#eval (match encodeCode (limits 1 1 0) (DataCode.string) with | .ok b => (match parseCode (limits 1 1 0) (cursor b) with | .ok (v,r) => decide (v = (DataCode.string)) && r.remaining == 0 | _ => false) | _ => false)
-- Code-5-literal
#eval (same (encodeCode (limits 1 1 0) (DataCode.bytes)) (.ok ([5] : Bytes)))
-- Code-5-prefix
#eval (match parseCode (limits 3 1 0) (cursor (([5] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (DataCode.bytes)) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Code-5-byte-cap
#eval (fails (encodeCode (limits 0 1 0) (DataCode.bytes)) .tooLarge)
-- Code-5-depth-cap
#eval (fails (encodeCode (limits 1 0 0) (DataCode.bytes)) .tooDeep)
-- Code-5-self-roundtrip
#eval (match encodeCode (limits 1 1 0) (DataCode.bytes) with | .ok b => (match parseCode (limits 1 1 0) (cursor b) with | .ok (v,r) => decide (v = (DataCode.bytes)) && r.remaining == 0 | _ => false) | _ => false)
-- Code-6-literal
#eval (same (encodeCode (limits 3 2 0) (DataCode.prod (DataCode.nat) (DataCode.string))) (.ok ([6,2,4] : Bytes)))
-- Code-6-prefix
#eval (match parseCode (limits 5 2 0) (cursor (([6,2,4] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (DataCode.prod (DataCode.nat) (DataCode.string))) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Code-6-byte-cap
#eval (fails (encodeCode (limits 2 2 0) (DataCode.prod (DataCode.nat) (DataCode.string))) .tooLarge)
-- Code-6-depth-cap
#eval (fails (encodeCode (limits 3 1 0) (DataCode.prod (DataCode.nat) (DataCode.string))) .tooDeep)
-- Code-6-self-roundtrip
#eval (match encodeCode (limits 3 2 0) (DataCode.prod (DataCode.nat) (DataCode.string)) with | .ok b => (match parseCode (limits 3 2 0) (cursor b) with | .ok (v,r) => decide (v = (DataCode.prod (DataCode.nat) (DataCode.string))) && r.remaining == 0 | _ => false) | _ => false)
-- Code-7-literal
#eval (same (encodeCode (limits 3 2 0) (DataCode.sum (DataCode.unit) (DataCode.bool))) (.ok ([7,0,1] : Bytes)))
-- Code-7-prefix
#eval (match parseCode (limits 5 2 0) (cursor (([7,0,1] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (DataCode.sum (DataCode.unit) (DataCode.bool))) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Code-7-byte-cap
#eval (fails (encodeCode (limits 2 2 0) (DataCode.sum (DataCode.unit) (DataCode.bool))) .tooLarge)
-- Code-7-depth-cap
#eval (fails (encodeCode (limits 3 1 0) (DataCode.sum (DataCode.unit) (DataCode.bool))) .tooDeep)
-- Code-7-self-roundtrip
#eval (match encodeCode (limits 3 2 0) (DataCode.sum (DataCode.unit) (DataCode.bool)) with | .ok b => (match parseCode (limits 3 2 0) (cursor b) with | .ok (v,r) => decide (v = (DataCode.sum (DataCode.unit) (DataCode.bool))) && r.remaining == 0 | _ => false) | _ => false)
-- Code-8-literal
#eval (same (encodeCode (limits 2 2 0) (DataCode.list (DataCode.nat))) (.ok ([8,2] : Bytes)))
-- Code-8-prefix
#eval (match parseCode (limits 4 2 0) (cursor (([8,2] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (DataCode.list (DataCode.nat))) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Code-8-byte-cap
#eval (fails (encodeCode (limits 1 2 0) (DataCode.list (DataCode.nat))) .tooLarge)
-- Code-8-depth-cap
#eval (fails (encodeCode (limits 2 1 0) (DataCode.list (DataCode.nat))) .tooDeep)
-- Code-8-self-roundtrip
#eval (match encodeCode (limits 2 2 0) (DataCode.list (DataCode.nat)) with | .ok b => (match parseCode (limits 2 2 0) (cursor b) with | .ok (v,r) => decide (v = (DataCode.list (DataCode.nat))) && r.remaining == 0 | _ => false) | _ => false)
-- Code-9-literal
#eval (same (encodeCode (limits 2 2 0) (DataCode.option (DataCode.string))) (.ok ([9,4] : Bytes)))
-- Code-9-prefix
#eval (match parseCode (limits 4 2 0) (cursor (([9,4] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (DataCode.option (DataCode.string))) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Code-9-byte-cap
#eval (fails (encodeCode (limits 1 2 0) (DataCode.option (DataCode.string))) .tooLarge)
-- Code-9-depth-cap
#eval (fails (encodeCode (limits 2 1 0) (DataCode.option (DataCode.string))) .tooDeep)
-- Code-9-self-roundtrip
#eval (match encodeCode (limits 2 2 0) (DataCode.option (DataCode.string)) with | .ok b => (match parseCode (limits 2 2 0) (cursor b) with | .ok (v,r) => decide (v = (DataCode.option (DataCode.string))) && r.remaining == 0 | _ => false) | _ => false)
-- Code-10-literal
#eval (same (encodeCode (limits 2 2 0) (DataCode.handle (DataCode.nat))) (.ok ([10,2] : Bytes)))
-- Code-10-prefix
#eval (match parseCode (limits 4 2 0) (cursor (([10,2] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (DataCode.handle (DataCode.nat))) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Code-10-byte-cap
#eval (fails (encodeCode (limits 1 2 0) (DataCode.handle (DataCode.nat))) .tooLarge)
-- Code-10-depth-cap
#eval (fails (encodeCode (limits 2 1 0) (DataCode.handle (DataCode.nat))) .tooDeep)
-- Code-10-self-roundtrip
#eval (match encodeCode (limits 2 2 0) (DataCode.handle (DataCode.nat)) with | .ok b => (match parseCode (limits 2 2 0) (cursor b) with | .ok (v,r) => decide (v = (DataCode.handle (DataCode.nat))) && r.remaining == 0 | _ => false) | _ => false)
-- Code-11-literal
#eval (same (encodeCode (limits 7 1 2) (DataCode.named 257)) (.ok ([11,2,0,0,0,1,1] : Bytes)))
-- Code-11-prefix
#eval (match parseCode (limits 9 1 2) (cursor (([11,2,0,0,0,1,1] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (DataCode.named 257)) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Code-11-byte-cap
#eval (fails (encodeCode (limits 6 1 2) (DataCode.named 257)) .tooLarge)
-- Code-11-depth-cap
#eval (fails (encodeCode (limits 7 0 2) (DataCode.named 257)) .tooDeep)
-- Code-11-width-cap
#eval (fails (encodeCode (limits 7 1 1) (DataCode.named 257)) .natTooWide)
-- Code-11-self-roundtrip
#eval (match encodeCode (limits 7 1 2) (DataCode.named 257) with | .ok b => (match parseCode (limits 7 1 2) (cursor b) with | .ok (v,r) => decide (v = (DataCode.named 257)) && r.remaining == 0 | _ => false) | _ => false)
-- Term-0-literal
#eval (same (encodeTerm (limits 1 1 0) (Term.unit)) (.ok ([0] : Bytes)))
-- Term-0-prefix
#eval (match parseTerm (limits 3 1 0) (cursor (([0] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.unit)) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-0-byte-cap
#eval (fails (encodeTerm (limits 0 1 0) (Term.unit)) .tooLarge)
-- Term-0-depth-cap
#eval (fails (encodeTerm (limits 1 0 0) (Term.unit)) .tooDeep)
-- Term-0-self-roundtrip
#eval (match encodeTerm (limits 1 1 0) (Term.unit) with | .ok b => (match parseTerm (limits 1 1 0) (cursor b) with | .ok (v,r) => decide (v = (Term.unit)) && r.remaining == 0 | _ => false) | _ => false)
-- Term-1-literal
#eval (same (encodeTerm (limits 1 1 0) (Term.bool false)) (.ok ([1] : Bytes)))
-- Term-1-prefix
#eval (match parseTerm (limits 3 1 0) (cursor (([1] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.bool false)) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-1-byte-cap
#eval (fails (encodeTerm (limits 0 1 0) (Term.bool false)) .tooLarge)
-- Term-1-depth-cap
#eval (fails (encodeTerm (limits 1 0 0) (Term.bool false)) .tooDeep)
-- Term-1-self-roundtrip
#eval (match encodeTerm (limits 1 1 0) (Term.bool false) with | .ok b => (match parseTerm (limits 1 1 0) (cursor b) with | .ok (v,r) => decide (v = (Term.bool false)) && r.remaining == 0 | _ => false) | _ => false)
-- Term-2-literal
#eval (same (encodeTerm (limits 1 1 0) (Term.bool true)) (.ok ([2] : Bytes)))
-- Term-2-prefix
#eval (match parseTerm (limits 3 1 0) (cursor (([2] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.bool true)) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-2-byte-cap
#eval (fails (encodeTerm (limits 0 1 0) (Term.bool true)) .tooLarge)
-- Term-2-depth-cap
#eval (fails (encodeTerm (limits 1 0 0) (Term.bool true)) .tooDeep)
-- Term-2-self-roundtrip
#eval (match encodeTerm (limits 1 1 0) (Term.bool true) with | .ok b => (match parseTerm (limits 1 1 0) (cursor b) with | .ok (v,r) => decide (v = (Term.bool true)) && r.remaining == 0 | _ => false) | _ => false)
-- Term-3-literal
#eval (same (encodeTerm (limits 6 1 1) (Term.nat 1)) (.ok ([3,1,0,0,0,1] : Bytes)))
-- Term-3-prefix
#eval (match parseTerm (limits 8 1 1) (cursor (([3,1,0,0,0,1] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.nat 1)) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-3-byte-cap
#eval (fails (encodeTerm (limits 5 1 1) (Term.nat 1)) .tooLarge)
-- Term-3-depth-cap
#eval (fails (encodeTerm (limits 6 0 1) (Term.nat 1)) .tooDeep)
-- Term-3-width-cap
#eval (fails (encodeTerm (limits 6 1 0) (Term.nat 1)) .natTooWide)
-- Term-3-self-roundtrip
#eval (match encodeTerm (limits 6 1 1) (Term.nat 1) with | .ok b => (match parseTerm (limits 6 1 1) (cursor b) with | .ok (v,r) => decide (v = (Term.nat 1)) && r.remaining == 0 | _ => false) | _ => false)
-- Term-4-literal
#eval (same (encodeTerm (limits 5 1 0) (Term.int (Int.ofNat 0))) (.ok ([4,0,0,0,0] : Bytes)))
-- Term-4-prefix
#eval (match parseTerm (limits 7 1 0) (cursor (([4,0,0,0,0] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.int (Int.ofNat 0))) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-4-byte-cap
#eval (fails (encodeTerm (limits 4 1 0) (Term.int (Int.ofNat 0))) .tooLarge)
-- Term-4-depth-cap
#eval (fails (encodeTerm (limits 5 0 0) (Term.int (Int.ofNat 0))) .tooDeep)
-- Term-4-self-roundtrip
#eval (match encodeTerm (limits 5 1 0) (Term.int (Int.ofNat 0)) with | .ok b => (match parseTerm (limits 5 1 0) (cursor b) with | .ok (v,r) => decide (v = (Term.int (Int.ofNat 0))) && r.remaining == 0 | _ => false) | _ => false)
-- Term-5-literal
#eval (same (encodeTerm (limits 6 1 1) (Term.int (Int.ofNat 42))) (.ok ([4,1,0,0,0,42] : Bytes)))
-- Term-5-prefix
#eval (match parseTerm (limits 8 1 1) (cursor (([4,1,0,0,0,42] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.int (Int.ofNat 42))) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-5-byte-cap
#eval (fails (encodeTerm (limits 5 1 1) (Term.int (Int.ofNat 42))) .tooLarge)
-- Term-5-depth-cap
#eval (fails (encodeTerm (limits 6 0 1) (Term.int (Int.ofNat 42))) .tooDeep)
-- Term-5-width-cap
#eval (fails (encodeTerm (limits 6 1 0) (Term.int (Int.ofNat 42))) .natTooWide)
-- Term-5-self-roundtrip
#eval (match encodeTerm (limits 6 1 1) (Term.int (Int.ofNat 42)) with | .ok b => (match parseTerm (limits 6 1 1) (cursor b) with | .ok (v,r) => decide (v = (Term.int (Int.ofNat 42))) && r.remaining == 0 | _ => false) | _ => false)
-- Term-6-literal
#eval (same (encodeTerm (limits 5 1 0) (Term.int (Int.negSucc 0))) (.ok ([5,0,0,0,0] : Bytes)))
-- Term-6-prefix
#eval (match parseTerm (limits 7 1 0) (cursor (([5,0,0,0,0] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.int (Int.negSucc 0))) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-6-byte-cap
#eval (fails (encodeTerm (limits 4 1 0) (Term.int (Int.negSucc 0))) .tooLarge)
-- Term-6-depth-cap
#eval (fails (encodeTerm (limits 5 0 0) (Term.int (Int.negSucc 0))) .tooDeep)
-- Term-6-self-roundtrip
#eval (match encodeTerm (limits 5 1 0) (Term.int (Int.negSucc 0)) with | .ok b => (match parseTerm (limits 5 1 0) (cursor b) with | .ok (v,r) => decide (v = (Term.int (Int.negSucc 0))) && r.remaining == 0 | _ => false) | _ => false)
-- Term-7-literal
#eval (same (encodeTerm (limits 7 1 2) (Term.int (Int.negSucc 256))) (.ok ([5,2,0,0,0,0,1] : Bytes)))
-- Term-7-prefix
#eval (match parseTerm (limits 9 1 2) (cursor (([5,2,0,0,0,0,1] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.int (Int.negSucc 256))) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-7-byte-cap
#eval (fails (encodeTerm (limits 6 1 2) (Term.int (Int.negSucc 256))) .tooLarge)
-- Term-7-depth-cap
#eval (fails (encodeTerm (limits 7 0 2) (Term.int (Int.negSucc 256))) .tooDeep)
-- Term-7-width-cap
#eval (fails (encodeTerm (limits 7 1 1) (Term.int (Int.negSucc 256))) .natTooWide)
-- Term-7-self-roundtrip
#eval (match encodeTerm (limits 7 1 2) (Term.int (Int.negSucc 256)) with | .ok b => (match parseTerm (limits 7 1 2) (cursor b) with | .ok (v,r) => decide (v = (Term.int (Int.negSucc 256))) && r.remaining == 0 | _ => false) | _ => false)
-- Term-8-literal
#eval (same (encodeTerm (limits 6 1 0) (Term.string (String.ofList [Char.ofNat 113]))) (.ok ([6,1,0,0,0,113] : Bytes)))
-- Term-8-prefix
#eval (match parseTerm (limits 8 1 0) (cursor (([6,1,0,0,0,113] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.string (String.ofList [Char.ofNat 113]))) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-8-byte-cap
#eval (fails (encodeTerm (limits 5 1 0) (Term.string (String.ofList [Char.ofNat 113]))) .tooLarge)
-- Term-8-depth-cap
#eval (fails (encodeTerm (limits 6 0 0) (Term.string (String.ofList [Char.ofNat 113]))) .tooDeep)
-- Term-8-self-roundtrip
#eval (match encodeTerm (limits 6 1 0) (Term.string (String.ofList [Char.ofNat 113])) with | .ok b => (match parseTerm (limits 6 1 0) (cursor b) with | .ok (v,r) => decide (v = (Term.string (String.ofList [Char.ofNat 113]))) && r.remaining == 0 | _ => false) | _ => false)
-- Term-9-literal
#eval (same (encodeTerm (limits 5 1 0) (Term.bytes [])) (.ok ([7,0,0,0,0] : Bytes)))
-- Term-9-prefix
#eval (match parseTerm (limits 7 1 0) (cursor (([7,0,0,0,0] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.bytes [])) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-9-byte-cap
#eval (fails (encodeTerm (limits 4 1 0) (Term.bytes [])) .tooLarge)
-- Term-9-depth-cap
#eval (fails (encodeTerm (limits 5 0 0) (Term.bytes [])) .tooDeep)
-- Term-9-self-roundtrip
#eval (match encodeTerm (limits 5 1 0) (Term.bytes []) with | .ok b => (match parseTerm (limits 5 1 0) (cursor b) with | .ok (v,r) => decide (v = (Term.bytes [])) && r.remaining == 0 | _ => false) | _ => false)
-- Term-10-literal
#eval (same (encodeTerm (limits 13 2 1) (Term.pair (Term.nat 1) (Term.string (String.ofList [Char.ofNat 113])))) (.ok ([8,3,1,0,0,0,1,6,1,0,0,0,113] : Bytes)))
-- Term-10-prefix
#eval (match parseTerm (limits 15 2 1) (cursor (([8,3,1,0,0,0,1,6,1,0,0,0,113] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.pair (Term.nat 1) (Term.string (String.ofList [Char.ofNat 113])))) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-10-byte-cap
#eval (fails (encodeTerm (limits 12 2 1) (Term.pair (Term.nat 1) (Term.string (String.ofList [Char.ofNat 113])))) .tooLarge)
-- Term-10-depth-cap
#eval (fails (encodeTerm (limits 13 1 1) (Term.pair (Term.nat 1) (Term.string (String.ofList [Char.ofNat 113])))) .tooDeep)
-- Term-10-width-cap
#eval (fails (encodeTerm (limits 13 2 0) (Term.pair (Term.nat 1) (Term.string (String.ofList [Char.ofNat 113])))) .natTooWide)
-- Term-10-self-roundtrip
#eval (match encodeTerm (limits 13 2 1) (Term.pair (Term.nat 1) (Term.string (String.ofList [Char.ofNat 113]))) with | .ok b => (match parseTerm (limits 13 2 1) (cursor b) with | .ok (v,r) => decide (v = (Term.pair (Term.nat 1) (Term.string (String.ofList [Char.ofNat 113])))) && r.remaining == 0 | _ => false) | _ => false)
-- Term-11-literal
#eval (same (encodeTerm (limits 2 2 0) (Term.left (Term.unit))) (.ok ([9,0] : Bytes)))
-- Term-11-prefix
#eval (match parseTerm (limits 4 2 0) (cursor (([9,0] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.left (Term.unit))) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-11-byte-cap
#eval (fails (encodeTerm (limits 1 2 0) (Term.left (Term.unit))) .tooLarge)
-- Term-11-depth-cap
#eval (fails (encodeTerm (limits 2 1 0) (Term.left (Term.unit))) .tooDeep)
-- Term-11-self-roundtrip
#eval (match encodeTerm (limits 2 2 0) (Term.left (Term.unit)) with | .ok b => (match parseTerm (limits 2 2 0) (cursor b) with | .ok (v,r) => decide (v = (Term.left (Term.unit))) && r.remaining == 0 | _ => false) | _ => false)
-- Term-12-literal
#eval (same (encodeTerm (limits 2 2 0) (Term.right (Term.bool true))) (.ok ([10,2] : Bytes)))
-- Term-12-prefix
#eval (match parseTerm (limits 4 2 0) (cursor (([10,2] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.right (Term.bool true))) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-12-byte-cap
#eval (fails (encodeTerm (limits 1 2 0) (Term.right (Term.bool true))) .tooLarge)
-- Term-12-depth-cap
#eval (fails (encodeTerm (limits 2 1 0) (Term.right (Term.bool true))) .tooDeep)
-- Term-12-self-roundtrip
#eval (match encodeTerm (limits 2 2 0) (Term.right (Term.bool true)) with | .ok b => (match parseTerm (limits 2 2 0) (cursor b) with | .ok (v,r) => decide (v = (Term.right (Term.bool true))) && r.remaining == 0 | _ => false) | _ => false)
-- Term-13-literal
#eval (same (encodeTerm (limits 1 1 0) (Term.nil)) (.ok ([11] : Bytes)))
-- Term-13-prefix
#eval (match parseTerm (limits 3 1 0) (cursor (([11] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.nil)) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-13-byte-cap
#eval (fails (encodeTerm (limits 0 1 0) (Term.nil)) .tooLarge)
-- Term-13-depth-cap
#eval (fails (encodeTerm (limits 1 0 0) (Term.nil)) .tooDeep)
-- Term-13-self-roundtrip
#eval (match encodeTerm (limits 1 1 0) (Term.nil) with | .ok b => (match parseTerm (limits 1 1 0) (cursor b) with | .ok (v,r) => decide (v = (Term.nil)) && r.remaining == 0 | _ => false) | _ => false)
-- Term-14-literal
#eval (same (encodeTerm (limits 8 2 1) (Term.cons (Term.nat 1) (Term.nil))) (.ok ([12,3,1,0,0,0,1,11] : Bytes)))
-- Term-14-prefix
#eval (match parseTerm (limits 10 2 1) (cursor (([12,3,1,0,0,0,1,11] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.cons (Term.nat 1) (Term.nil))) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-14-byte-cap
#eval (fails (encodeTerm (limits 7 2 1) (Term.cons (Term.nat 1) (Term.nil))) .tooLarge)
-- Term-14-depth-cap
#eval (fails (encodeTerm (limits 8 1 1) (Term.cons (Term.nat 1) (Term.nil))) .tooDeep)
-- Term-14-width-cap
#eval (fails (encodeTerm (limits 8 2 0) (Term.cons (Term.nat 1) (Term.nil))) .natTooWide)
-- Term-14-self-roundtrip
#eval (match encodeTerm (limits 8 2 1) (Term.cons (Term.nat 1) (Term.nil)) with | .ok b => (match parseTerm (limits 8 2 1) (cursor b) with | .ok (v,r) => decide (v = (Term.cons (Term.nat 1) (Term.nil))) && r.remaining == 0 | _ => false) | _ => false)
-- Term-15-literal
#eval (same (encodeTerm (limits 1 1 0) (Term.none)) (.ok ([13] : Bytes)))
-- Term-15-prefix
#eval (match parseTerm (limits 3 1 0) (cursor (([13] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.none)) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-15-byte-cap
#eval (fails (encodeTerm (limits 0 1 0) (Term.none)) .tooLarge)
-- Term-15-depth-cap
#eval (fails (encodeTerm (limits 1 0 0) (Term.none)) .tooDeep)
-- Term-15-self-roundtrip
#eval (match encodeTerm (limits 1 1 0) (Term.none) with | .ok b => (match parseTerm (limits 1 1 0) (cursor b) with | .ok (v,r) => decide (v = (Term.none)) && r.remaining == 0 | _ => false) | _ => false)
-- Term-16-literal
#eval (same (encodeTerm (limits 2 2 0) (Term.some (Term.unit))) (.ok ([14,0] : Bytes)))
-- Term-16-prefix
#eval (match parseTerm (limits 4 2 0) (cursor (([14,0] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.some (Term.unit))) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-16-byte-cap
#eval (fails (encodeTerm (limits 1 2 0) (Term.some (Term.unit))) .tooLarge)
-- Term-16-depth-cap
#eval (fails (encodeTerm (limits 2 1 0) (Term.some (Term.unit))) .tooDeep)
-- Term-16-self-roundtrip
#eval (match encodeTerm (limits 2 2 0) (Term.some (Term.unit)) with | .ok b => (match parseTerm (limits 2 2 0) (cursor b) with | .ok (v,r) => decide (v = (Term.some (Term.unit))) && r.remaining == 0 | _ => false) | _ => false)
-- Term-17-literal
#eval (same (encodeTerm (limits 34 3 1) (Term.handle ⟨1,2,3,4,5,6,(DataCode.prod (DataCode.nat) (DataCode.string))⟩)) (.ok ([15,1,0,0,0,1,1,0,0,0,2,1,0,0,0,3,1,0,0,0,4,1,0,0,0,5,1,0,0,0,6,6,2,4] : Bytes)))
-- Term-17-prefix
#eval (match parseTerm (limits 36 3 1) (cursor (([15,1,0,0,0,1,1,0,0,0,2,1,0,0,0,3,1,0,0,0,4,1,0,0,0,5,1,0,0,0,6,6,2,4] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.handle ⟨1,2,3,4,5,6,(DataCode.prod (DataCode.nat) (DataCode.string))⟩)) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-17-byte-cap
#eval (fails (encodeTerm (limits 33 3 1) (Term.handle ⟨1,2,3,4,5,6,(DataCode.prod (DataCode.nat) (DataCode.string))⟩)) .tooLarge)
-- Term-17-depth-cap
#eval (fails (encodeTerm (limits 34 2 1) (Term.handle ⟨1,2,3,4,5,6,(DataCode.prod (DataCode.nat) (DataCode.string))⟩)) .tooDeep)
-- Term-17-width-cap
#eval (fails (encodeTerm (limits 34 3 0) (Term.handle ⟨1,2,3,4,5,6,(DataCode.prod (DataCode.nat) (DataCode.string))⟩)) .natTooWide)
-- Term-17-self-roundtrip
#eval (match encodeTerm (limits 34 3 1) (Term.handle ⟨1,2,3,4,5,6,(DataCode.prod (DataCode.nat) (DataCode.string))⟩) with | .ok b => (match parseTerm (limits 34 3 1) (cursor b) with | .ok (v,r) => decide (v = (Term.handle ⟨1,2,3,4,5,6,(DataCode.prod (DataCode.nat) (DataCode.string))⟩)) && r.remaining == 0 | _ => false) | _ => false)
-- Term-18-literal
#eval (same (encodeTerm (limits 26 4 2) (Term.ctor 257 2 (Term.cons (Term.ctor 3 4 (Term.unit)) (Term.nil)))) (.ok ([16,2,0,0,0,1,1,1,0,0,0,2,12,16,1,0,0,0,3,1,0,0,0,4,0,11] : Bytes)))
-- Term-18-prefix
#eval (match parseTerm (limits 28 4 2) (cursor (([16,2,0,0,0,1,1,1,0,0,0,2,12,16,1,0,0,0,3,1,0,0,0,4,0,11] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.ctor 257 2 (Term.cons (Term.ctor 3 4 (Term.unit)) (Term.nil)))) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-18-byte-cap
#eval (fails (encodeTerm (limits 25 4 2) (Term.ctor 257 2 (Term.cons (Term.ctor 3 4 (Term.unit)) (Term.nil)))) .tooLarge)
-- Term-18-depth-cap
#eval (fails (encodeTerm (limits 26 3 2) (Term.ctor 257 2 (Term.cons (Term.ctor 3 4 (Term.unit)) (Term.nil)))) .tooDeep)
-- Term-18-width-cap
#eval (fails (encodeTerm (limits 26 4 1) (Term.ctor 257 2 (Term.cons (Term.ctor 3 4 (Term.unit)) (Term.nil)))) .natTooWide)
-- Term-18-self-roundtrip
#eval (match encodeTerm (limits 26 4 2) (Term.ctor 257 2 (Term.cons (Term.ctor 3 4 (Term.unit)) (Term.nil))) with | .ok b => (match parseTerm (limits 26 4 2) (cursor b) with | .ok (v,r) => decide (v = (Term.ctor 257 2 (Term.cons (Term.ctor 3 4 (Term.unit)) (Term.nil)))) && r.remaining == 0 | _ => false) | _ => false)
-- Term-19-literal
#eval (same (encodeTerm (limits 16 1 11) (Term.nat 1208925819614629174706467)) (.ok ([3,11,0,0,0,35,1,0,0,0,0,0,0,0,0,1] : Bytes)))
-- Term-19-prefix
#eval (match parseTerm (limits 18 1 11) (cursor (([3,11,0,0,0,35,1,0,0,0,0,0,0,0,0,1] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.nat 1208925819614629174706467)) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-19-byte-cap
#eval (fails (encodeTerm (limits 15 1 11) (Term.nat 1208925819614629174706467)) .tooLarge)
-- Term-19-depth-cap
#eval (fails (encodeTerm (limits 16 0 11) (Term.nat 1208925819614629174706467)) .tooDeep)
-- Term-19-width-cap
#eval (fails (encodeTerm (limits 16 1 10) (Term.nat 1208925819614629174706467)) .natTooWide)
-- Term-19-self-roundtrip
#eval (match encodeTerm (limits 16 1 11) (Term.nat 1208925819614629174706467) with | .ok b => (match parseTerm (limits 16 1 11) (cursor b) with | .ok (v,r) => decide (v = (Term.nat 1208925819614629174706467)) && r.remaining == 0 | _ => false) | _ => false)
-- Term-20-literal
#eval (same (encodeTerm (limits 10 1 0) (Term.string (String.ofList [Char.ofNat 0,Char.ofNat 65279,Char.ofNat 113]))) (.ok ([6,5,0,0,0,0,239,187,191,113] : Bytes)))
-- Term-20-prefix
#eval (match parseTerm (limits 12 1 0) (cursor (([6,5,0,0,0,0,239,187,191,113] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.string (String.ofList [Char.ofNat 0,Char.ofNat 65279,Char.ofNat 113]))) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-20-byte-cap
#eval (fails (encodeTerm (limits 9 1 0) (Term.string (String.ofList [Char.ofNat 0,Char.ofNat 65279,Char.ofNat 113]))) .tooLarge)
-- Term-20-depth-cap
#eval (fails (encodeTerm (limits 10 0 0) (Term.string (String.ofList [Char.ofNat 0,Char.ofNat 65279,Char.ofNat 113]))) .tooDeep)
-- Term-20-self-roundtrip
#eval (match encodeTerm (limits 10 1 0) (Term.string (String.ofList [Char.ofNat 0,Char.ofNat 65279,Char.ofNat 113])) with | .ok b => (match parseTerm (limits 10 1 0) (cursor b) with | .ok (v,r) => decide (v = (Term.string (String.ofList [Char.ofNat 0,Char.ofNat 65279,Char.ofNat 113]))) && r.remaining == 0 | _ => false) | _ => false)
-- Term-21-literal
#eval (same (encodeTerm (limits 11 1 0) (Term.string (String.ofList [Char.ofNat 955,Char.ofNat 128578]))) (.ok ([6,6,0,0,0,206,187,240,159,153,130] : Bytes)))
-- Term-21-prefix
#eval (match parseTerm (limits 13 1 0) (cursor (([6,6,0,0,0,206,187,240,159,153,130] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.string (String.ofList [Char.ofNat 955,Char.ofNat 128578]))) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-21-byte-cap
#eval (fails (encodeTerm (limits 10 1 0) (Term.string (String.ofList [Char.ofNat 955,Char.ofNat 128578]))) .tooLarge)
-- Term-21-depth-cap
#eval (fails (encodeTerm (limits 11 0 0) (Term.string (String.ofList [Char.ofNat 955,Char.ofNat 128578]))) .tooDeep)
-- Term-21-self-roundtrip
#eval (match encodeTerm (limits 11 1 0) (Term.string (String.ofList [Char.ofNat 955,Char.ofNat 128578])) with | .ok b => (match parseTerm (limits 11 1 0) (cursor b) with | .ok (v,r) => decide (v = (Term.string (String.ofList [Char.ofNat 955,Char.ofNat 128578]))) && r.remaining == 0 | _ => false) | _ => false)
-- Term-22-literal
#eval (same (encodeTerm (limits 8 1 0) (Term.bytes [0,255,128])) (.ok ([7,3,0,0,0,0,255,128] : Bytes)))
-- Term-22-prefix
#eval (match parseTerm (limits 10 1 0) (cursor (([7,3,0,0,0,0,255,128] : Bytes) ++ [165,255])) with | .ok (v,r) => decide (v = (Term.bytes [0,255,128])) && r.bytes == [165,255] && r.remaining == 2 | _ => false)
-- Term-22-byte-cap
#eval (fails (encodeTerm (limits 7 1 0) (Term.bytes [0,255,128])) .tooLarge)
-- Term-22-depth-cap
#eval (fails (encodeTerm (limits 8 0 0) (Term.bytes [0,255,128])) .tooDeep)
-- Term-22-self-roundtrip
#eval (match encodeTerm (limits 8 1 0) (Term.bytes [0,255,128]) with | .ok b => (match parseTerm (limits 8 1 0) (cursor b) with | .ok (v,r) => decide (v = (Term.bytes [0,255,128])) && r.remaining == 0 | _ => false) | _ => false)
-- Payload-0-literal
#eval (same (encodePayload (limits 20 1 1) ({moduleEpoch := 7, code := (DataCode.nat), term := (Term.nat 1)} : Payload)) (.ok ([76,80,68,84,1,0,0,0,1,0,0,0,7,2,3,1,0,0,0,1] : Bytes)))
-- Payload-0-decode
#eval (match decodePayload (limits 20 1 1) ([76,80,68,84,1,0,0,0,1,0,0,0,7,2,3,1,0,0,0,1] : Bytes) with | .ok p => decide (p.moduleEpoch = 7) && decide (p.code = (DataCode.nat)) && decide (p.term = (Term.nat 1)) | _ => false)
-- Payload-0-byte-cap
#eval (fails (encodePayload (limits 19 1 1) ({moduleEpoch := 7, code := (DataCode.nat), term := (Term.nat 1)} : Payload)) .tooLarge)
-- Payload-0-depth-cap
#eval (fails (encodePayload (limits 20 0 1) ({moduleEpoch := 7, code := (DataCode.nat), term := (Term.nat 1)} : Payload)) .tooDeep)
-- Payload-0-width-cap
#eval (fails (encodePayload (limits 20 1 0) ({moduleEpoch := 7, code := (DataCode.nat), term := (Term.nat 1)} : Payload)) .natTooWide)
-- Payload-0-strict-prefix-0
#eval (fails (decodePayload (limits 20 1 1) ([] : Bytes)) .truncated)
-- Payload-0-strict-prefix-1
#eval (fails (decodePayload (limits 20 1 1) ([76] : Bytes)) .truncated)
-- Payload-0-strict-prefix-2
#eval (fails (decodePayload (limits 20 1 1) ([76,80] : Bytes)) .truncated)
-- Payload-0-strict-prefix-3
#eval (fails (decodePayload (limits 20 1 1) ([76,80,68] : Bytes)) .truncated)
-- Payload-0-strict-prefix-4
#eval (fails (decodePayload (limits 20 1 1) ([76,80,68,84] : Bytes)) .truncated)
-- Payload-0-strict-prefix-5
#eval (fails (decodePayload (limits 20 1 1) ([76,80,68,84,1] : Bytes)) .truncated)
-- Payload-0-strict-prefix-6
#eval (fails (decodePayload (limits 20 1 1) ([76,80,68,84,1,0] : Bytes)) .truncated)
-- Payload-0-strict-prefix-7
#eval (fails (decodePayload (limits 20 1 1) ([76,80,68,84,1,0,0] : Bytes)) .truncated)
-- Payload-0-strict-prefix-8
#eval (fails (decodePayload (limits 20 1 1) ([76,80,68,84,1,0,0,0] : Bytes)) .truncated)
-- Payload-0-strict-prefix-9
#eval (fails (decodePayload (limits 20 1 1) ([76,80,68,84,1,0,0,0,1] : Bytes)) .truncated)
-- Payload-0-strict-prefix-10
#eval (fails (decodePayload (limits 20 1 1) ([76,80,68,84,1,0,0,0,1,0] : Bytes)) .truncated)
-- Payload-0-strict-prefix-11
#eval (fails (decodePayload (limits 20 1 1) ([76,80,68,84,1,0,0,0,1,0,0] : Bytes)) .truncated)
-- Payload-0-strict-prefix-12
#eval (fails (decodePayload (limits 20 1 1) ([76,80,68,84,1,0,0,0,1,0,0,0] : Bytes)) .truncated)
-- Payload-0-strict-prefix-13
#eval (fails (decodePayload (limits 20 1 1) ([76,80,68,84,1,0,0,0,1,0,0,0,7] : Bytes)) .truncated)
-- Payload-0-strict-prefix-14
#eval (fails (decodePayload (limits 20 1 1) ([76,80,68,84,1,0,0,0,1,0,0,0,7,2] : Bytes)) .truncated)
-- Payload-0-strict-prefix-15
#eval (fails (decodePayload (limits 20 1 1) ([76,80,68,84,1,0,0,0,1,0,0,0,7,2,3] : Bytes)) .truncated)
-- Payload-0-strict-prefix-16
#eval (fails (decodePayload (limits 20 1 1) ([76,80,68,84,1,0,0,0,1,0,0,0,7,2,3,1] : Bytes)) .truncated)
-- Payload-0-strict-prefix-17
#eval (fails (decodePayload (limits 20 1 1) ([76,80,68,84,1,0,0,0,1,0,0,0,7,2,3,1,0] : Bytes)) .truncated)
-- Payload-0-strict-prefix-18
#eval (fails (decodePayload (limits 20 1 1) ([76,80,68,84,1,0,0,0,1,0,0,0,7,2,3,1,0,0] : Bytes)) .truncated)
-- Payload-0-strict-prefix-19
#eval (fails (decodePayload (limits 20 1 1) ([76,80,68,84,1,0,0,0,1,0,0,0,7,2,3,1,0,0,0] : Bytes)) .truncated)
-- Payload-1-literal
#eval (same (encodePayload (limits 14 1 0) ({moduleEpoch := 0, code := (DataCode.unit), term := (Term.unit)} : Payload)) (.ok ([76,80,68,84,1,0,0,0,0,0,0,0,0,0] : Bytes)))
-- Payload-1-decode
#eval (match decodePayload (limits 14 1 0) ([76,80,68,84,1,0,0,0,0,0,0,0,0,0] : Bytes) with | .ok p => decide (p.moduleEpoch = 0) && decide (p.code = (DataCode.unit)) && decide (p.term = (Term.unit)) | _ => false)
-- Payload-1-byte-cap
#eval (fails (encodePayload (limits 13 1 0) ({moduleEpoch := 0, code := (DataCode.unit), term := (Term.unit)} : Payload)) .tooLarge)
-- Payload-1-depth-cap
#eval (fails (encodePayload (limits 14 0 0) ({moduleEpoch := 0, code := (DataCode.unit), term := (Term.unit)} : Payload)) .tooDeep)
-- Payload-1-strict-prefix-0
#eval (fails (decodePayload (limits 14 1 0) ([] : Bytes)) .truncated)
-- Payload-1-strict-prefix-1
#eval (fails (decodePayload (limits 14 1 0) ([76] : Bytes)) .truncated)
-- Payload-1-strict-prefix-2
#eval (fails (decodePayload (limits 14 1 0) ([76,80] : Bytes)) .truncated)
-- Payload-1-strict-prefix-3
#eval (fails (decodePayload (limits 14 1 0) ([76,80,68] : Bytes)) .truncated)
-- Payload-1-strict-prefix-4
#eval (fails (decodePayload (limits 14 1 0) ([76,80,68,84] : Bytes)) .truncated)
-- Payload-1-strict-prefix-5
#eval (fails (decodePayload (limits 14 1 0) ([76,80,68,84,1] : Bytes)) .truncated)
-- Payload-1-strict-prefix-6
#eval (fails (decodePayload (limits 14 1 0) ([76,80,68,84,1,0] : Bytes)) .truncated)
-- Payload-1-strict-prefix-7
#eval (fails (decodePayload (limits 14 1 0) ([76,80,68,84,1,0,0] : Bytes)) .truncated)
-- Payload-1-strict-prefix-8
#eval (fails (decodePayload (limits 14 1 0) ([76,80,68,84,1,0,0,0] : Bytes)) .truncated)
-- Payload-1-strict-prefix-9
#eval (fails (decodePayload (limits 14 1 0) ([76,80,68,84,1,0,0,0,0] : Bytes)) .truncated)
-- Payload-1-strict-prefix-10
#eval (fails (decodePayload (limits 14 1 0) ([76,80,68,84,1,0,0,0,0,0] : Bytes)) .truncated)
-- Payload-1-strict-prefix-11
#eval (fails (decodePayload (limits 14 1 0) ([76,80,68,84,1,0,0,0,0,0,0] : Bytes)) .truncated)
-- Payload-1-strict-prefix-12
#eval (fails (decodePayload (limits 14 1 0) ([76,80,68,84,1,0,0,0,0,0,0,0] : Bytes)) .truncated)
-- Payload-1-strict-prefix-13
#eval (fails (decodePayload (limits 14 1 0) ([76,80,68,84,1,0,0,0,0,0,0,0,0] : Bytes)) .truncated)
-- error-order-0
#eval (fails (parseCode (limits 4096 64 64) (cursor [255])) .badTag)
-- error-order-1
#eval (fails (parseTerm (limits 4096 64 64) (cursor [255])) .badTag)
-- error-order-2
#eval (fails (parseTerm (limits 4096 64 64) (cursor [3,1,0,0,0,0])) .nonCanonicalNat)
-- error-order-3
#eval (fails (parseTerm (limits 4096 64 64) (cursor [6,2,0,0,0,192,128])) .malformedUTF8)
-- error-order-4
#eval (fails (parseTerm (limits 4096 64 64) (cursor [7,5,0,0,0,1])) .truncated)
-- error-order-5
#eval (fails (parseTerm (limits 4096 64 0) (cursor [3,255,255,255,255,1])) .truncated)
-- error-order-6
#eval (fails (parseTerm (limits 4096 64 0) (cursor [3,1,0,0,0,1])) .natTooWide)
-- error-order-7
#eval (fails (parseCode (limits 4096 0 64) (cursor [255])) .tooDeep)
-- error-order-8
#eval (fails (parseCode (limits 4096 0 64) (cursor [])) .tooDeep)
-- error-order-9
#eval (fails (parseCode (limits 4096 64 64) (cursor [])) .truncated)
-- error-order-10
#eval (fails (decodePayload (limits 4096 64 64) [0,0,0,0,2,0,0,0,255]) .badMagic)
-- error-order-11
#eval (fails (decodePayload (limits 4096 64 64) [76,80,68,84,2,0,0,0,255]) .badVersion)
-- error-order-12
#eval (fails (decodePayload (limits 4096 64 64) [76,80,68,84,1,0,0,0,0,0,0,0,0,0,255]) .trailingBytes)
-- error-order-13
#eval (fails (decodePayload (limits 0 64 64) [255]) .tooLarge)
-- error-order-14
#eval (fails (decodePayload (limits 12 64 64) [76,80,68,84,1,0,0,0,0,0,0,0,0,0]) .tooLarge)
-- Code-unknown-12
#eval (fails (parseCode (limits 1 64 64) (cursor [12])) .badTag)
-- Code-unknown-13
#eval (fails (parseCode (limits 1 64 64) (cursor [13])) .badTag)
-- Code-unknown-14
#eval (fails (parseCode (limits 1 64 64) (cursor [14])) .badTag)
-- Code-unknown-15
#eval (fails (parseCode (limits 1 64 64) (cursor [15])) .badTag)
-- Code-unknown-16
#eval (fails (parseCode (limits 1 64 64) (cursor [16])) .badTag)
-- Code-unknown-17
#eval (fails (parseCode (limits 1 64 64) (cursor [17])) .badTag)
-- Code-unknown-18
#eval (fails (parseCode (limits 1 64 64) (cursor [18])) .badTag)
-- Code-unknown-19
#eval (fails (parseCode (limits 1 64 64) (cursor [19])) .badTag)
-- Code-unknown-20
#eval (fails (parseCode (limits 1 64 64) (cursor [20])) .badTag)
-- Code-unknown-21
#eval (fails (parseCode (limits 1 64 64) (cursor [21])) .badTag)
-- Code-unknown-22
#eval (fails (parseCode (limits 1 64 64) (cursor [22])) .badTag)
-- Code-unknown-23
#eval (fails (parseCode (limits 1 64 64) (cursor [23])) .badTag)
-- Code-unknown-24
#eval (fails (parseCode (limits 1 64 64) (cursor [24])) .badTag)
-- Code-unknown-25
#eval (fails (parseCode (limits 1 64 64) (cursor [25])) .badTag)
-- Code-unknown-26
#eval (fails (parseCode (limits 1 64 64) (cursor [26])) .badTag)
-- Code-unknown-27
#eval (fails (parseCode (limits 1 64 64) (cursor [27])) .badTag)
-- Code-unknown-28
#eval (fails (parseCode (limits 1 64 64) (cursor [28])) .badTag)
-- Code-unknown-29
#eval (fails (parseCode (limits 1 64 64) (cursor [29])) .badTag)
-- Code-unknown-30
#eval (fails (parseCode (limits 1 64 64) (cursor [30])) .badTag)
-- Code-unknown-31
#eval (fails (parseCode (limits 1 64 64) (cursor [31])) .badTag)
-- Code-unknown-32
#eval (fails (parseCode (limits 1 64 64) (cursor [32])) .badTag)
-- Code-unknown-33
#eval (fails (parseCode (limits 1 64 64) (cursor [33])) .badTag)
-- Code-unknown-34
#eval (fails (parseCode (limits 1 64 64) (cursor [34])) .badTag)
-- Code-unknown-35
#eval (fails (parseCode (limits 1 64 64) (cursor [35])) .badTag)
-- Code-unknown-36
#eval (fails (parseCode (limits 1 64 64) (cursor [36])) .badTag)
-- Code-unknown-37
#eval (fails (parseCode (limits 1 64 64) (cursor [37])) .badTag)
-- Code-unknown-38
#eval (fails (parseCode (limits 1 64 64) (cursor [38])) .badTag)
-- Code-unknown-39
#eval (fails (parseCode (limits 1 64 64) (cursor [39])) .badTag)
-- Code-unknown-40
#eval (fails (parseCode (limits 1 64 64) (cursor [40])) .badTag)
-- Code-unknown-41
#eval (fails (parseCode (limits 1 64 64) (cursor [41])) .badTag)
-- Code-unknown-42
#eval (fails (parseCode (limits 1 64 64) (cursor [42])) .badTag)
-- Code-unknown-43
#eval (fails (parseCode (limits 1 64 64) (cursor [43])) .badTag)
-- Code-unknown-44
#eval (fails (parseCode (limits 1 64 64) (cursor [44])) .badTag)
-- Code-unknown-45
#eval (fails (parseCode (limits 1 64 64) (cursor [45])) .badTag)
-- Code-unknown-46
#eval (fails (parseCode (limits 1 64 64) (cursor [46])) .badTag)
-- Code-unknown-47
#eval (fails (parseCode (limits 1 64 64) (cursor [47])) .badTag)
-- Code-unknown-48
#eval (fails (parseCode (limits 1 64 64) (cursor [48])) .badTag)
-- Code-unknown-49
#eval (fails (parseCode (limits 1 64 64) (cursor [49])) .badTag)
-- Code-unknown-50
#eval (fails (parseCode (limits 1 64 64) (cursor [50])) .badTag)
-- Code-unknown-51
#eval (fails (parseCode (limits 1 64 64) (cursor [51])) .badTag)
-- Code-unknown-52
#eval (fails (parseCode (limits 1 64 64) (cursor [52])) .badTag)
-- Code-unknown-53
#eval (fails (parseCode (limits 1 64 64) (cursor [53])) .badTag)
-- Code-unknown-54
#eval (fails (parseCode (limits 1 64 64) (cursor [54])) .badTag)
-- Code-unknown-55
#eval (fails (parseCode (limits 1 64 64) (cursor [55])) .badTag)
-- Code-unknown-56
#eval (fails (parseCode (limits 1 64 64) (cursor [56])) .badTag)
-- Code-unknown-57
#eval (fails (parseCode (limits 1 64 64) (cursor [57])) .badTag)
-- Code-unknown-58
#eval (fails (parseCode (limits 1 64 64) (cursor [58])) .badTag)
-- Code-unknown-59
#eval (fails (parseCode (limits 1 64 64) (cursor [59])) .badTag)
-- Code-unknown-60
#eval (fails (parseCode (limits 1 64 64) (cursor [60])) .badTag)
-- Code-unknown-61
#eval (fails (parseCode (limits 1 64 64) (cursor [61])) .badTag)
-- Code-unknown-62
#eval (fails (parseCode (limits 1 64 64) (cursor [62])) .badTag)
-- Code-unknown-63
#eval (fails (parseCode (limits 1 64 64) (cursor [63])) .badTag)
-- Code-unknown-64
#eval (fails (parseCode (limits 1 64 64) (cursor [64])) .badTag)
-- Code-unknown-65
#eval (fails (parseCode (limits 1 64 64) (cursor [65])) .badTag)
-- Code-unknown-66
#eval (fails (parseCode (limits 1 64 64) (cursor [66])) .badTag)
-- Code-unknown-67
#eval (fails (parseCode (limits 1 64 64) (cursor [67])) .badTag)
-- Code-unknown-68
#eval (fails (parseCode (limits 1 64 64) (cursor [68])) .badTag)
-- Code-unknown-69
#eval (fails (parseCode (limits 1 64 64) (cursor [69])) .badTag)
-- Code-unknown-70
#eval (fails (parseCode (limits 1 64 64) (cursor [70])) .badTag)
-- Code-unknown-71
#eval (fails (parseCode (limits 1 64 64) (cursor [71])) .badTag)
-- Code-unknown-72
#eval (fails (parseCode (limits 1 64 64) (cursor [72])) .badTag)
-- Code-unknown-73
#eval (fails (parseCode (limits 1 64 64) (cursor [73])) .badTag)
-- Code-unknown-74
#eval (fails (parseCode (limits 1 64 64) (cursor [74])) .badTag)
-- Code-unknown-75
#eval (fails (parseCode (limits 1 64 64) (cursor [75])) .badTag)
-- Code-unknown-76
#eval (fails (parseCode (limits 1 64 64) (cursor [76])) .badTag)
-- Code-unknown-77
#eval (fails (parseCode (limits 1 64 64) (cursor [77])) .badTag)
-- Code-unknown-78
#eval (fails (parseCode (limits 1 64 64) (cursor [78])) .badTag)
-- Code-unknown-79
#eval (fails (parseCode (limits 1 64 64) (cursor [79])) .badTag)
-- Code-unknown-80
#eval (fails (parseCode (limits 1 64 64) (cursor [80])) .badTag)
-- Code-unknown-81
#eval (fails (parseCode (limits 1 64 64) (cursor [81])) .badTag)
-- Code-unknown-82
#eval (fails (parseCode (limits 1 64 64) (cursor [82])) .badTag)
-- Code-unknown-83
#eval (fails (parseCode (limits 1 64 64) (cursor [83])) .badTag)
-- Code-unknown-84
#eval (fails (parseCode (limits 1 64 64) (cursor [84])) .badTag)
-- Code-unknown-85
#eval (fails (parseCode (limits 1 64 64) (cursor [85])) .badTag)
-- Code-unknown-86
#eval (fails (parseCode (limits 1 64 64) (cursor [86])) .badTag)
-- Code-unknown-87
#eval (fails (parseCode (limits 1 64 64) (cursor [87])) .badTag)
-- Code-unknown-88
#eval (fails (parseCode (limits 1 64 64) (cursor [88])) .badTag)
-- Code-unknown-89
#eval (fails (parseCode (limits 1 64 64) (cursor [89])) .badTag)
-- Code-unknown-90
#eval (fails (parseCode (limits 1 64 64) (cursor [90])) .badTag)
-- Code-unknown-91
#eval (fails (parseCode (limits 1 64 64) (cursor [91])) .badTag)
-- Code-unknown-92
#eval (fails (parseCode (limits 1 64 64) (cursor [92])) .badTag)
-- Code-unknown-93
#eval (fails (parseCode (limits 1 64 64) (cursor [93])) .badTag)
-- Code-unknown-94
#eval (fails (parseCode (limits 1 64 64) (cursor [94])) .badTag)
-- Code-unknown-95
#eval (fails (parseCode (limits 1 64 64) (cursor [95])) .badTag)
-- Code-unknown-96
#eval (fails (parseCode (limits 1 64 64) (cursor [96])) .badTag)
-- Code-unknown-97
#eval (fails (parseCode (limits 1 64 64) (cursor [97])) .badTag)
-- Code-unknown-98
#eval (fails (parseCode (limits 1 64 64) (cursor [98])) .badTag)
-- Code-unknown-99
#eval (fails (parseCode (limits 1 64 64) (cursor [99])) .badTag)
-- Code-unknown-100
#eval (fails (parseCode (limits 1 64 64) (cursor [100])) .badTag)
-- Code-unknown-101
#eval (fails (parseCode (limits 1 64 64) (cursor [101])) .badTag)
-- Code-unknown-102
#eval (fails (parseCode (limits 1 64 64) (cursor [102])) .badTag)
-- Code-unknown-103
#eval (fails (parseCode (limits 1 64 64) (cursor [103])) .badTag)
-- Code-unknown-104
#eval (fails (parseCode (limits 1 64 64) (cursor [104])) .badTag)
-- Code-unknown-105
#eval (fails (parseCode (limits 1 64 64) (cursor [105])) .badTag)
-- Code-unknown-106
#eval (fails (parseCode (limits 1 64 64) (cursor [106])) .badTag)
-- Code-unknown-107
#eval (fails (parseCode (limits 1 64 64) (cursor [107])) .badTag)
-- Code-unknown-108
#eval (fails (parseCode (limits 1 64 64) (cursor [108])) .badTag)
-- Code-unknown-109
#eval (fails (parseCode (limits 1 64 64) (cursor [109])) .badTag)
-- Code-unknown-110
#eval (fails (parseCode (limits 1 64 64) (cursor [110])) .badTag)
-- Code-unknown-111
#eval (fails (parseCode (limits 1 64 64) (cursor [111])) .badTag)
-- Code-unknown-112
#eval (fails (parseCode (limits 1 64 64) (cursor [112])) .badTag)
-- Code-unknown-113
#eval (fails (parseCode (limits 1 64 64) (cursor [113])) .badTag)
-- Code-unknown-114
#eval (fails (parseCode (limits 1 64 64) (cursor [114])) .badTag)
-- Code-unknown-115
#eval (fails (parseCode (limits 1 64 64) (cursor [115])) .badTag)
-- Code-unknown-116
#eval (fails (parseCode (limits 1 64 64) (cursor [116])) .badTag)
-- Code-unknown-117
#eval (fails (parseCode (limits 1 64 64) (cursor [117])) .badTag)
-- Code-unknown-118
#eval (fails (parseCode (limits 1 64 64) (cursor [118])) .badTag)
-- Code-unknown-119
#eval (fails (parseCode (limits 1 64 64) (cursor [119])) .badTag)
-- Code-unknown-120
#eval (fails (parseCode (limits 1 64 64) (cursor [120])) .badTag)
-- Code-unknown-121
#eval (fails (parseCode (limits 1 64 64) (cursor [121])) .badTag)
-- Code-unknown-122
#eval (fails (parseCode (limits 1 64 64) (cursor [122])) .badTag)
-- Code-unknown-123
#eval (fails (parseCode (limits 1 64 64) (cursor [123])) .badTag)
-- Code-unknown-124
#eval (fails (parseCode (limits 1 64 64) (cursor [124])) .badTag)
-- Code-unknown-125
#eval (fails (parseCode (limits 1 64 64) (cursor [125])) .badTag)
-- Code-unknown-126
#eval (fails (parseCode (limits 1 64 64) (cursor [126])) .badTag)
-- Code-unknown-127
#eval (fails (parseCode (limits 1 64 64) (cursor [127])) .badTag)
-- Code-unknown-128
#eval (fails (parseCode (limits 1 64 64) (cursor [128])) .badTag)
-- Code-unknown-129
#eval (fails (parseCode (limits 1 64 64) (cursor [129])) .badTag)
-- Code-unknown-130
#eval (fails (parseCode (limits 1 64 64) (cursor [130])) .badTag)
-- Code-unknown-131
#eval (fails (parseCode (limits 1 64 64) (cursor [131])) .badTag)
-- Code-unknown-132
#eval (fails (parseCode (limits 1 64 64) (cursor [132])) .badTag)
-- Code-unknown-133
#eval (fails (parseCode (limits 1 64 64) (cursor [133])) .badTag)
-- Code-unknown-134
#eval (fails (parseCode (limits 1 64 64) (cursor [134])) .badTag)
-- Code-unknown-135
#eval (fails (parseCode (limits 1 64 64) (cursor [135])) .badTag)
-- Code-unknown-136
#eval (fails (parseCode (limits 1 64 64) (cursor [136])) .badTag)
-- Code-unknown-137
#eval (fails (parseCode (limits 1 64 64) (cursor [137])) .badTag)
-- Code-unknown-138
#eval (fails (parseCode (limits 1 64 64) (cursor [138])) .badTag)
-- Code-unknown-139
#eval (fails (parseCode (limits 1 64 64) (cursor [139])) .badTag)
-- Code-unknown-140
#eval (fails (parseCode (limits 1 64 64) (cursor [140])) .badTag)
-- Code-unknown-141
#eval (fails (parseCode (limits 1 64 64) (cursor [141])) .badTag)
-- Code-unknown-142
#eval (fails (parseCode (limits 1 64 64) (cursor [142])) .badTag)
-- Code-unknown-143
#eval (fails (parseCode (limits 1 64 64) (cursor [143])) .badTag)
-- Code-unknown-144
#eval (fails (parseCode (limits 1 64 64) (cursor [144])) .badTag)
-- Code-unknown-145
#eval (fails (parseCode (limits 1 64 64) (cursor [145])) .badTag)
-- Code-unknown-146
#eval (fails (parseCode (limits 1 64 64) (cursor [146])) .badTag)
-- Code-unknown-147
#eval (fails (parseCode (limits 1 64 64) (cursor [147])) .badTag)
-- Code-unknown-148
#eval (fails (parseCode (limits 1 64 64) (cursor [148])) .badTag)
-- Code-unknown-149
#eval (fails (parseCode (limits 1 64 64) (cursor [149])) .badTag)
-- Code-unknown-150
#eval (fails (parseCode (limits 1 64 64) (cursor [150])) .badTag)
-- Code-unknown-151
#eval (fails (parseCode (limits 1 64 64) (cursor [151])) .badTag)
-- Code-unknown-152
#eval (fails (parseCode (limits 1 64 64) (cursor [152])) .badTag)
-- Code-unknown-153
#eval (fails (parseCode (limits 1 64 64) (cursor [153])) .badTag)
-- Code-unknown-154
#eval (fails (parseCode (limits 1 64 64) (cursor [154])) .badTag)
-- Code-unknown-155
#eval (fails (parseCode (limits 1 64 64) (cursor [155])) .badTag)
-- Code-unknown-156
#eval (fails (parseCode (limits 1 64 64) (cursor [156])) .badTag)
-- Code-unknown-157
#eval (fails (parseCode (limits 1 64 64) (cursor [157])) .badTag)
-- Code-unknown-158
#eval (fails (parseCode (limits 1 64 64) (cursor [158])) .badTag)
-- Code-unknown-159
#eval (fails (parseCode (limits 1 64 64) (cursor [159])) .badTag)
-- Code-unknown-160
#eval (fails (parseCode (limits 1 64 64) (cursor [160])) .badTag)
-- Code-unknown-161
#eval (fails (parseCode (limits 1 64 64) (cursor [161])) .badTag)
-- Code-unknown-162
#eval (fails (parseCode (limits 1 64 64) (cursor [162])) .badTag)
-- Code-unknown-163
#eval (fails (parseCode (limits 1 64 64) (cursor [163])) .badTag)
-- Code-unknown-164
#eval (fails (parseCode (limits 1 64 64) (cursor [164])) .badTag)
-- Code-unknown-165
#eval (fails (parseCode (limits 1 64 64) (cursor [165])) .badTag)
-- Code-unknown-166
#eval (fails (parseCode (limits 1 64 64) (cursor [166])) .badTag)
-- Code-unknown-167
#eval (fails (parseCode (limits 1 64 64) (cursor [167])) .badTag)
-- Code-unknown-168
#eval (fails (parseCode (limits 1 64 64) (cursor [168])) .badTag)
-- Code-unknown-169
#eval (fails (parseCode (limits 1 64 64) (cursor [169])) .badTag)
-- Code-unknown-170
#eval (fails (parseCode (limits 1 64 64) (cursor [170])) .badTag)
-- Code-unknown-171
#eval (fails (parseCode (limits 1 64 64) (cursor [171])) .badTag)
-- Code-unknown-172
#eval (fails (parseCode (limits 1 64 64) (cursor [172])) .badTag)
-- Code-unknown-173
#eval (fails (parseCode (limits 1 64 64) (cursor [173])) .badTag)
-- Code-unknown-174
#eval (fails (parseCode (limits 1 64 64) (cursor [174])) .badTag)
-- Code-unknown-175
#eval (fails (parseCode (limits 1 64 64) (cursor [175])) .badTag)
-- Code-unknown-176
#eval (fails (parseCode (limits 1 64 64) (cursor [176])) .badTag)
-- Code-unknown-177
#eval (fails (parseCode (limits 1 64 64) (cursor [177])) .badTag)
-- Code-unknown-178
#eval (fails (parseCode (limits 1 64 64) (cursor [178])) .badTag)
-- Code-unknown-179
#eval (fails (parseCode (limits 1 64 64) (cursor [179])) .badTag)
-- Code-unknown-180
#eval (fails (parseCode (limits 1 64 64) (cursor [180])) .badTag)
-- Code-unknown-181
#eval (fails (parseCode (limits 1 64 64) (cursor [181])) .badTag)
-- Code-unknown-182
#eval (fails (parseCode (limits 1 64 64) (cursor [182])) .badTag)
-- Code-unknown-183
#eval (fails (parseCode (limits 1 64 64) (cursor [183])) .badTag)
-- Code-unknown-184
#eval (fails (parseCode (limits 1 64 64) (cursor [184])) .badTag)
-- Code-unknown-185
#eval (fails (parseCode (limits 1 64 64) (cursor [185])) .badTag)
-- Code-unknown-186
#eval (fails (parseCode (limits 1 64 64) (cursor [186])) .badTag)
-- Code-unknown-187
#eval (fails (parseCode (limits 1 64 64) (cursor [187])) .badTag)
-- Code-unknown-188
#eval (fails (parseCode (limits 1 64 64) (cursor [188])) .badTag)
-- Code-unknown-189
#eval (fails (parseCode (limits 1 64 64) (cursor [189])) .badTag)
-- Code-unknown-190
#eval (fails (parseCode (limits 1 64 64) (cursor [190])) .badTag)
-- Code-unknown-191
#eval (fails (parseCode (limits 1 64 64) (cursor [191])) .badTag)
-- Code-unknown-192
#eval (fails (parseCode (limits 1 64 64) (cursor [192])) .badTag)
-- Code-unknown-193
#eval (fails (parseCode (limits 1 64 64) (cursor [193])) .badTag)
-- Code-unknown-194
#eval (fails (parseCode (limits 1 64 64) (cursor [194])) .badTag)
-- Code-unknown-195
#eval (fails (parseCode (limits 1 64 64) (cursor [195])) .badTag)
-- Code-unknown-196
#eval (fails (parseCode (limits 1 64 64) (cursor [196])) .badTag)
-- Code-unknown-197
#eval (fails (parseCode (limits 1 64 64) (cursor [197])) .badTag)
-- Code-unknown-198
#eval (fails (parseCode (limits 1 64 64) (cursor [198])) .badTag)
-- Code-unknown-199
#eval (fails (parseCode (limits 1 64 64) (cursor [199])) .badTag)
-- Code-unknown-200
#eval (fails (parseCode (limits 1 64 64) (cursor [200])) .badTag)
-- Code-unknown-201
#eval (fails (parseCode (limits 1 64 64) (cursor [201])) .badTag)
-- Code-unknown-202
#eval (fails (parseCode (limits 1 64 64) (cursor [202])) .badTag)
-- Code-unknown-203
#eval (fails (parseCode (limits 1 64 64) (cursor [203])) .badTag)
-- Code-unknown-204
#eval (fails (parseCode (limits 1 64 64) (cursor [204])) .badTag)
-- Code-unknown-205
#eval (fails (parseCode (limits 1 64 64) (cursor [205])) .badTag)
-- Code-unknown-206
#eval (fails (parseCode (limits 1 64 64) (cursor [206])) .badTag)
-- Code-unknown-207
#eval (fails (parseCode (limits 1 64 64) (cursor [207])) .badTag)
-- Code-unknown-208
#eval (fails (parseCode (limits 1 64 64) (cursor [208])) .badTag)
-- Code-unknown-209
#eval (fails (parseCode (limits 1 64 64) (cursor [209])) .badTag)
-- Code-unknown-210
#eval (fails (parseCode (limits 1 64 64) (cursor [210])) .badTag)
-- Code-unknown-211
#eval (fails (parseCode (limits 1 64 64) (cursor [211])) .badTag)
-- Code-unknown-212
#eval (fails (parseCode (limits 1 64 64) (cursor [212])) .badTag)
-- Code-unknown-213
#eval (fails (parseCode (limits 1 64 64) (cursor [213])) .badTag)
-- Code-unknown-214
#eval (fails (parseCode (limits 1 64 64) (cursor [214])) .badTag)
-- Code-unknown-215
#eval (fails (parseCode (limits 1 64 64) (cursor [215])) .badTag)
-- Code-unknown-216
#eval (fails (parseCode (limits 1 64 64) (cursor [216])) .badTag)
-- Code-unknown-217
#eval (fails (parseCode (limits 1 64 64) (cursor [217])) .badTag)
-- Code-unknown-218
#eval (fails (parseCode (limits 1 64 64) (cursor [218])) .badTag)
-- Code-unknown-219
#eval (fails (parseCode (limits 1 64 64) (cursor [219])) .badTag)
-- Code-unknown-220
#eval (fails (parseCode (limits 1 64 64) (cursor [220])) .badTag)
-- Code-unknown-221
#eval (fails (parseCode (limits 1 64 64) (cursor [221])) .badTag)
-- Code-unknown-222
#eval (fails (parseCode (limits 1 64 64) (cursor [222])) .badTag)
-- Code-unknown-223
#eval (fails (parseCode (limits 1 64 64) (cursor [223])) .badTag)
-- Code-unknown-224
#eval (fails (parseCode (limits 1 64 64) (cursor [224])) .badTag)
-- Code-unknown-225
#eval (fails (parseCode (limits 1 64 64) (cursor [225])) .badTag)
-- Code-unknown-226
#eval (fails (parseCode (limits 1 64 64) (cursor [226])) .badTag)
-- Code-unknown-227
#eval (fails (parseCode (limits 1 64 64) (cursor [227])) .badTag)
-- Code-unknown-228
#eval (fails (parseCode (limits 1 64 64) (cursor [228])) .badTag)
-- Code-unknown-229
#eval (fails (parseCode (limits 1 64 64) (cursor [229])) .badTag)
-- Code-unknown-230
#eval (fails (parseCode (limits 1 64 64) (cursor [230])) .badTag)
-- Code-unknown-231
#eval (fails (parseCode (limits 1 64 64) (cursor [231])) .badTag)
-- Code-unknown-232
#eval (fails (parseCode (limits 1 64 64) (cursor [232])) .badTag)
-- Code-unknown-233
#eval (fails (parseCode (limits 1 64 64) (cursor [233])) .badTag)
-- Code-unknown-234
#eval (fails (parseCode (limits 1 64 64) (cursor [234])) .badTag)
-- Code-unknown-235
#eval (fails (parseCode (limits 1 64 64) (cursor [235])) .badTag)
-- Code-unknown-236
#eval (fails (parseCode (limits 1 64 64) (cursor [236])) .badTag)
-- Code-unknown-237
#eval (fails (parseCode (limits 1 64 64) (cursor [237])) .badTag)
-- Code-unknown-238
#eval (fails (parseCode (limits 1 64 64) (cursor [238])) .badTag)
-- Code-unknown-239
#eval (fails (parseCode (limits 1 64 64) (cursor [239])) .badTag)
-- Code-unknown-240
#eval (fails (parseCode (limits 1 64 64) (cursor [240])) .badTag)
-- Code-unknown-241
#eval (fails (parseCode (limits 1 64 64) (cursor [241])) .badTag)
-- Code-unknown-242
#eval (fails (parseCode (limits 1 64 64) (cursor [242])) .badTag)
-- Code-unknown-243
#eval (fails (parseCode (limits 1 64 64) (cursor [243])) .badTag)
-- Code-unknown-244
#eval (fails (parseCode (limits 1 64 64) (cursor [244])) .badTag)
-- Code-unknown-245
#eval (fails (parseCode (limits 1 64 64) (cursor [245])) .badTag)
-- Code-unknown-246
#eval (fails (parseCode (limits 1 64 64) (cursor [246])) .badTag)
-- Code-unknown-247
#eval (fails (parseCode (limits 1 64 64) (cursor [247])) .badTag)
-- Code-unknown-248
#eval (fails (parseCode (limits 1 64 64) (cursor [248])) .badTag)
-- Code-unknown-249
#eval (fails (parseCode (limits 1 64 64) (cursor [249])) .badTag)
-- Code-unknown-250
#eval (fails (parseCode (limits 1 64 64) (cursor [250])) .badTag)
-- Code-unknown-251
#eval (fails (parseCode (limits 1 64 64) (cursor [251])) .badTag)
-- Code-unknown-252
#eval (fails (parseCode (limits 1 64 64) (cursor [252])) .badTag)
-- Code-unknown-253
#eval (fails (parseCode (limits 1 64 64) (cursor [253])) .badTag)
-- Code-unknown-254
#eval (fails (parseCode (limits 1 64 64) (cursor [254])) .badTag)
-- Code-unknown-255
#eval (fails (parseCode (limits 1 64 64) (cursor [255])) .badTag)
-- Term-unknown-17
#eval (fails (parseTerm (limits 1 64 64) (cursor [17])) .badTag)
-- Term-unknown-18
#eval (fails (parseTerm (limits 1 64 64) (cursor [18])) .badTag)
-- Term-unknown-19
#eval (fails (parseTerm (limits 1 64 64) (cursor [19])) .badTag)
-- Term-unknown-20
#eval (fails (parseTerm (limits 1 64 64) (cursor [20])) .badTag)
-- Term-unknown-21
#eval (fails (parseTerm (limits 1 64 64) (cursor [21])) .badTag)
-- Term-unknown-22
#eval (fails (parseTerm (limits 1 64 64) (cursor [22])) .badTag)
-- Term-unknown-23
#eval (fails (parseTerm (limits 1 64 64) (cursor [23])) .badTag)
-- Term-unknown-24
#eval (fails (parseTerm (limits 1 64 64) (cursor [24])) .badTag)
-- Term-unknown-25
#eval (fails (parseTerm (limits 1 64 64) (cursor [25])) .badTag)
-- Term-unknown-26
#eval (fails (parseTerm (limits 1 64 64) (cursor [26])) .badTag)
-- Term-unknown-27
#eval (fails (parseTerm (limits 1 64 64) (cursor [27])) .badTag)
-- Term-unknown-28
#eval (fails (parseTerm (limits 1 64 64) (cursor [28])) .badTag)
-- Term-unknown-29
#eval (fails (parseTerm (limits 1 64 64) (cursor [29])) .badTag)
-- Term-unknown-30
#eval (fails (parseTerm (limits 1 64 64) (cursor [30])) .badTag)
-- Term-unknown-31
#eval (fails (parseTerm (limits 1 64 64) (cursor [31])) .badTag)
-- Term-unknown-32
#eval (fails (parseTerm (limits 1 64 64) (cursor [32])) .badTag)
-- Term-unknown-33
#eval (fails (parseTerm (limits 1 64 64) (cursor [33])) .badTag)
-- Term-unknown-34
#eval (fails (parseTerm (limits 1 64 64) (cursor [34])) .badTag)
-- Term-unknown-35
#eval (fails (parseTerm (limits 1 64 64) (cursor [35])) .badTag)
-- Term-unknown-36
#eval (fails (parseTerm (limits 1 64 64) (cursor [36])) .badTag)
-- Term-unknown-37
#eval (fails (parseTerm (limits 1 64 64) (cursor [37])) .badTag)
-- Term-unknown-38
#eval (fails (parseTerm (limits 1 64 64) (cursor [38])) .badTag)
-- Term-unknown-39
#eval (fails (parseTerm (limits 1 64 64) (cursor [39])) .badTag)
-- Term-unknown-40
#eval (fails (parseTerm (limits 1 64 64) (cursor [40])) .badTag)
-- Term-unknown-41
#eval (fails (parseTerm (limits 1 64 64) (cursor [41])) .badTag)
-- Term-unknown-42
#eval (fails (parseTerm (limits 1 64 64) (cursor [42])) .badTag)
-- Term-unknown-43
#eval (fails (parseTerm (limits 1 64 64) (cursor [43])) .badTag)
-- Term-unknown-44
#eval (fails (parseTerm (limits 1 64 64) (cursor [44])) .badTag)
-- Term-unknown-45
#eval (fails (parseTerm (limits 1 64 64) (cursor [45])) .badTag)
-- Term-unknown-46
#eval (fails (parseTerm (limits 1 64 64) (cursor [46])) .badTag)
-- Term-unknown-47
#eval (fails (parseTerm (limits 1 64 64) (cursor [47])) .badTag)
-- Term-unknown-48
#eval (fails (parseTerm (limits 1 64 64) (cursor [48])) .badTag)
-- Term-unknown-49
#eval (fails (parseTerm (limits 1 64 64) (cursor [49])) .badTag)
-- Term-unknown-50
#eval (fails (parseTerm (limits 1 64 64) (cursor [50])) .badTag)
-- Term-unknown-51
#eval (fails (parseTerm (limits 1 64 64) (cursor [51])) .badTag)
-- Term-unknown-52
#eval (fails (parseTerm (limits 1 64 64) (cursor [52])) .badTag)
-- Term-unknown-53
#eval (fails (parseTerm (limits 1 64 64) (cursor [53])) .badTag)
-- Term-unknown-54
#eval (fails (parseTerm (limits 1 64 64) (cursor [54])) .badTag)
-- Term-unknown-55
#eval (fails (parseTerm (limits 1 64 64) (cursor [55])) .badTag)
-- Term-unknown-56
#eval (fails (parseTerm (limits 1 64 64) (cursor [56])) .badTag)
-- Term-unknown-57
#eval (fails (parseTerm (limits 1 64 64) (cursor [57])) .badTag)
-- Term-unknown-58
#eval (fails (parseTerm (limits 1 64 64) (cursor [58])) .badTag)
-- Term-unknown-59
#eval (fails (parseTerm (limits 1 64 64) (cursor [59])) .badTag)
-- Term-unknown-60
#eval (fails (parseTerm (limits 1 64 64) (cursor [60])) .badTag)
-- Term-unknown-61
#eval (fails (parseTerm (limits 1 64 64) (cursor [61])) .badTag)
-- Term-unknown-62
#eval (fails (parseTerm (limits 1 64 64) (cursor [62])) .badTag)
-- Term-unknown-63
#eval (fails (parseTerm (limits 1 64 64) (cursor [63])) .badTag)
-- Term-unknown-64
#eval (fails (parseTerm (limits 1 64 64) (cursor [64])) .badTag)
-- Term-unknown-65
#eval (fails (parseTerm (limits 1 64 64) (cursor [65])) .badTag)
-- Term-unknown-66
#eval (fails (parseTerm (limits 1 64 64) (cursor [66])) .badTag)
-- Term-unknown-67
#eval (fails (parseTerm (limits 1 64 64) (cursor [67])) .badTag)
-- Term-unknown-68
#eval (fails (parseTerm (limits 1 64 64) (cursor [68])) .badTag)
-- Term-unknown-69
#eval (fails (parseTerm (limits 1 64 64) (cursor [69])) .badTag)
-- Term-unknown-70
#eval (fails (parseTerm (limits 1 64 64) (cursor [70])) .badTag)
-- Term-unknown-71
#eval (fails (parseTerm (limits 1 64 64) (cursor [71])) .badTag)
-- Term-unknown-72
#eval (fails (parseTerm (limits 1 64 64) (cursor [72])) .badTag)
-- Term-unknown-73
#eval (fails (parseTerm (limits 1 64 64) (cursor [73])) .badTag)
-- Term-unknown-74
#eval (fails (parseTerm (limits 1 64 64) (cursor [74])) .badTag)
-- Term-unknown-75
#eval (fails (parseTerm (limits 1 64 64) (cursor [75])) .badTag)
-- Term-unknown-76
#eval (fails (parseTerm (limits 1 64 64) (cursor [76])) .badTag)
-- Term-unknown-77
#eval (fails (parseTerm (limits 1 64 64) (cursor [77])) .badTag)
-- Term-unknown-78
#eval (fails (parseTerm (limits 1 64 64) (cursor [78])) .badTag)
-- Term-unknown-79
#eval (fails (parseTerm (limits 1 64 64) (cursor [79])) .badTag)
-- Term-unknown-80
#eval (fails (parseTerm (limits 1 64 64) (cursor [80])) .badTag)
-- Term-unknown-81
#eval (fails (parseTerm (limits 1 64 64) (cursor [81])) .badTag)
-- Term-unknown-82
#eval (fails (parseTerm (limits 1 64 64) (cursor [82])) .badTag)
-- Term-unknown-83
#eval (fails (parseTerm (limits 1 64 64) (cursor [83])) .badTag)
-- Term-unknown-84
#eval (fails (parseTerm (limits 1 64 64) (cursor [84])) .badTag)
-- Term-unknown-85
#eval (fails (parseTerm (limits 1 64 64) (cursor [85])) .badTag)
-- Term-unknown-86
#eval (fails (parseTerm (limits 1 64 64) (cursor [86])) .badTag)
-- Term-unknown-87
#eval (fails (parseTerm (limits 1 64 64) (cursor [87])) .badTag)
-- Term-unknown-88
#eval (fails (parseTerm (limits 1 64 64) (cursor [88])) .badTag)
-- Term-unknown-89
#eval (fails (parseTerm (limits 1 64 64) (cursor [89])) .badTag)
-- Term-unknown-90
#eval (fails (parseTerm (limits 1 64 64) (cursor [90])) .badTag)
-- Term-unknown-91
#eval (fails (parseTerm (limits 1 64 64) (cursor [91])) .badTag)
-- Term-unknown-92
#eval (fails (parseTerm (limits 1 64 64) (cursor [92])) .badTag)
-- Term-unknown-93
#eval (fails (parseTerm (limits 1 64 64) (cursor [93])) .badTag)
-- Term-unknown-94
#eval (fails (parseTerm (limits 1 64 64) (cursor [94])) .badTag)
-- Term-unknown-95
#eval (fails (parseTerm (limits 1 64 64) (cursor [95])) .badTag)
-- Term-unknown-96
#eval (fails (parseTerm (limits 1 64 64) (cursor [96])) .badTag)
-- Term-unknown-97
#eval (fails (parseTerm (limits 1 64 64) (cursor [97])) .badTag)
-- Term-unknown-98
#eval (fails (parseTerm (limits 1 64 64) (cursor [98])) .badTag)
-- Term-unknown-99
#eval (fails (parseTerm (limits 1 64 64) (cursor [99])) .badTag)
-- Term-unknown-100
#eval (fails (parseTerm (limits 1 64 64) (cursor [100])) .badTag)
-- Term-unknown-101
#eval (fails (parseTerm (limits 1 64 64) (cursor [101])) .badTag)
-- Term-unknown-102
#eval (fails (parseTerm (limits 1 64 64) (cursor [102])) .badTag)
-- Term-unknown-103
#eval (fails (parseTerm (limits 1 64 64) (cursor [103])) .badTag)
-- Term-unknown-104
#eval (fails (parseTerm (limits 1 64 64) (cursor [104])) .badTag)
-- Term-unknown-105
#eval (fails (parseTerm (limits 1 64 64) (cursor [105])) .badTag)
-- Term-unknown-106
#eval (fails (parseTerm (limits 1 64 64) (cursor [106])) .badTag)
-- Term-unknown-107
#eval (fails (parseTerm (limits 1 64 64) (cursor [107])) .badTag)
-- Term-unknown-108
#eval (fails (parseTerm (limits 1 64 64) (cursor [108])) .badTag)
-- Term-unknown-109
#eval (fails (parseTerm (limits 1 64 64) (cursor [109])) .badTag)
-- Term-unknown-110
#eval (fails (parseTerm (limits 1 64 64) (cursor [110])) .badTag)
-- Term-unknown-111
#eval (fails (parseTerm (limits 1 64 64) (cursor [111])) .badTag)
-- Term-unknown-112
#eval (fails (parseTerm (limits 1 64 64) (cursor [112])) .badTag)
-- Term-unknown-113
#eval (fails (parseTerm (limits 1 64 64) (cursor [113])) .badTag)
-- Term-unknown-114
#eval (fails (parseTerm (limits 1 64 64) (cursor [114])) .badTag)
-- Term-unknown-115
#eval (fails (parseTerm (limits 1 64 64) (cursor [115])) .badTag)
-- Term-unknown-116
#eval (fails (parseTerm (limits 1 64 64) (cursor [116])) .badTag)
-- Term-unknown-117
#eval (fails (parseTerm (limits 1 64 64) (cursor [117])) .badTag)
-- Term-unknown-118
#eval (fails (parseTerm (limits 1 64 64) (cursor [118])) .badTag)
-- Term-unknown-119
#eval (fails (parseTerm (limits 1 64 64) (cursor [119])) .badTag)
-- Term-unknown-120
#eval (fails (parseTerm (limits 1 64 64) (cursor [120])) .badTag)
-- Term-unknown-121
#eval (fails (parseTerm (limits 1 64 64) (cursor [121])) .badTag)
-- Term-unknown-122
#eval (fails (parseTerm (limits 1 64 64) (cursor [122])) .badTag)
-- Term-unknown-123
#eval (fails (parseTerm (limits 1 64 64) (cursor [123])) .badTag)
-- Term-unknown-124
#eval (fails (parseTerm (limits 1 64 64) (cursor [124])) .badTag)
-- Term-unknown-125
#eval (fails (parseTerm (limits 1 64 64) (cursor [125])) .badTag)
-- Term-unknown-126
#eval (fails (parseTerm (limits 1 64 64) (cursor [126])) .badTag)
-- Term-unknown-127
#eval (fails (parseTerm (limits 1 64 64) (cursor [127])) .badTag)
-- Term-unknown-128
#eval (fails (parseTerm (limits 1 64 64) (cursor [128])) .badTag)
-- Term-unknown-129
#eval (fails (parseTerm (limits 1 64 64) (cursor [129])) .badTag)
-- Term-unknown-130
#eval (fails (parseTerm (limits 1 64 64) (cursor [130])) .badTag)
-- Term-unknown-131
#eval (fails (parseTerm (limits 1 64 64) (cursor [131])) .badTag)
-- Term-unknown-132
#eval (fails (parseTerm (limits 1 64 64) (cursor [132])) .badTag)
-- Term-unknown-133
#eval (fails (parseTerm (limits 1 64 64) (cursor [133])) .badTag)
-- Term-unknown-134
#eval (fails (parseTerm (limits 1 64 64) (cursor [134])) .badTag)
-- Term-unknown-135
#eval (fails (parseTerm (limits 1 64 64) (cursor [135])) .badTag)
-- Term-unknown-136
#eval (fails (parseTerm (limits 1 64 64) (cursor [136])) .badTag)
-- Term-unknown-137
#eval (fails (parseTerm (limits 1 64 64) (cursor [137])) .badTag)
-- Term-unknown-138
#eval (fails (parseTerm (limits 1 64 64) (cursor [138])) .badTag)
-- Term-unknown-139
#eval (fails (parseTerm (limits 1 64 64) (cursor [139])) .badTag)
-- Term-unknown-140
#eval (fails (parseTerm (limits 1 64 64) (cursor [140])) .badTag)
-- Term-unknown-141
#eval (fails (parseTerm (limits 1 64 64) (cursor [141])) .badTag)
-- Term-unknown-142
#eval (fails (parseTerm (limits 1 64 64) (cursor [142])) .badTag)
-- Term-unknown-143
#eval (fails (parseTerm (limits 1 64 64) (cursor [143])) .badTag)
-- Term-unknown-144
#eval (fails (parseTerm (limits 1 64 64) (cursor [144])) .badTag)
-- Term-unknown-145
#eval (fails (parseTerm (limits 1 64 64) (cursor [145])) .badTag)
-- Term-unknown-146
#eval (fails (parseTerm (limits 1 64 64) (cursor [146])) .badTag)
-- Term-unknown-147
#eval (fails (parseTerm (limits 1 64 64) (cursor [147])) .badTag)
-- Term-unknown-148
#eval (fails (parseTerm (limits 1 64 64) (cursor [148])) .badTag)
-- Term-unknown-149
#eval (fails (parseTerm (limits 1 64 64) (cursor [149])) .badTag)
-- Term-unknown-150
#eval (fails (parseTerm (limits 1 64 64) (cursor [150])) .badTag)
-- Term-unknown-151
#eval (fails (parseTerm (limits 1 64 64) (cursor [151])) .badTag)
-- Term-unknown-152
#eval (fails (parseTerm (limits 1 64 64) (cursor [152])) .badTag)
-- Term-unknown-153
#eval (fails (parseTerm (limits 1 64 64) (cursor [153])) .badTag)
-- Term-unknown-154
#eval (fails (parseTerm (limits 1 64 64) (cursor [154])) .badTag)
-- Term-unknown-155
#eval (fails (parseTerm (limits 1 64 64) (cursor [155])) .badTag)
-- Term-unknown-156
#eval (fails (parseTerm (limits 1 64 64) (cursor [156])) .badTag)
-- Term-unknown-157
#eval (fails (parseTerm (limits 1 64 64) (cursor [157])) .badTag)
-- Term-unknown-158
#eval (fails (parseTerm (limits 1 64 64) (cursor [158])) .badTag)
-- Term-unknown-159
#eval (fails (parseTerm (limits 1 64 64) (cursor [159])) .badTag)
-- Term-unknown-160
#eval (fails (parseTerm (limits 1 64 64) (cursor [160])) .badTag)
-- Term-unknown-161
#eval (fails (parseTerm (limits 1 64 64) (cursor [161])) .badTag)
-- Term-unknown-162
#eval (fails (parseTerm (limits 1 64 64) (cursor [162])) .badTag)
-- Term-unknown-163
#eval (fails (parseTerm (limits 1 64 64) (cursor [163])) .badTag)
-- Term-unknown-164
#eval (fails (parseTerm (limits 1 64 64) (cursor [164])) .badTag)
-- Term-unknown-165
#eval (fails (parseTerm (limits 1 64 64) (cursor [165])) .badTag)
-- Term-unknown-166
#eval (fails (parseTerm (limits 1 64 64) (cursor [166])) .badTag)
-- Term-unknown-167
#eval (fails (parseTerm (limits 1 64 64) (cursor [167])) .badTag)
-- Term-unknown-168
#eval (fails (parseTerm (limits 1 64 64) (cursor [168])) .badTag)
-- Term-unknown-169
#eval (fails (parseTerm (limits 1 64 64) (cursor [169])) .badTag)
-- Term-unknown-170
#eval (fails (parseTerm (limits 1 64 64) (cursor [170])) .badTag)
-- Term-unknown-171
#eval (fails (parseTerm (limits 1 64 64) (cursor [171])) .badTag)
-- Term-unknown-172
#eval (fails (parseTerm (limits 1 64 64) (cursor [172])) .badTag)
-- Term-unknown-173
#eval (fails (parseTerm (limits 1 64 64) (cursor [173])) .badTag)
-- Term-unknown-174
#eval (fails (parseTerm (limits 1 64 64) (cursor [174])) .badTag)
-- Term-unknown-175
#eval (fails (parseTerm (limits 1 64 64) (cursor [175])) .badTag)
-- Term-unknown-176
#eval (fails (parseTerm (limits 1 64 64) (cursor [176])) .badTag)
-- Term-unknown-177
#eval (fails (parseTerm (limits 1 64 64) (cursor [177])) .badTag)
-- Term-unknown-178
#eval (fails (parseTerm (limits 1 64 64) (cursor [178])) .badTag)
-- Term-unknown-179
#eval (fails (parseTerm (limits 1 64 64) (cursor [179])) .badTag)
-- Term-unknown-180
#eval (fails (parseTerm (limits 1 64 64) (cursor [180])) .badTag)
-- Term-unknown-181
#eval (fails (parseTerm (limits 1 64 64) (cursor [181])) .badTag)
-- Term-unknown-182
#eval (fails (parseTerm (limits 1 64 64) (cursor [182])) .badTag)
-- Term-unknown-183
#eval (fails (parseTerm (limits 1 64 64) (cursor [183])) .badTag)
-- Term-unknown-184
#eval (fails (parseTerm (limits 1 64 64) (cursor [184])) .badTag)
-- Term-unknown-185
#eval (fails (parseTerm (limits 1 64 64) (cursor [185])) .badTag)
-- Term-unknown-186
#eval (fails (parseTerm (limits 1 64 64) (cursor [186])) .badTag)
-- Term-unknown-187
#eval (fails (parseTerm (limits 1 64 64) (cursor [187])) .badTag)
-- Term-unknown-188
#eval (fails (parseTerm (limits 1 64 64) (cursor [188])) .badTag)
-- Term-unknown-189
#eval (fails (parseTerm (limits 1 64 64) (cursor [189])) .badTag)
-- Term-unknown-190
#eval (fails (parseTerm (limits 1 64 64) (cursor [190])) .badTag)
-- Term-unknown-191
#eval (fails (parseTerm (limits 1 64 64) (cursor [191])) .badTag)
-- Term-unknown-192
#eval (fails (parseTerm (limits 1 64 64) (cursor [192])) .badTag)
-- Term-unknown-193
#eval (fails (parseTerm (limits 1 64 64) (cursor [193])) .badTag)
-- Term-unknown-194
#eval (fails (parseTerm (limits 1 64 64) (cursor [194])) .badTag)
-- Term-unknown-195
#eval (fails (parseTerm (limits 1 64 64) (cursor [195])) .badTag)
-- Term-unknown-196
#eval (fails (parseTerm (limits 1 64 64) (cursor [196])) .badTag)
-- Term-unknown-197
#eval (fails (parseTerm (limits 1 64 64) (cursor [197])) .badTag)
-- Term-unknown-198
#eval (fails (parseTerm (limits 1 64 64) (cursor [198])) .badTag)
-- Term-unknown-199
#eval (fails (parseTerm (limits 1 64 64) (cursor [199])) .badTag)
-- Term-unknown-200
#eval (fails (parseTerm (limits 1 64 64) (cursor [200])) .badTag)
-- Term-unknown-201
#eval (fails (parseTerm (limits 1 64 64) (cursor [201])) .badTag)
-- Term-unknown-202
#eval (fails (parseTerm (limits 1 64 64) (cursor [202])) .badTag)
-- Term-unknown-203
#eval (fails (parseTerm (limits 1 64 64) (cursor [203])) .badTag)
-- Term-unknown-204
#eval (fails (parseTerm (limits 1 64 64) (cursor [204])) .badTag)
-- Term-unknown-205
#eval (fails (parseTerm (limits 1 64 64) (cursor [205])) .badTag)
-- Term-unknown-206
#eval (fails (parseTerm (limits 1 64 64) (cursor [206])) .badTag)
-- Term-unknown-207
#eval (fails (parseTerm (limits 1 64 64) (cursor [207])) .badTag)
-- Term-unknown-208
#eval (fails (parseTerm (limits 1 64 64) (cursor [208])) .badTag)
-- Term-unknown-209
#eval (fails (parseTerm (limits 1 64 64) (cursor [209])) .badTag)
-- Term-unknown-210
#eval (fails (parseTerm (limits 1 64 64) (cursor [210])) .badTag)
-- Term-unknown-211
#eval (fails (parseTerm (limits 1 64 64) (cursor [211])) .badTag)
-- Term-unknown-212
#eval (fails (parseTerm (limits 1 64 64) (cursor [212])) .badTag)
-- Term-unknown-213
#eval (fails (parseTerm (limits 1 64 64) (cursor [213])) .badTag)
-- Term-unknown-214
#eval (fails (parseTerm (limits 1 64 64) (cursor [214])) .badTag)
-- Term-unknown-215
#eval (fails (parseTerm (limits 1 64 64) (cursor [215])) .badTag)
-- Term-unknown-216
#eval (fails (parseTerm (limits 1 64 64) (cursor [216])) .badTag)
-- Term-unknown-217
#eval (fails (parseTerm (limits 1 64 64) (cursor [217])) .badTag)
-- Term-unknown-218
#eval (fails (parseTerm (limits 1 64 64) (cursor [218])) .badTag)
-- Term-unknown-219
#eval (fails (parseTerm (limits 1 64 64) (cursor [219])) .badTag)
-- Term-unknown-220
#eval (fails (parseTerm (limits 1 64 64) (cursor [220])) .badTag)
-- Term-unknown-221
#eval (fails (parseTerm (limits 1 64 64) (cursor [221])) .badTag)
-- Term-unknown-222
#eval (fails (parseTerm (limits 1 64 64) (cursor [222])) .badTag)
-- Term-unknown-223
#eval (fails (parseTerm (limits 1 64 64) (cursor [223])) .badTag)
-- Term-unknown-224
#eval (fails (parseTerm (limits 1 64 64) (cursor [224])) .badTag)
-- Term-unknown-225
#eval (fails (parseTerm (limits 1 64 64) (cursor [225])) .badTag)
-- Term-unknown-226
#eval (fails (parseTerm (limits 1 64 64) (cursor [226])) .badTag)
-- Term-unknown-227
#eval (fails (parseTerm (limits 1 64 64) (cursor [227])) .badTag)
-- Term-unknown-228
#eval (fails (parseTerm (limits 1 64 64) (cursor [228])) .badTag)
-- Term-unknown-229
#eval (fails (parseTerm (limits 1 64 64) (cursor [229])) .badTag)
-- Term-unknown-230
#eval (fails (parseTerm (limits 1 64 64) (cursor [230])) .badTag)
-- Term-unknown-231
#eval (fails (parseTerm (limits 1 64 64) (cursor [231])) .badTag)
-- Term-unknown-232
#eval (fails (parseTerm (limits 1 64 64) (cursor [232])) .badTag)
-- Term-unknown-233
#eval (fails (parseTerm (limits 1 64 64) (cursor [233])) .badTag)
-- Term-unknown-234
#eval (fails (parseTerm (limits 1 64 64) (cursor [234])) .badTag)
-- Term-unknown-235
#eval (fails (parseTerm (limits 1 64 64) (cursor [235])) .badTag)
-- Term-unknown-236
#eval (fails (parseTerm (limits 1 64 64) (cursor [236])) .badTag)
-- Term-unknown-237
#eval (fails (parseTerm (limits 1 64 64) (cursor [237])) .badTag)
-- Term-unknown-238
#eval (fails (parseTerm (limits 1 64 64) (cursor [238])) .badTag)
-- Term-unknown-239
#eval (fails (parseTerm (limits 1 64 64) (cursor [239])) .badTag)
-- Term-unknown-240
#eval (fails (parseTerm (limits 1 64 64) (cursor [240])) .badTag)
-- Term-unknown-241
#eval (fails (parseTerm (limits 1 64 64) (cursor [241])) .badTag)
-- Term-unknown-242
#eval (fails (parseTerm (limits 1 64 64) (cursor [242])) .badTag)
-- Term-unknown-243
#eval (fails (parseTerm (limits 1 64 64) (cursor [243])) .badTag)
-- Term-unknown-244
#eval (fails (parseTerm (limits 1 64 64) (cursor [244])) .badTag)
-- Term-unknown-245
#eval (fails (parseTerm (limits 1 64 64) (cursor [245])) .badTag)
-- Term-unknown-246
#eval (fails (parseTerm (limits 1 64 64) (cursor [246])) .badTag)
-- Term-unknown-247
#eval (fails (parseTerm (limits 1 64 64) (cursor [247])) .badTag)
-- Term-unknown-248
#eval (fails (parseTerm (limits 1 64 64) (cursor [248])) .badTag)
-- Term-unknown-249
#eval (fails (parseTerm (limits 1 64 64) (cursor [249])) .badTag)
-- Term-unknown-250
#eval (fails (parseTerm (limits 1 64 64) (cursor [250])) .badTag)
-- Term-unknown-251
#eval (fails (parseTerm (limits 1 64 64) (cursor [251])) .badTag)
-- Term-unknown-252
#eval (fails (parseTerm (limits 1 64 64) (cursor [252])) .badTag)
-- Term-unknown-253
#eval (fails (parseTerm (limits 1 64 64) (cursor [253])) .badTag)
-- Term-unknown-254
#eval (fails (parseTerm (limits 1 64 64) (cursor [254])) .badTag)
-- Term-unknown-255
#eval (fails (parseTerm (limits 1 64 64) (cursor [255])) .badTag)
