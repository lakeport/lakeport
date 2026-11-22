import LakeportWeb.Oracle

namespace Lakeport.Web.Oracle.Fixtures

open Lakeport Lakeport.Web Lakeport.Signals Lakeport.DataCodec
variable {D Msg Meta Ref CE IE E F C : Type} {spec : Session2.Spec D Msg Meta Ref CE IE E F C}
def caps : Entry2.Caps := ⟨20000,20000⟩
def external (value : Reference.External) : Wire2.Request2.Payload :=
  let pair : Nat × DataCodec.Payload := match value with
    | .baseReply epoch request value => (0,⟨0,ConsumerCodec.code5,
      .pair (.nat epoch.owner) (.pair (.nat epoch.lifetime) (.pair (.nat epoch.reload) (.pair (.nat request) (.nat value))))⟩)
    | .rowReply epoch key serial value => (1,⟨0,ConsumerCodec.code6,
      .pair (.nat epoch.owner) (.pair (.nat epoch.lifetime) (.pair (.nat epoch.reload) (.pair (.nat key) (.pair (.nat serial) (.nat value)))))⟩)
  .named pair.1.toUInt32 ((encodePayload ConsumerCodec.limits pair.2).toOption.getD [])
open Lakeport.Web.Entry Lakeport.Web.Session2 Lakeport.Web.Wire2
open Lakeport.Web.Oracle

private def initReq : Request2.Structural.Request :=
  ⟨⟨11,2,3⟩, 0, .initialize⟩
private def requestBytes : ByteArray :=
  match (Request2.check initReq >>= Request2.encode) with
  | .ok bytes => bytes.toByteArray
  | .error _ => ByteArray.empty
private def appBoot := appStep (appInitState ()) requestBytes caps
private def candidateBoot := candidateStep (candidateInitState ()) requestBytes caps

#eval String.fromUTF8? (appProjectState appBoot.1)
#eval String.fromUTF8? (candidateProjectState candidateBoot.1)
#guard ((projectState (appInitState ())).roots.isEmpty &&
  (projectState (appInitState ())).nodes.isEmpty)
#guard ((projectState appBoot.1).roots.length == 1 &&
  (projectState appBoot.1).nodes.length == 21)
#guard ((projectState candidateBoot.1).roots.length == 1 &&
  (projectState candidateBoot.1).nodes.length > 21)
#guard (quoteString "a\nb\"\\" == "\"a\\nb\\\"\\\\\"")
#guard (quoteString (String.singleton (Char.ofNat 0)) == "\"\\u0000\"")
#guard (quoteString "💠" == "\"💠\"")

end Lakeport.Web.Oracle.Fixtures
