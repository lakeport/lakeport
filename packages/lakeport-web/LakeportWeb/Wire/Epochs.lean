import Lakeport.Core.Transition

namespace Lakeport.Web.Wire.Request

/-- Host transport and mounted-replica epoch. The carrier is Nat in the
session model and UInt32 in the checked wire image. -/
structure HostEpoch (W : Type) where
  owner : W
  lifetime : W
  reload : W
  deriving Repr, DecidableEq, BEq

/-- Application async ticket epoch. Its numbers may equal a host epoch, but
the types are distinct so a ticket cannot be passed as transport authority. -/
structure AppTicketEpoch (W : Type) where
  owner : W
  lifetime : W
  reload : W
  deriving Repr, DecidableEq, BEq

def HostEpoch.toCore (e : HostEpoch Nat) : Lakeport.Epoch :=
  ⟨e.owner, e.lifetime, e.reload⟩

def AppTicketEpoch.toCore (e : AppTicketEpoch Nat) : Lakeport.Epoch :=
  ⟨e.owner, e.lifetime, e.reload⟩

def HostEpoch.ofCore (e : Lakeport.Epoch) : HostEpoch Nat :=
  ⟨e.owner, e.lifetime, e.reload⟩

def AppTicketEpoch.ofCore (e : Lakeport.Epoch) : AppTicketEpoch Nat :=
  ⟨e.owner, e.lifetime, e.reload⟩

def HostEpoch.map (f : W → V) (e : HostEpoch W) : HostEpoch V :=
  ⟨f e.owner, f e.lifetime, f e.reload⟩

def AppTicketEpoch.map (f : W → V) (e : AppTicketEpoch W) : AppTicketEpoch V :=
  ⟨f e.owner, f e.lifetime, f e.reload⟩

end Lakeport.Web.Wire.Request
