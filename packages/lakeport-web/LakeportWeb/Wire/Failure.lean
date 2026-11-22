import LakeportHost.Renderer.Machine

namespace Lakeport.Web.Wire.Reply
open Lakeport.Host.Renderer.Machine

inductive Failure where
  | transport (reason : TransportReject)
  | resource (reason : ResourceReason)
  | replyTooLarge
  deriving Repr, DecidableEq

end Lakeport.Web.Wire.Reply
