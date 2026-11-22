import LakeportWeb.Session2.Trace
namespace Lakeport.Web.Session2

/-- Projection never renumbers a call, including after an arbitrary refusal. -/
theorem projectOccurrence_position (spec : Spec D Msg Meta Ref CE IE E F C) (occurrence : Occurrence spec)
    (projected : ProjectedCall D E F C) (found : projectOccurrence spec occurrence = some projected) :
    projected.position = occurrence.position := by
  unfold projectOccurrence at found
  cases delivery : occurrence.delivery <;> simp only [delivery] at found
  case installed candidate =>
    cases input : projectedInput spec occurrence.prior occurrence.invocation.request candidate with
    | none => simp [input] at found
    | some pair =>
        cases pair
        simp [input] at found
        cases found
        rfl
  all_goals contradiction

theorem projectCalls_positions_sublist (spec : Spec D Msg Meta Ref CE IE E F C)
    (occurrences : List (Occurrence spec)) :
    ((projectCalls spec occurrences).map (·.position)).Sublist (occurrences.map (·.position)) := by
  induction occurrences with
  | nil => exact .slnil
  | cons head tail ih =>
      cases found : projectOccurrence spec head with
      | none =>
          simpa [projectCalls,List.filterMap_cons,found] using List.Sublist.cons head.position ih
      | some projected =>
          have position := projectOccurrence_position spec head projected found
          simpa [projectCalls,List.filterMap_cons,found,position] using List.Sublist.cons_cons head.position ih

/-- Every original invocation, including pending and preflight stutters, retains
    its original list position independently of transport sequence. -/
theorem runCalls_positions (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec)
    (position : Nat) (calls : List Invocation) :
    ((runCalls spec initial position calls).2.map (·.position)) = List.range' position calls.length := by
  induction calls generalizing initial position with
  | nil => rfl
  | cons call rest ih =>
      simpa [runCalls,List.range'] using congrArg (List.cons position)
        (ih (step spec initial call.request call.verdict).state (position+1))

theorem actual_projection_positions (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec)
    (position : Nat) (calls : List Invocation) :
    ((projectCalls spec (runCalls spec initial position calls).2).map (·.position)).Sublist
      (List.range' position calls.length) := by
  rw [← runCalls_positions spec initial position calls]
  exact projectCalls_positions_sublist spec _
end Lakeport.Web.Session2
