import Main
open LakeportEffects GalleryData Main
example (s : GalleryState) (id : Nat) (e : EffectError) :
    encodeSnapshot (applyEffectResp s (.kvValue id (.error e))) = encodeSnapshot s := rfl
example (s : GalleryState) (id : Nat) (key : String) (e : EffectError) :
    encodeSnapshot (applyEffectResp s (.kvAck id key (.error e))) = encodeSnapshot s := rfl
example (s : GalleryState) (id : Nat) (e : EffectError) :
    (applyEffectResp s (.hapticAck id (.error e))).effects.hapticCount = s.effects.hapticCount := rfl
example (s : GalleryState) (id : Nat) (e : EffectError) :
    (applyEffectResp s (.kvValue id (.error e))).effects.kvLastValue = s.effects.kvLastValue := rfl
