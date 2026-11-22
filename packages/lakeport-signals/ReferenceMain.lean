import LakeportSignals.Fuel
import LakeportSignals.GraphExamples

open Lakeport.Signals
open Lakeport.Signals.GraphExamples

def require (label : String) (condition : Bool) : IO Unit := do
  if condition then IO.println s!"PASS {label}"
  else throw (IO.userError s!"FAIL {label}")

def expectNat (label : String) (result : Res (Val [] .nat) budget)
    (expected : Nat) (foot : List RawHandle) : IO Unit := do
  match result with
  | .done (.ok value) _ actual _ _ =>
      require label (decide (value.val = .nat expected ∧ actual = foot))
  | _ => require label false

def expectFault (label : String) (result : Res α budget)
    (expected : Fault) (foot : List RawHandle) : IO Unit := do
  match result with
  | .done (.fault error) _ actual _ _ =>
      require label (decide (error = expected ∧ actual = foot))
  | _ => require label false

def expectAct (label : String) (result : Except ActivationErr α)
    (expected : ActivationErr) : IO Unit := do
  match result with
  | .error error => require label (decide (error = expected))
  | .ok _ => require label false

def expectBodyFault (label : String) (result : Res α budget)
    (expected : Fault) (direct : List DirectObs) (foot : List RawHandle) : IO Unit := do
  match result with
  | .done (.fault error) actualDirect actualFoot _ _ =>
      require label (decide
        (error = expected ∧ actualDirect = direct ∧ actualFoot = foot))
  | _ => require label false

def expectOutOfFuel (label : String) (result : Res α budget) : IO Unit := do
  match result with
  | .outOfFuel => require label true
  | .done .. => require label false

def expectRemainder (label : String) (result : Res α budget)
    (expected : Nat) : IO Unit := do
  match result with
  | .outOfFuel => require label false
  | .done _ _ _ rem _ => require label (decide (rem = expected))

def malformedGraph : Graph [] :=
  { graph with cells := (h1.val, .node (node 999)) :: graph.cells.eraseIdx 1 }

/-- Issued and resolvable, but absent from the retained cells. -/
def missingGraph : Graph [] :=
  { graph with cells := graph.cells.eraseIdx 0 }

/-- Deliberately malformed source data tests the semantic ill-typed branch. -/
def illTypedGraph : Graph [] :=
  { graph with cells := (h0.val, .source (some (.bool true))) :: graph.cells.eraseIdx 0 }

def main : IO Unit := do
  let fuel := 40
  expectNat "source" (evalFuel graph checked fuel h0) 12 [h0.val]
  expectNat "chain-one" (evalFuel graph checked fuel h1) 12 [h1.val, h0.val]
  expectNat "chain-two" (evalFuel graph checked fuel h2) 12
    [h2.val, h1.val, h0.val]
  expectNat "diamond" (evalFuel graph checked fuel h3) 24
    [h3.val, h1.val, h0.val, h2.val, h1.val, h0.val]
  expectNat "conditional-unread-stale" (evalFuel graph checked fuel h4) 12
    [h4.val, h0.val]
  expectFault "conditional-taken-stale" (evalFuel falseBranch checked fuel h4)
    (.resolution stale.val .unknownHandle) [h4.val, stale.val]
  expectNat "domain-error-value-consumed" (evalFuel graph checked fuel hd) 42
    [hd.val, he.val]
  expectNat "retained-dynamic-list" (evalFuel graph checked fuel hl) 24
    [hl.val, h0.val, h1.val, h0.val]
  expectFault "unavailable-source" (evalFuel unavailableGraph checked fuel h0)
    (.unavailable h0.val) [h0.val]
  expectFault "missing-issued-cell" (evalFuel missingGraph checked fuel h0)
    (.missing h0.val) [h0.val]
  expectFault "ill-typed-source" (evalFuel illTypedGraph checked fuel h0)
    (.illTyped h0.val) [h0.val]
  expectFault "self-cycle" (evalFuel graph checked fuel hc)
    (.cycle hc.val) [hc.val, hc.val]
  expectFault "two-node-cycle" (evalFuel graph checked fuel hx)
    (.cycle hx.val) [hx.val, hy.val, hx.val]
  expectFault "cycle-stack-empty" (evalFuel graph checked fuel hy)
    (.cycle hy.val) [hy.val, hx.val, hy.val]
  expectFault "cycle-stack-seeded" (valAt graph checked fuel [hx.val] hy fuel)
    (.cycle hx.val) [hy.val, hx.val]
  expectFault "healthy-source-on-stack" (valAt graph checked fuel [h0.val] h0 fuel)
    (.cycle h0.val) [h0.val]
  expectNat "undemanded-cycle" (evalFuel graph checked fuel h1) 12 [h1.val, h0.val]
  expectFault "malformed-activation-node" (evalFuel malformedGraph checked fuel h1)
    (.activation h1.val) [h1.val]
  expectBodyFault "failed-read-direct-prefix"
    (evalBodyFuel graph checked fuel []
      (.read h0 (fun _ => .read stale (fun _ => ReadM.pure (natValue 0)))))
    (.resolution stale.val .unknownHandle)
    [.saw (observe h0 (natValue 12)),
      .failed stale.val (.resolution stale.val .unknownHandle)]
    [h0.val, stale.val]
  expectBodyFault "nested-failed-read-direct-vs-transitive"
    (evalBodyFuel graph checked fuel []
      (.read h1 (fun _ => .read stale (fun _ => ReadM.pure (natValue 0)))))
    (.resolution stale.val .unknownHandle)
    [.saw (observe h1 (natValue 12)),
      .failed stale.val (.resolution stale.val .unknownHandle)]
    [h1.val, h0.val, stale.val]
  expectNat "source-zero-fuel" (evalFuel graph checked 0 h0) 12 [h0.val]
  expectRemainder "source-zero-cost" (evalFuel graph checked 0 h0) 0
  expectOutOfFuel "node-zero-fuel" (evalFuel graph checked 0 h1)
  expectOutOfFuel "node-read-fuel-one" (evalFuel graph checked 1 h1)
  expectNat "node-read-fuel-two" (evalFuel graph checked 2 h1) 12
    [h1.val, h0.val]
  expectRemainder "node-read-cost-two" (evalFuel graph checked 2 h1) 0
  expectOutOfFuel "chain-fuel-three" (evalFuel graph checked 3 h2)
  expectNat "chain-fuel-four" (evalFuel graph checked 4 h2) 12
    [h2.val, h1.val, h0.val]
  expectRemainder "chain-cost-four" (evalFuel graph checked 4 h2) 0
  expectOutOfFuel "depth-zero-node" (valAt graph checked 0 [] h1 40)
  expectOutOfFuel "read-zero-fuel"
    (evalBodyFuel graph checked 0 [] (identity h0))
  expectRemainder "read-cost-one"
    (evalBodyFuel graph checked 1 [] (identity h0)) 0
  expectOutOfFuel "rejected-node-zero-fuel" (evalFuel malformedGraph checked 0 h1)
  expectFault "rejected-node-one-fuel" (evalFuel malformedGraph checked 1 h1)
    (.activation h1.val) [h1.val]
  expectRemainder "rejected-node-cost-one" (evalFuel malformedGraph checked 1 h1) 0
  require "full-handle-key" (decide (graph.lookup stale.val = none))
  require "full-handle-authority" (match resolve graph.authority stale.val .nat with
    | .error .unknownHandle => true
    | _ => false)
  expectAct "malformed-schema"
    (checkRegistry [⟨1, [[]]⟩, ⟨1, [[]]⟩] 2 []) .malformedSchema
  expectAct "duplicate-code-id"
    (checkRegistry [] 2 (registry.take 1 ++ registry.take 1)) .duplicateCodeId
  expectAct "unknown-code-reference"
    (checkRegistry [] 2 [⟨99, .named 999, .nat,
      fun _ => .pure (natValue 0)⟩]) .unknownCode
  expectAct "ill-typed-parameter"
    (checkNodeParameters checked 9 (.list (.handle .nat)) (.nat 0) 4 0)
    .parameterIllTyped
  expectAct "missing-code-id" (activate checked h1 (node 999)) .missingCodeId
  expectAct "parameter-code" (activate checked h1
    ⟨1, .bool, boolValue true, 4, 0, 2⟩) .parameterCode
  expectAct "output-code" (activate checked he (node 1)) .outputCode
  expectAct "owner" (activate checked h1 {node 1 with owner := 5}) .owner
  expectAct "generation" (activate checked h1 {node 1 with generation := 5}) .generation
  expectAct "node-module-epoch" (activate checked h1 {node 1 with moduleEpoch := 5})
    .moduleEpoch
  let staleEpoch : TypedHandle .nat := ⟨{h1.val with moduleEpoch := 5}, rfl⟩
  expectAct "handle-module-epoch" (activate checked staleEpoch (node 1))
    .moduleEpoch
