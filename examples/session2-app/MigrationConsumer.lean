import LakeportWeb.Consumer
import LakeportWeb.Wire.Epochs
import Candidate

namespace Lakeport.Web.MigrationConsumer
namespace Input
open Lakeport.Web.Wire.Request Lakeport.Host.Protocol
inductive External where
  | baseReply (ticketEpoch : AppTicketEpoch Nat) (request value : Nat)
  | rowReply (ticketEpoch : AppTicketEpoch Nat) (key serial value : Nat)
  deriving Repr, DecidableEq

inductive Payload (X : Type) where
  | capture (serial capturedGen : Nat) (kind : EventKind)
      (compSeq : Nat) (text : String) (origin : Origin)
  | ack (generation hostDeliveryCommitId : Nat)
  | presentationFailed (generation : Nat)
  | recoverHostInvariant (generation : Nat)
  | external (payload : X)
  | retire
  | initialize
  deriving Repr, DecidableEq

structure Message (X : Type) where
  epoch : HostEpoch Nat
  transportSeq : Nat
  payload : Payload X
  deriving Repr, DecidableEq

abbrev FirstPortMessage := Message External


end Input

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
  simp [AppSlice.view, ViewApi.View.valid, ViewApi.View.map, ViewApi.ElementProps.map, ViewApi.ElementContent.map, ViewApi.View.group, ViewApi.ElementProps.valid, ViewApi.ElementContent.allowsChildren,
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

def appExternal (state : AppSlice.State) (h : True) : Input.External →
    Decision AppSlice.State AppSlice.Event AppSlice.Field AppSlice.Command
      AppSlice.view (fun _ => True)
  | .baseReply ticketEpoch request value =>
      appEvent state h ⟨state.epoch, .reply ⟨ticketEpoch.toCore, request⟩ value⟩
  | .rowReply .. => .noHandler

/-- `True` adds no redundant domain check: AppSlice.State itself stores the
    counter bound, unique row keys, and allocation proof. The trusted initial
    term and actual core handlers construct those dependent fields. View
    validity remains a separate checked-view witness in `Consumer`. -/
def app : Consumer AppSlice.State AppSlice.Event AppSlice.Field
    AppSlice.Command Input.External :=
  ⟨AppSlice.initial, fun _ => True, trivial, AppSlice.view,
   app_view_valid AppSlice.initial, AppSlice.route,
   appEvent, appExternal⟩


end Lakeport.Web.MigrationConsumer
