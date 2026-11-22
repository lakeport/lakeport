import Domain.StateLaws
import LakeportStyle.Memo
/-!
# Chat laws (proof-only)

Message merge and outbox convergence: server echoes and history pages merge idempotently, keys stay
unique, acknowledgements settle exactly their entry, a dropped socket never loses or regresses a
command, retries keep the original identity *and* payload, and the memoised timeline is exact.
-/
namespace Harbor
open LakeportEffects LakeportStyle ChatState

/-! ## Message merge -/

theorem isKnown_self (xs : List Message) (m : Message) : isKnown (xs ++ [m]) m = true := by
  simp [isKnown]

/-- A merged message is always known afterwards. -/
theorem isKnown_mergeMessage (xs : List Message) (m : Message) : isKnown (mergeMessage xs m) m = true := by
  unfold mergeMessage
  split
  · assumption
  · exact isKnown_self xs m

/-- Replaying or double-delivering a message (socket echo plus HTTP bootstrap) never duplicates it. -/
theorem mergeMessage_idempotent (xs : List Message) (m : Message) :
    mergeMessage (mergeMessage xs m) m = mergeMessage xs m := by
  have h := isKnown_mergeMessage xs m
  generalize mergeMessage xs m = ys at h ⊢
  simp [mergeMessage, h]

/-- History merge preserves uniqueness of `(channel, clientId)` keys. -/
theorem mergeMessage_keys_nodup (xs : List Message) (m : Message) (h : (xs.map Message.key).Nodup) :
    ((mergeMessage xs m).map Message.key).Nodup := by
  unfold mergeMessage
  split
  · exact h
  · rename_i hk
    apply nodup_map_append_single _ _ _ h
    intro y hy heq
    simp only [Message.key, Prod.mk.injEq] at heq
    apply hk
    exact List.any_eq_true.mpr ⟨y, hy, by simp [heq.1, heq.2]⟩

/-- History merge preserves uniqueness of `(channel, id)` identities. -/
theorem mergeMessage_ids_nodup (xs : List Message) (m : Message) (h : (xs.map Message.idKey).Nodup) :
    ((mergeMessage xs m).map Message.idKey).Nodup := by
  unfold mergeMessage
  split
  · exact h
  · rename_i hk
    apply nodup_map_append_single _ _ _ h
    intro y hy heq
    simp only [Message.idKey, Prod.mk.injEq] at heq
    apply hk
    exact List.any_eq_true.mpr ⟨y, hy, by simp [heq.1, heq.2]⟩

/-- Merging never loses a message. -/
theorem mergeMessage_mono (xs : List Message) (m x : Message) (hx : x ∈ xs) : x ∈ mergeMessage xs m := by
  unfold mergeMessage
  split
  · exact hx
  · exact List.mem_append_left _ hx

/-! ## Outbox convergence -/

/-- An acknowledgement keeps every key and marks exactly its `(channel, clientId)` delivered. -/
theorem ack_sets_delivered (box : List Pending) (ch cid : String) (seq : Nat) :
    (Outbox.ackDelivered box ch cid seq).map Outbox.keyOf = box.map Outbox.keyOf ∧
      (∀ e ∈ Outbox.ackDelivered box ch cid seq, e.channelId = ch ∧ e.clientMsgId = cid → e.status = .delivered seq) :=
  Outbox.ackDelivered_transitions box ch cid seq

/-- After an acknowledgement, the acknowledged command is no longer pending (it will not be retried). -/
theorem ack_settles (box : List Pending) (ch cid : String) (seq : Nat) (e : Pending)
    (he : e ∈ Outbox.ackDelivered box ch cid seq) (hk : e.channelId = ch ∧ e.clientMsgId = cid) :
    e.status.isPending = false := by
  rw [Outbox.ackDelivered_sets_delivered box ch cid seq e he hk]
  rfl

/-- A dropped socket never drops a queued command and never regresses a delivered one. -/
theorem drop_preserves_outbox (box : List Pending) (connId : Nat) (reason : String) :
    (Outbox.markSocketUnknown box connId reason).map Outbox.keyOf = box.map Outbox.keyOf ∧
      (∀ e ∈ box, ∀ seq, e.status = .delivered seq →
        ∃ e' ∈ Outbox.markSocketUnknown box connId reason, Outbox.keyOf e' = Outbox.keyOf e ∧ e'.status = .delivered seq) :=
  ⟨Outbox.markSocketUnknown_keys box connId reason, Outbox.markSocketUnknown_preserves_delivered box connId reason⟩

/-- Re-arming a retry preserves every command's payload (the exact frame is resent). -/
theorem rearmRetry_payloads (box : List Pending) (ch cid : String) (r c : Nat) :
    (Outbox.rearmRetry box ch cid r c).map (·.payload) = box.map (·.payload) := by
  induction box with
  | nil => rfl
  | cons e rest ih =>
    simp only [Outbox.rearmRetry, List.map_cons] at ih ⊢
    rw [ih]
    split
    · cases e.status <;> rfl
    · rfl

/-- Retrying keeps both the idempotency keys and the payloads of every queued command. -/
theorem retry_preserves_identity (box : List Pending) (ch cid : String) (r c : Nat) :
    (Outbox.rearmRetry box ch cid r c).map Outbox.keyOf = box.map Outbox.keyOf ∧
      (Outbox.rearmRetry box ch cid r c).map (·.payload) = box.map (·.payload) :=
  ⟨Outbox.rearmRetry_preserves_keys box ch cid r c, rearmRetry_payloads box ch cid r c⟩

/-- Re-enqueueing a command whose key is already queued is a no-op (no duplicate send). -/
theorem enqueue_twice (box : List Pending) (e : Pending) :
    Outbox.enqueue (Outbox.enqueue box e) e = Outbox.enqueue box e := by
  apply Outbox.enqueue_existing_idempotent
  unfold Outbox.enqueue
  split
  · assumption
  · simp [Outbox.containsKey]

/-- The manual "Retry outbox" control preserves every key. -/
theorem retryOutbox_keys (s : ChatState) :
    s.retryOutboxS.1.outbox.map Outbox.keyOf = s.outbox.map Outbox.keyOf :=
  foldl_keys _ _ (fun box _ => Outbox.rearmRetry_preserves_keys box _ _ _ _) _

/-- Disconnect safety: a closed socket never drops a queued command. -/
theorem wsClosed_keys (s : ChatState) (conn : Nat) (reason : String) :
    (step s (.wsClosed conn reason)).1.outbox.map Outbox.keyOf = s.outbox.map Outbox.keyOf := by
  show (if conn == s.conn then ({ s with live := false, outbox := Outbox.markSocketUnknown s.outbox conn reason }, [])
    else (s, [])).1.outbox.map Outbox.keyOf = s.outbox.map Outbox.keyOf
  split
  · exact Outbox.markSocketUnknown_keys _ _ _
  · rfl

/-- A failed HTTP send never drops a queued command either. -/
theorem httpFailure_keys (s : ChatState) (req : Nat) (body : String) :
    (step s (.httpResult req false body)).1.outbox.map Outbox.keyOf = s.outbox.map Outbox.keyOf := by
  simp only [step]
  split
  · rfl
  · exact Outbox.markReqUnknown_keys _ _ _

theorem containsKey_enqueue (box : List Pending) (e : Pending) :
    Outbox.containsKey (Outbox.enqueue box e) e.channelId e.clientMsgId = true := by
  unfold Outbox.enqueue
  by_cases h : Outbox.containsKey box e.channelId e.clientMsgId = true
  · simp only [h, ite_true]
  · simp only [h, Bool.false_eq_true, ite_false]
    simp [Outbox.containsKey]

/-- Queuing a command makes its key tracked in the outbox. -/
theorem enqueueCommand_tracks (s : ChatState) (ch cid : String) (f : Wire.Frame) :
    Outbox.containsKey (s.enqueueCommand ch cid f).1.outbox ch cid = true :=
  containsKey_enqueue s.outbox _

/-! ## Presentation laws -/

theorem foldl_dedup_nodup (xs : List String) (acc : List String) (hnd : acc.Nodup) :
    (xs.foldl (fun a x => if a.contains x then a else a ++ [x]) acc).Nodup := by
  induction xs generalizing acc with
  | nil => exact hnd
  | cons x rest ih =>
    simp only [List.foldl_cons]
    split
    · exact ih acc hnd
    · rename_i hc
      apply ih
      rw [List.nodup_append]
      refine ⟨hnd, by simp, ?_⟩
      intro a ha b hb heq
      simp only [List.mem_singleton] at hb
      subst hb; subst heq
      exact hc (by simpa using ha)

/-- Sidebar category headers never repeat. -/
theorem categoriesOf_nodup (cs : List Channel) : (categoriesOf cs).Nodup := by
  unfold categoriesOf
  have h := foldl_dedup_nodup (cs.map Channel.category) [] List.nodup_nil
  rw [List.foldl_map] at h
  exact h

/-- Deduplicated participant lists never repeat. -/
theorem dedupStrings_nodup (xs : List String) : (dedupStrings xs).Nodup :=
  foldl_dedup_nodup xs [] List.nodup_nil

/-- The latest stamp bounds every message stamp (new messages never sort before history). -/
theorem le_lastStamp (xs : List Message) (m : Message) (hm : m ∈ xs) : m.stamp ≤ lastStamp xs := by
  unfold lastStamp
  have key : ∀ (l : List Message) (acc : Nat), acc ≤ l.foldl (fun a x => max a x.stamp) acc ∧
      ∀ x ∈ l, x.stamp ≤ l.foldl (fun a x => max a x.stamp) acc := by
    intro l
    induction l with
    | nil => intro acc; exact ⟨Nat.le_refl _, fun x hx => nomatch hx⟩
    | cons y l ih =>
      intro acc
      obtain ⟨h1, h2⟩ := ih (max acc y.stamp)
      refine ⟨Nat.le_trans (Nat.le_max_left _ _) h1, ?_⟩
      intro x hx
      rcases List.mem_cons.mp hx with rfl | hx
      · exact Nat.le_trans (Nat.le_max_right _ _) h1
      · exact h2 x hx
  exact (key xs 0).2 m hm

/-- Clock labels are periodic in days. -/
theorem clock_periodic (stamp : Nat) : clock (stamp + 1440) = clock stamp := by
  simp [clock, Nat.add_mod_right]

/-- The memoised timeline is exactly the unmemoised render, and a hit reuses the cached cell. -/
theorem timeline_memo_exact {α β : Type} [DecidableEq α] {render : α → β}
    (cell : MemoCell α β render) (input : α) :
    (cell.refresh input).get = render input ∧ (cell.input = input → cell.refresh input = cell) :=
  ⟨MemoCell.refresh_get cell input, fun h => MemoCell.refresh_hit cell h⟩

end Harbor

namespace Harbor
/-- Late HTTP replies from an earlier connection cannot mutate the current chat,
including optimistic state and outbox. This is the actual executed reducer. -/
theorem stale_http_ignored (s : ChatState) (req : Nat) (ok : Bool) (body : String)
    (stale : req < s.conn) : step s (.httpResult req ok body) = (s, []) := by
  simp [step, stale]
end Harbor

namespace Harbor
/-- The stale-reply guard preserves productive processing of current HTTP replies. -/
theorem current_http_processed (s : ChatState) (req : Nat) (body : String)
    (fresh : s.conn ≤ req) :
    step s (.httpResult req true body) = (s.receiveFrames (Wire.decodeLines body), []) := by
  simp [step, Nat.not_lt.mpr fresh]
end Harbor
