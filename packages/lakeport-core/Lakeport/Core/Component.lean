import Lakeport.Core.View

namespace ViewApi

/-!
## 1. Keyed Component-Local State / Owned Slots

`ComponentStore` carries component-owned local state across reconciliations
keyed by `ComponentSlotKey`. It is a pure, deterministic functional store:
surviving mounted keys keep their local state across renders while unmounted
keys can be garbage-collected via `retain`.
-/

/-- Stable address identifying a component-owned state slot. -/
structure ComponentSlotKey where
  componentKey : String
  slot : String := "default"
  deriving Repr, DecidableEq, Inhabited

/-- Pure keyed store of component-local state values. -/
structure ComponentStore (S : Type) where
  entries : List (ComponentSlotKey × S) := []
  deriving Repr, DecidableEq, Inhabited

namespace ComponentStore

def empty : ComponentStore S := ⟨[]⟩

def get? (store : ComponentStore S) (k : ComponentSlotKey) : Option S :=
  match store.entries.find? (fun p => p.1 == k) with
  | some (_, v) => some v
  | none => none

def set (store : ComponentStore S) (k : ComponentSlotKey) (v : S) : ComponentStore S :=
  ⟨(k, v) :: store.entries.filter (fun p => p.1 != k)⟩

def remove (store : ComponentStore S) (k : ComponentSlotKey) : ComponentStore S :=
  ⟨store.entries.filter (fun p => p.1 != k)⟩

def getOrInit (store : ComponentStore S) (k : ComponentSlotKey) (init : Unit → S) :
    S × ComponentStore S :=
  match store.get? k with
  | some v => (v, store)
  | none =>
      let v := init ()
      (v, store.set k v)

def update (store : ComponentStore S) (k : ComponentSlotKey) (init : Unit → S) (f : S → S) :
    S × ComponentStore S :=
  let (cur, s1) := store.getOrInit k init
  let next := f cur
  (next, s1.set k next)

/-- Garbage-collect any slots whose key is no longer in `liveKeys`. -/
def retain (store : ComponentStore S) (liveKeys : List ComponentSlotKey) : ComponentStore S :=
  ⟨store.entries.filter (fun p => liveKeys.contains p.1)⟩

def keys (store : ComponentStore S) : List ComponentSlotKey :=
  store.entries.map Prod.fst

@[simp] theorem get?_empty (k : ComponentSlotKey) :
    (ComponentStore.empty : ComponentStore S).get? k = none := rfl

@[simp] theorem get?_set_self (store : ComponentStore S) (k : ComponentSlotKey) (v : S) :
    (store.set k v).get? k = some v := by
  simp [set, get?]

theorem get?_set_ne (store : ComponentStore S) (k k' : ComponentSlotKey) (v : S)
    (hne : k' ≠ k) :
    (store.set k v).get? k' = store.get? k' := by
  have hk : (k == k') = false := beq_false_of_ne (Ne.symm hne)
  unfold set get?
  simp only [List.find?_cons, hk]
  suffices h : (store.entries.filter (fun p => p.1 != k)).find? (fun p => p.1 == k') =
      store.entries.find? (fun p => p.1 == k') by
    rw [h]
  induction store.entries with
  | nil => rfl
  | cons hd tl ih =>
    simp only [List.filter_cons, List.find?_cons]
    by_cases h1 : hd.1 = k
    · have hb1 : (hd.1 != k) = false := by simp [h1]
      have hb2 : (hd.1 == k') = false := beq_false_of_ne (by rw [h1]; exact Ne.symm hne)
      simp [hb1, hb2, ih]
    · have hb1 : (hd.1 != k) = true := by simp [h1]
      simp only [hb1, ↓reduceIte, List.find?_cons]
      cases h2 : (hd.1 == k') with
      | true => rfl
      | false => exact ih

@[simp] theorem get?_remove_self (store : ComponentStore S) (k : ComponentSlotKey) :
    (store.remove k).get? k = none := by
  unfold remove get?
  suffices h : (store.entries.filter (fun p => p.1 != k)).find? (fun p => p.1 == k) = none by
    rw [h]
  induction store.entries with
  | nil => rfl
  | cons hd tl ih =>
    simp only [List.filter_cons]
    by_cases h1 : hd.1 = k
    · simp [h1, ih]
    · have hb1 : (hd.1 != k) = true := by simp [h1]
      have hb2 : (hd.1 == k) = false := beq_false_of_ne h1
      simp [hb1, hb2, ih]

theorem get?_remove_ne (store : ComponentStore S) (k k' : ComponentSlotKey) (hne : k' ≠ k) :
    (store.remove k).get? k' = store.get? k' := by
  unfold remove get?
  suffices h : (store.entries.filter (fun p => p.1 != k)).find? (fun p => p.1 == k') =
      store.entries.find? (fun p => p.1 == k') by
    rw [h]
  induction store.entries with
  | nil => rfl
  | cons hd tl ih =>
    simp only [List.filter_cons, List.find?_cons]
    by_cases h1 : hd.1 = k
    · have hb1 : (hd.1 != k) = false := by simp [h1]
      have hb2 : (hd.1 == k') = false := beq_false_of_ne (by rw [h1]; exact Ne.symm hne)
      simp [hb1, hb2, ih]
    · have hb1 : (hd.1 != k) = true := by simp [h1]
      simp only [hb1, ↓reduceIte, List.find?_cons]
      cases h2 : (hd.1 == k') with
      | true => rfl
      | false => exact ih

theorem get?_retain_mem (store : ComponentStore S) (liveKeys : List ComponentSlotKey)
    (k : ComponentSlotKey) (hmem : liveKeys.contains k = true) :
    (store.retain liveKeys).get? k = store.get? k := by
  unfold retain get?
  suffices h : (store.entries.filter (fun p => liveKeys.contains p.1)).find? (fun p => p.1 == k) =
      store.entries.find? (fun p => p.1 == k) by
    rw [h]
  induction store.entries with
  | nil => rfl
  | cons hd tl ih =>
    simp only [List.filter_cons, List.find?_cons]
    by_cases heq : hd.1 = k
    · have hc : liveKeys.contains hd.1 = true := by rw [heq]; exact hmem
      have hb : (hd.1 == k) = true := by simp [heq]
      simp only [hc, ↓reduceIte, List.find?_cons, hb]
    · have hb : (hd.1 == k) = false := beq_false_of_ne heq
      cases hcont : liveKeys.contains hd.1 with
      | true => simp only [↓reduceIte, List.find?_cons, hb]; exact ih
      | false => simp only [Bool.false_eq_true, ↓reduceIte, hb]; exact ih

theorem get?_retain_not_mem (store : ComponentStore S) (liveKeys : List ComponentSlotKey)
    (k : ComponentSlotKey) (hnot : liveKeys.contains k = false) :
    (store.retain liveKeys).get? k = none := by
  unfold retain get?
  suffices h : (store.entries.filter (fun p => liveKeys.contains p.1)).find? (fun p => p.1 == k) = none by
    rw [h]
  induction store.entries with
  | nil => rfl
  | cons hd tl ih =>
    simp only [List.filter_cons]
    cases hcont : liveKeys.contains hd.1 with
    | false => exact ih
    | true =>
      have hne : hd.1 ≠ k := by
        intro heq
        rw [heq] at hcont
        rw [hcont] at hnot
        cases hnot
      have hb : (hd.1 == k) = false := beq_false_of_ne hne
      simp only [↓reduceIte, List.find?_cons, hb]
      exact ih

theorem getOrInit_existing (store : ComponentStore S) (k : ComponentSlotKey) (v : S)
    (init : Unit → S) (h : store.get? k = some v) :
    store.getOrInit k init = (v, store) := by
  simp [getOrInit, h]

theorem getOrInit_missing (store : ComponentStore S) (k : ComponentSlotKey)
    (init : Unit → S) (h : store.get? k = none) :
    store.getOrInit k init = (init (), store.set k (init ())) := by
  simp [getOrInit, h]

end ComponentStore

/-!
## 2. Lifecycle Hooks (`onMount` / `onUnmount`)

Lifecycle hooks declared on `ElementProps.lifecycle` are collected in deterministic
pre-order from a `View` and reconciled across consecutive renders into typed
`LifecycleIntent` values (all unmounts first, then mounts).
-/

/-- Typed lifecycle event emitted when a keyed element mounts or unmounts. -/
inductive LifecycleIntent where
  | mount (key : String) (hookId : Nat)
  | unmount (key : String) (hookId : Nat)
  deriving Repr, DecidableEq

mutual
/-- Collect all `LifecycleHooks` attached to elements in deterministic pre-order. -/
def collectLifecycleHooks : View E F → List LifecycleHooks
  | .text _ => []
  | .element p cs =>
      (match p.lifecycle with | some h => [h] | none => []) ++ collectLifecycleHooksList cs

def collectLifecycleHooksList : List (ChildAddress × View E F) → List LifecycleHooks
  | [] => []
  | (_, v) :: rest => collectLifecycleHooks v ++ collectLifecycleHooksList rest
end

mutual
theorem collectLifecycleHooks_map (v : View E F) (e : E → E') (f : F → F') :
    collectLifecycleHooks (v.map e f) = collectLifecycleHooks v := by
  cases v with
  | text s => simp [View.map, collectLifecycleHooks]
  | element p cs =>
    simp only [View.map, collectLifecycleHooks, ElementProps.map_lifecycle]
    rw [collectLifecycleHooksList_map cs e f]

theorem collectLifecycleHooksList_map (cs : List (ChildAddress × View E F)) (e : E → E') (f : F → F') :
    collectLifecycleHooksList (cs.map fun pair => (pair.1, pair.2.map e f)) =
      collectLifecycleHooksList cs := by
  cases cs with
  | nil => rfl
  | cons hd tl =>
    cases hd with
    | mk addr child =>
      simp only [List.map_cons, collectLifecycleHooksList]
      rw [collectLifecycleHooks_map child e f, collectLifecycleHooksList_map tl e f]
end

/-- Compute unmount and mount intents between previous and next lifecycle hook sets. -/
def reconcileLifecycle (prev next : List LifecycleHooks) : List LifecycleIntent :=
  let nextKeys := next.map (·.key)
  let prevKeys := prev.map (·.key)
  let unmounts := prev.filterMap fun h =>
    if nextKeys.contains h.key then none
    else h.onUnmount.map (LifecycleIntent.unmount h.key)
  let mounts := next.filterMap fun h =>
    if prevKeys.contains h.key then none
    else h.onMount.map (LifecycleIntent.mount h.key)
  unmounts ++ mounts

theorem reconcileLifecycle_self_empty (hooks : List LifecycleHooks) :
    reconcileLifecycle hooks hooks = [] := by
  unfold reconcileLifecycle
  simp only [List.append_eq_nil_iff, List.filterMap_eq_nil_iff]
  constructor
  · intro h hmem
    have hc : (hooks.map (·.key)).contains h.key = true :=
      List.contains_iff_mem.mpr (List.mem_map_of_mem hmem)
    rw [hc]; rfl
  · intro h hmem
    have hc : (hooks.map (·.key)).contains h.key = true :=
      List.contains_iff_mem.mpr (List.mem_map_of_mem hmem)
    rw [hc]; rfl

theorem reconcileLifecycle_unmount_iff (prev next : List LifecycleHooks) (k : String) (id : Nat) :
    LifecycleIntent.unmount k id ∈ reconcileLifecycle prev next ↔
      ∃ h ∈ prev, h.key = k ∧ h.onUnmount = some id ∧ ¬ (k ∈ next.map (·.key)) := by
  unfold reconcileLifecycle
  simp only [List.mem_append, List.mem_filterMap]
  constructor
  · intro hmem
    rcases hmem with ⟨h, hp, heq⟩ | ⟨h, hn, heq⟩
    · split at heq
      · cases heq
      · rename_i hnc
        cases hu : h.onUnmount with
        | none => simp [hu] at heq
        | some uid =>
          simp [hu] at heq
          rcases heq with ⟨hk, hid⟩
          refine ⟨h, hp, hk, ?_, ?_⟩
          · simp [hu, hid]
          · intro hm
            have hc : (next.map (·.key)).contains h.key = true :=
              List.contains_iff_mem.mpr (hk ▸ hm)
            exact hnc hc
    · split at heq
      · cases heq
      · cases hm : h.onMount with
        | none => simp [hm] at heq
        | some _ => simp [hm] at heq
  · rintro ⟨h, hp, hk, hu, hnot⟩
    left
    refine ⟨h, hp, ?_⟩
    have hnc : (next.map (·.key)).contains h.key = false := by
      cases hc : (next.map (·.key)).contains h.key with
      | false => rfl
      | true => exact False.elim (hnot (hk ▸ List.contains_iff_mem.mp hc))
    rw [hnc]; simp [hu, hk]

theorem reconcileLifecycle_mount_iff (prev next : List LifecycleHooks) (k : String) (id : Nat) :
    LifecycleIntent.mount k id ∈ reconcileLifecycle prev next ↔
      ∃ h ∈ next, h.key = k ∧ h.onMount = some id ∧ ¬ (k ∈ prev.map (·.key)) := by
  unfold reconcileLifecycle
  simp only [List.mem_append, List.mem_filterMap]
  constructor
  · intro hmem
    rcases hmem with ⟨h, hp, heq⟩ | ⟨h, hn, heq⟩
    · split at heq
      · cases heq
      · cases hu : h.onUnmount with
        | none => simp [hu] at heq
        | some _ => simp [hu] at heq
    · split at heq
      · cases heq
      · rename_i hnc
        cases hm : h.onMount with
        | none => simp [hm] at heq
        | some mid =>
          simp [hm] at heq
          rcases heq with ⟨hk, hid⟩
          refine ⟨h, hn, hk, ?_, ?_⟩
          · simp [hm, hid]
          · intro hpm
            have hc : (prev.map (·.key)).contains h.key = true :=
              List.contains_iff_mem.mpr (hk ▸ hpm)
            exact hnc hc
  · rintro ⟨h, hn, hk, hm, hnot⟩
    right
    refine ⟨h, hn, ?_⟩
    have hnc : (prev.map (·.key)).contains h.key = false := by
      cases hc : (prev.map (·.key)).contains h.key with
      | false => rfl
      | true => exact False.elim (hnot (hk ▸ List.contains_iff_mem.mp hc))
    rw [hnc]; simp [hm, hk]

/-!
## 3. Imperative Node Refs & Synchronous Layout Measurement Channel

Nodes carrying a `NodeRef` can receive typed imperative commands (`focus`, `blur`,
`measure`, `scrollTo`, `setSelectionRange`). Measurements return exact integer-scaled
`LayoutRect` geometry (thousandths of a logical pixel) through a deterministic
`LayoutChannel` suitable for `Popper` / overlay positioning.
-/

/-- Scroll alignment / animation mode for imperative `scrollTo` commands. -/
inductive ScrollBehavior where
  | auto
  | smooth
  | instant
  deriving Repr, DecidableEq, Inhabited

/-- Typed imperative command targeted at a rendered node via its `NodeRef`. -/
inductive ImperativeCommand where
  | focus
  | blur
  | measure (requestId : Nat)
  | scrollTo (x : Int) (y : Int) (behavior : ScrollBehavior := .auto)
  | setSelectionRange (range : SelectionRange)
  deriving Repr, DecidableEq

/-- A host-bound imperative command bound to a specific `NodeRef`. -/
structure NodeCommand where
  ref : NodeRef
  command : ImperativeCommand
  deriving Repr, DecidableEq

/-- Exact synchronous layout box measurement in thousandths of a logical pixel (milli-px). -/
structure LayoutRect where
  x : Int := 0
  y : Int := 0
  width : Nat := 0
  height : Nat := 0
  scrollLeft : Int := 0
  scrollTop : Int := 0
  scrollWidth : Nat := 0
  scrollHeight : Nat := 0
  viewportWidth : Nat := 0
  viewportHeight : Nat := 0
  deriving Repr, DecidableEq, Inhabited

def LayoutRect.right (r : LayoutRect) : Int := r.x + Int.ofNat r.width
def LayoutRect.bottom (r : LayoutRect) : Int := r.y + Int.ofNat r.height

/-- Outbound synchronous layout measurement request issued for a `NodeRef`. -/
structure LayoutMeasurementRequest where
  requestId : Nat
  ref : NodeRef
  deriving Repr, DecidableEq

/-- Inbound layout measurement response returned by the host renderer. -/
structure LayoutMeasurementResponse where
  requestId : Nat
  ref : NodeRef
  rect : LayoutRect
  deriving Repr, DecidableEq

/-- Deterministic synchronous layout measurement feedback channel. -/
structure LayoutChannel where
  nextRequestId : Nat := 1
  pending : List LayoutMeasurementRequest := []
  measurements : List (NodeRef × LayoutRect) := []
  deriving Repr, DecidableEq, Inhabited

namespace LayoutChannel

def empty : LayoutChannel := {}

def latestRect? (ch : LayoutChannel) (ref : NodeRef) : Option LayoutRect :=
  match ch.measurements.find? (fun p => p.1 == ref) with
  | some (_, r) => some r
  | none => none

/-- Allocate a fresh measurement request and its corresponding imperative `NodeCommand`. -/
def requestMeasure (ch : LayoutChannel) (ref : NodeRef) :
    LayoutMeasurementRequest × NodeCommand × LayoutChannel :=
  let req : LayoutMeasurementRequest := { requestId := ch.nextRequestId, ref := ref }
  let cmd : NodeCommand := { ref := ref, command := .measure req.requestId }
  let ch' : LayoutChannel := {
    nextRequestId := ch.nextRequestId + 1
    pending := ch.pending ++ [req]
    measurements := ch.measurements
  }
  (req, cmd, ch')

/-- Record a host measurement response and clear the matching pending request. -/
def resolveResponse (ch : LayoutChannel) (resp : LayoutMeasurementResponse) : LayoutChannel :=
  { ch with
    pending := ch.pending.filter (fun req => req.requestId != resp.requestId)
    measurements := (resp.ref, resp.rect) :: ch.measurements.filter (fun p => p.1 != resp.ref) }

/-- Synchronous measurement helper when the host supplies a layout oracle directly. -/
def measureSync (ch : LayoutChannel) (ref : NodeRef) (hostMeasure : NodeRef → LayoutRect) :
    LayoutRect × LayoutChannel :=
  let (req, _, ch1) := ch.requestMeasure ref
  let rect := hostMeasure ref
  let ch2 := ch1.resolveResponse { requestId := req.requestId, ref := ref, rect := rect }
  (rect, ch2)

@[simp] theorem requestMeasure_increments_id (ch : LayoutChannel) (ref : NodeRef) :
    (ch.requestMeasure ref).2.2.nextRequestId = ch.nextRequestId + 1 := rfl

@[simp] theorem requestMeasure_enqueues_command (ch : LayoutChannel) (ref : NodeRef) :
    (ch.requestMeasure ref).2.1 = { ref := ref, command := .measure ch.nextRequestId } := rfl

@[simp] theorem resolveResponse_stores_rect (ch : LayoutChannel) (resp : LayoutMeasurementResponse) :
    (ch.resolveResponse resp).latestRect? resp.ref = some resp.rect := by
  simp [resolveResponse, latestRect?]

theorem resolveResponse_preserves_other (ch : LayoutChannel) (resp : LayoutMeasurementResponse)
    (other : NodeRef) (hne : other ≠ resp.ref) :
    (ch.resolveResponse resp).latestRect? other = ch.latestRect? other := by
  have hk : (resp.ref == other) = false := beq_false_of_ne (Ne.symm hne)
  unfold resolveResponse latestRect?
  simp only [List.find?_cons, hk]
  suffices h : (ch.measurements.filter (fun p => p.1 != resp.ref)).find? (fun p => p.1 == other) =
      ch.measurements.find? (fun p => p.1 == other) by
    rw [h]
  induction ch.measurements with
  | nil => rfl
  | cons hd tl ih =>
    simp only [List.filter_cons, List.find?_cons]
    by_cases h1 : hd.1 = resp.ref
    · have hb1 : (hd.1 != resp.ref) = false := by simp [h1]
      have hb2 : (hd.1 == other) = false := beq_false_of_ne (by rw [h1]; exact Ne.symm hne)
      simp [hb1, hb2, ih]
    · have hb1 : (hd.1 != resp.ref) = true := by simp [h1]
      simp only [hb1, ↓reduceIte, List.find?_cons]
      cases h2 : (hd.1 == other) with
      | true => rfl
      | false => exact ih

theorem resolveResponse_clears_pending (ch : LayoutChannel) (resp : LayoutMeasurementResponse) :
    ∀ req ∈ (ch.resolveResponse resp).pending, req.requestId ≠ resp.requestId := by
  intro req hmem
  simp only [resolveResponse, List.mem_filter, bne_iff_ne] at hmem
  exact hmem.2

theorem measureSync_updates_latest (ch : LayoutChannel) (ref : NodeRef)
    (hostMeasure : NodeRef → LayoutRect) :
    let (rect, ch') := ch.measureSync ref hostMeasure
    rect = hostMeasure ref ∧ ch'.latestRect? ref = some (hostMeasure ref) := by
  simp [measureSync, requestMeasure, resolveResponse, latestRect?]

end LayoutChannel

mutual
/-- Collect all `NodeRef` handles attached to elements in deterministic pre-order. -/
def collectNodeRefs : View E F → List NodeRef
  | .text _ => []
  | .element p cs =>
      (match p.nodeRef with | some r => [r] | none => []) ++ collectNodeRefsList cs

def collectNodeRefsList : List (ChildAddress × View E F) → List NodeRef
  | [] => []
  | (_, v) :: rest => collectNodeRefs v ++ collectNodeRefsList rest
end

mutual
theorem collectNodeRefs_map (v : View E F) (e : E → E') (f : F → F') :
    collectNodeRefs (v.map e f) = collectNodeRefs v := by
  cases v with
  | text s => simp [View.map, collectNodeRefs]
  | element p cs =>
    simp only [View.map, collectNodeRefs, ElementProps.map_nodeRef]
    rw [collectNodeRefsList_map cs e f]

theorem collectNodeRefsList_map (cs : List (ChildAddress × View E F)) (e : E → E') (f : F → F') :
    collectNodeRefsList (cs.map fun pair => (pair.1, pair.2.map e f)) =
      collectNodeRefsList cs := by
  cases cs with
  | nil => rfl
  | cons hd tl =>
    cases hd with
    | mk addr child =>
      simp only [List.map_cons, collectNodeRefsList]
      rw [collectNodeRefs_map child e f, collectNodeRefsList_map tl e f]
end

/-!
## 4. Subtree `ErrorBoundary` Recovery

`ErrorBoundary` isolates subtree render or decode errors into a typed fallback
`View` (or `CheckedView`) without crashing or retiring the whole application
instance. Faulted boundaries stay isolated until explicitly `reset` or until
their `resetKey` changes.
-/

inductive SubtreeErrorKind where
  | renderFailure
  | decodeFailure
  | invariantViolation
  | lifecycleFailure
  deriving Repr, DecidableEq, Inhabited

structure SubtreeError where
  boundaryKey : String
  kind : SubtreeErrorKind := .renderFailure
  message : String
  resetKey : String := ""
  deriving Repr, DecidableEq, Inhabited

inductive ErrorBoundaryState where
  | healthy
  | faulted (err : SubtreeError)
  deriving Repr, DecidableEq, Inhabited

structure ErrorBoundary (E F : Type) where
  key : String
  fallback : SubtreeError → View E F

namespace ErrorBoundary

def reset (_ : ErrorBoundaryState) : ErrorBoundaryState := .healthy

/-- Render a fallible subtree under an `ErrorBoundary`.
    Once faulted, the boundary renders its fallback until explicitly `reset`. -/
def render (b : ErrorBoundary E F) (state : ErrorBoundaryState)
    (body : Except SubtreeError (View E F)) : ErrorBoundaryState × View E F :=
  match state with
  | .faulted err => (.faulted err, b.fallback err)
  | .healthy =>
      match body with
      | .ok view => (.healthy, view)
      | .error err =>
          let tagged := { err with boundaryKey := b.key }
          (.faulted tagged, b.fallback tagged)

/-- Render with automatic recovery whenever `resetKey` changes from the captured error's `resetKey`. -/
def renderRecoverable (b : ErrorBoundary E F) (state : ErrorBoundaryState) (resetKey : String)
    (body : Except SubtreeError (View E F)) : ErrorBoundaryState × View E F :=
  let effectiveState : ErrorBoundaryState :=
    match state with
    | .faulted err => if err.resetKey == resetKey then .faulted err else .healthy
    | .healthy => .healthy
  match effectiveState with
  | .faulted err => (.faulted err, b.fallback err)
  | .healthy =>
      match body with
      | .ok view => (.healthy, view)
      | .error err =>
          let tagged := { err with boundaryKey := b.key, resetKey := resetKey }
          (.faulted tagged, b.fallback tagged)

/-- Checked variant that guarantees the resulting view is valid whenever both
    the happy path and fallback return `CheckedView`. -/
def renderChecked (bKey : String) (fallback : SubtreeError → CheckedView E F)
    (state : ErrorBoundaryState) (body : Except SubtreeError (CheckedView E F)) :
    ErrorBoundaryState × CheckedView E F :=
  match state with
  | .faulted err => (.faulted err, fallback err)
  | .healthy =>
      match body with
      | .ok view => (.healthy, view)
      | .error err =>
          let tagged := { err with boundaryKey := bKey }
          (.faulted tagged, fallback tagged)

@[simp] theorem reset_restores_healthy (state : ErrorBoundaryState) :
    ErrorBoundary.reset state = .healthy := rfl

@[simp] theorem render_ok_healthy (b : ErrorBoundary E F) (v : View E F) :
    b.render .healthy (.ok v) = (.healthy, v) := rfl

@[simp] theorem render_error_isolated (b : ErrorBoundary E F) (err : SubtreeError) :
    b.render .healthy (.error err) =
      (.faulted { err with boundaryKey := b.key }, b.fallback { err with boundaryKey := b.key }) := rfl

@[simp] theorem render_faulted_sticks_until_reset (b : ErrorBoundary E F) (err : SubtreeError)
    (body : Except SubtreeError (View E F)) :
    b.render (.faulted err) body = (.faulted err, b.fallback err) := rfl

theorem renderRecoverable_resets_on_key_change (b : ErrorBoundary E F) (err : SubtreeError)
    (newResetKey : String) (v : View E F) (hne : err.resetKey ≠ newResetKey) :
    b.renderRecoverable (.faulted err) newResetKey (.ok v) = (.healthy, v) := by
  have hb : (err.resetKey == newResetKey) = false := beq_false_of_ne hne
  simp [renderRecoverable, hb]

theorem renderRecoverable_same_key_sticks (b : ErrorBoundary E F) (err : SubtreeError)
    (body : Except SubtreeError (View E F)) :
    b.renderRecoverable (.faulted err) err.resetKey body = (.faulted err, b.fallback err) := by
  simp [renderRecoverable]

theorem renderChecked_preserves_valid (bKey : String) (fallback : SubtreeError → CheckedView E F)
    (state : ErrorBoundaryState) (body : Except SubtreeError (CheckedView E F)) :
    (renderChecked bKey fallback state body).2.tree.valid = true :=
  (renderChecked bKey fallback state body).2.valid

end ErrorBoundary

end ViewApi
