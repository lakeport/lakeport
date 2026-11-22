import LakeportSignals.Graph
import LakeportSignals.Activation

namespace Lakeport.Signals

/-- Semantic failures are independent of the executable activation error detail. -/
inductive Fault where
  | cycle (handle : RawHandle)
  | resolution (handle : RawHandle) (error : HandleErr)
  | missing (handle : RawHandle)
  | unavailable (handle : RawHandle)
  | illTyped (handle : RawHandle)
  | activation (handle : RawHandle)
  deriving Repr, DecidableEq

inductive Outcome (α : Type) where
  | ok (value : α)
  | fault (error : Fault)

/-- A failed read identifies the demanded handle and the root semantic failure. -/
inductive DirectObs where
  | saw (observation : Observation)
  | failed (handle : RawHandle) (error : Fault)
  deriving Repr, DecidableEq

/-- The three indices form a single inductive family for structural induction. -/
inductive Judg (ds : DataDecls) : Type 1 where
  | val {c : DataCode} (handle : TypedHandle c)
      (outcome : Outcome (Val ds c)) (footprint : List RawHandle)
  | node {c : DataCode} (handle : TypedHandle c) (data : NodeInstance ds)
      (outcome : Outcome (Val ds c)) (direct : List DirectObs)
      (footprint : List RawHandle)
  | body {α : Type} (program : ReadM ds α)
      (outcome : Outcome α) (direct : List DirectObs)
      (footprint : List RawHandle)

/-- Reference evaluation only: no evaluator, fuel, or cache occurs in this relation. -/
inductive Ev (g : Graph ds) (R : CheckedRegistry ds ep) :
    List RawHandle → Judg ds → Prop where
  | val_cycle {S c} (h : TypedHandle c) (seen : h.val ∈ S) :
      Ev g R S (.val h (.fault (.cycle h.val)) [h.val])
  | val_resolution {S c} (h : TypedHandle c) (fresh : h.val ∉ S)
      (bad : resolve g.authority h.val c = .error err) :
      Ev g R S (.val h (.fault (.resolution h.val err)) [h.val])
  | val_missing {S c} (h : TypedHandle c) (fresh : h.val ∉ S)
      (good : resolve g.authority h.val c = .ok ())
      (absent : g.lookup h.val = none) :
      Ev g R S (.val h (.fault (.missing h.val)) [h.val])
  | val_unavailable {S c} (h : TypedHandle c) (fresh : h.val ∉ S)
      (good : resolve g.authority h.val c = .ok ())
      (found : g.lookup h.val = some (.source none)) :
      Ev g R S (.val h (.fault (.unavailable h.val)) [h.val])
  | val_source {S c} (h : TypedHandle c) (t : Term)
      (fresh : h.val ∉ S)
      (good : resolve g.authority h.val c = .ok ())
      (found : g.lookup h.val = some (.source (some t)))
      (wellTyped : WT ds c t) :
      Ev g R S (.val h (.ok ⟨t, wellTyped⟩) [h.val])
  | val_illTyped {S c} (h : TypedHandle c) (t : Term)
      (fresh : h.val ∉ S)
      (good : resolve g.authority h.val c = .ok ())
      (found : g.lookup h.val = some (.source (some t)))
      (bad : ¬ WT ds c t) :
      Ev g R S (.val h (.fault (.illTyped h.val)) [h.val])
  | val_node {S c} (h : TypedHandle c) (data : NodeInstance ds)
      (outcome : Outcome (Val ds c)) (direct : List DirectObs)
      (footprint : List RawHandle)
      (fresh : h.val ∉ S)
      (good : resolve g.authority h.val c = .ok ())
      (found : g.lookup h.val = some (.node data))
      (run : Ev g R S (.node h data outcome direct footprint)) :
      Ev g R S (.val h outcome (h.val :: footprint))
  | node_reject {S c} (h : TypedHandle c) (data : NodeInstance ds)
      (rejected : ¬ ∃ body, Activates R h data body) :
      Ev g R S (.node h data (.fault (.activation h.val)) [] [])
  | node_run {S c} (h : TypedHandle c) (data : NodeInstance ds)
      (body : ReadM ds (Val ds c)) (outcome : Outcome (Val ds c))
      (direct : List DirectObs) (footprint : List RawHandle)
      (activated : Activates R h data body)
      (run : Ev g R (h.val :: S) (.body body outcome direct footprint)) :
      Ev g R S (.node h data outcome direct footprint)
  | body_pure {S α} (value : α) :
      Ev g R S (.body (.pure value) (.ok value) [] [])
  | body_read_ok {S α c} (h : TypedHandle c)
      (next : Val ds c → ReadM ds α) (value : Val ds c)
      (outcome : Outcome α) (direct : List DirectObs)
      (readFoot tailFoot : List RawHandle)
      (read : Ev g R S (.val h (.ok value) readFoot))
      (tail : Ev g R S (.body (next value) outcome direct tailFoot)) :
      Ev g R S (.body (.read h next) outcome
        (.saw (observe h value) :: direct) (readFoot ++ tailFoot))
  | body_read_fault {S α c} (h : TypedHandle c)
      (next : Val ds c → ReadM ds α) (error : Fault)
      (readFoot : List RawHandle)
      (read : Ev g R S (.val h (.fault error) readFoot)) :
      Ev g R S (.body (.read h next) (.fault error)
        [.failed h.val error] readFoot)

abbrev ValOf (g : Graph ds) (R : CheckedRegistry ds ep)
    (S : List RawHandle) (h : TypedHandle c)
    (outcome : Outcome (Val ds c)) (footprint : List RawHandle) : Prop :=
  Ev g R S (.val h outcome footprint)

abbrev EvNode (g : Graph ds) (R : CheckedRegistry ds ep)
    (S : List RawHandle) (h : TypedHandle c) (data : NodeInstance ds)
    (outcome : Outcome (Val ds c)) (direct : List DirectObs)
    (footprint : List RawHandle) : Prop :=
  Ev g R S (.node h data outcome direct footprint)

abbrev RunBody (g : Graph ds) (R : CheckedRegistry ds ep)
    (S : List RawHandle) (program : ReadM ds α)
    (outcome : Outcome α) (direct : List DirectObs)
    (footprint : List RawHandle) : Prop :=
  Ev g R S (.body program outcome direct footprint)

/-- Registry compatibility is an admission condition separate from graph structure. -/
def ActivatedGraph (g : Graph ds) (R : CheckedRegistry ds ep) : Prop :=
  g.authority.moduleEpoch = ep ∧
  ∀ (c : DataCode) (h : TypedHandle c) (data : NodeInstance ds),
    g.lookup h.val = some (.node data) →
    ∃ body : ReadM ds (Val ds c), Activates R h data body

/-- The same checked registry fixes declarations and code; graph agreement covers
    precisely the handles demanded by a derivation, including failed demands. -/
def FrameOn (g g' : Graph ds) (_R : CheckedRegistry ds ep)
    (footprint : List RawHandle) : Prop :=
  ∀ h ∈ footprint,
    g.lookup h = g'.lookup h ∧
    ∀ c : DataCode, resolve g.authority h c = resolve g'.authority h c

end Lakeport.Signals
