import LakeportWeb.Entry2.Composition
import Init.Data.ByteArray.Bootstrap
namespace Lakeport.Web.Entry2.ByteArrayBridge
variable {D Msg Meta Ref CE IE : Type} {spec : Session2.Spec D Msg Meta Ref CE IE E F C}

/-- Pure representation conversion of the existing erase projection; no ABI layout is fixed. -/
def erase (prior : Session2.State spec) (result : Lakeport.Web.Entry2.Result spec) :
    Session2.State spec × (ByteArray × ByteArray) :=
  let lists := Lakeport.Web.Entry2.erase prior result
  (lists.1,(lists.2.1.toByteArray,lists.2.2.toByteArray))

/-- One logical list-entry result. No conversion-allocation or physical-copy claim. -/
def enter (adapter : Lakeport.Web.Entry2.Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : ByteArray) (caps : Lakeport.Web.Entry2.Caps) :
    Session2.State spec × (ByteArray × ByteArray) :=
  let result := Lakeport.Web.Entry2.enter adapter spec prior request.data.toList caps
  erase prior result
end Lakeport.Web.Entry2.ByteArrayBridge
