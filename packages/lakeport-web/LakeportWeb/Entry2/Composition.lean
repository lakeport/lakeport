import LakeportWeb.Entry2.ConcreteLaws
import LakeportWeb.Wire2.Productivity
namespace Lakeport.Web.Entry2
open Lakeport Host.Renderer Wire2
variable {D Msg Meta Ref CE IE : Type}

def rangeResult (spec : Session2.Spec D Msg Meta Ref CE IE E F C) : Result spec :=
  .refused (.resource .wireValueOutOfRange) (.base (.resource .wireValueOutOfRange))

def admit (adapter : Adapter Meta Ref CE IE) (spec : Session2.Spec D Msg Meta Ref CE IE E F C)
    (request : Session2.Request) (candidate : Session2.Prepared spec) (caps : Caps) : Result spec :=
  match shape candidate with
  | .error error => .terminal (.encoder (.shape error))
  | .ok () =>
    match project adapter spec request candidate with
    | .error .outOfRange => rangeResult spec
    | .error error => .terminal (.encoder (.projection error))
    | .ok value =>
      let required := needs value
      match narrowNeeds required with
      | .error _ => rangeResult spec
      | .ok words =>
        if required.needPublic > caps.publicCap.toNat ∨ required.needHeld > caps.heldCap.toNat then
          .refused (.capacity required.needPublic required.needHeld)
            (.base (.capacity words.publicWord words.heldWord))
        else
          match Reply2.encode value.publicMessage with
          | .error error => .terminal (.encoder (.reply error))
          | .ok publicBytes =>
            match Snapshot.encodeOptional value.snapshot with
            | .error error => .terminal (.encoder (.snapshot error))
            | .ok heldBytes => .installed candidate ⟨publicBytes,heldBytes⟩

def finish (adapter : Adapter Meta Ref CE IE) (spec : Session2.Spec D Msg Meta Ref CE IE E F C)
    (request : Session2.Request) (preparation : Session2.Preparation spec) (caps : Caps) : Result spec :=
  match preparation with
  | .prepared candidate => admit adapter spec request candidate caps
  | .internalFault fault => .terminal (.fault fault)
  | .rejected reason =>
    match adapter.rejection reason with
    | .ok wire => .refused reason wire
    | .error .outOfRange => .refused reason (.base (.resource .wireValueOutOfRange))
    | .error error => .terminal (.rejectionMapping reason error)

def enter (adapter : Adapter Meta Ref CE IE) (spec : Session2.Spec D Msg Meta Ref CE IE E F C)
    (prior : Session2.State spec) (raw : Wire.Raw.Bytes) (caps : Caps) : Result spec :=
  if allowed caps then
    match Request2.decode raw with
    | .error error =>
      match Model.requestDecode error with
      | some wire => .undecoded error wire
      | none => .terminal (.requestMapping error)
    | .ok decoded =>
      let request := Model.request decoded
      let preparation := Session2.prepare spec prior request
      finish adapter spec request preparation caps
  else .preflight

theorem enter_preflight (adapter : Adapter Meta Ref CE IE) (spec : Session2.Spec D Msg Meta Ref CE IE E F C)
    (prior : Session2.State spec) (raw : Wire.Raw.Bytes) (caps : Caps) (gated : allowed caps = false) :
    enter adapter spec prior raw caps = .preflight := by simp [enter,gated]

theorem enter_decoded (adapter : Adapter Meta Ref CE IE) (spec : Session2.Spec D Msg Meta Ref CE IE E F C)
    (prior : Session2.State spec) (raw : Wire.Raw.Bytes) (caps : Caps) (decoded : Request2.Request)
    (validCaps : allowed caps = true) (decodedRaw : Request2.decode raw = .ok decoded) :
    enter adapter spec prior raw caps =
      finish adapter spec (Model.request decoded) (Session2.prepare spec prior (Model.request decoded)) caps := by
  simp [enter,validCaps,decodedRaw]

theorem finish_fault (adapter : Adapter Meta Ref CE IE) (spec : Session2.Spec D Msg Meta Ref CE IE E F C)
    (request : Session2.Request) (fault : Session2.Fault CE) (caps : Caps) :
    finish adapter spec request (.internalFault fault) caps = .terminal (.fault fault) := rfl

theorem finish_mapping_range (adapter : Adapter Meta Ref CE IE) (spec : Session2.Spec D Msg Meta Ref CE IE E F C)
    (request : Session2.Request) (reason : Session2.Reject Ref CE IE) (caps : Caps)
    (failed : adapter.rejection reason = .error .outOfRange) :
    finish adapter spec request (.rejected reason) caps =
      .refused reason (.base (.resource .wireValueOutOfRange)) := by simp [finish,failed]
end Lakeport.Web.Entry2
