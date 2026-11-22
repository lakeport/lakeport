import LakeportDataCodec.Term
namespace Lakeport.DataCodec
open Lakeport.Signals

def magic : Nat := 0x5444504c
def grammarVersion : Nat := 1

def payloadBytes (p : Payload) : Bytes :=
  u32Bytes magic ++ u32Bytes grammarVersion ++ natBytes p.moduleEpoch ++ codeBytes p.code ++ termBytes p.term

def payloadInto (p : Payload) (tail : Bytes) : Bytes :=
  u32Bytes magic ++ (u32Bytes grammarVersion ++ (natBytes p.moduleEpoch ++ codeInto p.code (termInto p.term tail)))
theorem payload_into (p : Payload) (tail : Bytes) : payloadInto p tail = payloadBytes p ++ tail := by
  simp [payloadInto,payloadBytes,code_into,term_into,List.append_assoc]

def payloadSize (p : Payload) : Nat := 12 + natWidth p.moduleEpoch + codeSize p.code + termSize p.term
def payloadDepth (p : Payload) : Nat := max (codeDepth p.code) (termDepth p.term)
def payloadWidth (p : Payload) : Nat := max (natWidth p.moduleEpoch) (max (codeWidth p.code) (termWidth p.term))
def Fits (limits : Limits) (p : Payload) : Prop :=
  payloadDepth p ≤ limits.maxDepth ∧ payloadWidth p ≤ limits.maxNatBytes ∧ payloadSize p ≤ limits.maxBytes

def encodePayload (limits : Limits) (p : Payload) : Except Error Bytes :=
  if payloadDepth p > limits.maxDepth then .error .tooDeep
  else if payloadWidth p > limits.maxNatBytes then .error .natTooWide
  else if payloadSize p > limits.maxBytes then .error .tooLarge
  else .ok (payloadInto p [])

def readPayload (limits : Limits) (input : Cursor) : Except Error Payload := do
  let (m,s1) ← readU32Cursor input
  if m ≠ magic then .error .badMagic else do
    let (v,s2) ← readU32Cursor s1
    if v ≠ grammarVersion then .error .badVersion else do
      let (epoch,s3) ← readNat limits.maxNatBytes s2
      let (code,s4) ← readCode limits.maxDepth limits.maxNatBytes s3
      let (term,tail) ← readTerm limits.maxDepth limits.maxNatBytes limits.maxBytes s4
      if tail.remaining ≠ 0 then .error .trailingBytes else
        pure ⟨epoch,code,term⟩

def decodePayload (limits : Limits) (bytes : Bytes) : Except Error Payload :=
  if bytes.length > limits.maxBytes then .error .tooLarge
  else readPayload limits (cursor bytes)

theorem payload_size (p : Payload) : (payloadBytes p).length = payloadSize p := by
  simp [payloadBytes,payloadSize,u32_size,nat_size,code_size,term_size,Nat.add_assoc] <;> omega
theorem payload_width_size (p : Payload) : payloadWidth p ≤ payloadSize p := by
  have c := code_width_size p.code
  have t := term_width_size p.term
  unfold payloadWidth payloadSize
  omega

theorem encode_payload_image (limits : Limits) (p : Payload) (bytes : Bytes) :
    encodePayload limits p = .ok bytes ↔ Fits limits p ∧ bytes = payloadBytes p := by
  constructor
  · intro done
    unfold encodePayload at done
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
          exact ⟨⟨by omega,by omega,by omega⟩,by simp [payload_into]⟩
  · rintro ⟨⟨deep,wide,size⟩,image⟩
    have dg : ¬ payloadDepth p > limits.maxDepth := by omega
    have wg : ¬ payloadWidth p > limits.maxNatBytes := by omega
    have sg : ¬ payloadSize p > limits.maxBytes := by omega
    simp [encodePayload,dg,wg,sg,payload_into,image]

theorem encode_payload_cap (limits : Limits) (p : Payload) (bytes : Bytes)
    (done : encodePayload limits p = .ok bytes) : bytes.length ≤ limits.maxBytes := by
  obtain ⟨fits,rfl⟩ := (encode_payload_image limits p bytes).mp done
  simpa [payload_size] using fits.2.2

@[simp] theorem cursor_empty_prepend (bytes : Bytes) : prepend bytes (cursor []) = cursor bytes := by
  apply cursor_ext
  simp [prepend,cursor]

theorem payload_roundtrip (limits : Limits) (p : Payload) (fits : Fits limits p) :
    decodePayload limits (payloadBytes p) = .ok p := by
  obtain ⟨depth,width,size⟩ := fits
  have global := limits.bytesBound
  have codeW := code_width_size p.code
  have termW := term_width_size p.term
  have termS := term_span_size p.term
  have de : codeDepth p.code ≤ limits.maxDepth := by unfold payloadDepth at depth; omega
  have dt : termDepth p.term ≤ limits.maxDepth := by unfold payloadDepth at depth; omega
  have we : natWidth p.moduleEpoch ≤ limits.maxNatBytes := by unfold payloadWidth at width; omega
  have wc : codeWidth p.code ≤ limits.maxNatBytes := by unfold payloadWidth at width; omega
  have wt : termWidth p.term ≤ limits.maxNatBytes := by unfold payloadWidth at width; omega
  have re : natWidth p.moduleEpoch < 2^32 := by unfold payloadSize at size; omega
  have rc : codeWidth p.code < 2^32 := by unfold payloadSize at size; omega
  have rt : termWidth p.term < 2^32 := by unfold payloadSize at size; omega
  have sp : termSpan p.term ≤ limits.maxBytes := by unfold payloadSize at size; omega
  have sr : termSpan p.term < 2^32 := by unfold payloadSize at size; omega
  have cap : ¬ (payloadBytes p).length > limits.maxBytes := by rw [payload_size]; omega
  unfold decodePayload
  rw [if_neg cap]
  rw [← cursor_empty_prepend (payloadBytes p)]
  simp only [payloadBytes,prepend_append,readPayload,cursor_u32_roundtrip _ _ (by decide : magic < 2^32),
    cursor_u32_roundtrip _ _ (by decide : grammarVersion < 2^32),Except.bind,ne_eq,not_true_eq_false,if_false,
    nat_roundtrip _ _ _ re we,code_roundtrip _ _ _ _ de wc rc,term_roundtrip _ _ _ _ _ dt wt rt sp sr,
    except_ok_bind,except_ok_map,except_pure_value,cursor,pure,Except.pure]
  cases p
  rfl

theorem read_payload_converse (limits : Limits) (input : Cursor) (p : Payload)
    (done : readPayload limits input = .ok p) :
    payloadDepth p ≤ limits.maxDepth ∧ payloadWidth p ≤ limits.maxNatBytes ∧
      input = prepend (payloadBytes p) (cursor []) := by
  unfold readPayload at done
  obtain ⟨⟨m,s1⟩,pm,more⟩ := (except_bind_ok _ _ _).mp done
  by_cases wrong : m ≠ magic
  · simp [wrong] at more
  · simp only [wrong,if_false] at more
    obtain ⟨⟨v,s2⟩,pv,more⟩ := (except_bind_ok _ _ _).mp more
    by_cases wrongVersion : v ≠ grammarVersion
    · simp [wrongVersion] at more
    · simp only [wrongVersion,if_false] at more
      obtain ⟨⟨e,s3⟩,pe,more⟩ := (except_bind_ok _ _ _).mp more
      obtain ⟨⟨c,s4⟩,pc,more⟩ := (except_bind_ok _ _ _).mp more
      obtain ⟨⟨t,tail⟩,pt,more⟩ := (except_bind_ok _ _ _).mp more
      by_cases trailing : tail.remaining ≠ 0
      · simp [trailing] at more
      · simp only [trailing,if_false] at more
        cases more
        obtain ⟨_,im⟩ := cursor_u32_converse input s1 m pm
        obtain ⟨_,iv⟩ := cursor_u32_converse s1 s2 v pv
        obtain ⟨_,we,ie⟩ := nat_converse limits.maxNatBytes s2 s3 e pe
        obtain ⟨dc,wc,_,ic⟩ := code_converse limits.maxDepth limits.maxNatBytes s3 s4 c pc
        obtain ⟨dt,wt,_,_,_,it⟩ := term_converse limits.maxDepth limits.maxNatBytes limits.maxBytes s4 tail t pt
        have eof : tail = cursor [] := by
          apply cursor_ext
          have exactCount := tail.exactRemaining
          simp only [cursor]
          apply List.eq_nil_of_length_eq_zero
          omega
        have mm : m = magic := by omega
        have vv : v = grammarVersion := by omega
        refine ⟨by simp [payloadDepth]; omega,by simp [payloadWidth]; omega,?_⟩
        rw [im,iv,ie,ic,it,eof,mm,vv]
        simp only [← prepend_append,payloadBytes,List.append_assoc]

theorem payload_converse (limits : Limits) (bytes : Bytes) (p : Payload)
    (done : decodePayload limits bytes = .ok p) :
    Fits limits p ∧ bytes = payloadBytes p ∧ encodePayload limits p = .ok bytes := by
  unfold decodePayload at done
  split at done
  · contradiction
  · rename_i cap
    obtain ⟨deep,wide,image⟩ := read_payload_converse limits (cursor bytes) p done
    have exactBytes : bytes = payloadBytes p := by
      have eq := congrArg Cursor.bytes image
      simpa [cursor,prepend] using eq
    have size : payloadSize p ≤ limits.maxBytes := by rw [← payload_size,← exactBytes]; omega
    have fits : Fits limits p := ⟨deep,wide,size⟩
    exact ⟨fits,exactBytes,(encode_payload_image limits p bytes).mpr ⟨fits,exactBytes⟩⟩

theorem encoded_payload_roundtrip (limits : Limits) (p : Payload) (bytes : Bytes)
    (done : encodePayload limits p = .ok bytes) : decodePayload limits bytes = .ok p := by
  obtain ⟨fits,rfl⟩ := (encode_payload_image limits p bytes).mp done
  exact payload_roundtrip limits p fits
end Lakeport.DataCodec
