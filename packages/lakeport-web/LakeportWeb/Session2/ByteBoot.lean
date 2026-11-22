import LakeportWeb.Session2.ByteAck
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec
theorem preparePending_bytes (spec : Spec D Msg Meta Ref CE IE E F C) (pending : Pending spec)
    (request : Request) :
    AllPrepared (ByteSafe spec (.pending pending)) (preparePending spec pending request) := by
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
            apply noncommand_byteSafe
            · intro commit impossible; cases impossible
            · intro commit impossible; cases impossible
        all_goals trivial
end Lakeport.Web.Session2
