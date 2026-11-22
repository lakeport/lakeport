import LakeportMemo.BoundedWeight
namespace Lakeport.Memo.Bounded
open Signals
structure Limits where
 maxEntries : Nat
 maxFootprint : Nat
 maxPayload : Nat
 maxWeight : Nat
 deriving DecidableEq,Repr

def Fits (L : Limits) (e : Entry ds c) : Prop :=
 e.footprint.length≤L.maxFootprint ∧ termWeight e.value.val≤L.maxPayload ∧ entryWeight e≤L.maxWeight

def fits (L : Limits) (e : Entry ds c) : Bool :=
 checkLength e.footprint L.maxFootprint &&
 (checkTerm e.value.val L.maxPayload).isSome && (checkEntry e L.maxWeight).isSome

def Within (L : Limits) (C : Cache ds) : Prop :=
 C.length≤L.maxEntries ∧ (∀ e∈C, e.2.footprint.length≤L.maxFootprint ∧ termWeight e.2.value.val≤L.maxPayload) ∧
 cacheWeight C≤L.maxWeight

def KeysUnique (C : Cache ds) : Prop := (C.map (fun e=>e.2.handle.val)).Nodup

def eraseKey (h : RawHandle) (C : Cache ds) : Cache ds := C.filter (fun e=>e.2.handle.val != h)

def takePrefix (L : Limits) : Nat → Nat → Cache ds → Cache ds
 | 0,_,_ => []
 | _ ,_,[] => []
 | n+1,w,e::tail => if fits L e.2 && decide (entryWeight e.2≤w) then
     e::takePrefix L n (w-entryWeight e.2) tail else []

def admit (L : Limits) (e : (c : DataCode) × Entry ds c) (C : Cache ds) : Cache ds :=
 if fits L e.2 && decide (0<L.maxEntries) then
   e::takePrefix L (L.maxEntries-1) (L.maxWeight-entryWeight e.2) (eraseKey e.2.handle.val C)
 else C

def clamp (L : Limits) (C : Cache ds) : Cache ds := C.foldr (admit L) []


end Lakeport.Memo.Bounded
