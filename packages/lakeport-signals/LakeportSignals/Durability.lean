import LakeportSignals.Witness
namespace Lakeport.Signals

def refsKnown (ds : DataDecls) : DataCode → Bool
  | .named id => ds.any (fun d => d.id == id)
  | .prod a b | .sum a b => refsKnown ds a && refsKnown ds b
  | .list a | .option a | .handle a => refsKnown ds a
  | _ => true

def schemaValid (ds : DataDecls) : Bool :=
  decide (ds.map DataDecl.id).Nodup &&
  ds.all (fun d => d.constructors.all (fun cs => cs.all (refsKnown ds)))
abbrev CheckedDecls := {ds : DataDecls // schemaValid ds = true}

def localSafe : DataCode → Bool
  | .handle _ => false
  | .prod a b | .sum a b => localSafe a && localSafe b
  | .list a | .option a => localSafe a
  | _ => true

def allFieldsSafe (ds : DataDecls) : Bool :=
  ds.all (fun d => d.constructors.all (fun cs => cs.all localSafe))

inductive CodeEdge (ds : DataDecls) : DataCode → DataCode → Prop where
  | prodLeft : CodeEdge ds (.prod a b) a
  | prodRight : CodeEdge ds (.prod a b) b
  | sumLeft : CodeEdge ds (.sum a b) a
  | sumRight : CodeEdge ds (.sum a b) b
  | list : CodeEdge ds (.list a) a
  | option : CodeEdge ds (.option a) a
  | named (hd : d ∈ ds) (hc : cs ∈ d.constructors) (hf : c ∈ cs) : CodeEdge ds (.named d.id) c
inductive CodeReach (ds : DataDecls) : DataCode → DataCode → Prop where
  | refl : CodeReach ds c c
  | step : CodeReach ds c a → CodeEdge ds a b → CodeReach ds c b

/-- Semantic durability: no handle type is reachable through the finite named schema graph. -/
def Durable (ds : DataDecls) (c : DataCode) : Prop :=
  ∀ target, CodeReach ds c target → ∀ output, target ≠ .handle output

/-- Conservative finite validator: scans each declared field once; no schema unfolding.
    It also rejects unused handle-bearing declarations, so completeness is not claimed. -/
def durableCheck (ds : DataDecls) (c : DataCode) : Bool :=
  schemaValid ds && refsKnown ds c && localSafe c && allFieldsSafe ds

theorem safe_edge (ds : DataDecls) (hg : allFieldsSafe ds = true)
    (hs : localSafe a = true) (he : CodeEdge ds a b) : localSafe b = true := by
  cases he with
  | prodLeft => simp only [localSafe, Bool.and_eq_true] at hs; exact hs.1
  | prodRight => simp only [localSafe, Bool.and_eq_true] at hs; exact hs.2
  | sumLeft => simp only [localSafe, Bool.and_eq_true] at hs; exact hs.1
  | sumRight => simp only [localSafe, Bool.and_eq_true] at hs; exact hs.2
  | list => exact hs
  | option => exact hs
  | named hd hc hf =>
    exact List.all_eq_true.mp (List.all_eq_true.mp (List.all_eq_true.mp hg _ hd) _ hc) _ hf

theorem durableCheck_sound (ds : DataDecls) (c : DataCode)
    (h : durableCheck ds c = true) : Durable ds c := by
  have hh := h
  simp only [durableCheck, Bool.and_eq_true] at hh
  have hc : localSafe c = true := hh.1.2
  have hg : allFieldsSafe ds = true := hh.2
  intro target hr
  have ht : localSafe target = true := by
    induction hr with
    | refl => exact hc
    | step _ edge ih => exact safe_edge ds hg ih edge
  intro output he
  subst target
  simp [localSafe] at ht

/-- A checkpoint boundary carries both validated schema and semantic durability evidence. -/
structure DurableValue (ds : DataDecls) (c : DataCode) where
  schema : schemaValid ds = true
  durable : Durable ds c
  value : Val ds c

def checkDurableValue (ds : DataDecls) (c : DataCode) (t : Term) : Option (DurableValue ds c) :=
  if hd : durableCheck ds c = true then
    if ht : WT ds c t then
      some ⟨by have hh := hd; simp only [durableCheck, Bool.and_eq_true] at hh; exact hh.1.1.1,
        durableCheck_sound ds c hd, ⟨t, ht⟩⟩
    else none
  else none
end Lakeport.Signals
