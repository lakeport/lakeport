import LakeportMemo.Certificate

namespace Lakeport.Memo
open Signals

/-- Metadata describes logical reference needs; counters describe executed work. -/
structure Run (ds : DataDecls) (α : Type) (budget : Nat) where
  result : Res α budget
  cache : Cache ds
  need : Nat := 0
  bodies : Nat := 0
  hits : Nat := 0

def body
    (enter : {c : DataCode} → List RawHandle → TypedHandle c →
      (budget : Nat) → Cache ds → Run ds (Val ds c) budget)
    (S : List RawHandle) (p : ReadM ds α) (b : Nat) (C : Cache ds) : Run ds α b :=
  match p, b with
  | .pure v, budget => ⟨.done (.ok v) [] [] budget (Nat.le_refl _), C, 0, 0, 0⟩
  | .read _ _, 0 => ⟨.outOfFuel, C, 0, 0, 0⟩
  | .read h next, b + 1 =>
    let child := enter S h b C
    match child.result with
    | .outOfFuel => ⟨.outOfFuel, child.cache, child.need, child.bodies, child.hits⟩
    | .done (.fault err) _ F rem bound =>
      ⟨.done (.fault err) [.failed h.val err] F rem (by omega),
       child.cache, child.need, child.bodies, child.hits⟩
    | .done (.ok v) _ F rem bound =>
      let tail := body enter S (next v) rem child.cache
      let need := max child.need tail.need
      let bodies := child.bodies + tail.bodies
      let hits := child.hits + tail.hits
      match tail.result with
      | .outOfFuel => ⟨.outOfFuel, tail.cache, need, bodies, hits⟩
      | .done out D F' rem' bound' =>
        ⟨.done out (.saw (observe h v) :: D) (F ++ F') rem' (by omega),
         tail.cache, need, bodies, hits⟩
termination_by b
decreasing_by omega

def node (R : CheckedRegistry ds ep)
    (enter : {c : DataCode} → List RawHandle → TypedHandle c →
      (budget : Nat) → Cache ds → Run ds (Val ds c) budget)
    (S : List RawHandle) (h : TypedHandle c) (data : NodeInstance ds)
    (b : Nat) (C : Cache ds) : Run ds (Val ds c) b :=
  match b with
  | 0 => ⟨.outOfFuel, C, 0, 0, 0⟩
  | b + 1 =>
    match activate R h data with
    | .error _ => ⟨.done (.fault (.activation h.val)) [] [] b (by omega), C, 0, 0, 0⟩
    | .ok p =>
      let run := body enter (h.val :: S) p b C
      match run.result with
      | .outOfFuel => ⟨.outOfFuel, run.cache, run.need, run.bodies + 1, run.hits⟩
      | .done out D F rem bound =>
        ⟨.done out D F rem (by omega), run.cache, run.need, run.bodies + 1, run.hits⟩

/-- Fixed-graph evaluator; universal refinement is proved in Refinement.lean. -/
def value (g : Graph ds) (R : CheckedRegistry ds ep) (d : Nat)
    (S : List RawHandle) (h : TypedHandle c) (b : Nat) (C : Cache ds) :
    Run ds (Val ds c) b :=
  match lookup h C with
  | some e =>
    if eligible e S d b then
      ⟨.done (.ok e.value) [] e.footprint (b - e.cost) (Nat.sub_le _ _), C, e.need, 0, 1⟩
    else miss d S h b C
  | none => miss d S h b C
termination_by (d, 1)
where
  miss (d : Nat) (S : List RawHandle) (h : TypedHandle c) (b : Nat) (C : Cache ds) :
      Run ds (Val ds c) b :=
    if h.val ∈ S then
      ⟨.done (.fault (.cycle h.val)) [] [h.val] b (Nat.le_refl _), C, 0, 0, 0⟩
    else match resolve g.authority h.val c with
    | .error err =>
      ⟨.done (.fault (.resolution h.val err)) [] [h.val] b (Nat.le_refl _), C, 0, 0, 0⟩
    | .ok _ =>
      match g.lookup h.val with
      | none => ⟨.done (.fault (.missing h.val)) [] [h.val] b (Nat.le_refl _), C, 0, 0, 0⟩
      | some (.source none) =>
        ⟨.done (.fault (.unavailable h.val)) [] [h.val] b (Nat.le_refl _), C, 0, 0, 0⟩
      | some (.source (some t)) =>
        if wt : WT ds c t then
          ⟨.done (.ok ⟨t, wt⟩) [] [h.val] b (Nat.le_refl _), C, 0, 0, 0⟩
        else ⟨.done (.fault (.illTyped h.val)) [] [h.val] b (Nat.le_refl _), C, 0, 0, 0⟩
      | some (.node data) =>
        match d with
        | 0 => ⟨.outOfFuel, C, 0, 0, 0⟩
        | d + 1 =>
          let run := node R (fun S' h' b' C' => value g R d S' h' b' C') S h data b C
          match run.result with
          | .outOfFuel => ⟨.outOfFuel, run.cache, run.need + 1, run.bodies, run.hits⟩
          | .done out _ F rem bound =>
            let F' := h.val :: F
            let C' := match out with
              | .fault _ => run.cache
              | .ok v => ⟨c, ⟨h, v, F', b - rem, run.need + 1⟩⟩ :: run.cache
            ⟨.done out [] F' rem bound, C', run.need + 1, run.bodies, run.hits⟩
  termination_by (d, 0)

end Lakeport.Memo
