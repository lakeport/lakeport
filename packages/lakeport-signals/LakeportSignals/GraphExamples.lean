import LakeportSignals.Fuel

namespace Lakeport.Signals.GraphExamples

def natValue (n : Nat) : Val [] .nat := ⟨.nat n, .nat⟩
def boolValue (b : Bool) : Val [] .bool := ⟨.bool b, .bool⟩

def natHandle (i : Nat) : TypedHandle .nat :=
  ⟨⟨1, 2, 3, 4, i, 0, .nat⟩, rfl⟩
def sumHandle (i : Nat) : TypedHandle (.sum .nat .string) :=
  ⟨⟨1, 2, 3, 4, i, 0, .sum .nat .string⟩, rfl⟩

def h0 := natHandle 0  -- source
def h1 := natHandle 1  -- chain step one
def h2 := natHandle 2  -- chain step two
def h3 := natHandle 3  -- diamond join
def h4 := natHandle 4  -- conditional branch
def stale : TypedHandle .nat := ⟨{h0.val with generation := 9}, rfl⟩
def he := sumHandle 5  -- ordinary domain-error value
def hd := natHandle 6  -- domain-error consumer
def hc := natHandle 7  -- self cycle
def hx := natHandle 8  -- two-node cycle, first
def hy := natHandle 9  -- two-node cycle, second
def hl := natHandle 10 -- node with a retained dynamic handle list

def authority : Authority :=
  { graphEpoch := 1, moduleEpoch := 2, namespaceId := 3,
    nextIndex := 11,
    issued := [h0.val, h1.val, h2.val, h3.val, h4.val,
      he.val, hd.val, hc.val, hx.val, hy.val, hl.val] }

def node (id : Nat) : NodeInstance [] :=
  ⟨id, .unit, ⟨.unit, .unit⟩, 4, 0, 2⟩
def branchNode (b : Bool) : NodeInstance [] :=
  ⟨4, .bool, boolValue b, 4, 0, 2⟩

def identity (h : TypedHandle c) : ReadM [] (Val [] c) :=
  .read h (fun v => .pure v)

def natOf (v : Val [] .nat) : Nat :=
  match v.val with
  | .nat n => n
  | _ => 0

def handlesOfTerm : Term → List (TypedHandle .nat)
  | .cons (.handle raw) tail =>
      if he : raw.outputCode = .nat then
        ⟨raw, he⟩ :: handlesOfTerm tail
      else []
  | _ => []

def sumList : List (TypedHandle .nat) → ReadM [] (Val [] .nat)
  | [] => .pure (natValue 0)
  | h :: hs => .read h (fun v =>
      (sumList hs).bind (fun tail => .pure (natValue (natOf v + natOf tail))))

def listParameter : Val [] (.list (.handle .nat)) :=
  ⟨.cons (.handle h0.val) (.cons (.handle h1.val) .nil),
    .cons (.handle rfl) (.cons (.handle rfl) .nil)⟩

def listNode : NodeInstance [] :=
  ⟨9, .list (.handle .nat), listParameter, 4, 0, 2⟩

def registry : Registry [] :=
  [ ⟨1, .unit, .nat, fun _ => identity h0⟩,
    ⟨2, .unit, .nat, fun _ => identity h1⟩,
    ⟨3, .unit, .nat, fun _ =>
      .read h1 (fun a => .read h2 (fun b =>
        .pure (natValue (natOf a + natOf b))))⟩,
    ⟨4, .bool, .nat, fun v =>
      if v.val = .bool true then identity h0 else identity stale⟩,
    ⟨5, .unit, .nat, fun _ =>
      .read he (fun v =>
        .pure (natValue (match v.val with
          | .right _ => 42
          | _ => 0)))⟩,
    ⟨6, .unit, .nat, fun _ => identity hc⟩,
    ⟨7, .unit, .nat, fun _ => identity hy⟩,
    ⟨8, .unit, .nat, fun _ => identity hx⟩,
    ⟨9, .list (.handle .nat), .nat, fun v => sumList (handlesOfTerm v.val)⟩ ]

def checked : CheckedRegistry [] 2 :=
  ⟨rfl, registry, by simp [Registry.valid, registry], by decide⟩

def graph : Graph [] :=
  { authority := authority,
    cells :=
      [ (h0.val, .source (some (.nat 12))),
        (h1.val, .node (node 1)),
        (h2.val, .node (node 2)),
        (h3.val, .node (node 3)),
        (h4.val, .node (branchNode true)),
        (he.val, .source (some (.right (.string "domain error")))),
        (hd.val, .node (node 5)),
        (hc.val, .node (node 6)),
        (hx.val, .node (node 7)),
        (hy.val, .node (node 8)),
        (hl.val, .node listNode) ] }

def falseBranch : Graph [] :=
  { graph with cells := (h4.val, .node (branchNode false)) :: graph.cells.eraseIdx 4 }

def unavailableGraph : Graph [] :=
  { graph with cells := (h0.val, .source none) :: graph.cells.eraseIdx 0 }

theorem authority_valid : authority.Valid := by
  constructor
  · intro h hm
    simp [authority] at hm
    rcases hm with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
    all_goals decide
  · intro h hm
    simp [authority] at hm

theorem graph_wf : graph.WF := by
  refine ⟨by decide, authority_valid, ?_⟩
  intro h cell hm
  simp [graph] at hm
  rcases hm with hcase | hcase | hcase | hcase | hcase | hcase | hcase |
    hcase | hcase | hcase | hcase
  all_goals rcases hcase with ⟨rfl, rfl⟩
  all_goals simp [graph, authority, h0, h1, h2, h3, h4, he, hd, hc, hx, hy, hl,
    natHandle, sumHandle]
  all_goals constructor
  all_goals constructor

theorem falseBranch_wf : falseBranch.WF := by
  refine ⟨by decide, authority_valid, ?_⟩
  intro h cell hm
  simp [falseBranch, graph] at hm
  rcases hm with hcase | hcase | hcase | hcase | hcase | hcase | hcase |
    hcase | hcase | hcase | hcase
  all_goals rcases hcase with ⟨rfl, rfl⟩
  all_goals simp [falseBranch, graph, authority, h0, h1, h2, h3, h4,
    he, hd, hc, hx, hy, hl, natHandle, sumHandle]
  all_goals constructor
  all_goals constructor

theorem unavailableGraph_wf : unavailableGraph.WF := by
  refine ⟨by decide, authority_valid, ?_⟩
  intro h cell hm
  simp [unavailableGraph, graph] at hm
  rcases hm with hcase | hcase | hcase | hcase | hcase | hcase | hcase |
    hcase | hcase | hcase | hcase
  all_goals rcases hcase with ⟨rfl, rfl⟩
  all_goals simp [unavailableGraph, graph, authority, h0, h1, h2, h3, h4,
    he, hd, hc, hx, hy, hl, natHandle, sumHandle]
  all_goals constructor
  all_goals constructor

private theorem transfer_activation (h : TypedHandle c) (k : TypedHandle d)
    (data expected : NodeInstance []) (he : h.val = k.val)
    (hd : data = expected)
    (hk : ∃ body, Activates checked k expected body) :
    ∃ body, Activates checked h data body := by
  have hc : c = d := by
    calc
      c = h.val.outputCode := h.property.symm
      _ = k.val.outputCode := congrArg RawHandle.outputCode he
      _ = d := k.property
  cases hc
  have hh : h = k := Subtype.ext he
  cases hh
  cases hd
  exact hk

private theorem activate_known (k : TypedHandle c) (data : NodeInstance [])
    (body : ReadM [] (Val [] c))
    (ok : activate checked k data = .ok body) :
    ∃ body, Activates checked k data body :=
  ⟨body, activate_sound checked k data body ok⟩

theorem graph_activated : ActivatedGraph graph checked := by
  refine ⟨rfl, ?_⟩
  intro c h data found
  have member := Graph.lookup_some_key graph h.val (.node data) found
  simp [Graph.keys, graph] at member
  rcases member with e | e | e | e | e | e | e | e | e | e | e
  all_goals rw [e] at found
  · simp [Graph.lookup, graph] at found
  · have hdata : data = node 1 := by
      have lookup : graph.lookup h1.val = some (.node (node 1)) := rfl
      rw [lookup] at found
      exact Cell.node.inj (Option.some.inj found).symm
    exact transfer_activation h h1 data (node 1) e hdata
      (activate_known h1 (node 1) (identity h0) rfl)
  · have hdata : data = node 2 := by
      have lookup : graph.lookup h2.val = some (.node (node 2)) := rfl
      rw [lookup] at found
      exact Cell.node.inj (Option.some.inj found).symm
    exact transfer_activation h h2 data (node 2) e hdata
      (activate_known h2 (node 2) (identity h1) rfl)
  · have hdata : data = node 3 := by
      have lookup : graph.lookup h3.val = some (.node (node 3)) := rfl
      rw [lookup] at found
      exact Cell.node.inj (Option.some.inj found).symm
    exact transfer_activation h h3 data (node 3) e hdata
      (activate_known h3 (node 3) _ rfl)
  · have hdata : data = branchNode true := by
      have lookup : graph.lookup h4.val = some (.node (branchNode true)) := rfl
      rw [lookup] at found
      exact Cell.node.inj (Option.some.inj found).symm
    exact transfer_activation h h4 data (branchNode true) e hdata
      (activate_known h4 (branchNode true) _ rfl)
  · have lookup : graph.lookup he.val = some (.source (some (.right (.string "domain error")))) := rfl
    rw [lookup] at found
    cases found
  · have hdata : data = node 5 := by
      have lookup : graph.lookup hd.val = some (.node (node 5)) := rfl
      rw [lookup] at found
      exact Cell.node.inj (Option.some.inj found).symm
    exact transfer_activation h hd data (node 5) e hdata
      (activate_known hd (node 5) _ rfl)
  · have hdata : data = node 6 := by
      have lookup : graph.lookup hc.val = some (.node (node 6)) := rfl
      rw [lookup] at found
      exact Cell.node.inj (Option.some.inj found).symm
    exact transfer_activation h hc data (node 6) e hdata
      (activate_known hc (node 6) _ rfl)
  · have hdata : data = node 7 := by
      have lookup : graph.lookup hx.val = some (.node (node 7)) := rfl
      rw [lookup] at found
      exact Cell.node.inj (Option.some.inj found).symm
    exact transfer_activation h hx data (node 7) e hdata
      (activate_known hx (node 7) _ rfl)
  · have hdata : data = node 8 := by
      have lookup : graph.lookup hy.val = some (.node (node 8)) := rfl
      rw [lookup] at found
      exact Cell.node.inj (Option.some.inj found).symm
    exact transfer_activation h hy data (node 8) e hdata
      (activate_known hy (node 8) _ rfl)
  · have hdata : data = listNode := by
      have lookup : graph.lookup hl.val = some (.node listNode) := rfl
      rw [lookup] at found
      exact Cell.node.inj (Option.some.inj found).symm
    exact transfer_activation h hl data listNode e hdata
      (activate_known hl listNode _ rfl)

theorem falseBranch_activated : ActivatedGraph falseBranch checked := by
  refine ⟨rfl, ?_⟩
  intro c h data found
  by_cases eh : h.val = h4.val
  · rw [eh] at found
    have lookup : falseBranch.lookup h4.val = some (.node (branchNode false)) := rfl
    rw [lookup] at found
    have hdata : data = branchNode false :=
      Cell.node.inj (Option.some.inj found).symm
    exact transfer_activation h h4 data (branchNode false) eh hdata
      (activate_known h4 (branchNode false) _ rfl)
  · have old : graph.lookup h.val = some (.node data) := by
      have eh' : h4.val ≠ h.val := Ne.symm eh
      simpa [Graph.lookup, falseBranch, graph, eh, eh'] using found
    exact graph_activated.2 c h data old

theorem unavailableGraph_activated : ActivatedGraph unavailableGraph checked := by
  refine ⟨rfl, ?_⟩
  intro c h data found
  by_cases eh : h.val = h0.val
  · rw [eh] at found
    have lookup : unavailableGraph.lookup h0.val = some (.source none) := rfl
    rw [lookup] at found
    cases found
  · have old : graph.lookup h.val = some (.node data) := by
      simpa [Graph.lookup, unavailableGraph, graph, eh] using found
    exact graph_activated.2 c h data old

/-- A full-handle lookup rejects an index match with a stale generation. -/
example : graph.lookup stale.val = none := by rfl
example : resolve graph.authority stale.val .nat = .error .unknownHandle := by rfl
example : graph.lookup h0.val = some (.source (some (.nat 12))) := by rfl

/-- A dynamic read list is a transient program, never retained in a graph cell. -/
def readList : List (TypedHandle .nat) → ReadM [] (List Term)
  | [] => .pure []
  | h :: hs => .read h (fun v =>
      (readList hs).bind (fun tail => .pure (v.val :: tail)))

def domainProgram : ReadM [] (Val [] .nat) := identity hd

theorem cycle_empty_hy :
    ValOf graph checked [] hy (.fault (.cycle hy.val))
      [hy.val, hx.val, hy.val] := by
  apply Ev.val_node hy (node 8) (.fault (.cycle hy.val))
    [.failed hx.val (.cycle hy.val)] [hx.val, hy.val]
  · decide
  · rfl
  · rfl
  · apply Ev.node_run hy (node 8) (identity hx)
      (.fault (.cycle hy.val)) [.failed hx.val (.cycle hy.val)] [hx.val, hy.val]
    · exact activate_sound checked hy (node 8) (identity hx) rfl
    · apply Ev.body_read_fault hx (fun v => ReadM.pure v)
        (.cycle hy.val) [hx.val, hy.val]
      apply Ev.val_node hx (node 7) (.fault (.cycle hy.val))
        [.failed hy.val (.cycle hy.val)] [hy.val]
      · decide
      · rfl
      · rfl
      · apply Ev.node_run hx (node 7) (identity hy)
          (.fault (.cycle hy.val)) [.failed hy.val (.cycle hy.val)] [hy.val]
        · exact activate_sound checked hx (node 7) (identity hy) rfl
        · apply Ev.body_read_fault hy (fun v => ReadM.pure v)
            (.cycle hy.val) [hy.val]
          exact Ev.val_cycle hy (by simp)

theorem cycle_seeded_hy :
    ValOf graph checked [hx.val] hy (.fault (.cycle hx.val))
      [hy.val, hx.val] := by
  apply Ev.val_node hy (node 8) (.fault (.cycle hx.val))
    [.failed hx.val (.cycle hx.val)] [hx.val]
  · decide
  · rfl
  · rfl
  · apply Ev.node_run hy (node 8) (identity hx)
      (.fault (.cycle hx.val)) [.failed hx.val (.cycle hx.val)] [hx.val]
    · exact activate_sound checked hy (node 8) (identity hx) rfl
    · apply Ev.body_read_fault hx (fun v => ReadM.pure v)
        (.cycle hx.val) [hx.val]
      exact Ev.val_cycle hx (by simp)

theorem healthy_source_empty :
    ValOf graph checked [] h0 (.ok (natValue 12)) [h0.val] := by
  exact Ev.val_source h0 (.nat 12) (by decide) rfl rfl .nat

theorem healthy_source_seeded_cycle :
    ValOf graph checked [h0.val] h0 (.fault (.cycle h0.val)) [h0.val] := by
  exact Ev.val_cycle h0 (by simp)

def failedProgram : ReadM [] (Val [] .nat) :=
  .read h0 (fun _ => .read stale (fun _ => .pure (natValue 0)))

theorem failed_read_prefix :
    RunBody graph checked [] failedProgram
      (.fault (.resolution stale.val .unknownHandle))
      [.saw (observe h0 (natValue 12)),
        .failed stale.val (.resolution stale.val .unknownHandle)]
      [h0.val, stale.val] := by
  apply Ev.body_read_ok h0
    (fun _ => ReadM.read stale (fun _ => ReadM.pure (natValue 0)))
    (natValue 12) (.fault (.resolution stale.val .unknownHandle))
    [.failed stale.val (.resolution stale.val .unknownHandle)]
    [h0.val] [stale.val]
  · exact healthy_source_empty
  · apply Ev.body_read_fault stale (fun _ => ReadM.pure (natValue 0))
      (.resolution stale.val .unknownHandle) [stale.val]
    exact Ev.val_resolution stale (by decide) rfl

end Lakeport.Signals.GraphExamples
