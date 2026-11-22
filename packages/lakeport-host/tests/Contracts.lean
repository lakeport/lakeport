import LakeportHost
open Lakeport Lakeport.Host

def empty : HostTree := ⟨⟨1, 0, 0⟩, [], [], 0, 3⟩
def n0 : NodeId := (nextNodeId empty).get (by decide)
def one : HostTree := (applyOp empty (.create n0 (.element {}))).state
def n1 : NodeId := (nextNodeId one).get (by decide)
def two : HostTree := (applyOp one (.create n1 (.text "child"))).state
def mounted : HostTree := (applyOp two (.place n1 (some n0) 0)).state
example : wellFormed empty = true := by decide
example : wellFormed mounted = true := by decide
example : mounted.roots = [n0] := by decide
example : (findNode mounted n0).map Node.children = some [n1] := by decide
example : (applyOp mounted (.setText n1 "new")).error = none := by decide
example : (applyOp mounted (.setElement n1 {content := .input {value := "bad", field := ()}} (.write "bad"))).error = some .wrongKind := by decide
example : (applyOp mounted (.place n0 (some n0) 0)).error = some .cycle := by decide
example : (applyOp mounted (.place n1 none 2)).error = some .invalidPlacement := by decide
example : (applyOp mounted (.create n0 (.element {}))).error = some .duplicateId := by decide
example : (applyOp mounted (.remove n0)).state.nodes = [] := by decide
example : (applyOp mounted (.remove n0)).state.nextId = 2 := by decide
example : (applyBatch mounted [.setText n1 "changed", .setElement n1 {content := .input {value := "bad", field := ()}} (.write "bad")]).state = mounted := by decide
example : (applyBatch mounted [.setText n1 "changed", .setElement n1 {content := .input {value := "bad", field := ()}} (.write "bad")]).error = some .wrongKind := by decide
example : (applyOp {empty with capacity := 0} (.create n0 (.element {}))).error = some .allocationExhausted := by decide
example : (applyOp one (.create n1 (.element {}))).state.nextId = 2 := by decide
-- Malformed forests discriminate duplicate incoming edges, dead edges, cycles and orphans.
example : graphError {one with roots := [n0, n0]} = .duplicateReference := by decide
example : graphError {one with roots := [n1]} = .danglingReference := by decide
example : graphError {one with roots := [], nodes := [⟨n0, (.element {}), [n0]⟩]} = .cycle := by decide
example : graphError {one with roots := []} = .unreachableNode := by decide
example : wellFormed {one with roots := [], nodes := [⟨n0, (.element {}), [n0]⟩]} = false := by decide
example : ViewApi.ChildAddress.position 1 ≠ ViewApi.ChildAddress.keyed ⟨0, 0, 1⟩ := by decide

open Lakeport.Host.Protocol
def observation : TextObservation := ⟨n0, "edit", some "edit", false, 0, 0⟩
example : needsValueWrite "edit" observation = false := by decide
example : needsValueWrite "old" observation = true := by decide
example : needsValueWrite "transformed" observation = true := by decide
example : needsValueWrite "old" {observation with composing := true} = false := by decide
example : effectiveValue "old" {observation with composing := true} = "edit" := by decide
example : capacityGate (17 : Nat) 23 4 false = (17, .replyTooLarge) := by decide
#print axioms Lakeport.Host.checkedOp_valid
#print axioms Lakeport.Host.prepareBatch_valid
#print axioms Lakeport.Host.batch_error_atomic
#print axioms Lakeport.Host.batch_success_valid
#print axioms Lakeport.Host.Protocol.oversize_exact_old
#print axioms Lakeport.Host.Protocol.composing_no_value_write
#print axioms Lakeport.Host.Protocol.watermark_nondecreasing
