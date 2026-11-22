import LakeportWeb.Entry2.Composition
namespace Lakeport.Web.Entry2
open Lakeport Host.Renderer Wire2
variable {D Msg Meta Ref CE IE : Type}

theorem finish_rejected_bytes (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (reason : Session2.Reject Ref CE IE) (caps : Caps) (wire : RejectX.Reason)
    (mapped : adapter.rejection reason = .ok wire) :
    finish adapter spec request (.rejected reason) caps = .refused reason wire ∧
    Result.outputs (finish adapter spec request (.rejected reason) caps) = ⟨fixedBytes wire,[]⟩ ∧
    RejectX.encode wire = .ok (fixedBytes wire) := by
  exact ⟨by simp [finish,mapped],by simp [finish,mapped,Result.outputs],fixedBytes_encode wire⟩

theorem finish_rejected_range_bytes (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : Session2.Request) (reason : Session2.Reject Ref CE IE) (caps : Caps)
    (mapped : adapter.rejection reason = .error .outOfRange) :
    Result.core prior (finish adapter spec request (.rejected reason) caps) = some (.rejected prior reason) ∧
    Result.outputs (finish adapter spec request (.rejected reason) caps) =
      ⟨fixedBytes (.base (.resource .wireValueOutOfRange)),[]⟩ := by
  simp [finish,mapped,Result.core,Result.outputs]

theorem finish_rejected_mapping_fault (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : Session2.Request) (reason : Session2.Reject Ref CE IE) (caps : Caps)
    (error : Model.Error) (mapped : adapter.rejection reason = .error error) (nonrange : error ≠ .outOfRange) :
    finish adapter spec request (.rejected reason) caps = .terminal (.rejectionMapping reason error) ∧
    Result.core prior (finish adapter spec request (.rejected reason) caps) = some (.rejected prior reason) ∧
    erase prior (finish adapter spec request (.rejected reason) caps) = (prior,[],[]) := by
  cases error <;> simp_all [finish,Result.core,erase,Result.state,Result.outputs]

theorem admit_projection_range (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (candidate : Session2.Prepared spec) (caps : Caps)
    (shaped : shape candidate = .ok ())
    (failed : project adapter spec request candidate = .error .outOfRange) :
    admit adapter spec request candidate caps = rangeResult spec ∧
    Result.verdict (admit adapter spec request candidate caps) = some (.resource .wireValueOutOfRange) ∧
    Result.outputs (admit adapter spec request candidate caps) =
      ⟨fixedBytes (.base (.resource .wireValueOutOfRange)),[]⟩ := by
  simp [admit,shaped,failed,rangeResult,Result.verdict,Result.outputs]

theorem admit_narrow_range (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (candidate : Session2.Prepared spec) (caps : Caps) (value : Projected) (error : Model.Error)
    (shaped : shape candidate = .ok ()) (projected : project adapter spec request candidate = .ok value)
    (failed : narrowNeeds (needs value) = .error error) :
    admit adapter spec request candidate caps = rangeResult spec ∧ error = .outOfRange := by
  exact ⟨by simp [admit,shaped,projected,failed],narrowNeeds_error_outOfRange _ _ failed⟩
end Lakeport.Web.Entry2
