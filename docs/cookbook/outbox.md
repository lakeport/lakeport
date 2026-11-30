# Durable idempotent outbox (`outbox`)

Track outbound writes (`httpPost` or `wsSend`) whose delivery outcome can become uncertain after a timeout or disconnect using `LakeportEffects.Outbox`. Entries transition from `.sending` to `.unknownOutcome` instead of being silently dropped, and retries reuse the original `(channelId, clientMsgId)` idempotency key.

## API

- `LakeportEffects.DeliveryStatus` (`.sending`, `.delivered (serverSeq : Nat)`, `.unknownOutcome (attempts : Nat) (reason : String)`)
- `LakeportEffects.DeliveryStatus.isDelivered`, `isUnknown`, `isPending`
- `LakeportEffects.OutboxEntry (Payload : Type)` (`clientMsgId`, `channelId`, `payload`, `status`, `reqId`, `connId`)
- `LakeportEffects.Outbox.enqueue` (idempotent on `(channelId, clientMsgId)`)
- `LakeportEffects.Outbox.ackDelivered`
- `LakeportEffects.Outbox.markReqUnknown` (HTTP failure/timeout by `reqId`)
- `LakeportEffects.Outbox.markSocketUnknown` (WebSocket drop by `connId`)
- `LakeportEffects.Outbox.pendingRetries`
- `LakeportEffects.Outbox.rearmRetry` (assigns new `reqId`/`connId`, preserves `(channelId, clientMsgId, payload)`)

## Minimal example

Checked by: `docs/cookbook/fixtures/src/Outbox.lean`

```lean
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
```

## Units, limits, and edge cases

- `Outbox.enqueue` is a no-op if `(channelId, clientMsgId)` already exists (`Outbox.enqueue_existing_idempotent`, `Outbox.enqueue_preserves_nodup`).
- `Outbox.markReqUnknown` and `Outbox.markSocketUnknown` never overwrite `.delivered` entries (`Outbox.markSocketUnknown_preserves_delivered`).
- When retrying a batch with `retryUnknown`, check `StyledApp.profile.input.maxCount` and `maxTotalBytes` (or retry one entry at a time) so you do not exceed the per-step command cap.
- Local cancellation (`EffectReq.httpCancel`) does not prove the server skipped the write; treat cancelled writes as `.unknownOutcome` unless the server confirms otherwise.

## See also

- `lakeport docs http-json`
- `lakeport docs timers` (exponential backoff for `retryUnknown`)
- `lakeport docs effect-limits` (`StyledApp.profile` batch caps)
- `lakeport docs command-limits`
