import LakeportWeb.Consumer
import LakeportWeb.ReferenceCommand
import Candidate

namespace Lakeport.Web.Consumers

open Lakeport.Web.Reference
open Lakeport.Web.Wire
open Lakeport.Host.Protocol

private theorem list_view_valid (state : ViewApi.KeyedList.State) :
    (ViewApi.KeyedList.view state).valid = true := by
  unfold ViewApi.KeyedList.view ViewApi.keyed ViewApi.View.valid
  rw [Bool.and_eq_true]
  constructor
  · exact decide_eq_true (ViewApi.KeyedList.unique_children state)
  · apply List.all_eq_true.mpr
    intro pair _
    obtain ⟨row, _, eq⟩ := List.mem_map.mp pair.property
    simp [← eq, ViewApi.KeyedList.rowView, ViewApi.View.valid, ViewApi.View.group, ViewApi.ElementProps.valid, ViewApi.ElementContent.allowsChildren]

private theorem app_view_valid (state : AppSlice.State) :
    (AppSlice.view state).valid = true := by
  simp [AppSlice.view, ViewApi.View.valid, ViewApi.View.group, ViewApi.ElementProps.valid, ViewApi.ElementContent.allowsChildren, ViewApi.View.map, ViewApi.ElementProps.map, ViewApi.ElementContent.map,
    ViewApi.Counter.view, ViewApi.Form.view,
    ViewApi.KeyedList.view, ViewApi.keyed,
    ViewApi.KeyedList.children, ViewApi.KeyedList.rowView]
  simpa [ViewApi.KeyedList.children, List.map_map, Function.comp_def] using
    ViewApi.KeyedList.unique_children (AppSlice.listState state)

private theorem app_mapped_valid (state : AppSlice.State)
    (event : AppSlice.Event → E') (field : AppSlice.Field → F') :
    ((AppSlice.view state).map event field).valid = true := by
  rw [ViewApi.View.map_valid]
  exact app_view_valid state

/-- The original AppSlice.hostStep is the only event authority. -/
def appEvent (state : AppSlice.State) (_ : True) (event : AppSlice.Event) :
    Decision AppSlice.State AppSlice.Event AppSlice.Field AppSlice.Command
      AppSlice.view (fun _ => True) := by
  let output := AppSlice.hostStep state event
  cases h : output.rejected with
  | some _ => exact .denied
  | none =>
      exact .accepted ⟨output.state, trivial,
        AppSlice.accepted_view_valid state event (by simpa [output] using h),
        output.commands⟩

def appExternal (state : AppSlice.State) (h : True) : External →
    Decision AppSlice.State AppSlice.Event AppSlice.Field AppSlice.Command
      AppSlice.view (fun _ => True)
  | .baseReply ticketEpoch request value =>
      appEvent state h ⟨state.epoch, .reply ⟨ticketEpoch.toCore, request⟩ value⟩
  | .rowReply .. => .noHandler

def appCommandBody (_id : CommandId) : AppSlice.Command → CommandBody
  | .fetch ticket query =>
      .fetchBase
        (Wire.Request.AppTicketEpoch.ofCore ticket.epoch) ticket.request query

/-- `True` adds no redundant domain check: AppSlice.State itself stores the
    counter bound, unique row keys, and allocation proof. The trusted initial
    term and actual core handlers construct those dependent fields. View
    validity remains a separate checked-view witness in `Consumer`. -/
def app : Consumer AppSlice.State AppSlice.Event AppSlice.Field
    AppSlice.Command External :=
  ⟨AppSlice.initial, fun _ => True, trivial, AppSlice.view,
   app_view_valid AppSlice.initial, AppSlice.route,
   appEvent, appExternal⟩

private theorem candidate_view_valid (state : AuthoringTrial.State) :
    (AuthoringCandidate.view state).valid = true := by
  simp [AuthoringCandidate.view, AuthoringCandidate.rowView,
    ViewApi.View.valid, ViewApi.View.group, ViewApi.ElementProps.valid, ViewApi.ElementContent.allowsChildren]
  constructor
  · exact app_mapped_valid state.base _ _
  · simpa [ViewApi.KeyedList.children, AppSlice.listState,
      List.map_map, Function.comp_def] using
      ViewApi.KeyedList.unique_children (AppSlice.listState state.base)

/-- Candidate.step remains the event and publication authority; validity of
    every Candidate view follows structurally from its proof-bearing rows. -/
def candidateEvent (state : AuthoringTrial.State) (_ : True)
    (event : AuthoringTrial.Event) :
    Decision AuthoringTrial.State AuthoringTrial.Event AppSlice.Field
      AuthoringTrial.Command AuthoringCandidate.view (fun _ => True) := by
  let output := AuthoringCandidate.step state event
  cases h : output.rejected with
  | some _ => exact .denied
  | none =>
      exact .accepted ⟨output.state, trivial,
        candidate_view_valid output.state,
        output.commands⟩

def candidateExternal (state : AuthoringTrial.State) (h : True) :
    External →
    Decision AuthoringTrial.State AuthoringTrial.Event AppSlice.Field
      AuthoringTrial.Command AuthoringCandidate.view (fun _ => True)
  | .baseReply ticketEpoch request value =>
      candidateEvent state h
        ⟨state.base.epoch, .base (.reply ⟨ticketEpoch.toCore, request⟩ value)⟩
  | .rowReply ticketEpoch key serial value =>
      candidateEvent state h
        ⟨state.base.epoch, .reply ⟨ticketEpoch.toCore, key, serial⟩ value⟩

def candidateCommandBody (_id : CommandId) :
    AuthoringTrial.Command → CommandBody
  | .base (.fetch ticket query) =>
      .fetchBase
        (Wire.Request.AppTicketEpoch.ofCore ticket.epoch) ticket.request query
  | .fetch ticket query =>
      .fetchRow
        (Wire.Request.AppTicketEpoch.ofCore ticket.epoch)
        ticket.key ticket.serial query

/-- AuthoringTrial.State contains the proof-bearing AppSlice.State; its row
    ticket and pending lists are governed by Candidate.step and RowAdapter. -/
def candidate : Consumer AuthoringTrial.State AuthoringTrial.Event AppSlice.Field
    AuthoringTrial.Command External :=
  ⟨AuthoringCandidate.initial, fun _ => True, trivial, AuthoringCandidate.view,
   candidate_view_valid AuthoringCandidate.initial,
   (fun field value => ⟨field.epoch, .base (AppSlice.route field value).action⟩),
   candidateEvent, candidateExternal⟩

end Lakeport.Web.Consumers
