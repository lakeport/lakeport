import LakeportEffects
/-! Cookbook fixture for `docs/cookbook/outbox.md`. -/
namespace Cookbook.Outbox
open LakeportEffects

structure NotePayload where
  text : String
  deriving DecidableEq, Repr, Inhabited

structure SyncState where
  outbox : List (OutboxEntry NotePayload) := []
  idGen : EffectIdGen := EffectIdGen.init
  nextClientSeq : Nat := 1
  deriving DecidableEq, Repr, Inhabited

/-- Enqueue an idempotent outbound write and emit an HTTP POST with `clientMsgId`. -/
def sendNote (s : SyncState) (channelId text : String) : SyncState × List Lakeport.Signals.Term :=
  let clientMsgId := s!"client-{s.nextClientSeq}"
  let (req, idGen') := s.idGen.httpPost "/api/notes" text
  let entry : OutboxEntry NotePayload := {
    clientMsgId := clientMsgId
    channelId := channelId
    payload := { text := text }
    status := .sending
    reqId := req.reqId
  }
  ({ s with
     outbox := Outbox.enqueue s.outbox entry
     idGen := idGen'
     nextClientSeq := s.nextClientSeq + 1 }, [req.toTerm])

/-- Reconcile HTTP outcome: 2xx confirms delivery; network/5xx moves to `.unknownOutcome`. -/
def onHttpOutcome (s : SyncState) (channelId clientMsgId : String) (reqId status serverSeq : Nat) : SyncState :=
  if status >= 200 && status < 300 then
    { s with outbox := Outbox.ackDelivered s.outbox channelId clientMsgId serverSeq }
  else
    { s with outbox := Outbox.markReqUnknown s.outbox reqId s!"http-{status}" }

/-- Retry every `.unknownOutcome` entry using its original `clientMsgId`. -/
def retryUnknown (s : SyncState) : SyncState × List Lakeport.Signals.Term :=
  (Outbox.pendingRetries s.outbox).foldl (init := (s, [])) fun (acc, cmds) entry =>
    let (req, idGen') := acc.idGen.httpPost "/api/notes" entry.payload.text
    let box' := Outbox.rearmRetry acc.outbox entry.channelId entry.clientMsgId req.reqId 0
    ({ acc with outbox := box', idGen := idGen' }, cmds ++ [req.toTerm])

end Cookbook.Outbox
