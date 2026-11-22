import LakeportWeb.Session2.AppOffsetRecovery
namespace Lakeport.Web.Session2.App
open Lakeport.App Producer Signals DataCodec Host Host.Protocol Host.Renderer
section
variable {s : Schema} {plan : RuntimePlan s} {companion : Companion s plan}
  {mounted : CommandBytes.Mounted s} {descriptor : Bytes} {profile : Profile} {fuel : Nat} {mode : Mode}
local notation "configured" => specification s plan companion mounted descriptor profile fuel mode

theorem pending_offset_all (pending : Pending configured)
    (request : Request) :
    AllPrepared (fun candidate => Offset configured candidate.next) (preparePending configured pending request) := by
  unfold preparePending
  split
  · trivial
  · rename_i epoch
    split
    · trivial
    · rename_i sequence
      split
      · trivial
      · cases payload : request.payload <;> simp only [payload]
        case «initialize» =>
          split
          · exact rendererFailure_allPrepared _ _
          · rename_i replica ops done
            exact boot_offset s plan companion mounted descriptor profile fuel mode pending replica ops
              (prepareInitial_source configured pending replica ops done)
        all_goals trivial
end
end Lakeport.Web.Session2.App
