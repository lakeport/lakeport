import App
import Domain.StateLaws
open LakeportEffects App

-- A platform read refusal is not the business-domain missing-value action.
example (s : AppState) (id : Nat) (e : EffectError) :
    (message s (.effect (.kvValue id (.error e)))).1.chat = s.chat := rfl
example (s : AppState) (id : Nat) (key : String) (e : EffectError) :
    (message s (.effect (.kvAck id key (.error e)))).1.chat = s.chat := rfl
example (s : AppState) (id : Nat) (e : EffectError) :
    (message s (.effect (.kvValue id (.error e)))).2 = [] := rfl
example (s : AppState) (id : Nat) (e : EffectError)
    (h : Harbor.WellFormedState s.chat) :
    Harbor.WellFormedState (message s (.effect (.kvValue id (.error e)))).1.chat := h
