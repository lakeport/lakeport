import LakeportMemo.RebaseCache
namespace Lakeport.Memo.Bounded
open Signals

def natWeight (n : Nat) : Nat := 1+n.log2

def codeWeight : DataCode → Nat
 | .prod a b | .sum a b => 1+codeWeight a+codeWeight b
 | .list a | .option a | .handle a => 1+codeWeight a
 | .named id => 1+natWeight id
 | _ => 1

def handleWeight (h : RawHandle) : Nat :=
 1+natWeight h.graphEpoch+natWeight h.moduleEpoch+natWeight h.namespaceId+
 natWeight h.owner+natWeight h.index+natWeight h.generation+codeWeight h.outputCode

def termWeight : Term → Nat
 | .nat n => 1+natWeight n
 | .int n => 1+natWeight n.natAbs
 | .string s => 1+s.utf8ByteSize
 | .bytes b => 1+b.length
 | .pair a b | .cons a b => 1+termWeight a+termWeight b
 | .left a | .right a | .some a => 1+termWeight a
 | .handle h => 1+handleWeight h
 | .ctor id tag a => 1+natWeight id+natWeight tag+termWeight a
 | _ => 1

def footprintWeight : List RawHandle → Nat
 | [] => 1
 | h::tail => 1+handleWeight h+footprintWeight tail

/-- Two units cover the entry record and its containing cache cons cell. Empty
    cache has weight zero. This is retained logical structure, not allocation. -/
def entryWeight (e : Entry ds c) : Nat :=
 2+handleWeight e.handle.val+termWeight e.value.val+footprintWeight e.footprint+
 natWeight e.cost+natWeight e.need

def cacheWeight (C : Cache ds) : Nat := (C.map (fun e=>entryWeight e.2)).sum

def charge (n b : Nat) : Option Nat := if n≤b then some (b-n) else none

theorem charge_add (a b fuel : Nat) :
 (charge a fuel).bind (charge b) = charge (a+b) fuel := by
 by_cases ha : a≤fuel <;> by_cases hb : b≤fuel-a <;>
   by_cases hab : a+b≤fuel <;> simp [charge,ha,hb,hab] <;> omega

/-- Check the constructor before recursing. Option.bind does not visit rejected
    subtrees. Scalar primitive costs (log2/UTF8-size/list length) are unproved. -/
def checkCode : DataCode → Nat → Option Nat
 | .prod a b, fuel | .sum a b, fuel => (charge 1 fuel).bind (fun f=> (checkCode a f).bind (fun f=>checkCode b f))
 | .list a, fuel | .option a, fuel | .handle a, fuel => (charge 1 fuel).bind (fun f=>checkCode a f)
 | .named id, fuel => charge (1+natWeight id) fuel
 | _, fuel => charge 1 fuel

theorem checkCode_eq (code : DataCode) (fuel : Nat) : checkCode code fuel = charge (codeWeight code) fuel := by
 induction code generalizing fuel <;> simp_all [checkCode,codeWeight,charge_add,Nat.add_assoc]

def checkHandle (h : RawHandle) (fuel : Nat) : Option Nat :=
 (charge (1+natWeight h.graphEpoch+natWeight h.moduleEpoch+natWeight h.namespaceId+
 natWeight h.owner+natWeight h.index+natWeight h.generation) fuel).bind (fun f=>checkCode h.outputCode f)

theorem checkHandle_eq (h : RawHandle) (fuel : Nat) :
 checkHandle h fuel = charge (handleWeight h) fuel := by
 simp [checkHandle,handleWeight,checkCode_eq,charge_add]

def checkBytes : List UInt8 → Nat → Option Nat
 | [],fuel => some fuel
 | _::tail,fuel => (charge 1 fuel).bind (fun f=>checkBytes tail f)

theorem checkBytes_eq (xs : List UInt8) (fuel : Nat) :
 checkBytes xs fuel=charge xs.length fuel := by
 induction xs generalizing fuel with
 | nil => simp [checkBytes,charge]
 | cons x xs ih => simp [checkBytes,ih,charge_add,Nat.add_comm]

def checkTerm : Term → Nat → Option Nat
 | .nat n, fuel => charge (1+natWeight n) fuel
 | .int n, fuel => charge (1+natWeight n.natAbs) fuel
 | .string s, fuel => charge (1+s.utf8ByteSize) fuel
 | .bytes bs, fuel => (charge 1 fuel).bind (fun f=>checkBytes bs f)
 | .pair a b, fuel | .cons a b, fuel => (charge 1 fuel).bind (fun f=> (checkTerm a f).bind (fun f=>checkTerm b f))
 | .left a, fuel | .right a, fuel | .some a, fuel => (charge 1 fuel).bind (fun f=>checkTerm a f)
 | .handle h, fuel => (charge 1 fuel).bind (fun f=>checkHandle h f)
 | .ctor id tag a, fuel => (charge (1+natWeight id+natWeight tag) fuel).bind (fun f=>checkTerm a f)
 | _, fuel => charge 1 fuel

theorem checkTerm_eq (t : Term) (fuel : Nat) : checkTerm t fuel = charge (termWeight t) fuel := by
 induction t generalizing fuel <;> simp_all [checkTerm,termWeight,checkHandle_eq,checkBytes_eq,charge_add,Nat.add_assoc]

def checkFootprint : List RawHandle → Nat → Option Nat
 | [],fuel => charge 1 fuel
 | h::tail,fuel => (charge 1 fuel).bind (fun f=>(checkHandle h f).bind (fun f=>checkFootprint tail f))

theorem checkFootprint_eq (F : List RawHandle) (fuel : Nat) :
 checkFootprint F fuel = charge (footprintWeight F) fuel := by
 induction F generalizing fuel <;> simp_all [checkFootprint,footprintWeight,checkHandle_eq,charge_add,Nat.add_assoc]

theorem entryWeight_pos (e : Entry ds c) : 0<entryWeight e := by simp [entryWeight]; omega

theorem footprint_length_le (F : List RawHandle) : F.length≤footprintWeight F := by
 induction F <;> simp_all [footprintWeight]; omega

def checkEntry (e : Entry ds c) (fuel : Nat) : Option Nat :=
 (charge 2 fuel).bind (fun f=>(checkHandle e.handle.val f).bind (fun f=>
 (checkTerm e.value.val f).bind (fun f=>(checkFootprint e.footprint f).bind (fun f=>
 charge (natWeight e.cost+natWeight e.need) f))))

theorem checkEntry_eq (e : Entry ds c) (fuel : Nat) :
 checkEntry e fuel = charge (entryWeight e) fuel := by
 simp [checkEntry,entryWeight,checkHandle_eq,checkTerm_eq,checkFootprint_eq,charge_add,Nat.add_assoc]

def checkLength : List α → Nat → Bool
 | [], _ => true
 | _::_,0 => false
 | _::tail,n+1 => checkLength tail n

theorem checkLength_eq (xs : List α) (n : Nat) :
 checkLength xs n = decide (xs.length≤n) := by
 induction xs generalizing n with
 | nil => simp [checkLength]
 | cons x xs ih => cases n <;> simp [checkLength,ih]

theorem charge_isSome (n b : Nat) : (charge n b).isSome = decide (n≤b) := by
 simp [charge]; split <;> simp_all

end Lakeport.Memo.Bounded
