import LakeportEffects.Laws
open LakeportEffects
example : EffectResp.ofTuple? (2, 9, 0, "") = some (.kvValue 9 (.ok none)) := rfl
example : EffectResp.ofTuple? (2, 9, 1, "") = some (.kvValue 9 (.ok (some ""))) := rfl
example : EffectResp.ofTuple? (2, 9, 0, "wrong") = none := rfl
example : EffectResp.ofTuple? (2, 9, 6, "") = none := rfl
example : EffectResp.ofTuple? (3, 9, 5, "key") = none := rfl
example : EffectResp.ofTuple? (5, 9, 0, "wrong") = none := rfl
example : EffectResp.ofTuple? (6, 9, 4, "wrong") = none := rfl
example (e : EffectError) : EffectResp.ofTuple? (2, 9, e.toTag + 1, "") =
    some (.kvValue 9 (.error e)) := by cases e <;> rfl
example (e : EffectError) (key : String) : EffectResp.ofTuple? (3, 9, e.toTag, key) =
    some (.kvAck 9 key (.error e)) := by cases e <;> rfl
example (e : EffectError) : EffectResp.ofTuple? (5, 9, e.toTag, "") =
    some (.clipboardAck 9 (.error e)) := by cases e <;> rfl
example (e : EffectError) : EffectResp.ofTuple? (6, 9, e.toTag, "") =
    some (.hapticAck 9 (.error e)) := by cases e <;> rfl
example (e : EffectError) : EffectResp.ofTuple? (2, 9, e.toTag + 1, "wrong") = none := by cases e <;> rfl
example (value : String) : EffectResp.ofTuple? (2, 9, 1, value) =
    some (.kvValue 9 (.ok (some value))) := rfl
