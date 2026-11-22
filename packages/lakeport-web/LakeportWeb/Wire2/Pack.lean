import LakeportWeb.Wire.Raw
namespace Lakeport.Web.Wire2.Pack
open Wire.Raw

inductive Error where
  | outOfRange | wrongCount | nonzeroPadding
  deriving Repr, DecidableEq

/-- Raw finite image: arbitrary inhabitants still require count/padding checks. -/
structure Image where
  byteLength : UInt32
  words : List UInt32
  deriving Repr, DecidableEq

def checkedNat (n : Nat) : Except Error UInt32 :=
  if n < 2^32 then .ok n.toUInt32 else .error .outOfRange

def wordCount (n : Nat) : Nat := (n+3)/4

def words : Bytes → List UInt32
  | [] => []
  | [a] => [word32 a 0 0 0]
  | [a,b] => [word32 a b 0 0]
  | [a,b,c] => [word32 a b c 0]
  | a::b::c::d::rest => word32 a b c d :: words rest

/-- Bounded-stack implementation preserving exact little-endian packing. -/
def wordsRev : Bytes → List UInt32 → List UInt32
  | [], acc => acc.reverse
  | [a], acc => (word32 a 0 0 0 :: acc).reverse
  | [a,b], acc => (word32 a b 0 0 :: acc).reverse
  | [a,b,c], acc => (word32 a b c 0 :: acc).reverse
  | a::b::c::d::rest, acc => wordsRev rest (word32 a b c d :: acc)

theorem wordsRev_eq (bytes : Bytes) (acc : List UInt32) :
    wordsRev bytes acc = acc.reverse ++ words bytes := by
  induction bytes using words.induct generalizing acc with
  | case1 => simp [wordsRev, words]
  | case2 a => simp [wordsRev, words]
  | case3 a b => simp [wordsRev, words]
  | case4 a b c => simp [wordsRev, words]
  | case5 a b c d rest ih => simp [wordsRev, words, ih, List.append_assoc]

def wordsTR (bytes : Bytes) : List UInt32 := wordsRev bytes []
@[csimp] theorem words_eq_TR : words = wordsTR := by
  funext bytes
  simp [wordsTR, wordsRev_eq]

def encode (bytes : Bytes) : Except Error Image := do
  let length ← checkedNat bytes.length
  pure ⟨length,words bytes⟩

/-- Count is checked before flatten/take; zero padding follows exact count. -/
def decode (image : Image) : Except Error Bytes :=
  if image.words.length ≠ wordCount image.byteLength.toNat then .error .wrongCount
  else
    let bytes := image.words.flatMap put32
    if bytes.drop image.byteLength.toNat ≠ List.replicate (bytes.length-image.byteLength.toNat) 0 then
      .error .nonzeroPadding
    else .ok (bytes.take image.byteLength.toNat)

theorem checkedNat_exact (n : Nat) (word : UInt32) (done : checkedNat n = .ok word) :
    word.toNat = n := by
  unfold checkedNat at done
  split at done
  · rename_i bound
    cases done
    exact Wire.Raw.nat_toUInt32_round n bound
  · contradiction

theorem checkedNat_range (n : Nat) : checkedNat n = .error .outOfRange ↔ 2^32 ≤ n := by
  simp [checkedNat]

theorem words_count (bytes : Bytes) : (words bytes).length = wordCount bytes.length := by
  induction bytes using words.induct with
  | case1 => rfl
  | case2 a => simp [words,wordCount]
  | case3 a b => simp [words,wordCount]
  | case4 a b c => simp [words,wordCount]
  | case5 a b c d rest ih =>
      simp only [words,List.length_cons] at *
      unfold wordCount at *
      omega

theorem words_image (bytes : Bytes) :
    (words bytes).flatMap put32 = bytes ++ List.replicate (4*wordCount bytes.length-bytes.length) 0 := by
  induction bytes using words.induct with
  | case1 => rfl
  | case2 a => simp [words,put32_read32,wordCount]
  | case3 a b => simp [words,put32_read32,wordCount]
  | case4 a b c => simp [words,put32_read32,wordCount]
  | case5 a b c d rest ih =>
      simp only [words,List.flatMap_cons,put32_read32,ih,List.length_cons]
      have same : 4*wordCount (rest.length+1+1+1+1)-(rest.length+1+1+1+1) =
          4*wordCount rest.length-rest.length := by unfold wordCount; omega
      rw [same]
      rfl

theorem encode_length (bytes : Bytes) (image : Image) (done : encode bytes = .ok image) :
    image.byteLength.toNat = bytes.length ∧ image.words.length = wordCount bytes.length := by
  unfold encode at done
  cases checked : checkedNat bytes.length with
  | error error => simp [checked,bind,Except.bind,Except.map] at done
  | ok length =>
      simp only [checked,bind,Except.bind,Except.map] at done
      cases done
      exact ⟨checkedNat_exact _ _ checked,words_count bytes⟩

theorem checkedNat_word (word : UInt32) : checkedNat word.toNat = .ok word := by
  simp only [checkedNat,if_pos (UInt32.toNat_lt word),Nat.toUInt32,UInt32.ofNat_toNat]

theorem encode_productive (bytes : Bytes) (bound : bytes.length < 2^32) :
    encode bytes = .ok ⟨bytes.length.toUInt32,words bytes⟩ := by
  simp [encode,checkedNat,bound,bind,Except.bind] <;> rfl

theorem decode_not_outOfRange (image : Image) : decode image ≠ .error .outOfRange := by
  unfold decode
  split
  · simp
  · dsimp only
    split <;> simp

theorem decode_image (image : Image) (bytes : Bytes) (done : decode image = .ok bytes) :
    image.words.length = wordCount image.byteLength.toNat ∧
    (image.words.flatMap put32).drop image.byteLength.toNat =
      List.replicate ((image.words.flatMap put32).length-image.byteLength.toNat) 0 ∧
    bytes = (image.words.flatMap put32).take image.byteLength.toNat ∧
    bytes.length = image.byteLength.toNat := by
  unfold decode at done
  split at done
  · contradiction
  · rename_i count
    dsimp only at done
    split at done
    · contradiction
    · rename_i padding
      cases done
      have exactCount : image.words.length = wordCount image.byteLength.toNat := by simpa using count
      refine ⟨exactCount,by simpa using padding,rfl,?_⟩
      simp only [List.length_take,Wire.Raw.words_length,exactCount]
      unfold wordCount
      omega

theorem decode_encode (bytes : Bytes) (image : Image) (done : encode bytes = .ok image) :
    decode image = .ok bytes := by
  unfold encode at done
  cases checked : checkedNat bytes.length with
  | error error => simp [checked,bind,Except.bind] at done
  | ok length =>
      simp only [checked,bind,Except.bind] at done
      cases done
      have exactLength := checkedNat_exact _ _ checked
      simp [decode,exactLength,words_count,words_image]

theorem flat_words_injective (left right : List UInt32)
    (same : left.flatMap put32 = right.flatMap put32) : left = right := by
  have size := congrArg List.length same
  simp only [Wire.Raw.words_length] at size
  have equalLength : left.length = right.length := by omega
  have a := Wire.Raw.readWords_encode left []
  have b := Wire.Raw.readWords_encode right []
  simp only [List.append_nil] at a b
  rw [← equalLength] at b
  have equal := a.symm.trans ((congrArg (Wire.Raw.readWords left.length) same).trans b)
  exact congrArg Prod.fst (Option.some.inj equal)

theorem encode_decode (image : Image) (bytes : Bytes) (done : decode image = .ok bytes) :
    encode bytes = .ok image := by
  obtain ⟨count,padding,shape,size⟩ := decode_image image bytes done
  have rawSize : (image.words.flatMap put32).length = 4*wordCount image.byteLength.toNat := by
    rw [Wire.Raw.words_length,count]
  have padSize : 4*wordCount bytes.length-bytes.length =
      (image.words.flatMap put32).length-image.byteLength.toNat := by rw [size,rawSize]
  have flat : (words bytes).flatMap put32 = image.words.flatMap put32 := by
    rw [words_image,padSize,← padding,shape]
    exact List.take_append_drop _ _
  have sameWords := flat_words_injective _ _ flat
  have narrow : checkedNat bytes.length = .ok image.byteLength := by rw [size]; exact checkedNat_word _
  simp [encode,narrow,sameWords,bind,Except.bind] <;> rfl

theorem decode_size (image : Image) (bytes : Bytes) (done : decode image = .ok bytes) :
    bytes.length = image.byteLength.toNat ∧ bytes.length < 2^32 := by
  have size := (decode_image image bytes done).2.2.2
  exact ⟨size,size ▸ UInt32.toNat_lt image.byteLength⟩
end Lakeport.Web.Wire2.Pack
