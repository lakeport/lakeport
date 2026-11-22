import Entry2LegacyComposition
namespace CurrentLegacyTrace
open Lakeport Lakeport.Web Lakeport.Web.Session2 LegacyDifferential
set_option maxRecDepth 20000
set_option maxHeartbeats 8000000

def check (payload : DataCodec.Bytes) (expected : Host.Protocol.NoCommitCause) : Bool :=
  mounted.toOption.any fun image =>
    (Producer.CommandBytes.encodeDescriptor limits
      (Producer.CommandBytes.configurationOf ReactiveApp.schema image.limits)).toOption.any fun descriptor =>
    (Legacy.initial consumer).toOption.any fun genesis =>
      let spec := makeSpec image descriptor
      let host : Wire.Request.HostEpoch Nat := ⟨91,2,3⟩
      let initial : State spec := .pending ⟨host,256,genesis⟩
      let boot := step spec initial ⟨host,0,.initialize⟩ .ok
      let idle := step spec boot.state ⟨host,1,.ack 1 0⟩ .ok
      let result := step spec idle.state ⟨host,2,.named (if expected == .denied then 0 else 1) payload⟩ .ok
      match result with
      | .installed candidate =>
          decide (candidate.outcome = .noCommit expected) && candidate.ops.isEmpty &&
          candidate.presented.isEmpty &&
          decide (candidate.next.machine.phase = .idle) &&
          candidate.next.machine.nextTransportSeq == 3
      | _ => false
#guard check baseBytes .denied
#guard check rowBytes .noHandler
end CurrentLegacyTrace
