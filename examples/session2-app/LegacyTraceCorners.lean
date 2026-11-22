import LegacyTraceProofs
namespace LegacyTraceCorners
open Lakeport Lakeport.Web Lakeport.Web.Session2 LegacyDifferential
set_option maxRecDepth 20000
set_option maxHeartbeats 8000000
/-- Actual runtime: denied, noHandler, replay, preflight, capacity, resource,
    then a valid retry. Refused calls must not consume the retry sequence. -/
def check : Bool :=
  mounted.toOption.any fun image =>
    (Legacy.initial consumer).toOption.any fun genesis =>
      let spec := makeSpec image []
      let host : Wire.Request.HostEpoch Nat := ⟨91,2,3⟩
      let initial : State spec := .pending ⟨host,256,genesis⟩
      let call (seq : Nat) (payload : Payload) (verdict : EncodeVerdict) : Invocation :=
        ⟨⟨host,seq,payload⟩,verdict⟩
      let calls := [call 0 .initialize .ok, call 1 (.ack 1 0) .ok,
        call 2 (.named 0 baseBytes) .ok, call 3 (.named 1 rowBytes) .ok,
        call 3 (.named 1 rowBytes) .ok,
        call 4 (.named 0 baseBytes) .preflight,
        call 4 (.named 0 baseBytes) (.capacity 300 0),
        call 4 (.named 0 baseBytes) (.resource .allocationExhausted),
        call 4 (.named 1 rowBytes) .ok]
      let result := runCalls spec initial 0 calls
      let outcomes := result.2.map fun occurrence =>
        match occurrence.delivery with
        | .installed candidate => match candidate.outcome with
          | .noCommit .denied => 1
          | .noCommit .noHandler => 2
          | _ => 0
        | .preflight _ => 3
        | .rejected _ _ => 4
        | .internalFault _ _ => 5
      outcomes == [0,0,1,2,4,3,4,4,2] &&
      (match result.1 with
      | .ready final => final.machine.nextTransportSeq == 5 &&
          decide (final.machine.phase = .idle) && final.machine.domain.transactions == 0
      | _ => false) &&
      (issuedIds result.2).isEmpty
#guard check
end LegacyTraceCorners
