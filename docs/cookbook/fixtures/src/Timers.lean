import LakeportEffects
/-! Cookbook fixture for `docs/cookbook/timers.md`. -/
namespace Cookbook.Timers
open LakeportEffects

/-- Capped exponential backoff in milliseconds (`baseMs * 2^attempt`, capped at `maxMs`). -/
def backoffMs (attempt : Nat) (baseMs : Nat := 250) (maxMs : Nat := 30000) : Nat :=
  let exp := min attempt 16
  min maxMs (baseMs * (2 ^ exp))

structure DebounceState where
  draft : String := ""
  savedDraft : String := ""
  activeTimerReqId : Option Nat := none
  retryAttempt : Nat := 0
  idGen : EffectIdGen := EffectIdGen.init
  deriving DecidableEq, Repr, Inhabited

/-- Editing replaces `activeTimerReqId`; older timers are ignored when they fire. -/
def onEditDraft (s : DebounceState) (text : String) : DebounceState × List Lakeport.Signals.Term :=
  let (req, idGen') := s.idGen.sleepMs 300
  ({ s with draft := text, activeTimerReqId := some req.reqId, idGen := idGen' }, [req.toTerm])

/-- Schedule a retry using `backoffMs`. -/
def scheduleRetry (s : DebounceState) : DebounceState × List Lakeport.Signals.Term :=
  let delay := backoffMs s.retryAttempt
  let (req, idGen') := s.idGen.sleepMs delay
  ({ s with activeTimerReqId := some req.reqId, retryAttempt := s.retryAttempt + 1, idGen := idGen' }, [req.toTerm])

/-- Only act on `.timerFired` if `reqId` matches the latest scheduled timer. -/
def handleTimer (s : DebounceState) (resp : EffectResp) : DebounceState × List Lakeport.Signals.Term :=
  match resp with
  | .timerFired reqId =>
    if s.activeTimerReqId == some reqId then
      let (saveReq, idGen') := s.idGen.kvSet "draft" s.draft
      ({ s with savedDraft := s.draft, activeTimerReqId := none, idGen := idGen' }, [saveReq.toTerm])
    else
      (s, [])
  | _ => (s, [])

#guard backoffMs 0 == 250
#guard backoffMs 3 == 2000
#guard backoffMs 20 == 30000

end Cookbook.Timers
