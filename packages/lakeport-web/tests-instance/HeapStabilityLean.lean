import LakeportHost.Renderer.Reconcile
import Lakeport.App.TxnM

namespace Lakeport.Tests.HeapStability

open Lakeport Lakeport.Host Lakeport.Host.Renderer Lakeport.Signals Lakeport.App ViewApi

private def mkBox (label : String) : TargetNode Nat Nat :=
  .element { label := label, enabled := true }

private def mkText (value : String) : TargetNode Nat Nat :=
  .text value

private def mkButton (label : String) (tag : Nat) : TargetNode Nat Nat :=
  .element {
    content := .button
    label := label
    enabled := true
    bindings := .ofList [⟨.click, tag⟩]
  }

/-- 8-node target forest (root container + 7 children).
    With `capacity = 64`, 200 mount/unmount cycles perform 1,600 cumulative mounts
    (25x capacity), which immediately exhausts monotonic `Allocation` at toggle 9
    but succeeds indefinitely with `RecycledAllocation`. -/
def toggleTarget : Target Nat Nat :=
  .node (.position 0, mkBox "root")
    (.node (.position 0, mkText "Lakeport Heap Stability") .nil
      (.node (.position 1, mkButton "input-a" 1) .nil
        (.node (.position 2, mkButton "input-b" 2) .nil
          (.node (.position 3, mkButton "submit" 3) .nil
            (.node (.position 4, mkButton "reset" 4) .nil
              (.node (.position 5, mkText "ready") .nil
                (.node (.position 6, mkText "ok") .nil .nil)))))))
    .nil

private def boolRepr : UserTypeRepr [] Bool .bool :=
  ⟨Term.bool,
    (fun t => match t with | .bool b => some b | _ => none),
    (fun _ => rfl),
    (fun _ => .bool)⟩

private def unitRepr : UserTypeRepr [] Unit .unit :=
  ⟨fun _ => .unit,
    (fun t => match t with | .unit => some () | _ => none),
    (fun _ => rfl),
    (fun _ => .unit)⟩

private def rootHandle : TypedHandle .bool :=
  ⟨⟨0, 0, 1, 0, 0, 0, .bool⟩, rfl⟩

private def initialTable : IdentityTable [] :=
  ⟨⟨0, 0, 1, 1, [rootHandle.val], []⟩, [⟨rootHandle.val, .source 0⟩]⟩

private def toggleRegistry : CheckedRegistry [] 0 :=
  ⟨by decide, [], by simp [Registry.valid], by decide⟩

private def allocToggleHandles (table : IdentityTable []) : IdentityTable [] :=
  let (t1, _) := allocate table 1 0 .bool (.source 0)
  let (t2, _) := allocate t1 2 0 .bool (.source 0)
  let (t3, _) := allocate t2 3 0 .bool (.source 0)
  let (t4, _) := allocate t3 4 0 .bool (.source 0)
  t4

private def retireNonRoot (table : IdentityTable []) : Except Nat (IdentityTable []) :=
  table.authority.issued.foldlM (fun acc h =>
    if h == rootHandle.val then .ok acc
    else match retire acc h with
      | .ok next => .ok next
      | .error _ => .error 1) table

abbrev toggleSchema : Schema where
  Domain := Bool
  Event := Bool
  Command := Unit
  Error := Unit
  declarations := []
  domainCode := .bool
  domainRepr := boolRepr
  commandCode := .unit
  commandRepr := unitRepr
  moduleEpoch := ⟨0⟩
  registry := toggleRegistry
  sources := fun
    | 0 => some ⟨.bool, fun b => some ⟨.bool b, .bool⟩⟩
    | _ => none
  reactions := fun _ => none
  maxSubscriptions := 0
  tableValid := fun _ _ => true
  prepare := fun _ ev => .ok ⟨ev, []⟩
  errorCode := fun _ => .denied
  reconcile := fun old table next =>
    if old == next then .ok table
    else if next then .ok (allocToggleHandles table)
    else retireNonRoot table

structure HeapState where
  recycled : RecycledAllocation
  mounted : Mounted Nat Nat
  canonical : Canonical toggleSchema

@[export lp_heap_state_init]
def heapStateInit (_ : Unit) : HeapState :=
  { recycled := RecycledAllocation.init ⟨0, 0, 0⟩ 64
    mounted := .nil
    canonical := encoded toggleSchema false initialTable }

private def packResult (ok : Bool) (nextId freeLen issuedLen disposedLen bindingsLen : Nat) : UInt64 :=
  let b0 : UInt64 := if ok then 1 else 0
  let b1 : UInt64 := (UInt64.ofNat (nextId &&& 0xfff)) <<< 8
  let b2 : UInt64 := (UInt64.ofNat (freeLen &&& 0xfff)) <<< 20
  let b3 : UInt64 := (UInt64.ofNat (issuedLen &&& 0xfff)) <<< 32
  let b4 : UInt64 := (UInt64.ofNat (disposedLen &&& 0x3ff)) <<< 44
  let b5 : UInt64 := (UInt64.ofNat (bindingsLen &&& 0x3ff)) <<< 54
  b0 ||| b1 ||| b2 ||| b3 ||| b4 ||| b5

@[export lp_heap_state_toggle]
def heapStateToggle (st : HeapState) : HeapState × UInt64 :=
  match reconcileRecycled st.recycled st.mounted toggleTarget with
  | .error _ => (st, 0)
  | .ok (mountedTree, afterMount) =>
    match reconcileRecycled afterMount mountedTree .nil with
    | .error _ => (st, 0)
    | .ok (unmountedTree, afterUnmount) =>
      match stage toggleSchema st.canonical true 0 with
      | .error _ => (st, 0)
      | .ok mountedCanon =>
        let transientHandle :=
          mountedCanon.state.table.authority.issued.find? (fun h => h != rootHandle.val)
        match stage toggleSchema mountedCanon.state false 1 with
        | .error _ => (st, 0)
        | .ok unmountedCanon =>
          let disposedRejected :=
            match transientHandle with
            | none => false
            | some h =>
              match resolve unmountedCanon.state.table.authority h .bool with
              | .error .disposed => true
              | _ => false
          let rootStillLive :=
            match resolve unmountedCanon.state.table.authority rootHandle.val .bool with
            | .ok () => true
            | .error _ => false
          let ok := disposedRejected && rootStillLive
          let nextSt : HeapState :=
            { recycled := afterUnmount
              mounted := unmountedTree
              canonical := unmountedCanon.state }
          let packed := packResult ok
            afterUnmount.alloc.nextId
            afterUnmount.freeList.length
            unmountedCanon.state.table.authority.issued.length
            unmountedCanon.state.table.authority.disposed.length
            unmountedCanon.state.table.bindings.length
          (nextSt, packed)

private def runMonotonic (n : Nat) (a : Allocation) : Except HostErr Allocation :=
  match n with
  | 0 => .ok a
  | k + 1 =>
    match reconcile a (.nil : Mounted Nat Nat) toggleTarget with
    | .error e => .error e
    | .ok (m, a1) =>
      match reconcile a1 m (.nil : Target Nat Nat) with
      | .error e => .error e
      | .ok (_, a2) => runMonotonic k a2

/-- Negative control: non-recycled monotonic Allocation with capacity=64 MUST exhaust
    within 9 mount/unmount toggles (9 * 8 = 72 > 64). -/
@[export lp_heap_monotonic_exhausts]
def heapMonotonicExhausts (_ : Unit) : UInt8 :=
  match runMonotonic 9 ⟨⟨0, 0, 0⟩, 0, 64⟩ with
  | .error .allocationExhausted => 1
  | _ => 0

end Lakeport.Tests.HeapStability
