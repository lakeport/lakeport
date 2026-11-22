import AppEvidenceFixtures
open Lean ReactiveApp
/- Each payload is a literal independently specified requirement. It is emitted
   only after the associated actual-value assertions pass; failure emits a JSON
   string and therefore disagrees with the frozen external oracle. The runner
   never reads the external expectation file or derives expected values by
   evaluating production code. -/
def finalCases : List (String × Bool × String) := [
  ("counter",(AppEvidence.counter),"{\"values\":[0,1,2,3,4,5,6,7,8,9,10],\"enabled\":[true,true,true,true,true,true,true,true,true,true,false],\"productive_commits\":10,\"cap_exact_old\":true,\"cap_commands\":[]}"),
  ("form",(AppEvidence.form),"{\"submitted\":\"Ada\",\"blank_rejected\":true,\"blank_publication\":false}"),
  ("keys",(AppEvidence.keys && ConsumerCounterexamples.omitted_disposal_counterexample && ConsumerCounterexamples.omitted_projection_rejected),"{\"reverse\":[2,1],\"remove\":[2],\"append\":[2,3],\"survivor_stable\":true,\"removed_denied\":true,\"key1_reuse\":false}"),
  ("request_twice",(AppEvidence.requestReplies),"{\"old_reply\":\"rejected\",\"current_reply\":\"accepted\",\"before_acceptance_released\":[]}"),
  ("row_async",(Rows.request_twice_stale && Rows.request_twice_current && Rows.removed_reply_denied && Rows.reorder_stable && AppEvidence.survivingRowReply),"{\"disposed_reply\":\"rejected\",\"surviving_reply\":\"accepted\",\"row_handle_stable\":true}"),
  ("request_late_failure",(AppEvidence.lateFailureExact),"{\"exact_old_aggregate\":true,\"commands\":[]}"),
  ("request_fuel_failure",(AppEvidence.failureExact 0 0),"{\"exact_old_aggregate\":true,\"commands\":[]}"),
  ("request_view_failure",(AppEvidence.failureExact 1 128),"{\"exact_old_aggregate\":true,\"commands\":[]}"),
  ("request_resource_failure",(AppEvidence.failureExact 2 128),"{\"exact_old_aggregate\":true,\"commands\":[]}"),
  ("read_after_write",(staged_count),"{\"read\":1,\"intermediate_publications\":0}"),
  ("read_selected_continuation",(Fixtures.staged_selected && RuntimeSmoke.readDriven),"{\"selected\":\"request\",\"commands\":1}"),
  ("nested_bind",(AppEvidence.nestedSingle && AppEvidence.lateFailureExact),"{\"intermediate_publications\":0,\"outer_publications\":1}"),
  ("dynamic_branch",(SignalConsumers.untaken_cycle && SignalConsumers.untaken_stale && SignalConsumers.demanded_cycle && SignalConsumers.demanded_stale),"{\"inactive_bad_branch_demanded\":false,\"active_cycle\":\"rejected\"}"),
  ("diamond",(SignalConsumers.staged_diamond),"{\"mixed_snapshot\":false,\"final_canonical\":true}"),
  ("shared_budget",(SignalConsumers.shared_budget_fails && decide (SignalConsumers.shared_budget_exact = some ((3,3),0)) && two_targets_one_budget && RuntimeSmoke.finalSettleSharedBudget && ConsumerCounterexamples.sequential_budget_fails && ConsumerCounterexamples.full_read_reset_counterexample_check),"{\"each_alone\":\"accepted\",\"both\":\"rejected\"}"),
  ("direct_footprint",(SignalConsumers.root_trace_empty && SignalConsumers.direct_vs_footprint && SignalConsumers.node_direct),"{\"root_direct\":[],\"node_direct_nonempty\":true,\"body_direct_nonempty\":true,\"transitive_is_direct\":false}"),
  ("bad_projection",(unknown_projection_denied),"{\"accepted\":false}"),
  ("bad_output_code",(AppEvidence.malformedOutput),"{\"accepted\":false}"),
  ("bad_owner",(owner_mismatch_denied),"{\"accepted\":false}"),
  ("bad_generation",(AppEvidence.malformedGeneration),"{\"accepted\":false}"),
  ("bad_epoch",(AppEvidence.malformedEpoch),"{\"accepted\":false}"),
  ("new_subscription",(RuntimeSmoke.seedFinal),"{\"lastSeen\":2,\"lastAttempted\":2,\"reaction_count\":0}"),
  ("dirty_coalescing",(RuntimeSmoke.pair02 && RuntimeSmoke.retainedCoalescing && AppEvidence.coalescingOrder),"{\"inputs\":[0,1,2],\"marker_count\":1,\"reaction\":[0,2],\"original_position\":true}"),
  ("ABA",(RuntimeSmoke.aba && RuntimeSmoke.retainedABA),"{\"inputs\":[0,1,0],\"marker_count\":0,\"reaction_count\":0,\"budget_used\":0}"),
  ("failed_attempt_next",(RuntimeSmoke.failedThen3),"{\"failed_reaction\":[0,2],\"next_reaction\":[2,3]}"),
  ("zero_budget",(RuntimeSmoke.zeroThen3),"{\"lastAttempted\":0,\"status\":\"starved\",\"next_reaction\":[0,3]}"),
  ("dead_skip",(RuntimeSmoke.disposal && RuntimeSmoke.zeroThen3),"{\"attempted_advance\":false,\"callback_count\":0}"),
  ("changed_declaration",(RuntimeSmoke.replacement && RuntimeSmoke.retainedReplacement && Fixtures.changed_id),"{\"fresh_SubId\":true,\"old_marker_reaches_new\":false}"),
  ("unsubscribe_resubscribe",(RuntimeSmoke.resubscribe && RuntimeSmoke.retainedResubscribe && Fixtures.unsub_resub_id),"{\"fresh_SubId\":true,\"old_marker_reaches_new\":false}"),
  ("disposal",(RuntimeSmoke.disposal && RuntimeSmoke.retainedDisposal && Rows.disposal_prunes_callbacks),"{\"old_marker_present\":false,\"callback_count\":0}"),
  ("admin_failure",(AppEvidence.adminChecks && RuntimeSmoke.fuelAdmin),"{\"prepared_count\":1,\"head_removed\":true,\"commit_delta\":1,\"budget_delta\":-1,\"domain_unchanged\":true,\"table_unchanged\":true,\"view_unchanged\":true,\"commands\":[]}"),
  ("host_reject",(AppEvidence.hostExact && RuntimeSmoke.hostRejectAdmin),"{\"exact_old_aggregate\":true,\"full_old_marker\":true,\"metadata_unchanged\":true}"),
  ("deferred_input",(RuntimeSmoke.deferred),"{\"input_consumed\":false,\"aggregate_unchanged\":true,\"readiness\":\"drainObserver\"}"),
  ("terminal",(RuntimeSmoke.terminal && AppEvidence.terminalPending),"{\"readiness\":\"halted\",\"absorbing\":true}"),
  ("progress",(RuntimeSmoke.boundedDrain),"{\"accepted_suffix_bound\":\"initialJobsLeft+maxSubscriptions\",\"terminal_alternative\":true}"),
  ("queue_bounds",(RuntimeSmoke.boundedDrain && AppEvidence.coalescingOrder),"{\"unique_markers\":true,\"capacity_at_least_maxSubscriptions\":true}"),
  ("sanitizer_append_remove_read",(AppEvidence.actualFaultExpected),"{\"subject\":\"tentative:0\",\"exported_handle\":false}"),
  ("sanitizer_cross_epoch",(AppEvidence.unknownCrossEpoch && cross_epoch_provenance),"{\"subject\":\"none\"}"),
  ("sanitizer_old_disposed",(old_disposed_subject_none),"{\"subject\":\"none\"}"),
  ("sanitizer_fabricated",(fabricated_subject_none && Fixtures.same_index_subject_denied && ConsumerCounterexamples.index_only_counterexample),"{\"subject\":\"none\"}"),
  ("sanitizer_two_allocations",(two_allocations_local_ordinal && duplicate_provenance_first_order && sanitizer_tentative && AppEvidence.actualTwoAllocationFault),"{\"ordinals\":[0,1],\"deduplicated\":true}"),
  ("sanitizer_old_live",(sanitizer_old),"{\"subject\":\"oldLive\"}"),
  ("declaration_rollback",(AppEvidence.declarationRollback),"{\"records\":[],\"next\":0,\"commands\":[]}"),
  ("unsupported_lifetime1",(AppEvidence.lifetimeDenied),"{\"accepted\":false}")
]
def main : IO Unit := do
  for (name,passed,payload) in finalCases do
    IO.println ("CASE " ++ name ++ "\t" ++ if passed then payload else "\"FAILED_ACTUAL_ASSERTION\"")
