import LakeportEffects
import LakeportStyle.App
/-! Cookbook fixture for `docs/cookbook/effect-limits.md`. -/
namespace Cookbook.EffectLimits
open LakeportEffects LakeportStyle

-- Wire LPDT limits used by `encodeEffectReqBytes` / `decodeEffectRespBytes`:
-- `maxBytes = 1048576` (1 MiB), `maxDepth = 32`, `maxNatBytes = 16`.
#guard effectLimits.maxBytes == 1048576
#guard effectLimits.maxDepth == 32
#guard effectLimits.maxNatBytes == 16

/-- Override `StyledApp.profile` when a single step emits more than 4 commands
    or exceeds the default 512-byte total batch limit. -/
def expandedProfile : Lakeport.Web.Session2.Profile :=
  { input := { maxCount := 16, maxTotalBytes := 262144 }
    drain := { maxCount := 16, maxTotalBytes := 262144 } }

/-- Standard `StyledApp` command encoder for `Lakeport.Signals.Term` commands. -/
def encodeAppCommand (_id : Lakeport.Host.Protocol.CommandId) (cmd : Lakeport.Signals.Term) :
    Except LakeportStyle.CommandError Lakeport.DataCodec.Bytes :=
  EffectReq.withFallbackCommandImage LakeportStyle.Named.natCommandImage cmd

/-- Standard `StyledApp` inbound named-message decoder for `EFFECT_RESPONSE_ID` (5). -/
def decodeAppNamed (id : Nat) (bytes : Lakeport.DataCodec.Bytes) :
    Except LakeportStyle.InboundError EffectResp :=
  match decodeEffectNamed? id bytes with
  | some res => res
  | none => .error (.codec .badTag)

end Cookbook.EffectLimits
