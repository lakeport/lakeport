import LakeportDataCodec.Length
namespace Lakeport.DataCodec
open Lakeport.Signals

def readTag (input : Cursor) : Except Error (UInt8 × Cursor) :=
  match h : input.bytes with
  | [] => .error .truncated
  | byte::tail => .ok (byte,⟨tail,input.remaining-1,by have := input.exactRemaining; simp [h] at this; omega⟩)

theorem tag_roundtrip (tag : UInt8) (tail : Cursor) :
    readTag (prepend [tag] tail) = .ok (tag,tail) := by
  simp only [readTag,prepend,List.singleton_append]
  congr 2
  apply cursor_ext
  rfl

@[simp] theorem read_tag_prepend (tag : UInt8) (bytes : Bytes) (tail : Cursor) :
    readTag (prepend (tag::bytes) tail) = .ok (tag,prepend bytes tail) := by
  simp only [readTag,prepend,List.cons_append]
  congr 2
  apply cursor_ext
  rfl

theorem tag_converse (input tail : Cursor) (tag : UInt8)
    (done : readTag input = .ok (tag,tail)) : input = prepend [tag] tail := by
  unfold readTag at done
  split at done
  · contradiction
  · rename_i byte rest found
    cases done
    apply cursor_ext
    exact found

def codeBytes : DataCode → Bytes
  | .unit => [0] | .bool => [1] | .nat => [2] | .int => [3] | .string => [4] | .bytes => [5]
  | .prod a b => [6] ++ codeBytes a ++ codeBytes b
  | .sum a b => [7] ++ codeBytes a ++ codeBytes b
  | .list a => [8] ++ codeBytes a
  | .option a => [9] ++ codeBytes a
  | .handle a => [10] ++ codeBytes a
  | .named id => [11] ++ natBytes id

def codeInto : DataCode → Bytes → Bytes
  | .unit,tail => 0::tail | .bool,tail => 1::tail | .nat,tail => 2::tail
  | .int,tail => 3::tail | .string,tail => 4::tail | .bytes,tail => 5::tail
  | .prod a b,tail => 6 :: codeInto a (codeInto b tail)
  | .sum a b,tail => 7 :: codeInto a (codeInto b tail)
  | .list a,tail => 8 :: codeInto a tail
  | .option a,tail => 9 :: codeInto a tail
  | .handle a,tail => 10 :: codeInto a tail
  | .named id,tail => 11 :: (natBytes id ++ tail)

theorem code_into (code : DataCode) (tail : Bytes) : codeInto code tail = codeBytes code ++ tail := by
  induction code generalizing tail <;> simp_all [codeInto,codeBytes,List.append_assoc]

def codeSize : DataCode → Nat
  | .prod a b | .sum a b => 1 + codeSize a + codeSize b
  | .list a | .option a | .handle a => 1 + codeSize a
  | .named id => 5 + natWidth id
  | _ => 1

def codeWidth : DataCode → Nat
  | .prod a b | .sum a b => max (codeWidth a) (codeWidth b)
  | .list a | .option a | .handle a => codeWidth a
  | .named id => natWidth id
  | _ => 0

def readCode : Nat → Nat → Cursor → Except Error (DataCode × Cursor)
  | 0,_,_ => .error .tooDeep
  | depth+1,width,input => do
    let (tag,body) ← readTag input
    match tag.toNat with
    | 0 => pure (.unit,body)
    | 1 => pure (.bool,body)
    | 2 => pure (.nat,body)
    | 3 => pure (.int,body)
    | 4 => pure (.string,body)
    | 5 => pure (.bytes,body)
    | 6 => do
      let (a,rest) ← readCode depth width body
      let (b,tail) ← readCode depth width rest
      pure (.prod a b,tail)
    | 7 => do
      let (a,rest) ← readCode depth width body
      let (b,tail) ← readCode depth width rest
      pure (.sum a b,tail)
    | 8 => do
      let (a,tail) ← readCode depth width body
      pure (.list a,tail)
    | 9 => do
      let (a,tail) ← readCode depth width body
      pure (.option a,tail)
    | 10 => do
      let (a,tail) ← readCode depth width body
      pure (.handle a,tail)
    | 11 => do
      let (id,tail) ← readNat width body
      pure (.named id,tail)
    | _ => .error .badTag

theorem code_size (code : DataCode) : (codeBytes code).length = codeSize code := by
  induction code <;> simp_all [codeBytes,codeSize,nat_size,Nat.add_assoc] <;> omega
theorem code_width_size (code : DataCode) : codeWidth code ≤ codeSize code := by
  induction code <;> simp_all [codeWidth,codeSize] <;> omega

def encodeCode (limits : Limits) (code : DataCode) : Except Error Bytes :=
  if codeDepth code > limits.maxDepth then .error .tooDeep
  else if codeWidth code > limits.maxNatBytes then .error .natTooWide
  else if codeSize code > limits.maxBytes then .error .tooLarge
  else .ok (codeInto code [])

def parseCode (limits : Limits) (input : Cursor) : Except Error (DataCode × Cursor) :=
  if input.remaining > limits.maxBytes then .error .tooLarge
  else readCode limits.maxDepth limits.maxNatBytes input

theorem code_roundtrip (code : DataCode) (depth width : Nat) (tail : Cursor)
    (deep : codeDepth code ≤ depth) (wide : codeWidth code ≤ width) (range : codeWidth code < 2^32) :
    readCode depth width (prepend (codeBytes code) tail) = .ok (code,tail) := by
  induction code generalizing depth tail with
  | unit | bool | nat | int | string | bytes =>
    cases depth with
    | zero => simp [codeDepth] at deep
    | succ depth => simp [codeBytes,readCode,tag_roundtrip]
  | prod a b ia ib =>
    cases depth with
    | zero => simp [codeDepth] at deep
    | succ depth =>
      have da : codeDepth a ≤ depth := by simp [codeDepth] at deep; omega
      have db : codeDepth b ≤ depth := by simp [codeDepth] at deep; omega
      have wa : codeWidth a ≤ width := by simp [codeWidth] at wide; omega
      have wb : codeWidth b ≤ width := by simp [codeWidth] at wide; omega
      have ra : codeWidth a < 2^32 := by simp [codeWidth] at range; omega
      have rb : codeWidth b < 2^32 := by simp [codeWidth] at range; omega
      simp [codeBytes,prepend_append,readCode,tag_roundtrip,ia depth _ da wa ra,ib depth tail db wb rb]
  | sum a b ia ib =>
    cases depth with
    | zero => simp [codeDepth] at deep
    | succ depth =>
      have da : codeDepth a ≤ depth := by simp [codeDepth] at deep; omega
      have db : codeDepth b ≤ depth := by simp [codeDepth] at deep; omega
      have wa : codeWidth a ≤ width := by simp [codeWidth] at wide; omega
      have wb : codeWidth b ≤ width := by simp [codeWidth] at wide; omega
      have ra : codeWidth a < 2^32 := by simp [codeWidth] at range; omega
      have rb : codeWidth b < 2^32 := by simp [codeWidth] at range; omega
      simp [codeBytes,prepend_append,readCode,tag_roundtrip,ia depth _ da wa ra,ib depth tail db wb rb]
  | list a ih | option a ih | handle a ih =>
    cases depth with
    | zero => simp [codeDepth] at deep
    | succ depth =>
      have da : codeDepth a ≤ depth := by simp_all [codeDepth]; omega
      have wa : codeWidth a ≤ width := wide
      have ra : codeWidth a < 2^32 := range
      simp [codeBytes,prepend_append,readCode,tag_roundtrip,ih depth tail da wa ra]
  | named id =>
    cases depth with
    | zero => simp [codeDepth] at deep
    | succ depth =>
      simp [codeBytes,prepend_append,readCode,tag_roundtrip,nat_roundtrip id tail width range wide]
theorem code_converse (depth width : Nat) (input tail : Cursor) (code : DataCode)
    (done : readCode depth width input = .ok (code,tail)) :
    codeDepth code ≤ depth ∧ codeWidth code ≤ width ∧ codeWidth code < 2^32 ∧
      input = prepend (codeBytes code) tail := by
  induction depth generalizing input tail code with
  | zero => contradiction
  | succ depth ih =>
    simp only [readCode] at done
    obtain ⟨⟨tag,body⟩,tagged,more⟩ := (except_bind_ok _ _ _).mp done
    split at more
    next tagValue =>
      cases more
      have tagSame : tag = 0 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [codeDepth],by simp [codeWidth],by simp [codeWidth],?_⟩
      simpa [codeBytes,tagSame] using tag_converse input body tag tagged
    next tagValue =>
      cases more
      have tagSame : tag = 1 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [codeDepth],by simp [codeWidth],by simp [codeWidth],?_⟩
      simpa [codeBytes,tagSame] using tag_converse input body tag tagged
    next tagValue =>
      cases more
      have tagSame : tag = 2 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [codeDepth],by simp [codeWidth],by simp [codeWidth],?_⟩
      simpa [codeBytes,tagSame] using tag_converse input body tag tagged
    next tagValue =>
      cases more
      have tagSame : tag = 3 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [codeDepth],by simp [codeWidth],by simp [codeWidth],?_⟩
      simpa [codeBytes,tagSame] using tag_converse input body tag tagged
    next tagValue =>
      cases more
      have tagSame : tag = 4 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [codeDepth],by simp [codeWidth],by simp [codeWidth],?_⟩
      simpa [codeBytes,tagSame] using tag_converse input body tag tagged
    next tagValue =>
      cases more
      have tagSame : tag = 5 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [codeDepth],by simp [codeWidth],by simp [codeWidth],?_⟩
      simpa [codeBytes,tagSame] using tag_converse input body tag tagged
    next tagValue =>
      obtain ⟨⟨a,rest⟩,first,more⟩ := (except_bind_ok _ _ _).mp more
      obtain ⟨⟨b,finish⟩,second,ret⟩ := (except_bind_ok _ _ _).mp more
      cases ret
      obtain ⟨da,wa,ra,pa⟩ := ih body rest a first
      obtain ⟨db,wb,rb,pb⟩ := ih rest finish b second
      have tagSame : tag = 6 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [codeDepth]; omega,by simp [codeWidth]; omega,by simp [codeWidth]; omega,?_⟩
      rw [tag_converse input body tag tagged,pa,pb,tagSame]
      simp only [← prepend_append,codeBytes,List.singleton_append,List.cons_append,List.nil_append,List.append_assoc]
    next tagValue =>
      obtain ⟨⟨a,rest⟩,first,more⟩ := (except_bind_ok _ _ _).mp more
      obtain ⟨⟨b,finish⟩,second,ret⟩ := (except_bind_ok _ _ _).mp more
      cases ret
      obtain ⟨da,wa,ra,pa⟩ := ih body rest a first
      obtain ⟨db,wb,rb,pb⟩ := ih rest finish b second
      have tagSame : tag = 7 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [codeDepth]; omega,by simp [codeWidth]; omega,by simp [codeWidth]; omega,?_⟩
      rw [tag_converse input body tag tagged,pa,pb,tagSame]
      simp only [← prepend_append,codeBytes,List.singleton_append,List.cons_append,List.nil_append,List.append_assoc]
    next tagValue =>
      obtain ⟨⟨a,finish⟩,parsed,ret⟩ := (except_bind_ok _ _ _).mp more
      cases ret
      obtain ⟨da,wa,ra,pa⟩ := ih body finish a parsed
      have tagSame : tag = 8 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [codeDepth]; omega,wa,ra,?_⟩
      rw [tag_converse input body tag tagged,pa,tagSame]
      simp only [← prepend_append,codeBytes,List.singleton_append,List.cons_append,List.nil_append,List.append_assoc]
    next tagValue =>
      obtain ⟨⟨a,finish⟩,parsed,ret⟩ := (except_bind_ok _ _ _).mp more
      cases ret
      obtain ⟨da,wa,ra,pa⟩ := ih body finish a parsed
      have tagSame : tag = 9 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [codeDepth]; omega,wa,ra,?_⟩
      rw [tag_converse input body tag tagged,pa,tagSame]
      simp only [← prepend_append,codeBytes,List.singleton_append,List.cons_append,List.nil_append,List.append_assoc]
    next tagValue =>
      obtain ⟨⟨a,finish⟩,parsed,ret⟩ := (except_bind_ok _ _ _).mp more
      cases ret
      obtain ⟨da,wa,ra,pa⟩ := ih body finish a parsed
      have tagSame : tag = 10 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [codeDepth]; omega,wa,ra,?_⟩
      rw [tag_converse input body tag tagged,pa,tagSame]
      simp only [← prepend_append,codeBytes,List.singleton_append,List.cons_append,List.nil_append,List.append_assoc]
    next tagValue =>
      obtain ⟨⟨id,finish⟩,parsed,ret⟩ := (except_bind_ok _ _ _).mp more
      cases ret
      obtain ⟨range,bound,image⟩ := nat_converse width body finish id parsed
      have tagSame : tag = 11 := UInt8.toNat_inj.mp tagValue
      refine ⟨by simp [codeDepth],bound,range,?_⟩
      rw [tag_converse input body tag tagged,image,tagSame]
      simp only [← prepend_append,codeBytes,List.singleton_append,List.cons_append,List.nil_append,List.append_assoc]
    next => contradiction
theorem encode_code_image (limits : Limits) (code : DataCode) (bytes : Bytes) :
    encodeCode limits code = .ok bytes ↔
      codeDepth code ≤ limits.maxDepth ∧ codeWidth code ≤ limits.maxNatBytes ∧
      codeSize code ≤ limits.maxBytes ∧ bytes = codeBytes code := by
  constructor
  · intro done
    unfold encodeCode at done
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
          exact ⟨by omega,by omega,by omega,by simp [code_into]⟩
  · rintro ⟨deep,wide,size,image⟩
    have dg : ¬ codeDepth code > limits.maxDepth := by omega
    have wg : ¬ codeWidth code > limits.maxNatBytes := by omega
    have sg : ¬ codeSize code > limits.maxBytes := by omega
    simp [encodeCode,dg,wg,sg,code_into,image]

theorem parse_code_laws (limits : Limits) (input tail : Cursor) (code : DataCode)
    (done : parseCode limits input = .ok (code,tail)) :
    codeDepth code ≤ limits.maxDepth ∧ codeWidth code ≤ limits.maxNatBytes ∧
      codeSize code ≤ limits.maxBytes ∧ input = prepend (codeBytes code) tail ∧
      input.remaining = codeSize code + tail.remaining := by
  unfold parseCode at done
  split at done
  · contradiction
  · rename_i cap
    obtain ⟨deep,wide,_,image⟩ := code_converse limits.maxDepth limits.maxNatBytes input tail code done
    have count := congrArg Cursor.remaining image
    simp only [prepend,code_size] at count
    exact ⟨deep,wide,by omega,image,count⟩

theorem encoded_code_prefix (limits : Limits) (code : DataCode) (bytes : Bytes) (tail : Cursor)
    (done : encodeCode limits code = .ok bytes) (cap : bytes.length + tail.remaining ≤ limits.maxBytes) :
    parseCode limits (prepend bytes tail) = .ok (code,tail) := by
  obtain ⟨deep,wide,size,rfl⟩ := (encode_code_image limits code bytes).mp done
  have widthSize := code_width_size code
  have global := limits.bytesBound
  have range : codeWidth code < 2^32 := by omega
  have enough : ¬ (prepend (codeBytes code) tail).remaining > limits.maxBytes := by
    simp only [prepend] at *
    omega
  simp only [parseCode,if_neg enough]
  exact code_roundtrip code limits.maxDepth limits.maxNatBytes tail deep wide range
theorem encode_code_size (limits : Limits) (code : DataCode) (bytes : Bytes)
    (done : encodeCode limits code = .ok bytes) :
    bytes.length = codeSize code ∧ bytes.length ≤ limits.maxBytes := by
  obtain ⟨_,_,size,rfl⟩ := (encode_code_image limits code bytes).mp done
  exact ⟨code_size code,by simpa only [code_size] using size⟩
end Lakeport.DataCodec
