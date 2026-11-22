import LakeportSignals.Read
namespace Lakeport.App
open Signals
structure GraphEpoch where
  value : Nat
  deriving Repr, DecidableEq
structure ModuleEpoch where
  value : Nat
  deriving Repr, DecidableEq
structure TxnId where
  value : Nat
  deriving Repr, DecidableEq
structure CommitId where
  value : Nat
  deriving Repr, DecidableEq
deriving instance DecidableEq for NodeInstance
/-- No retained executable closure: sources name static projections; nodes hold closed Terms. -/
inductive Recipe (ds : DataDecls) where
  | source (projection : Nat)
  | node (data : NodeInstance ds)
  deriving DecidableEq
structure Binding (ds : DataDecls) where
  handle : RawHandle
  recipe : Recipe ds
  deriving DecidableEq
structure IdentityTable (ds : DataDecls) where
  authority : Authority
  bindings : List (Binding ds)

def Live (table : IdentityTable ds) (h : RawHandle) : Prop :=
  h.graphEpoch = table.authority.graphEpoch ∧
  h.moduleEpoch = table.authority.moduleEpoch ∧
  h.namespaceId = table.authority.namespaceId ∧
  h ∈ table.authority.issued ∧ h ∉ table.authority.disposed
instance (table : IdentityTable ds) (h : RawHandle) : Decidable (Live table h) :=
  inferInstanceAs (Decidable (_ ∧ _ ∧ _ ∧ _ ∧ _))

inductive SubjectDesc where
  | none
  | oldLive (handle : RawHandle)
  | tentative (index : Nat)
  deriving Repr, DecidableEq
inductive DomainDiagnostic where
  | denied | counterCap | formRequired | staleEpoch | staleReply | unsupportedSchema
  | keyReuse | duplicate | missingOwner
  deriving Repr, DecidableEq
inductive DeclarationDiagnostic where
  | deadOwner | unboundOwner | deadTarget | unboundTarget | unknownReaction
  | unknownCode | targetCode | parameter | capacity | invariant
  deriving Repr, DecidableEq
inductive AbortCategory where
  | domain (reason : DomainDiagnostic)
  | subscription (reason : DeclarationDiagnostic)
  | rejected | semantic | fuel | schema | invalidView | resource
  deriving Repr, DecidableEq
structure ExternalAbort where
  category : AbortCategory
  step : Nat
  subject : SubjectDesc
  deriving Repr, DecidableEq
/-- Internal only. The external facade must call sanitize. -/
structure TxnFault where
  category : AbortCategory
  step : Nat
  subject : Option RawHandle
  issuedAtFailure : List RawHandle := []
  deriving Repr, DecidableEq

def freshProvenance (old : IdentityTable ds) (fault : TxnFault) : List RawHandle :=
  (fault.issuedAtFailure.filter (fun h => h ∉ old.authority.issued)).eraseDups

def localOrdinal (handle : RawHandle) : List RawHandle → Option Nat
  | [] => none
  | first :: rest => if first = handle then some 0 else (localOrdinal handle rest).map Nat.succ

theorem localOrdinal_sound (handle : RawHandle) (handles : List RawHandle) (index : Nat)
    (found : localOrdinal handle handles = some index) : handles[index]? = some handle := by
  induction handles generalizing index with
  | nil => simp [localOrdinal] at found
  | cons first rest ih =>
    simp only [localOrdinal] at found
    split at found
    · rename_i same
      cases found
      simp [same]
    · cases tail : localOrdinal handle rest with
      | none => simp [tail] at found
      | some n =>
        have indexEq : n + 1 = index := by simpa [tail] using found
        subst index
        exact ih n tail

theorem localOrdinal_none (handle : RawHandle) (handles : List RawHandle) (absent : handle ∉ handles) :
    localOrdinal handle handles = none := by
  cases found : localOrdinal handle handles with
  | none => rfl
  | some index => exact False.elim (absent (List.mem_of_getElem? (localOrdinal_sound handle handles index found)))

theorem provenance_nodup (handles : List RawHandle) : handles.eraseDups.Nodup := by
  cases handles with
  | nil => simp
  | cons first rest =>
    rw [List.eraseDups_cons]
    apply List.nodup_cons.mpr
    constructor
    · simp
    · exact provenance_nodup (rest.filter (fun h => !h == first))
termination_by handles.length
decreasing_by
  have bound := List.length_filter_le (fun h => !h == first) rest
  simp only [List.length_cons]
  omega

theorem freshProvenance_nodup (old : IdentityTable ds) (fault : TxnFault) :
    (freshProvenance old fault).Nodup := provenance_nodup _

def sanitize (old : IdentityTable ds) (fault : TxnFault) : ExternalAbort :=
  ⟨fault.category, fault.step, match fault.subject with
    | none => .none
    | some h => if Live old h then .oldLive h else
        match localOrdinal h (freshProvenance old fault) with
        | none => .none
        | some index => .tentative index⟩
theorem sanitize_old_live (old : IdentityTable ds) (f : TxnFault) (h : RawHandle)
    (eq : (sanitize old f).subject = .oldLive h) : Live old h := by
  unfold sanitize at eq
  cases hs : f.subject with
  | none => simp [hs] at eq
  | some candidate =>
    simp only [hs] at eq
    split at eq
    · rename_i live
      cases eq
      exact live
    · split at eq <;> contradiction

theorem sanitize_tentative_origin (old : IdentityTable ds) (fault : TxnFault) (index : Nat)
    (eq : (sanitize old fault).subject = .tentative index) :
    ∃ h, fault.subject = some h ∧ ¬ Live old h ∧
      (freshProvenance old fault)[index]? = some h ∧
      h ∈ fault.issuedAtFailure ∧ h ∉ old.authority.issued := by
  unfold sanitize at eq
  cases hs : fault.subject with
  | none => simp [hs] at eq
  | some h =>
    simp only [hs] at eq
    split at eq
    · contradiction
    · rename_i notLive
      split at eq
      · contradiction
      · rename_i ordinal found
        cases eq
        have indexed := localOrdinal_sound h _ index found
        have member := List.mem_of_getElem? indexed
        have source : h ∈ fault.issuedAtFailure ∧ h ∉ old.authority.issued := by
          simpa [freshProvenance] using member
        exact ⟨h, rfl, notLive, indexed, source⟩

theorem sanitize_unknown_none (old : IdentityTable ds) (fault : TxnFault) (h : RawHandle)
    (subject : fault.subject = some h) (dead : ¬ Live old h)
    (absent : h ∉ freshProvenance old fault) : (sanitize old fault).subject = .none := by
  simp [sanitize, subject, dead, localOrdinal_none h _ absent]

theorem provenance_ordinal_unique (old : IdentityTable ds) (fault : TxnFault) (h : RawHandle)
    (i j : Nat) (first : (freshProvenance old fault)[i]? = some h)
    (second : (freshProvenance old fault)[j]? = some h) : i = j := by
  obtain ⟨bound, _⟩ := List.getElem?_eq_some_iff.mp first
  exact ((freshProvenance_nodup old fault).getElem?_inj bound).mp (first.trans second.symm)

theorem sanitize_old_dead_none (old : IdentityTable ds) (fault : TxnFault) (h : RawHandle)
    (subject : fault.subject = some h) (dead : ¬ Live old h) (issued : h ∈ old.authority.issued) :
    (sanitize old fault).subject = .none := by
  apply sanitize_unknown_none old fault h subject dead
  intro member
  have source : h ∈ fault.issuedAtFailure ∧ h ∉ old.authority.issued := by
    simpa [freshProvenance] using member
  exact source.2 issued

theorem sanitize_unissued_none (old : IdentityTable ds) (fault : TxnFault) (h : RawHandle)
    (subject : fault.subject = some h) (dead : ¬ Live old h) (unknown : h ∉ fault.issuedAtFailure) :
    (sanitize old fault).subject = .none := by
  apply sanitize_unknown_none old fault h subject dead
  intro member
  have source : h ∈ fault.issuedAtFailure ∧ h ∉ old.authority.issued := by
    simpa [freshProvenance] using member
  exact unknown source.1

def allocate (table : IdentityTable ds) (owner generation : Nat) (c : DataCode)
    (recipe : Recipe ds) : IdentityTable ds × TypedHandle c :=
  let issued := issue table.authority owner generation c
  (⟨issued.1, table.bindings ++ [⟨issued.2.val, recipe⟩]⟩, issued.2)

def retire (table : IdentityTable ds) (h : RawHandle) : Except HandleErr (IdentityTable ds) :=
  match dispose table.authority h with
  | .error e => .error e
  | .ok authority => .ok {table with authority := authority}

theorem allocate_fresh (table : IdentityTable ds) (valid : table.authority.Valid)
    (owner generation : Nat) (c : DataCode) (recipe : Recipe ds) :
    (allocate table owner generation c recipe).2.val ∉ table.authority.issued :=
  fresh_not_issued table.authority valid owner generation c

theorem allocate_survives (table : IdentityTable ds) (owner generation : Nat)
    (c : DataCode) (recipe : Recipe ds) (b : Binding ds) (member : b ∈ table.bindings) :
    b ∈ (allocate table owner generation c recipe).1.bindings := by
  simp [allocate, member]

theorem retire_denies (table next : IdentityTable ds) (h : RawHandle)
    (done : retire table h = .ok next) : ¬ Live next h := by
  unfold retire at done
  cases hd : dispose table.authority h with
  | error e => simp [hd] at done
  | ok authority =>
    simp only [hd, Except.ok.injEq] at done
    subst next
    intro live
    have admitted : resolve authority h h.outputCode = .ok () :=
      (resolve_ok_iff _ _ _).mpr ⟨live.1, live.2.1, live.2.2.1,
        live.2.2.2.1, live.2.2.2.2, rfl⟩
    exact dispose_success_denied table.authority authority h hd admitted

/-- Reclaim disposed handles and their dead bindings from an `IdentityTable`
    on commit so retained table size stays `O(live)` across mount/unmount cycles. -/
def IdentityTable.prune (table : IdentityTable ds) : IdentityTable ds :=
  { authority := table.authority.compact
    bindings := table.bindings.filter (fun b => !table.authority.disposed.contains b.handle) }

theorem live_prune_iff (table : IdentityTable ds) (h : RawHandle) :
    Live table.prune h ↔ Live table h := by
  simp [Live, IdentityTable.prune, Authority.compact]

theorem prune_disposed_empty (table : IdentityTable ds) :
    table.prune.authority.disposed = [] := rfl

theorem prune_idempotent (table : IdentityTable ds) :
    table.prune.prune = table.prune := by
  cases table with
  | mk auth binds =>
    simp only [IdentityTable.prune, Authority.compact_idempotent]
    congr 1
    simp only [Authority.compact]
    induction (binds.filter (fun b => !auth.disposed.contains b.handle)) with
    | nil => rfl
    | cons x xs _ => simp

/-- Stable-epoch extension; unpublished candidates may be discarded, never exposed.
    Disposed handles and dead bindings may be compacted on commit while live identities
    remain preserved and newly added bindings use indices at or above `old.authority.nextIndex`. -/
def Extends (old next : IdentityTable ds) : Prop :=
  next.authority.graphEpoch = old.authority.graphEpoch ∧
  next.authority.moduleEpoch = old.authority.moduleEpoch ∧
  next.authority.namespaceId = old.authority.namespaceId ∧
  old.authority.nextIndex ≤ next.authority.nextIndex ∧
  (∀ h ∈ next.authority.issued, h ∉ next.authority.disposed →
    (h ∈ old.authority.issued ∧ h ∉ old.authority.disposed) ∨ old.authority.nextIndex ≤ h.index) ∧
  (∀ b ∈ old.bindings,
    (b.handle ∈ next.authority.issued ∧ b.handle ∉ next.authority.disposed ∧
      b.handle.index < old.authority.nextIndex) → b ∈ next.bindings) ∧
  (∀ b ∈ next.bindings, b ∉ old.bindings → old.authority.nextIndex ≤ b.handle.index)
instance (old next : IdentityTable ds) : Decidable (Extends old next) := by
  unfold Extends
  infer_instance

theorem extends_refl (table : IdentityTable ds) : Extends table table :=
  ⟨rfl, rfl, rfl, Nat.le_refl _, fun _ hm hnd => Or.inl ⟨hm, hnd⟩,
   fun _ hm _ => hm, fun _ hm hn => False.elim (hn hm)⟩

theorem extends_trans (a b c : IdentityTable ds) (ab : Extends a b) (bc : Extends b c) :
    Extends a c := by
  rcases ab with ⟨ag, am, an, ai, liveAB, survivorAB, freshAB⟩
  rcases bc with ⟨bg, bm, bn, bi, liveBC, survivorBC, freshBC⟩
  refine ⟨bg.trans ag, bm.trans am, bn.trans an, Nat.le_trans ai bi, ?_, ?_, ?_⟩
  · intro h hIssC hNotDispC
    rcases liveBC h hIssC hNotDispC with ⟨hIssB, hNotDispB⟩ | hGeB
    · exact liveAB h hIssB hNotDispB
    · exact Or.inr (Nat.le_trans ai hGeB)
  · intro binding member hCond
    rcases hCond with ⟨hIssC, hNotDispC, hLtA⟩
    have hLtB : binding.handle.index < b.authority.nextIndex := Nat.lt_of_lt_of_le hLtA ai
    rcases liveBC binding.handle hIssC hNotDispC with ⟨hIssB, hNotDispB⟩ | hGeB
    · exact survivorBC binding (survivorAB binding member ⟨hIssB, hNotDispB, hLtA⟩) ⟨hIssC, hNotDispC, hLtB⟩
    · exact False.elim (Nat.not_lt.mpr hGeB hLtB)
  · intro binding member fresh
    by_cases middle : binding ∈ b.bindings
    · exact freshAB binding middle fresh
    · exact Nat.le_trans ai (freshBC binding member middle)

theorem extends_prune (table : IdentityTable ds) : Extends table table.prune := by
  refine ⟨rfl, rfl, rfl, Nat.le_refl _, ?_, ?_, ?_⟩
  · intro h hIss _
    exact Or.inl ((Authority.mem_compact_issued_iff table.authority h).mp hIss)
  · intro b hb hCond
    have hNotDisp : b.handle ∉ table.authority.disposed :=
      ((Authority.mem_compact_issued_iff table.authority b.handle).mp hCond.1).2
    simp only [IdentityTable.prune, List.mem_filter]
    exact ⟨hb, by simpa using hNotDisp⟩
  · intro b hb hNotOld
    simp only [IdentityTable.prune, List.mem_filter] at hb
    exact False.elim (hNotOld hb.1)

/-- Reload admission is distinct from stable-epoch extension. -/
def FreshEpoch (old next : IdentityTable ds) : Prop :=
  next.authority.graphEpoch = old.authority.graphEpoch + 1 ∧
  next.authority.moduleEpoch = old.authority.moduleEpoch ∧
  (∀ h ∈ next.authority.issued, h ∉ old.authority.issued)
instance (old next : IdentityTable ds) : Decidable (FreshEpoch old next) := by
  unfold FreshEpoch
  infer_instance

def IdentityTransition (old next : IdentityTable ds) : Prop := Extends old next ∨ FreshEpoch old next
instance (old next : IdentityTable ds) : Decidable (IdentityTransition old next) := by
  unfold IdentityTransition
  infer_instance
end Lakeport.App
