import LakeportWeb.Session2.Prepare
import LakeportHost.Renderer.Candidate

namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer

/-- Reachable presenter failure is the actual resource branch, never an
internal-fault alias; delivery retains the exact prior state. -/
theorem view_error_resource_exact_old (spec : Spec D Msg Meta Ref CE IE E F C)
    (prior : State spec) (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (hExact : TextRecordsExact old.replica.mounted staged)
    (hConsistent : TextConsistent old.replica.mounted staged)
    (generation : Nat) (error : HostErr) (verdict : EncodeVerdict)
    (h : prepareViewChecked old next staged hExact hConsistent generation = .error error) :
    deliver spec prior (rendererFailure error) verdict =
      .rejected prior (.resource .allocationExhausted) := by
  have he := prepareViewChecked_error_only_exhaustion old next staged hExact hConsistent generation error h
  subst error
  rfl

end Lakeport.Web.Session2
