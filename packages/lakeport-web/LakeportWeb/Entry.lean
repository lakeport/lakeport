import LakeportWeb.ConsumerCodec
import Consumers
namespace Lakeport.Web.Entry
open Lakeport Signals DataCodec Session2 Host.Protocol

/-- Concrete example configuration of the current entry engine. Original
    schema-one entry implementation/statements are retained in migration evidence. -/
def hostEpoch : Lakeport.Epoch := ⟨11,2,3⟩
def nodeCapacity : Nat := 512
def profile : Profile := ⟨⟨Wire.Raw.maxBytes,Wire.Raw.maxBytes⟩,⟨0,0⟩⟩
def appSpec := ConsumerCodec.specification Consumers.app Consumers.appCommandBody profile 128 .publicOnly
def candidateSpec := ConsumerCodec.specification Consumers.candidate Consumers.candidateCommandBody profile 128 .publicOnly

def initialDomain (consumer : Reference.Consumer D E F C Reference.External) : Legacy.Domain consumer :=
  ⟨consumer.initial,consumer.initialInvariant,
    ⟨consumer.view consumer.initial,consumer.initialViewValid⟩,rfl,0⟩

abbrev AppState := State appSpec
abbrev CandidateState := State candidateSpec

def appInitState (_ : Unit) : AppState :=
  .pending ⟨Wire.Request.HostEpoch.ofCore hostEpoch,nodeCapacity,initialDomain Consumers.app⟩
def candidateInitState (_ : Unit) : CandidateState :=
  .pending ⟨Wire.Request.HostEpoch.ofCore hostEpoch,nodeCapacity,initialDomain Consumers.candidate⟩

/-- Current request/reply schemas and independent public/held output caps. -/
def appStep (prior : AppState) (request : ByteArray) (caps : Entry2.Caps) :
    AppState × (ByteArray × ByteArray) :=
  Entry2.ByteArrayBridge.enter ConsumerCodec.adapter appSpec prior request caps

def candidateStep (prior : CandidateState) (request : ByteArray) (caps : Entry2.Caps) :
    CandidateState × (ByteArray × ByteArray) :=
  Entry2.ByteArrayBridge.enter ConsumerCodec.adapter candidateSpec prior request caps
end Lakeport.Web.Entry
