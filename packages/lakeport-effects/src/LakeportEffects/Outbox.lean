import LakeportEffects.Types
/-!
# `LakeportEffects.Outbox` — Durable Idempotent Client Outbox & `UnknownOutcome` Reconciliation

Models `docs/architecture.md` §"Observable semantics before optimization" (Doc 148 §3.2):
* A remote write (`wsSend` or `httpPost`) may succeed on the service even if a local socket
  disconnects or times out before an acknowledgement arrives.
* Therefore, transport failure transitions `.sending` → `.unknownOutcome (attempts + 1) reason`
  rather than silently dropping or falsely assuming rollback.
* Retrying an `.unknownOutcome` entry reuses the **exact same `clientMsgId`**, allowing a
  service-backed idempotency key (e.g. Cloudflare D1 `UNIQUE(channel_id, client_msg_id)`) to
  reconcile at-least-once client retries into a single durable record.

Pure Lean 4 `Init` only — `0 sorryAx`, `0 Float`, `Prop` invariants erased at compile time.
-/
namespace LakeportEffects

/-- Explicit client-observed delivery state for an outbound write with service idempotency. -/
inductive DeliveryStatus where
  | sending
  | delivered (serverSeq : Nat)
  | unknownOutcome (attempts : Nat) (reason : String)
  deriving DecidableEq, Repr, Inhabited

namespace DeliveryStatus

/-- True iff the entry has been acknowledged by the service (`.delivered _`). -/
def isDelivered : DeliveryStatus → Bool
  | .delivered _ => true
  | _ => false

/-- True iff the entry outcome is uncertain (`.unknownOutcome _ _`) and eligible for idempotent retry. -/
def isUnknown : DeliveryStatus → Bool
  | .unknownOutcome _ _ => true
  | _ => false

/-- True iff the entry is not yet confirmed delivered (`.sending` or `.unknownOutcome`). -/
def isPending : DeliveryStatus → Bool
  | .sending => true
  | .unknownOutcome _ _ => true
  | .delivered _ => false

end DeliveryStatus

/-- One tracked idempotent outbound write in an application outbox. -/
structure OutboxEntry (Payload : Type) where
  clientMsgId : String
  channelId : String
  payload : Payload
  status : DeliveryStatus
  reqId : Nat
  connId : Nat := 0
  deriving DecidableEq, Repr

namespace Outbox

/-- Composite idempotency key `(channelId, clientMsgId)`. -/
def keyOf {Payload : Type} (e : OutboxEntry Payload) : String × String :=
  (e.channelId, e.clientMsgId)

/-- Whether `(channelId, clientMsgId)` is already tracked in `box`. -/
def containsKey {Payload : Type} (box : List (OutboxEntry Payload)) (channelId clientMsgId : String) : Bool :=
  box.any fun e => e.channelId == channelId && e.clientMsgId == clientMsgId

/-- Enqueue a fresh outbound entry if its `(channelId, clientMsgId)` key is not already present.
    Re-enqueuing an existing key is a no-op (preserving idempotency). -/
def enqueue {Payload : Type} (box : List (OutboxEntry Payload)) (entry : OutboxEntry Payload) :
    List (OutboxEntry Payload) :=
  if containsKey box entry.channelId entry.clientMsgId then
    box
  else
    box ++ [entry]

/-- Confirm service acknowledgement for `(channelId, clientMsgId)` at `serverSeq`. -/
def ackDelivered {Payload : Type} (box : List (OutboxEntry Payload))
    (channelId clientMsgId : String) (serverSeq : Nat) : List (OutboxEntry Payload) :=
  box.map fun e =>
    if e.channelId == channelId && e.clientMsgId == clientMsgId then
      { e with status := .delivered serverSeq }
    else
      e

/-- Mark a specific `reqId` write as `unknownOutcome` (e.g. HTTP 5xx/timeout before ack). -/
def markReqUnknown {Payload : Type} (box : List (OutboxEntry Payload))
    (reqId : Nat) (reason : String) : List (OutboxEntry Payload) :=
  box.map fun e =>
    if e.reqId == reqId then
      match e.status with
      | .sending => { e with status := .unknownOutcome 1 reason }
      | .unknownOutcome n _ => { e with status := .unknownOutcome (n + 1) reason }
      | .delivered seq => { e with status := .delivered seq }
    else
      e

/-- When WebSocket `connId` drops (`wsClosed` with abnormal code), every `.sending` entry bound
    to `connId` transitions to `.unknownOutcome` (never dropped, never overwrites `.delivered`). -/
def markSocketUnknown {Payload : Type} (box : List (OutboxEntry Payload))
    (connId : Nat) (reason : String) : List (OutboxEntry Payload) :=
  box.map fun e =>
    if e.connId == connId then
      match e.status with
      | .sending => { e with status := .unknownOutcome 1 reason }
      | .unknownOutcome n prev => { e with status := .unknownOutcome n prev }
      | .delivered seq => { e with status := .delivered seq }
    else
      e

/-- Entries currently in `.unknownOutcome` that can be retried idempotently with their original `clientMsgId`. -/
def pendingRetries {Payload : Type} (box : List (OutboxEntry Payload)) : List (OutboxEntry Payload) :=
  box.filter fun e => e.status.isUnknown

/-- Re-arm an `.unknownOutcome` entry for retry under a new transport `reqId` and `connId`,
    strictly preserving `(channelId, clientMsgId, payload)`. -/
def rearmRetry {Payload : Type} (box : List (OutboxEntry Payload))
    (channelId clientMsgId : String) (newReqId newConnId : Nat) : List (OutboxEntry Payload) :=
  box.map fun e =>
    if e.channelId == channelId && e.clientMsgId == clientMsgId then
      match e.status with
      | .unknownOutcome _ _ => { e with status := .sending, reqId := newReqId, connId := newConnId }
      | _ => e
    else
      e

/-! ## Kernel-Proved Outbox Invariants (`0 sorryAx`) -/

theorem containsKey_iff {Payload : Type} (box : List (OutboxEntry Payload)) (ch cid : String) :
    containsKey box ch cid = true ↔ (ch, cid) ∈ box.map keyOf := by
  unfold containsKey keyOf
  simp only [List.any_eq_true, Bool.and_eq_true, beq_iff_eq, List.mem_map, Prod.ext_iff]

theorem enqueue_existing_idempotent {Payload : Type} (box : List (OutboxEntry Payload))
    (entry : OutboxEntry Payload) (h : containsKey box entry.channelId entry.clientMsgId = true) :
    enqueue box entry = box := by
  simp [enqueue, h]

theorem enqueue_preserves_nodup {Payload : Type} (box : List (OutboxEntry Payload))
    (entry : OutboxEntry Payload) (hnodup : (box.map keyOf).Nodup) :
    ((enqueue box entry).map keyOf).Nodup := by
  unfold enqueue
  by_cases hc : containsKey box entry.channelId entry.clientMsgId = true
  · simp [hc, hnodup]
  · simp only [Bool.not_eq_true] at hc
    simp only [hc, Bool.false_eq_true, ↓reduceIte, List.map_append, List.map_cons, List.map_nil]
    rw [List.nodup_append]
    refine ⟨hnodup, List.Pairwise.cons (fun _ h => nomatch h) List.Pairwise.nil, ?_⟩
    intro x hx y hy
    rcases List.mem_cons.mp hy with rfl | hnil
    · intro heq
      subst heq
      have hmem : containsKey box entry.channelId entry.clientMsgId = true :=
        (containsKey_iff box entry.channelId entry.clientMsgId).mpr hx
      rw [hc] at hmem
      cases hmem
    · nomatch hnil

theorem ackDelivered_keys {Payload : Type} (box : List (OutboxEntry Payload))
    (ch cid : String) (seq : Nat) :
    (ackDelivered box ch cid seq).map keyOf = box.map keyOf := by
  induction box with
  | nil => rfl
  | cons hd tl ih =>
    unfold ackDelivered
    simp only [List.map_cons]
    split <;> simp [keyOf, ackDelivered] at ih ⊢ <;> exact ih

theorem ackDelivered_length {Payload : Type} (box : List (OutboxEntry Payload))
    (ch cid : String) (seq : Nat) :
    (ackDelivered box ch cid seq).length = box.length := by
  simp [ackDelivered]

theorem ackDelivered_sets_delivered {Payload : Type} (box : List (OutboxEntry Payload))
    (ch cid : String) (seq : Nat) (e : OutboxEntry Payload)
    (hmem : e ∈ ackDelivered box ch cid seq)
    (hkey : e.channelId = ch ∧ e.clientMsgId = cid) :
    e.status = .delivered seq := by
  unfold ackDelivered at hmem
  rw [List.mem_map] at hmem
  rcases hmem with ⟨orig, _, horig⟩
  by_cases hm : (orig.channelId == ch && orig.clientMsgId == cid) = true
  · simp [hm] at horig
    subst horig
    rfl
  · simp [hm] at horig
    subst horig
    have hb : (orig.channelId == ch && orig.clientMsgId == cid) = true := by
      rw [hkey.1, hkey.2]
      simp
    exact absurd hb hm

theorem markSocketUnknown_keys {Payload : Type} (box : List (OutboxEntry Payload))
    (connId : Nat) (reason : String) :
    (markSocketUnknown box connId reason).map keyOf = box.map keyOf := by
  induction box with
  | nil => rfl
  | cons hd tl ih =>
    unfold markSocketUnknown
    simp only [List.map_cons]
    split
    · cases hd.status <;> simp [keyOf, markSocketUnknown] at ih ⊢ <;> exact ih
    · simp [keyOf, markSocketUnknown] at ih ⊢; exact ih

theorem markSocketUnknown_preserves_delivered {Payload : Type} (box : List (OutboxEntry Payload))
    (connId : Nat) (reason : String) :
    ∀ e ∈ box, ∀ seq, e.status = .delivered seq →
      ∃ e' ∈ markSocketUnknown box connId reason,
        keyOf e' = keyOf e ∧ e'.status = .delivered seq := by
  intro e he seq hst
  refine ⟨e, ?_, rfl, hst⟩
  unfold markSocketUnknown
  rw [List.mem_map]
  refine ⟨e, he, ?_⟩
  by_cases hc : e.connId == connId
  · cases e
    dsimp only at hst
    simp [hc, hst]
  · simp [hc]

theorem pendingRetries_all_unknown {Payload : Type} (box : List (OutboxEntry Payload)) :
    ∀ e ∈ pendingRetries box, e.status.isUnknown = true ∧ e ∈ box := by
  intro e he
  unfold pendingRetries at he
  rw [List.mem_filter] at he
  exact ⟨he.2, he.1⟩

theorem rearmRetry_preserves_keys {Payload : Type} (box : List (OutboxEntry Payload))
    (ch cid : String) (newReqId newConnId : Nat) :
    (rearmRetry box ch cid newReqId newConnId).map keyOf = box.map keyOf := by
  induction box with
  | nil => rfl
  | cons hd tl ih =>
    unfold rearmRetry
    simp only [List.map_cons]
    split
    · cases hd.status <;> simp [keyOf, rearmRetry] at ih ⊢ <;> exact ih
    · simp [keyOf, rearmRetry] at ih ⊢; exact ih

theorem markReqUnknown_keys {Payload : Type} (box : List (OutboxEntry Payload))
    (reqId : Nat) (reason : String) :
    (markReqUnknown box reqId reason).map keyOf = box.map keyOf := by
  induction box with
  | nil => rfl
  | cons hd tl ih =>
    unfold markReqUnknown
    simp only [List.map_cons]
    split
    · cases hd.status <;> simp [keyOf, markReqUnknown] at ih ⊢ <;> exact ih
    · simp [keyOf, markReqUnknown] at ih ⊢; exact ih

theorem enqueue_nodup_clientMsgId {Payload : Type} (box : List (OutboxEntry Payload))
    (entry : OutboxEntry Payload) (hnodup : (box.map keyOf).Nodup) :
    ((enqueue box entry).map keyOf).Nodup :=
  enqueue_preserves_nodup box entry hnodup

theorem ackDelivered_transitions {Payload : Type} (box : List (OutboxEntry Payload))
    (ch cid : String) (seq : Nat) :
    (ackDelivered box ch cid seq).map keyOf = box.map keyOf ∧
      (∀ e ∈ ackDelivered box ch cid seq, e.channelId = ch ∧ e.clientMsgId = cid → e.status = .delivered seq) :=
  ⟨ackDelivered_keys box ch cid seq, fun e hm hk => ackDelivered_sets_delivered box ch cid seq e hm hk⟩

theorem markUnknown_preserves_entries {Payload : Type} (box : List (OutboxEntry Payload))
    (connId : Nat) (reason : String) :
    (markSocketUnknown box connId reason).map keyOf = box.map keyOf :=
  markSocketUnknown_keys box connId reason

theorem pendingRetries_sound {Payload : Type} (box : List (OutboxEntry Payload)) :
    ∀ e ∈ pendingRetries box, e.status.isUnknown = true ∧ e ∈ box :=
  pendingRetries_all_unknown box

end Outbox
end LakeportEffects
