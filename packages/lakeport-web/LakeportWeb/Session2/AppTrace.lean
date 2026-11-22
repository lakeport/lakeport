import LakeportWeb.Session2.AppOffsetPublic
import LakeportWeb.Session2.GenesisTrace
namespace Lakeport.Web.Session2.App
open Lakeport.App Producer Signals DataCodec Host Host.Protocol Host.Renderer
section
variable {s : Schema} {plan : RuntimePlan s} {companion : Companion s plan}
  {mounted : CommandBytes.Mounted s} {descriptor : Bytes} {profile : Profile} {fuel : Nat} {mode : Mode}
local notation "configured" => specification s plan companion mounted descriptor profile fuel mode

/-- Concrete per-mounted-instance offset relative to the actual trusted Pending
    genesis, for arbitrary actual requests/verdicts. No restore/HMR premise. -/
theorem pending_trace_commit_offset (pending : Pending configured) (calls : List Invocation)
    (final : Ready configured) (ended : (runCalls configured (.pending pending) 0 calls).1 = .ready final) :
    final.machine.domain.commitId.value = pending.genesis.commitId.value + final.machine.commitId := by
  have offset := pending_trace_offset pending calls
  have genesis := runCalls_genesis configured ((configured).appCommit pending.genesis) (.pending pending) rfl 0 calls
  simp only [ended,StateOffset] at offset
  simp only [ended,StateGenesis] at genesis
  unfold Offset at offset
  simpa [genesis,specification] using offset
end
end Lakeport.Web.Session2.App
