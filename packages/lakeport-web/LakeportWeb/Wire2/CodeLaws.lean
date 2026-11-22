import LakeportWeb.Wire2.ReplyDecode
namespace Lakeport.Web.Wire2.Reply2.Structural
open Lakeport.Signals Lakeport.DataCodec

theorem code_depth_size (code : DataCode) : codeDepth code ≤ codeSize code := by
  induction code <;> simp_all [codeDepth,codeSize] <;> omega

/-- A uniform mathematical encoder bound, not an extra deployment profile. -/
def frameCodeLimits : Limits := ⟨Wire.Raw.maxBytes,Wire.Raw.maxBytes,Wire.Raw.maxBytes,by exact Nat.le_refl _⟩

theorem frame_fitting_code_encodes (code : DataCode)
    (fit : codeSize code ≤ Wire.Raw.maxBytes) :
    encodeCode frameCodeLimits code = .ok (codeInto code []) := by
  have deep := code_depth_size code
  have wide := code_width_size code
  simp [encodeCode,frameCodeLimits,show ¬codeDepth code > Wire.Raw.maxBytes by omega,
    show ¬codeWidth code > Wire.Raw.maxBytes by omega,show ¬codeSize code > Wire.Raw.maxBytes by omega]

theorem diagnostic_code_roundtrip (code : DataCode)
    (fit : codeSize code ≤ Wire.Raw.maxBytes) :
    parseDiagnosticCode (codeInto code []) = .ok code := by
  have inputEq : cursor (codeBytes code) = prepend (codeBytes code) (cursor []) := by
    apply cursor_ext
    simp [cursor,prepend]
  have width := code_width_size code
  have depth := code_depth_size code
  have range : codeWidth code < 2^32 := by
    change codeSize code ≤ 2^31-1 at fit
    omega
  have parsed : readCode (codeSize code) (codeSize code) (cursor (codeBytes code)) =
      .ok (code,cursor []) := by
    rw [inputEq]
    exact code_roundtrip code _ _ _ depth width range
  have parsedLength : readCode (codeBytes code).length (codeBytes code).length
      (cursor (codeBytes code)) = .ok (code,cursor []) := by simpa only [code_size] using parsed
  rw [code_into,List.append_nil]
  unfold parseDiagnosticCode
  rw [if_neg (show ¬ (codeBytes code).length > Wire.Raw.maxBytes by rw [code_size]; omega)]
  rw [parsedLength]
  rfl

theorem diagnostic_code_converse (bytes : Wire.Raw.Bytes) (code : DataCode)
    (done : parseDiagnosticCode bytes = .ok code) : codeInto code [] = bytes := by
  unfold parseDiagnosticCode at done
  split at done
  · contradiction
  · cases parsed : readCode bytes.length bytes.length (cursor bytes) with
    | error error => simp [parsed,Except.mapError,bind,Except.bind] at done
    | ok pair =>
      rcases pair with ⟨found,tail⟩
      simp only [parsed,Except.mapError,bind,Except.bind] at done
      split at done
      · rename_i empty
        cases done
        have reconstruct := (code_converse _ _ _ _ code parsed).2.2.2
        have emptyBytes : tail.bytes = [] := by simpa using empty
        have image := congrArg Cursor.bytes reconstruct
        simpa [cursor,prepend,emptyBytes,code_into] using image.symm
      · contradiction
end Lakeport.Web.Wire2.Reply2.Structural
