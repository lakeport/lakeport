import LakeportHost.Renderer.Routing
import LakeportHost.Renderer.Machine

namespace Lakeport.Web.Reference
open Lakeport.Host Lakeport.Host.Protocol Lakeport.Host.Renderer
open Lakeport.Host.Renderer.Machine

/-- A trusted domain transition supplies the view of its own next domain. -/
structure Accepted (D E F C : Type) (view : D → ViewApi.View E F)
    (domainInv : D → Prop) where
  nextDomain : D
  nextInvariant : domainInv nextDomain
  nextViewValid : (view nextDomain).valid = true
  commands : List C

inductive Decision (D E F C : Type) (view : D → ViewApi.View E F)
    (domainInv : D → Prop) where
  | denied
  | noHandler
  | accepted (value : Accepted D E F C view domainInv)

/-- Host epoch is an instance identity. A consumer's own epoch or ticket is
    domain data and can change during an ordinary accepted domain transition. -/
structure Consumer (D E F C External : Type) where
  initial : D
  domainInv : D → Prop
  initialInvariant : domainInv initial
  view : D → ViewApi.View E F
  initialViewValid : (view initial).valid = true
  routeField : F → String → E
  onEvent : (domain : D) → domainInv domain → E →
    Decision D E F C view domainInv
  onExternal : (domain : D) → domainInv domain → External →
    Decision D E F C view domainInv

namespace Consumer

def checkedView (consumer : Consumer D E F C External) (domain : D)
    (h : (consumer.view domain).valid = true) : ViewApi.CheckedView E F :=
  ⟨consumer.view domain, h⟩

def route (consumer : Consumer D E F C External) : Routed E F → E
  | .press event => event
  | .edit field value => consumer.routeField field value

end Consumer


end Lakeport.Web.Reference
