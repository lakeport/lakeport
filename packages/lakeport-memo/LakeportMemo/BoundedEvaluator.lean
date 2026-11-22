import LakeportMemo.BoundedData
namespace Lakeport.Memo.Bounded
open Signals
abbrev Packed (ds : DataDecls) := (c : DataCode) × Entry ds c

/-- Fixed-graph evaluator; universal refinement is proved in Refinement.lean. -/
def pvalue (insert : Packed ds → Cache ds → Cache ds) (g : Graph ds) (R : CheckedRegistry ds ep) (d : Nat)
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
          let run := node R (fun S' h' b' C' => pvalue insert g R d S' h' b' C') S h data b C
          match run.result with
          | .outOfFuel => ⟨.outOfFuel, run.cache, run.need + 1, run.bodies, run.hits⟩
          | .done out _ F rem bound =>
            let F' := h.val :: F
            let C' := match out with
              | .fault _ => run.cache
              | .ok v => insert ⟨c, ⟨h, v, F', b - rem, run.need + 1⟩⟩ run.cache
            ⟨.done out [] F' rem bound, C', run.need + 1, run.bodies, run.hits⟩
  termination_by (d, 0)

def bvalue (L : Limits) (g : Graph ds) (R : CheckedRegistry ds ep) (d : Nat)
 (S : List RawHandle) (h : TypedHandle c) (b : Nat) (C : Cache ds) :=
 pvalue (admit L) g R d S h b C

end Lakeport.Memo.Bounded
