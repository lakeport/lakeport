import LakeportMemo.BoundedEvaluator
namespace Lakeport.Memo.Bounded
open Signals
def ptargets (insert : Packed ds → Cache ds → Cache ds) (g : Graph ds) (R : CheckedRegistry ds ep) (d : Nat) (S : List RawHandle) :
    List Target → (b : Nat) → Cache ds → Run ds (List Observation) b
  | [], b, C => ⟨.done (.ok []) [] [] b (Nat.le_refl _), C, 0, 0, 0⟩
  | ⟨_, h⟩ :: rest, b, C =>
    let head := pvalue insert g R d S h b C
    match head.result with
    | .outOfFuel => ⟨.outOfFuel, head.cache, 0, head.bodies, head.hits⟩
    | .done (.fault err) _ F rem bound =>
      ⟨.done (.fault err) [] F rem bound, head.cache, 0, head.bodies, head.hits⟩
    | .done (.ok v) _ F rem bound =>
      let tail := ptargets insert g R d S rest rem head.cache
      match tail.result with
      | .outOfFuel => ⟨.outOfFuel, tail.cache, 0, head.bodies+tail.bodies, head.hits+tail.hits⟩
      | .done out _ F' rem' bound' =>
        let out' := match out with
          | .fault err => .fault err
          | .ok vs => .ok (observe h v :: vs)
        ⟨.done out' [] (F++F') rem' (by omega), tail.cache, 0,
          head.bodies+tail.bodies, head.hits+tail.hits⟩
def btargets (L : Limits) (g : Graph ds) (R : CheckedRegistry ds ep) (d : Nat)
 (S : List RawHandle) (ts : List Target) (b : Nat) (C : Cache ds) :=
 ptargets (admit L) g R d S ts b C

end Lakeport.Memo.Bounded
