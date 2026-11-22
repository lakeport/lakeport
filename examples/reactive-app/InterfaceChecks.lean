import AppSchema
import Lakeport.App.Reaction
namespace ReactiveApp
open Lakeport Lakeport.App Lakeport.Signals ViewApi
set_option maxRecDepth 4000
set_option maxHeartbeats 2000000

def initial : Canonical schema := canonical AppSlice.initial
def stagedInitial : Staged schema := ⟨initial, {}⟩
def scratch (fuel : Nat) : Scratch schema := ⟨stagedInitial, [], fuel, 0⟩
def event (action : AppSlice.Action) : AppSlice.Event := ⟨AppSlice.initial.epoch, action⟩
def readCount : ReadM [] Nat := .read countHandle (fun value => .pure (natValue value))
def send (action : AppSlice.Action) : Action schema := .event (event action)
def editThenRead : TxnM schema Nat :=
  .dispatch (send (.counter .increment)) (.read readCount .pure)

def staged_count : Bool := decide ((run schema 8 editThenRead (scratch 8)).toOption.map Prod.fst = some 1)

def readTextTwice : ReadM [] (Term × Term) :=
  .read textHandle (fun a => .read textHandle (fun b => .pure (a.val, b.val)))
def two_targets_exhaust : Bool := decide ((run schema 8 (.read readTextTwice .pure) (scratch 5)).toOption = none)
def two_targets_one_budget : Bool := decide ((run schema 8 (.read readTextTwice .pure) (scratch 6)).toOption.map
      (fun pair => (pair.1, pair.2.remaining)) = some ((.string "0", .string "0"), 0))

def reverseResult := stage schema initial (event (.rows .reverse)) 0
def removedResult := stage schema initial (event (.rows (.remove 1))) 0
def appendedResult := removedResult.bind (fun p => stage schema p.state (event (.rows (.append 3 "Three"))) 1)
def reloadedResult := stage schema initial (event (.reload 1)) 0

def reverse_surviving_handles : Bool := decide (reverseResult.toOption.map (fun p => p.state.table.bindings.map Binding.handle) =
      some (initial.table.bindings.map Binding.handle))

def rowOne : RawHandle := ⟨0, 0, 7, 9, 12, 0, .prod .nat .string⟩
def rowTwo : RawHandle := ⟨0, 0, 7, 10, 13, 0, .prod .nat .string⟩
def rowThree : RawHandle := ⟨0, 0, 7, 11, 14, 0, .prod .nat .string⟩
def remove_disposes_owner : Bool := decide (removedResult.toOption.map
    (fun p => decide (Live p.state.table rowOne)) = some false)
def remove_preserves_survivor : Bool := decide (removedResult.toOption.map
    (fun p => decide (Live p.state.table rowTwo)) = some true)
def append_fresh_and_frontier : Bool := decide (appendedResult.toOption.map
    (fun p => (decide (Live p.state.table rowThree), p.state.table.authority.nextIndex)) = some (true, 15))

def reload_distinct_epochs : Bool := decide (reloadedResult.toOption.map
    (fun p => (p.state.table.authority.graphEpoch, p.state.table.authority.moduleEpoch)) = some (1, 0))
def reload_invalidates_old : Bool := decide (reloadedResult.toOption.map
    (fun p => decide (Live p.state.table countHandle.val)) = some false)

def rollbackProgram : TxnM schema Unit :=
  .dispatch (send .request)
    (.dispatch (send (.rows (.remove 1)))
      (.dispatch (send (.rows (.append 3 "Three"))) .reject))
def rollback_rejected : Bool := decide ((attempt schema 8 8 stagedInitial rollbackProgram).rejected =
    some ⟨.rejected, 3, .none⟩)
def sanitizer_old : Bool := decide (sanitize initial.table ⟨.semantic, 0, some countHandle.val, []⟩ =
    ⟨.semantic, 0, .oldLive countHandle.val⟩)
def sanitizer_tentative : Bool := decide (sanitize initial.table ⟨.semantic, 0, some rowThree, [rowThree]⟩ =
    ⟨.semantic, 0, .tentative 0⟩)

def unknownProjection : Canonical schema :=
  {initial with table := {initial.table with bindings :=
    ⟨handle 0 .nat, .source 99⟩ :: initial.table.bindings.tail}}
def unknown_projection_denied : Bool := decide ((checkProjection schema unknownProjection).toOption.isNone = true)

def requestTwice : TxnM schema Unit := dispatches schema [event .request, event .request]
def ordered_commands : Bool := decide ((prepareTxn schema 8 8 stagedInitial requestTwice).toOption.map Prepared.commands =
    some [commandEncode (.fetch ⟨AppSlice.initial.epoch, 1⟩ ""),
      commandEncode (.fetch ⟨AppSlice.initial.epoch, 2⟩ "")])

def reachable_initial_checked : Bool := decide ((checkProjection schema initial).toOption.isSome = true)
def initial_named_text : Bool := decide ((run schema 8 (.read (.read textHandle (fun value => .pure value.val)) .pure) (scratch 3)).toOption.map Prod.fst =
      some (.string "0"))
def ownerMismatch : Canonical schema := canonical {AppSlice.initial with epoch := ⟨8, 0, 0⟩}
def owner_mismatch_denied : Bool := (checkProjection schema ownerMismatch).toOption.isNone

def missingDisposal : Option (Canonical schema) :=
  (AppSlice.prepare AppSlice.initial (event (.rows (.remove 1)))).toOption.map
    (fun prepared => encoded schema prepared.state initial.table)
def missing_disposal_denied : Bool :=
  missingDisposal.any (fun state => (checkProjection schema state).toOption.isNone)

def root_cost_two : Bool :=
  match valAt (graphOf schema initial) registry 8 [] textHandle 2 with
  | .done (.ok value) [] _ 0 _ => value.val == .string "0"
  | _ => false

def declaration (parameter : Nat) (owner : RawHandle := countHandle.val) : SubDecl :=
  ⟨⟨owner, 0⟩, countHandle.val, 0, .nat parameter⟩
def declarationProgram (changed : Bool) : TxnM schema Unit :=
  .dispatch (.subscribe (declaration 1))
    (.dispatch (.subscribe (declaration (if changed then 2 else 1))) (.pure ()))
def subscriptionSnapshot (program : TxnM schema Unit) : Option (Nat × List Nat) :=
  (prepareTxn schema 8 8 stagedInitial program).toOption.map
    (fun p => (p.state.subscriptions.next, p.state.subscriptions.records.map SubRecord.id))
def subscription_identical_idempotent : Bool :=
  subscriptionSnapshot (declarationProgram false) == some (1, [0])
def subscription_changed_fresh : Bool :=
  subscriptionSnapshot (declarationProgram true) == some (2, [1])
def subscription_resubscribe_fresh : Bool :=
  subscriptionSnapshot (.dispatch (.subscribe (declaration 1))
    (.dispatch (.unsubscribe (declaration 1).key)
      (.dispatch (.subscribe (declaration 1)) (.pure ())))) == some (2, [1])
def disposalProgram : TxnM schema Unit :=
  .dispatch (.subscribe (declaration 1 rowOne))
    (.dispatch (send (.rows (.remove 1))) (.pure ()))
def subscription_owner_disposal : Bool := subscriptionSnapshot disposalProgram == some (1, [])
def subscription_rollback : Bool :=
  (attempt schema 8 8 stagedInitial (.dispatch (.subscribe (declaration 1)) .reject : TxnM schema Unit)).state.subscriptions == stagedInitial.subscriptions

def unboundHandle : TypedHandle .nat := (issue initial.table.authority 7 0 .nat).2
def unboundTable : IdentityTable [] := {initial.table with authority := (issue initial.table.authority 7 0 .nat).1}
def unbound_owner_denied : Bool :=
  match checkDecl unboundTable schema.reactions (declaration 1 unboundHandle.val) with
  | .error .unboundOwner => true | _ => false
def unbound_target_denied : Bool :=
  match checkDecl unboundTable schema.reactions {declaration 1 with target := unboundHandle.val} with
  | .error .unboundTarget => true | _ => false
def wrong_parameter_denied : Bool :=
  match checkDecl initial.table schema.reactions {declaration 1 with parameter := .string "bad"} with
  | .error .parameter => true | _ => false
def wrong_target_code_denied : Bool :=
  match checkDecl initial.table schema.reactions {declaration 1 with target := textHandle.val} with
  | .error .targetCode => true | _ => false

def concreteReactions : ReactionRegistry schema where
  body := fun _ _ _ _ _ _ => .dispatch (send (.counter .increment)) (.pure ())
def concrete_reaction_runs : Bool :=
  match reactionTxn schema concreteReactions (declaration 1) (.nat 0) (.nat 1) with
  | .error _ => false
  | .ok program => (prepareTxn schema 8 8 stagedInitial program).toOption.any
      (fun prepared => prepared.state.canonical.domain == encode
        {AppSlice.initial with counter := ⟨1, by decide⟩})

def fabricated_subject_none : Bool :=
  (sanitize initial.table ⟨.semantic, 0, some rowThree, []⟩).subject == .none
def old_disposed_subject_none : Bool :=
  let old := {initial.table with authority := markDisposed initial.table.authority rowOne}
  (sanitize old ⟨.semantic, 0, some rowOne, old.authority.issued⟩).subject == .none
def rowFour : RawHandle := ⟨0, 0, 7, 12, 15, 0, .prod .nat .string⟩
def two_allocations_local_ordinal : Bool :=
  (sanitize initial.table ⟨.semantic, 0, some rowFour,
    initial.table.authority.issued ++ [rowThree, rowFour]⟩).subject == .tentative 1
def duplicate_provenance_first_order : Bool :=
  (sanitize initial.table ⟨.semantic, 0, some rowFour,
    initial.table.authority.issued ++ [rowThree, rowFour, rowThree, rowFour]⟩).subject == .tentative 1
def cross_epoch_provenance : Bool := reloadedResult.toOption.any (fun p =>
  (sanitize initial.table ⟨.semantic, 0, some (rebaseHandle 1 countHandle.val),
    p.state.table.authority.issued⟩).subject == .tentative 0)
def disposed_candidate_ordinal : Bool :=
  let issued := issue initial.table.authority 11 0 (.prod .nat .string)
  let disposed := markDisposed issued.1 issued.2.val
  (sanitize initial.table ⟨.semantic, 0, some issued.2.val, disposed.issued⟩).subject == .tentative 0

def unknown_reaction_parameter_code : Bool :=
  match checkDecl initial.table (fun _ => some ⟨.handle (.named 999), .nat⟩) (declaration 1) with
  | .error .unknownCode => true | _ => false
def unknown_reaction_target_code : Bool :=
  match checkDecl initial.table (fun _ => some ⟨.nat, .named 999⟩) (declaration 1) with
  | .error .unknownCode => true | _ => false

def subscriptionChecks : List (String × Bool) :=
  [("subscription_identical_idempotent", subscription_identical_idempotent),
   ("subscription_changed_fresh", subscription_changed_fresh),
   ("subscription_resubscribe_fresh", subscription_resubscribe_fresh),
   ("subscription_owner_disposal", subscription_owner_disposal),
   ("subscription_rollback", subscription_rollback),
   ("unbound_owner_denied", unbound_owner_denied), ("unbound_target_denied", unbound_target_denied),
   ("wrong_parameter_denied", wrong_parameter_denied), ("wrong_target_code_denied", wrong_target_code_denied),
   ("concrete_reaction_runs", concrete_reaction_runs),
   ("fabricated_subject_none", fabricated_subject_none), ("old_disposed_subject_none", old_disposed_subject_none),
   ("two_allocations_local_ordinal", two_allocations_local_ordinal),
   ("duplicate_provenance_first_order", duplicate_provenance_first_order),
   ("cross_epoch_provenance", cross_epoch_provenance), ("disposed_candidate_ordinal", disposed_candidate_ordinal),
   ("unknown_reaction_parameter_code", unknown_reaction_parameter_code),
   ("unknown_reaction_target_code", unknown_reaction_target_code)]

def checksExtra : List (String × Bool) :=
  [("owner_mismatch_denied", owner_mismatch_denied),
   ("missing_disposal_denied", missing_disposal_denied), ("root_cost_two", root_cost_two)]

def checks : List (String × Bool) :=
  [("staged_count", staged_count),
   ("two_targets_exhaust", two_targets_exhaust),
   ("two_targets_one_budget", two_targets_one_budget),
   ("reverse_surviving_handles", reverse_surviving_handles),
   ("remove_disposes_owner", remove_disposes_owner),
   ("remove_preserves_survivor", remove_preserves_survivor),
   ("append_fresh_and_frontier", append_fresh_and_frontier),
   ("reload_distinct_epochs", reload_distinct_epochs),
   ("reload_invalidates_old", reload_invalidates_old),
   ("rollback_rejected", rollback_rejected),
   ("sanitizer_old", sanitizer_old),
   ("sanitizer_tentative", sanitizer_tentative),
   ("unknown_projection_denied", unknown_projection_denied),
   ("ordered_commands", ordered_commands),
   ("reachable_initial_checked", reachable_initial_checked),
   ("initial_named_text", initial_named_text)]

end ReactiveApp

def main : IO Unit := do
  for (name, passed) in ReactiveApp.checks ++ ReactiveApp.checksExtra ++ ReactiveApp.subscriptionChecks do
    unless passed do throw (IO.userError ("FAIL: " ++ name))
    IO.println ("PASS: " ++ name)

