import LakeportDataCodec.Handle
namespace Lakeport.DataCodec
open Lakeport.Signals

def termBytes : Term → Bytes
  | .unit => [0]
  | .bool false => [1] | .bool true => [2]
  | .nat n => [3] ++ natBytes n
  | .int (.ofNat n) => [4] ++ natBytes n
  | .int (.negSucc n) => [5] ++ natBytes n
  | .string s => [6] ++ stringBytes s
  | .bytes bytes => [7] ++ blobBytes bytes
  | .pair a b => [8] ++ termBytes a ++ termBytes b
  | .left a => [9] ++ termBytes a | .right a => [10] ++ termBytes a
  | .nil => [11]
  | .cons a b => [12] ++ termBytes a ++ termBytes b
  | .none => [13] | .some a => [14] ++ termBytes a
  | .handle h => [15] ++ handleBytes h
  | .ctor id tag a => [16] ++ natBytes id ++ natBytes tag ++ termBytes a

def termInto : Term → Bytes → Bytes
  | .unit,tail => 0::tail | .bool false,tail => 1::tail | .bool true,tail => 2::tail
  | .nat n,tail => 3 :: (natBytes n ++ tail)
  | .int (.ofNat n),tail => 4 :: (natBytes n ++ tail)
  | .int (.negSucc n),tail => 5 :: (natBytes n ++ tail)
  | .string s,tail => 6 :: (stringBytes s ++ tail)
  | .bytes bytes,tail => 7 :: (blobBytes bytes ++ tail)
  | .pair a b,tail => 8 :: termInto a (termInto b tail)
  | .left a,tail => 9 :: termInto a tail | .right a,tail => 10 :: termInto a tail
  | .nil,tail => 11::tail
  | .cons a b,tail => 12 :: termInto a (termInto b tail)
  | .none,tail => 13::tail | .some a,tail => 14 :: termInto a tail
  | .handle h,tail => 15 :: handleInto h tail
  | .ctor id tag a,tail => 16 :: (natBytes id ++ (natBytes tag ++ termInto a tail))

theorem term_into (term : Term) (tail : Bytes) : termInto term tail = termBytes term ++ tail := by
  induction term generalizing tail <;> (try simp_all [termInto,termBytes,handle_into,List.append_assoc])
  case bool value => cases value <;> rfl
  case int value => cases value <;> simp [termInto,termBytes,List.append_assoc]

def termSize : Term → Nat
  | .nat n | .int (.ofNat n) | .int (.negSucc n) => 5 + natWidth n
  | .string s => 5 + s.utf8ByteSize
  | .bytes bytes => 5 + bytes.length
  | .pair a b | .cons a b => 1 + termSize a + termSize b
  | .left a | .right a | .some a => 1 + termSize a
  | .handle h => 1 + handleSize h
  | .ctor id tag a => 9 + natWidth id + natWidth tag + termSize a
  | _ => 1

def termWidth : Term → Nat
  | .nat n | .int (.ofNat n) | .int (.negSucc n) => natWidth n
  | .pair a b | .cons a b => max (termWidth a) (termWidth b)
  | .left a | .right a | .some a => termWidth a
  | .handle h => handleWidth h
  | .ctor id tag a => max (natWidth id) (max (natWidth tag) (termWidth a))
  | _ => 0

def termSpan : Term → Nat
  | .string s => s.utf8ByteSize
  | .bytes bytes => bytes.length
  | .pair a b | .cons a b => max (termSpan a) (termSpan b)
  | .left a | .right a | .some a | .ctor _ _ a => termSpan a
  | _ => 0

def readTerm : Nat → Nat → Nat → Cursor → Except Error (Term × Cursor)
  | 0,_,_,_ => .error .tooDeep
  | depth+1,width,cap,input => do
    let (tag,body) ← readTag input
    match tag.toNat with
    | 0 => pure (.unit,body)
    | 1 => pure (.bool false,body)
    | 2 => pure (.bool true,body)
    | 3 => do let (n,tail) ← readNat width body; pure (.nat n,tail)
    | 4 => do let (n,tail) ← readNat width body; pure (.int (.ofNat n),tail)
    | 5 => do let (n,tail) ← readNat width body; pure (.int (.negSucc n),tail)
    | 6 => do let (s,tail) ← readString cap body; pure (.string s,tail)
    | 7 => do let (bytes,tail) ← readBlob cap .tooLarge body; pure (.bytes bytes,tail)
    | 8 => do
      let (a,rest) ← readTerm depth width cap body
      let (b,tail) ← readTerm depth width cap rest
      pure (.pair a b,tail)
    | 9 => do let (a,tail) ← readTerm depth width cap body; pure (.left a,tail)
    | 10 => do let (a,tail) ← readTerm depth width cap body; pure (.right a,tail)
    | 11 => pure (.nil,body)
    | 12 => do
      let (a,rest) ← readTerm depth width cap body
      let (b,tail) ← readTerm depth width cap rest
      pure (.cons a b,tail)
    | 13 => pure (.none,body)
    | 14 => do let (a,tail) ← readTerm depth width cap body; pure (.some a,tail)
    | 15 => do let (h,tail) ← readHandle depth width body; pure (.handle h,tail)
    | 16 => do
      let (id,s1) ← readNat width body
      let (tag,s2) ← readNat width s1
      let (a,tail) ← readTerm depth width cap s2
      pure (.ctor id tag a,tail)
    | _ => .error .badTag

def encodeTerm (limits : Limits) (term : Term) : Except Error Bytes :=
  if termDepth term > limits.maxDepth then .error .tooDeep
  else if termWidth term > limits.maxNatBytes then .error .natTooWide
  else if termSize term > limits.maxBytes then .error .tooLarge
  else .ok (termInto term [])
def parseTerm (limits : Limits) (input : Cursor) : Except Error (Term × Cursor) :=
  if input.remaining > limits.maxBytes then .error .tooLarge
  else readTerm limits.maxDepth limits.maxNatBytes limits.maxBytes input

theorem term_size (term : Term) : (termBytes term).length = termSize term := by
  induction term <;> (try simp_all [termBytes,termSize,nat_size,string_size,blob_size,handle_size,Nat.add_assoc]) <;> try omega
  case bool value => cases value <;> rfl
  case int value => cases value <;> simp [termBytes,termSize,nat_size] <;> omega
theorem term_width_size (term : Term) : termWidth term ≤ termSize term := by
  induction term <;> (try simp_all [termWidth,termSize]) <;> try omega
  case int value => cases value <;> simp [termWidth,termSize]
  case handle h => have bound := handle_width_size h; omega
theorem term_span_size (term : Term) : termSpan term ≤ termSize term := by
  induction term <;> (try simp_all [termSpan,termSize]) <;> omega
theorem term_roundtrip (term : Term) (depth width cap : Nat) (tail : Cursor)
    (deep : termDepth term ≤ depth) (wide : termWidth term ≤ width) (range : termWidth term < 2^32)
    (span : termSpan term ≤ cap) (spanRange : termSpan term < 2^32) :
    readTerm depth width cap (prepend (termBytes term) tail) = .ok (term,tail) := by
  induction term generalizing depth tail with
  | unit | nil | none =>
    cases depth with
    | zero => simp [termDepth] at deep
    | succ depth => simp [termBytes,readTerm,tag_roundtrip]
  | bool value =>
    cases depth with
    | zero => simp [termDepth] at deep
    | succ depth => cases value <;> simp [termBytes,readTerm,tag_roundtrip]
  | nat n =>
    cases depth with
    | zero => simp [termDepth] at deep
    | succ depth => simp [termBytes,readTerm,prepend_append,tag_roundtrip,nat_roundtrip n tail width range wide]
  | int value =>
    cases depth with
    | zero => simp [termDepth] at deep
    | succ depth =>
      cases value with
      | ofNat n => simp [termBytes,readTerm,prepend_append,tag_roundtrip,nat_roundtrip n tail width range wide]
      | negSucc n => simp [termBytes,readTerm,prepend_append,tag_roundtrip,nat_roundtrip n tail width range wide]
  | string value =>
    cases depth with
    | zero => simp [termDepth] at deep
    | succ depth => simp [termBytes,readTerm,prepend_append,tag_roundtrip,string_roundtrip value tail cap spanRange span]
  | bytes value =>
    cases depth with
    | zero => simp [termDepth] at deep
    | succ depth => simp [termBytes,readTerm,prepend_append,tag_roundtrip,blob_roundtrip value tail cap .tooLarge spanRange span]
  | pair a b ia ib =>
    cases depth with
    | zero => simp [termDepth] at deep
    | succ depth =>
      simp only [termDepth,termWidth,termSpan] at deep wide range span spanRange
      have first := ia depth (prepend (termBytes b) tail) (by omega) (by omega) (by omega) (by omega) (by omega)
      have second := ib depth tail (by omega) (by omega) (by omega) (by omega) (by omega)
      simp [termBytes,prepend_append,readTerm,tag_roundtrip,first,second]
  | cons a b ia ib =>
    cases depth with
    | zero => simp [termDepth] at deep
    | succ depth =>
      simp only [termDepth,termWidth,termSpan] at deep wide range span spanRange
      have first := ia depth (prepend (termBytes b) tail) (by omega) (by omega) (by omega) (by omega) (by omega)
      have second := ib depth tail (by omega) (by omega) (by omega) (by omega) (by omega)
      simp [termBytes,prepend_append,readTerm,tag_roundtrip,first,second]
  | left a ih =>
    cases depth with
    | zero => simp [termDepth] at deep
    | succ depth =>
      have result := ih depth tail (by simp [termDepth] at deep; omega) wide range span spanRange
      simp [termBytes,prepend_append,readTerm,tag_roundtrip,result]
  | right a ih =>
    cases depth with
    | zero => simp [termDepth] at deep
    | succ depth =>
      have result := ih depth tail (by simp [termDepth] at deep; omega) wide range span spanRange
      simp [termBytes,prepend_append,readTerm,tag_roundtrip,result]
  | some a ih =>
    cases depth with
    | zero => simp [termDepth] at deep
    | succ depth =>
      have result := ih depth tail (by simp [termDepth] at deep; omega) wide range span spanRange
      simp [termBytes,prepend_append,readTerm,tag_roundtrip,result]
  | handle h =>
    cases depth with
    | zero => simp [termDepth] at deep
    | succ depth =>
      have hdeep : codeDepth h.outputCode ≤ depth := by simp [termDepth] at deep; omega
      simp [termBytes,prepend_append,readTerm,tag_roundtrip,handle_roundtrip h depth width tail hdeep wide range]
  | ctor id tag a ih =>
    cases depth with
    | zero => simp [termDepth] at deep
    | succ depth =>
      simp only [termWidth] at wide range
      have wi : natWidth id ≤ width := by omega
      have wt : natWidth tag ≤ width := by omega
      have ri : natWidth id < 2^32 := by omega
      have rt : natWidth tag < 2^32 := by omega
      have result := ih depth tail (by simp [termDepth] at deep; omega) (by omega) (by omega) span spanRange
      simp [termBytes,prepend_append,readTerm,tag_roundtrip,nat_roundtrip _ _ width ri wi,
        nat_roundtrip _ _ width rt wt,result]
theorem term_converse (depth width cap : Nat) (input tail : Cursor) (term : Term)
    (done : readTerm depth width cap input = .ok (term,tail)) :
    termDepth term ≤ depth ∧ termWidth term ≤ width ∧ termWidth term < 2^32 ∧
      termSpan term ≤ cap ∧ termSpan term < 2^32 ∧ input = prepend (termBytes term) tail := by
  induction depth generalizing input tail term with
  | zero => contradiction
  | succ depth ih =>
    simp only [readTerm] at done
    obtain ⟨⟨tag,body⟩,tagged,more⟩ := (except_bind_ok _ _ _).mp done
    split at more
    next tagValue =>
      cases more
      have tagSame : tag = 0 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [termDepth],by simp [termWidth],by simp [termWidth],by simp [termSpan],by simp [termSpan],?_⟩
      simpa [termBytes,tagSame] using tag_converse input body tag tagged
    next tagValue =>
      cases more
      have tagSame : tag = 1 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [termDepth],by simp [termWidth],by simp [termWidth],by simp [termSpan],by simp [termSpan],?_⟩
      simpa [termBytes,tagSame] using tag_converse input body tag tagged
    next tagValue =>
      cases more
      have tagSame : tag = 2 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [termDepth],by simp [termWidth],by simp [termWidth],by simp [termSpan],by simp [termSpan],?_⟩
      simpa [termBytes,tagSame] using tag_converse input body tag tagged
    next tagValue =>
      obtain ⟨⟨n,finish⟩,parsed,ret⟩ := (except_bind_ok _ _ _).mp more
      cases ret
      obtain ⟨r,w,image⟩ := nat_converse width body finish n parsed
      have tagSame : tag = 3 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [termDepth],w,r,by simp [termSpan],by simp [termSpan],?_⟩
      rw [tag_converse input body tag tagged,image,tagSame]
      simp only [← prepend_append,termBytes,List.singleton_append,List.cons_append,List.nil_append,List.append_assoc]
    next tagValue =>
      obtain ⟨⟨n,finish⟩,parsed,ret⟩ := (except_bind_ok _ _ _).mp more
      cases ret
      obtain ⟨r,w,image⟩ := nat_converse width body finish n parsed
      have tagSame : tag = 4 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [termDepth],w,r,by simp [termSpan],by simp [termSpan],?_⟩
      rw [tag_converse input body tag tagged,image,tagSame]
      simp only [← prepend_append,termBytes,List.singleton_append,List.cons_append,List.nil_append,List.append_assoc]
    next tagValue =>
      obtain ⟨⟨n,finish⟩,parsed,ret⟩ := (except_bind_ok _ _ _).mp more
      cases ret
      obtain ⟨r,w,image⟩ := nat_converse width body finish n parsed
      have tagSame : tag = 5 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [termDepth],w,r,by simp [termSpan],by simp [termSpan],?_⟩
      rw [tag_converse input body tag tagged,image,tagSame]
      simp only [← prepend_append,termBytes,List.singleton_append,List.cons_append,List.nil_append,List.append_assoc]
    next tagValue =>
      obtain ⟨⟨value,finish⟩,parsed,ret⟩ := (except_bind_ok _ _ _).mp more
      cases ret
      obtain ⟨r,bound,image⟩ := string_converse cap body finish value parsed
      have tagSame : tag = 6 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [termDepth],by simp [termWidth],by simp [termWidth],bound,r,?_⟩
      rw [tag_converse input body tag tagged,image,tagSame]
      simp only [← prepend_append,termBytes,List.singleton_append,List.cons_append,List.nil_append,List.append_assoc]
    next tagValue =>
      obtain ⟨⟨value,finish⟩,parsed,ret⟩ := (except_bind_ok _ _ _).mp more
      cases ret
      obtain ⟨r,bound,image⟩ := blob_converse cap .tooLarge body finish value parsed
      have tagSame : tag = 7 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [termDepth],by simp [termWidth],by simp [termWidth],bound,r,?_⟩
      rw [tag_converse input body tag tagged,image,tagSame]
      simp only [← prepend_append,termBytes,List.singleton_append,List.cons_append,List.nil_append,List.append_assoc]
    next tagValue =>
      obtain ⟨⟨a,rest⟩,first,more⟩ := (except_bind_ok _ _ _).mp more
      obtain ⟨⟨b,finish⟩,second,ret⟩ := (except_bind_ok _ _ _).mp more
      cases ret
      obtain ⟨da,wa,ra,sa,sra,pa⟩ := ih body rest a first
      obtain ⟨db,wb,rb,sb,srb,pb⟩ := ih rest finish b second
      have tagSame : tag = 8 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [termDepth]; omega,by simp [termWidth]; omega,by simp [termWidth]; omega,
        by simp [termSpan]; omega,by simp [termSpan]; omega,?_⟩
      rw [tag_converse input body tag tagged,pa,pb,tagSame]
      simp only [← prepend_append,termBytes,List.singleton_append,List.cons_append,List.nil_append,List.append_assoc]
    next tagValue =>
      obtain ⟨⟨a,finish⟩,parsed,ret⟩ := (except_bind_ok _ _ _).mp more
      cases ret
      obtain ⟨da,wa,ra,sa,sra,pa⟩ := ih body finish a parsed
      have tagSame : tag = 9 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [termDepth]; omega,wa,ra,sa,sra,?_⟩
      rw [tag_converse input body tag tagged,pa,tagSame]
      simp only [← prepend_append,termBytes,List.singleton_append,List.cons_append,List.nil_append,List.append_assoc]
    next tagValue =>
      obtain ⟨⟨a,finish⟩,parsed,ret⟩ := (except_bind_ok _ _ _).mp more
      cases ret
      obtain ⟨da,wa,ra,sa,sra,pa⟩ := ih body finish a parsed
      have tagSame : tag = 10 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [termDepth]; omega,wa,ra,sa,sra,?_⟩
      rw [tag_converse input body tag tagged,pa,tagSame]
      simp only [← prepend_append,termBytes,List.singleton_append,List.cons_append,List.nil_append,List.append_assoc]
    next tagValue =>
      cases more
      have tagSame : tag = 11 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [termDepth],by simp [termWidth],by simp [termWidth],by simp [termSpan],by simp [termSpan],?_⟩
      simpa [termBytes,tagSame] using tag_converse input body tag tagged
    next tagValue =>
      obtain ⟨⟨a,rest⟩,first,more⟩ := (except_bind_ok _ _ _).mp more
      obtain ⟨⟨b,finish⟩,second,ret⟩ := (except_bind_ok _ _ _).mp more
      cases ret
      obtain ⟨da,wa,ra,sa,sra,pa⟩ := ih body rest a first
      obtain ⟨db,wb,rb,sb,srb,pb⟩ := ih rest finish b second
      have tagSame : tag = 12 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [termDepth]; omega,by simp [termWidth]; omega,by simp [termWidth]; omega,
        by simp [termSpan]; omega,by simp [termSpan]; omega,?_⟩
      rw [tag_converse input body tag tagged,pa,pb,tagSame]
      simp only [← prepend_append,termBytes,List.singleton_append,List.cons_append,List.nil_append,List.append_assoc]
    next tagValue =>
      cases more
      have tagSame : tag = 13 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [termDepth],by simp [termWidth],by simp [termWidth],by simp [termSpan],by simp [termSpan],?_⟩
      simpa [termBytes,tagSame] using tag_converse input body tag tagged
    next tagValue =>
      obtain ⟨⟨a,finish⟩,parsed,ret⟩ := (except_bind_ok _ _ _).mp more
      cases ret
      obtain ⟨da,wa,ra,sa,sra,pa⟩ := ih body finish a parsed
      have tagSame : tag = 14 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [termDepth]; omega,wa,ra,sa,sra,?_⟩
      rw [tag_converse input body tag tagged,pa,tagSame]
      simp only [← prepend_append,termBytes,List.singleton_append,List.cons_append,List.nil_append,List.append_assoc]
    next tagValue =>
      obtain ⟨⟨h,finish⟩,parsed,ret⟩ := (except_bind_ok _ _ _).mp more
      cases ret
      obtain ⟨dh,wh,rh,ph⟩ := handle_converse depth width body finish h parsed
      have tagSame : tag = 15 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [termDepth]; omega,wh,rh,by simp [termSpan],by simp [termSpan],?_⟩
      rw [tag_converse input body tag tagged,ph,tagSame]
      simp only [← prepend_append,termBytes,List.singleton_append,List.cons_append,List.nil_append,List.append_assoc]
    next tagValue =>
      obtain ⟨⟨id,s1⟩,pi,more⟩ := (except_bind_ok _ _ _).mp more
      obtain ⟨⟨ctag,s2⟩,pt,more⟩ := (except_bind_ok _ _ _).mp more
      obtain ⟨⟨a,finish⟩,pa,ret⟩ := (except_bind_ok _ _ _).mp more
      cases ret
      obtain ⟨ri,wi,ii⟩ := nat_converse width body s1 id pi
      obtain ⟨rt,wt,it⟩ := nat_converse width s1 s2 ctag pt
      obtain ⟨da,wa,ra,sa,sra,ia⟩ := ih s2 finish a pa
      have tagSame : tag = 16 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [termDepth]; omega,by simp [termWidth]; omega,by simp [termWidth]; omega,sa,sra,?_⟩
      rw [tag_converse input body tag tagged,ii,it,ia,tagSame]
      simp only [← prepend_append,termBytes,List.singleton_append,List.cons_append,List.nil_append,List.append_assoc]
    next => contradiction
theorem encode_term_image (limits : Limits) (term : Term) (bytes : Bytes) :
    encodeTerm limits term = .ok bytes ↔
      termDepth term ≤ limits.maxDepth ∧ termWidth term ≤ limits.maxNatBytes ∧
      termSize term ≤ limits.maxBytes ∧ bytes = termBytes term := by
  constructor
  · intro done
    unfold encodeTerm at done
    split at done
    · contradiction
    · rename_i deep
      split at done
      · contradiction
      · rename_i wide
        split at done
        · contradiction
        · rename_i size
          cases done
          exact ⟨by omega,by omega,by omega,by simp [term_into]⟩
  · rintro ⟨deep,wide,size,image⟩
    have dg : ¬ termDepth term > limits.maxDepth := by omega
    have wg : ¬ termWidth term > limits.maxNatBytes := by omega
    have sg : ¬ termSize term > limits.maxBytes := by omega
    simp [encodeTerm,dg,wg,sg,term_into,image]

theorem parse_term_laws (limits : Limits) (input tail : Cursor) (term : Term)
    (done : parseTerm limits input = .ok (term,tail)) :
    termDepth term ≤ limits.maxDepth ∧ termWidth term ≤ limits.maxNatBytes ∧
      termSize term ≤ limits.maxBytes ∧ input = prepend (termBytes term) tail ∧
      input.remaining = termSize term + tail.remaining := by
  unfold parseTerm at done
  split at done
  · contradiction
  · rename_i cap
    obtain ⟨deep,wide,_,_,_,image⟩ := term_converse limits.maxDepth limits.maxNatBytes limits.maxBytes input tail term done
    have count := congrArg Cursor.remaining image
    simp only [prepend,term_size] at count
    exact ⟨deep,wide,by omega,image,count⟩

theorem encoded_term_prefix (limits : Limits) (term : Term) (bytes : Bytes) (tail : Cursor)
    (done : encodeTerm limits term = .ok bytes) (cap : bytes.length + tail.remaining ≤ limits.maxBytes) :
    parseTerm limits (prepend bytes tail) = .ok (term,tail) := by
  obtain ⟨deep,wide,size,rfl⟩ := (encode_term_image limits term bytes).mp done
  have widthSize := term_width_size term
  have spanSize := term_span_size term
  have global := limits.bytesBound
  have range : termWidth term < 2^32 := by omega
  have spanRange : termSpan term < 2^32 := by omega
  have span : termSpan term ≤ limits.maxBytes := by omega
  have enough : ¬ (prepend (termBytes term) tail).remaining > limits.maxBytes := by
    simp only [prepend] at *
    omega
  simp only [parseTerm,if_neg enough]
  exact term_roundtrip term limits.maxDepth limits.maxNatBytes limits.maxBytes tail deep wide range span spanRange
theorem encode_term_size (limits : Limits) (term : Term) (bytes : Bytes)
    (done : encodeTerm limits term = .ok bytes) :
    bytes.length = termSize term ∧ bytes.length ≤ limits.maxBytes := by
  obtain ⟨_,_,size,rfl⟩ := (encode_term_image limits term bytes).mp done
  exact ⟨term_size term,by simpa only [term_size] using size⟩
end Lakeport.DataCodec
