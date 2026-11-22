import Lakeport.App.TxnM
import LakeportMemo.BoundedTargets
namespace Lakeport.AppMemo
open Signals App Memo Memo.Bounded

/-- Private optimization state indexed by the canonical authority. -/
structure VCache (limits : Limits) (schema : Schema) (canonical : Canonical schema) where
  entries : Cache schema.declarations
  valid : CacheValid (graphOf schema canonical) schema.registry entries
  within : Within limits entries
  unique : KeysUnique entries

namespace VCache

def empty (limits : Limits) (schema : Schema) (canonical : Canonical schema) : VCache limits schema canonical :=
  ⟨[], by intro e h; contradiction, empty_within limits, empty_unique⟩

def rebase (next : Canonical schema) (cache : VCache limits schema old) : VCache limits schema next :=
  ⟨rawRebase (graphOf schema old) (graphOf schema next) cache.entries,
    rebase_valid cache.valid, rebase_within cache.within, rebase_unique cache.unique⟩

/-- No scan on subscription-only actions. -/
def transport {schema : Schema} {old next : Canonical schema} (same : old = next) (cache : VCache limits schema old) : VCache limits schema next :=
  same ▸ cache

@[simp] theorem transport_entries {schema : Schema} {old next : Canonical schema} (same : old = next) (cache : VCache limits schema old) :
    (transport same cache).entries = cache.entries := by cases same; rfl

@[simp] theorem rebase_self (cache : VCache limits schema old) : cache.rebase old = cache := by
  cases cache
  simp only [rebase, rebase_identity]
end VCache

/-- Output-only work counters; never fuel, admission, or publication authority. -/
structure Work where
  bodies : Nat := 0
  hits : Nat := 0
  need : Nat := 0
  scanned : Nat := 0
  deriving Repr, DecidableEq

def Work.add (a b : Work) : Work :=
  ⟨a.bodies + b.bodies, a.hits + b.hits, max a.need b.need, a.scanned + b.scanned⟩

structure ReadRun (limits : Limits) (schema : Schema) (canonical : Canonical schema)
    (α : Type) (budget : Nat) where
  result : Res α budget
  cache : VCache limits schema canonical
  work : Work

/-- Arbitrary ReadM; actual execution is Memo.body with bounded recursive reads. -/
def readBody (limits : Limits) (schema : Schema) (canonical : Canonical schema)
    (depth : Nat) (stack : List RawHandle) (program : ReadM schema.declarations α)
    (budget : Nat) (cache : VCache limits schema canonical) : ReadRun limits schema canonical α budget :=
  let enter := fun {c} S (h : TypedHandle c) b C =>
    bvalue limits (graphOf schema canonical) schema.registry depth S h b C
  let result := Memo.body enter stack program budget cache.entries
  let correct := body_correct enter
    (fun _ _ _ _ _ valid => bvalue_correct valid) budget stack α program cache.entries cache.valid
  ⟨result.result, ⟨result.cache, correct.2.1,
    body_preserves (Within limits) enter (fun _ _ _ _ _ old => bvalue_within old)
      budget stack α program cache.entries cache.within,
    body_preserves KeysUnique enter (fun _ _ _ _ _ old => bvalue_unique old)
      budget stack α program cache.entries cache.unique⟩,
    ⟨result.bodies, result.hits, result.need, 0⟩⟩

theorem readBody_exact (limits : Limits) (schema : Schema) (canonical : Canonical schema)
    (depth : Nat) (stack : List RawHandle) (program : ReadM schema.declarations α)
    (budget : Nat) (cache : VCache limits schema canonical) :
    (readBody limits schema canonical depth stack program budget cache).result =
      runBody (fun S h b => valAt (graphOf schema canonical) schema.registry depth S h b)
        stack program budget :=
  (body_correct _ (fun _ _ _ _ _ valid => bvalue_correct valid)
    budget stack α program cache.entries cache.valid).1

theorem readBody_noninterference (a b : VCache limits schema canonical) :
    (readBody limits schema canonical depth stack program budget a).result =
      (readBody limits schema canonical depth stack program budget b).result :=
  (readBody_exact ..).trans (readBody_exact ..).symm
end Lakeport.AppMemo
