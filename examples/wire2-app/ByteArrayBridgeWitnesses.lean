import LakeportWeb.Entry2.ByteArrayBridgeLaws
import EntryWitnesses
namespace ByteArrayBridgeWitnesses
open Lakeport Lakeport.Web Lakeport.Web.Entry2 Lakeport.Web.Wire2 Lakeport.Web.Session2
def maximum : Caps := ⟨2147483647,2147483647⟩
def raw_initialize : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,7,36,0,0,5,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
def raw_boot_ack : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,1,36,0,0,7,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
def raw_two_requests : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,11,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,10,0,0,0,14,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
def raw_increment : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,11,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,7,0,0,0,14,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
def raw_matching_ack : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,1,36,0,0,7,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,3,0,0,0,0,0,0,0,2,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]
def raw_empty_drain : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,5,36,0,0,5,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
def raw_retire : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,6,36,0,0,5,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
def raw_malformed_named : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,8,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,7,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]
def raw_payload_invalid_click : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,2,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0,88,0,0,0,0]
def raw_malformed_named_await_ack : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,8,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]
def raw_payload_invalid_click_wrong_epoch : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,92,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,2,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0,88,0,0,0,0]
def raw_payload_invalid_click_wrong_sequence : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,3,0,0,0,0,0,0,0,2,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0,88,0,0,0,0]
def raw_invalid_kind : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,2,0,0,0,1,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]
def raw_wrong_schema_and_empty_records : List UInt8 := [76,80,82,84,2,0,0,0,1,0,0,0,0,0,0,0]
def raw_truncated : List UInt8 := [1]
def raw_legacy_id0_wrong_code : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,23,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,64,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,6,2,2,8,3,1,0,0,0,23,8,3,1,0,0,0,29,8,3,1,0,0,0,31,8,3,1,0,0,0,37,8,3,1,0,0,0,41,3,1,0,0,0,43,0,0,0,0,0,0,0,0]
def raw_legacy_id1_wrong_code : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,21,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,1,0,0,0,55,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,2,8,3,1,0,0,0,7,8,3,1,0,0,0,11,8,3,1,0,0,0,13,8,3,1,0,0,0,17,3,1,0,0,0,19,0,0,0,0,0,0,0,0,0]
def raw_legacy_unknown_id : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,21,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,2,0,0,0,55,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,2,8,3,1,0,0,0,7,8,3,1,0,0,0,11,8,3,1,0,0,0,13,8,3,1,0,0,0,17,3,1,0,0,0,19,0,0,0,0,0,0,0,0,0]
def raw_legacy_id0_malformed : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,14,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,26,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,2,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
def raw_legacy_id1_malformed : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,14,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,1,0,0,0,28,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,6,2,2,3,0,0,0,0,0,0,0,0,0,0,0,0]
def raw_legacy_code_before_shape : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,14,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,28,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,6,2,2,3,0,0,0,0,0,0,0,0,0,0,0,0]
def raw_legacy_epoch_before_unknown_id : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,21,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,7,0,0,0,56,0,0,0,76,80,68,84,1,0,0,0,1,0,0,0,1,6,2,6,2,6,2,6,2,2,8,3,1,0,0,0,7,8,3,1,0,0,0,11,8,3,1,0,0,0,13,8,3,1,0,0,0,17,3,1,0,0,0,19,0,0,0,0,0,0,0,0]
def raw_legacy_codec_before_id : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,8,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,7,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]
def raw_legacy_denied : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,21,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,54,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,2,8,3,2,0,0,0,231,3,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,3,1,0,0,0,7,0,0,0,0,0,0,0,0,0,0]
def raw_legacy_noHandler : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,23,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,1,0,0,0,62,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,6,2,2,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,8,3,1,0,0,0,1,3,1,0,0,0,7,0,0,0,0,0,0,0,0,0,0]
def raw_legacy_observation : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,1,0,0,0,6,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]
def raw_legacy_observation_wrong_generation : List UInt8 := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]

def boot (adapter : Adapter Meta Ref CE IE) (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec) : State spec :=
  (Lakeport.Web.Entry2.ByteArrayBridge.enter adapter spec initial raw_initialize.toByteArray maximum).1

def idle (adapter : Adapter Meta Ref CE IE) (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec) : State spec :=
  let prior := boot adapter spec initial
  (Lakeport.Web.Entry2.ByteArrayBridge.enter adapter spec prior raw_boot_ack.toByteArray maximum).1

def committed (spec : FirstPath.TestSpec) (initial : State spec) : State spec :=
  let prior := idle appAdapter spec initial
  (Lakeport.Web.Entry2.ByteArrayBridge.enter appAdapter spec prior raw_two_requests.toByteArray maximum).1

def tupleCheck [Repr E] [Repr F] [Repr C] (spec : Spec D Msg Meta Ref CE IE E F C) (sameDomain : D → D → Bool)
    (prior : State spec) (out : State spec × (ByteArray × ByteArray))
    (publicBytes heldBytes : List UInt8) (installed : Bool) : Bool :=
  decide (out.2.1.data.toList = publicBytes) && decide (out.2.2.data.toList = heldBytes) &&
  out.2.1.size == publicBytes.length && out.2.2.size == heldBytes.length &&
  (if installed then true else EntryWitnesses.sameStateFields spec sameDomain prior out.1)

def case_0 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := initial
  let out := Lakeport.Web.Entry2.ByteArrayBridge.enter appAdapter spec prior raw_truncated.toByteArray ⟨55,0⟩
  tupleCheck spec EntryWitnesses.appSame prior out [] [] false
def case_1 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := initial
  let out := Lakeport.Web.Entry2.ByteArrayBridge.enter appAdapter spec prior raw_truncated.toByteArray ⟨56,0⟩
  tupleCheck spec EntryWitnesses.appSame prior out [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] false
def case_2 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := initial
  let out := Lakeport.Web.Entry2.ByteArrayBridge.enter appAdapter spec prior raw_initialize.toByteArray ⟨2543,0⟩
  tupleCheck spec EntryWitnesses.appSame prior out [76,80,82,84,2,0,0,0,3,0,0,0,43,0,0,0,0,38,0,0,18,0,0,0,3,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,26,38,0,0,1,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,87,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,0,0,0,0,3,0,0,0,0,8,6,0,0,0,0,8,2,8,16,1,0,0,0,1,0,0,0,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,26,38,0,0,1,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,87,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,0,0,0,0,3,0,0,0,0,8,6,0,0,0,0,8,2,8,16,1,0,0,0,1,0,0,0,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,16,38,0,0,1,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,48,0,0,0,0,26,38,0,0,1,0,0,0,3,0,0,0,0,0,0,0,1,0,0,0,102,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,1,0,0,0,1,0,8,6,9,0,0,0,73,110,99,114,101,109,101,110,116,8,2,8,16,1,0,0,0,1,1,0,0,0,1,8,3,0,0,0,0,8,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,16,38,0,0,1,0,0,0,4,0,0,0,1,0,0,0,9,0,0,0,73,110,99,114,101,109,101,110,116,0,0,0,0,26,38,0,0,1,0,0,0,5,0,0,0,0,0,0,0,1,0,0,0,87,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,0,0,0,0,3,0,0,0,0,8,6,0,0,0,0,8,2,8,16,1,0,0,0,1,0,0,0,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,26,38,0,0,1,0,0,0,6,0,0,0,0,0,0,0,1,0,0,0,123,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,1,0,0,0,2,8,6,0,0,0,0,8,0,8,14,6,8,0,0,0,82,101,113,117,105,114,101,100,8,6,0,0,0,0,8,3,0,0,0,0,0,8,6,4,0,0,0,78,97,109,101,8,2,8,16,1,0,0,0,1,0,0,0,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,26,38,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0,99,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,1,0,0,0,1,0,8,6,6,0,0,0,83,117,98,109,105,116,8,2,8,16,1,0,0,0,1,1,0,0,0,1,8,3,0,0,0,0,8,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,16,38,0,0,1,0,0,0,8,0,0,0,1,0,0,0,6,0,0,0,83,117,98,109,105,116,0,0,0,0,26,38,0,0,1,0,0,0,9,0,0,0,0,0,0,0,1,0,0,0,87,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,0,0,0,0,3,0,0,0,0,8,6,0,0,0,0,8,2,8,16,1,0,0,0,1,0,0,0,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,26,38,0,0,1,0,0,0,10,0,0,0,0,0,0,0,1,0,0,0,87,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,0,0,0,0,3,0,0,0,0,8,6,0,0,0,0,8,2,8,16,1,0,0,0,1,0,0,0,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,16,38,0,0,1,0,0,0,11,0,0,0,1,0,0,0,3,0,0,0,79,110,101,0,0,0,0,26,38,0,0,1,0,0,0,12,0,0,0,0,0,0,0,1,0,0,0,99,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,1,0,0,0,1,0,8,6,6,0,0,0,82,101,109,111,118,101,8,2,8,16,1,0,0,0,1,1,0,0,0,1,8,3,0,0,0,0,8,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,16,38,0,0,1,0,0,0,13,0,0,0,1,0,0,0,6,0,0,0,82,101,109,111,118,101,0,0,0,0,26,38,0,0,1,0,0,0,14,0,0,0,0,0,0,0,1,0,0,0,87,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,0,0,0,0,3,0,0,0,0,8,6,0,0,0,0,8,2,8,16,1,0,0,0,1,0,0,0,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,16,38,0,0,1,0,0,0,15,0,0,0,1,0,0,0,3,0,0,0,84,119,111,0,0,0,0,26,38,0,0,1,0,0,0,16,0,0,0,0,0,0,0,1,0,0,0,99,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,1,0,0,0,1,0,8,6,6,0,0,0,82,101,109,111,118,101,8,2,8,16,1,0,0,0,1,1,0,0,0,1,8,3,0,0,0,0,8,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,16,38,0,0,1,0,0,0,17,0,0,0,1,0,0,0,6,0,0,0,82,101,109,111,118,101,0,0,0,0,26,38,0,0,1,0,0,0,18,0,0,0,0,0,0,0,1,0,0,0,99,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,1,0,0,0,1,0,8,6,6,0,0,0,83,101,97,114,99,104,8,2,8,16,1,0,0,0,1,1,0,0,0,1,8,3,0,0,0,0,8,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,16,38,0,0,1,0,0,0,19,0,0,0,1,0,0,0,6,0,0,0,83,101,97,114,99,104,0,0,0,0,16,38,0,0,1,0,0,0,20,0,0,0,1,0,0,0,4,0,0,0,110,111,110,101,0,0,0,0,21,38,0,0,4,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,5,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,9,0,0,0,1,0,0,0,0,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,18,0,0,0,1,0,0,0,0,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,20,0,0,0,1,0,0,0,0,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,3,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,4,0,0,0,1,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,6,0,0,0,1,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,7,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,8,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,10,0,0,0,1,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,14,0,0,0,1,0,0,0,9,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,11,0,0,0,1,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,12,0,0,0,1,0,0,0,10,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,13,0,0,0,1,0,0,0,12,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,15,0,0,0,1,0,0,0,14,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,16,0,0,0,1,0,0,0,14,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,17,0,0,0,1,0,0,0,16,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,19,0,0,0,1,0,0,0,18,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,23,0,0,0,1,0,0,0,82,0,0,0,8,6,25,0,0,0,76,97,107,101,112,111,114,116,46,67,111,109,109,97,110,100,83,99,104,101,109,97,46,118,49,8,3,1,0,0,0,1,8,3,0,0,0,0,8,11,8,7,9,0,0,0,6,2,6,2,6,2,6,2,4,8,3,2,0,0,0,0,2,8,3,1,0,0,0,32,3,1,0,0,0,16,0,0,0,0,0,0,0,0,0,0] [] true && (match out.1 with | .pending _ => false | .ready ready => ready.machine.generation == 1 && ready.machine.commitId == 0 && ready.machine.nextTransportSeq == 1 && ready.machine.releasedThrough == 0 && decide (ready.machine.phase = (.awaitRemountAck 1)) && ready.machine.epoch == FirstPath.host.toCore && ready.machine.replica.replica.lastValueWriteGen == 0 && ready.genesisAppCommit.value == 0 && ready.machine.domain.staged.canonical.decoded.counter.count == 0 && decide (ready.machine.domain.staged.canonical.decoded.pending = false) && ready.machine.domain.staged.canonical.decoded.serial == 0 && ready.machine.domain.commitId.value == 0 && ready.machine.held.isNone)
def case_3 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := initial
  let out := Lakeport.Web.Entry2.ByteArrayBridge.enter appAdapter spec prior raw_initialize.toByteArray ⟨2542,0⟩
  tupleCheck spec EntryWitnesses.appSame prior out [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,239,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] false
def case_4 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idle appAdapter spec initial
  let out := Lakeport.Web.Entry2.ByteArrayBridge.enter appAdapter spec prior raw_two_requests.toByteArray ⟨211,212⟩
  tupleCheck spec EntryWitnesses.appSame prior out [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,1,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,22,38,0,0,1,0,0,0,20,0,0,0,1,0,0,0,7,0,0,0,80,101,110,100,105,110,103,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,39,0,0,9,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,2,0,0,0,104,0,0,0,0,0,0,0,0,0,0,0,1,39,0,0,14,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0,1,39,0,0,14,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0,0,0,0,0,0,0,0,0] true && (match out.1 with | .pending _ => false | .ready ready => ready.machine.generation == 2 && ready.machine.commitId == 1 && ready.machine.nextTransportSeq == 3 && ready.machine.releasedThrough == 0 && decide (ready.machine.phase = (.awaitAck 2)) && ready.machine.epoch == FirstPath.host.toCore && ready.machine.replica.replica.lastValueWriteGen == 0 && ready.genesisAppCommit.value == 0 && ready.machine.domain.staged.canonical.decoded.counter.count == 0 && decide (ready.machine.domain.staged.canonical.decoded.pending = true) && ready.machine.domain.staged.canonical.decoded.serial == 2 && ready.machine.domain.commitId.value == 1 && (match ready.machine.held with | none => false | some held => held.commitId == 1 && held.commands.length == 2 && (match (assignedTerms held.commitId held.commands).mapM spec.assignedImage with | .error _ => false | .ok bytes => decide (bytes = [[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0],[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0]]))))
def case_5 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idle appAdapter spec initial
  let out := Lakeport.Web.Entry2.ByteArrayBridge.enter appAdapter spec prior raw_two_requests.toByteArray ⟨210,212⟩
  tupleCheck spec EntryWitnesses.appSame prior out [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,211,0,0,0,212,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] false
def case_6 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idle appAdapter spec initial
  let out := Lakeport.Web.Entry2.ByteArrayBridge.enter appAdapter spec prior raw_two_requests.toByteArray ⟨211,211⟩
  tupleCheck spec EntryWitnesses.appSame prior out [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,211,0,0,0,212,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] false
def case_7 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idle appAdapter spec initial
  let out := Lakeport.Web.Entry2.ByteArrayBridge.enter appAdapter spec prior raw_two_requests.toByteArray ⟨210,211⟩
  tupleCheck spec EntryWitnesses.appSame prior out [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,211,0,0,0,212,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] false
def case_8 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idle appAdapter spec initial
  let out := Lakeport.Web.Entry2.ByteArrayBridge.enter appAdapter spec prior raw_increment.toByteArray ⟨205,68⟩
  tupleCheck spec EntryWitnesses.appSame prior out [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,1,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,22,38,0,0,1,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,49,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] true && (match out.1 with | .pending _ => false | .ready ready => ready.machine.generation == 2 && ready.machine.commitId == 1 && ready.machine.nextTransportSeq == 3 && ready.machine.releasedThrough == 0 && decide (ready.machine.phase = (.awaitAck 2)) && ready.machine.epoch == FirstPath.host.toCore && ready.machine.replica.replica.lastValueWriteGen == 0 && ready.genesisAppCommit.value == 0 && ready.machine.domain.staged.canonical.decoded.counter.count == 1 && decide (ready.machine.domain.staged.canonical.decoded.pending = false) && ready.machine.domain.staged.canonical.decoded.serial == 0 && ready.machine.domain.commitId.value == 1 && (match ready.machine.held with | none => false | some held => held.commitId == 1 && held.commands.length == 0 && (match (assignedTerms held.commitId held.commands).mapM spec.assignedImage with | .error _ => false | .ok bytes => decide (bytes = []))))
def case_9 : Bool := FirstPath.withSession .publicOnly fun spec initial =>
  let prior := idle appAdapter spec initial
  let out := Lakeport.Web.Entry2.ByteArrayBridge.enter appAdapter spec prior raw_two_requests.toByteArray ⟨211,0⟩
  tupleCheck spec EntryWitnesses.appSame prior out [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,1,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,22,38,0,0,1,0,0,0,20,0,0,0,1,0,0,0,7,0,0,0,80,101,110,100,105,110,103,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] true && (match out.1 with | .pending _ => false | .ready ready => ready.machine.generation == 2 && ready.machine.commitId == 1 && ready.machine.nextTransportSeq == 3 && ready.machine.releasedThrough == 0 && decide (ready.machine.phase = (.awaitAck 2)) && ready.machine.epoch == FirstPath.host.toCore && ready.machine.replica.replica.lastValueWriteGen == 0 && ready.genesisAppCommit.value == 0 && ready.machine.domain.staged.canonical.decoded.counter.count == 0 && decide (ready.machine.domain.staged.canonical.decoded.pending = true) && ready.machine.domain.staged.canonical.decoded.serial == 2 && ready.machine.domain.commitId.value == 1 && (match ready.machine.held with | none => false | some held => held.commitId == 1 && held.commands.length == 2 && (match (assignedTerms held.commitId held.commands).mapM spec.assignedImage with | .error _ => false | .ok bytes => decide (bytes = [[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0],[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0]]))))
def case_10 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := committed spec initial
  let out := Lakeport.Web.Entry2.ByteArrayBridge.enter appAdapter spec prior raw_matching_ack.toByteArray ⟨264,0⟩
  tupleCheck spec EntryWitnesses.appSame prior out [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,2,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,1,0,0,0,4,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,1,0,0,0,0,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,1,0,0,0,1,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0,0,0,0,0,0,0,0,0] [] true && (match out.1 with | .pending _ => false | .ready ready => ready.machine.generation == 2 && ready.machine.commitId == 1 && ready.machine.nextTransportSeq == 4 && ready.machine.releasedThrough == 1 && decide (ready.machine.phase = (.idle)) && ready.machine.epoch == FirstPath.host.toCore && ready.machine.replica.replica.lastValueWriteGen == 0 && ready.genesisAppCommit.value == 0 && ready.machine.domain.staged.canonical.decoded.counter.count == 0 && decide (ready.machine.domain.staged.canonical.decoded.pending = true) && ready.machine.domain.staged.canonical.decoded.serial == 2 && ready.machine.domain.commitId.value == 1 && ready.machine.held.isNone)
def case_11 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := committed spec initial
  let failed := Lakeport.Web.Entry2.ByteArrayBridge.enter appAdapter spec prior raw_matching_ack.toByteArray ⟨263,0⟩
  let retryPrior := failed.1
  let out := Lakeport.Web.Entry2.ByteArrayBridge.enter appAdapter spec retryPrior raw_matching_ack.toByteArray ⟨264,0⟩
  tupleCheck spec EntryWitnesses.appSame prior failed [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,8,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] false && EntryWitnesses.sameStateFields spec EntryWitnesses.appSame prior retryPrior && tupleCheck spec EntryWitnesses.appSame prior out [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,2,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,1,0,0,0,4,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,1,0,0,0,0,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,1,0,0,0,1,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0,0,0,0,0,0,0,0,0] [] true && (match out.1 with | .pending _ => false | .ready ready => ready.machine.generation == 2 && ready.machine.commitId == 1 && ready.machine.nextTransportSeq == 4 && ready.machine.releasedThrough == 1 && decide (ready.machine.phase = (.idle)) && ready.machine.epoch == FirstPath.host.toCore && ready.machine.replica.replica.lastValueWriteGen == 0 && ready.genesisAppCommit.value == 0 && ready.machine.domain.staged.canonical.decoded.counter.count == 0 && decide (ready.machine.domain.staged.canonical.decoded.pending = true) && ready.machine.domain.staged.canonical.decoded.serial == 2 && ready.machine.domain.commitId.value == 1 && ready.machine.held.isNone)
def case_12 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := boot appAdapter spec initial
  let result := finish EntryWitnesses.invalidRejection spec (FirstPath.request 0 .initialize) (.rejected (.resource .allocationExhausted)) ⟨56,0⟩
  let out := Lakeport.Web.Entry2.ByteArrayBridge.erase prior result
  tupleCheck spec EntryWitnesses.appSame prior out [] [] false && (match result with | .terminal (.rejectionMapping (.resource .allocationExhausted) .invalidSnapshot) => true | _ => false) && (match result.core prior with | some (.rejected _ (.resource .allocationExhausted)) => true | _ => false)
def case_13 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := boot appAdapter spec initial
  let result := finish appAdapter spec (FirstPath.request 0 .initialize) (.internalFault (.renderer .missingTarget)) ⟨56,0⟩
  let out := Lakeport.Web.Entry2.ByteArrayBridge.erase prior result
  tupleCheck spec EntryWitnesses.appSame prior out [] [] false && (match result with | .terminal (.fault (.renderer .missingTarget)) => true | _ => false)
def case_14 : Bool := LegacyDifferential.withInitial FirstPath.host 256 fun _ spec _ initial =>
  let prior := idle LegacyWire.Entry2Laws.adapter spec initial
  let out := Lakeport.Web.Entry2.ByteArrayBridge.enter LegacyWire.Entry2Laws.adapter spec prior raw_legacy_observation_wrong_generation.toByteArray ⟨104,0⟩
  tupleCheck spec EntryWitnesses.legacySame prior out [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] false
def case_15 : Bool := LegacyDifferential.withInitial FirstPath.host 256 fun _ spec _ initial =>
  let prior := idle LegacyWire.Entry2Laws.adapter spec initial
  let out := Lakeport.Web.Entry2.ByteArrayBridge.enter LegacyWire.Entry2Laws.adapter spec prior raw_legacy_observation.toByteArray ⟨104,0⟩
  tupleCheck spec EntryWitnesses.legacySame prior out [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,0,0,0,0,2,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] true && (match out.1 with | .pending _ => false | .ready ready => ready.machine.generation == 1 && ready.machine.commitId == 0 && ready.machine.nextTransportSeq == 3 && ready.machine.releasedThrough == 0 && decide (ready.machine.phase = (.idle)) && ready.machine.epoch == FirstPath.host.toCore && ready.machine.replica.replica.lastValueWriteGen == 0 && ready.genesisAppCommit.value == 0 && ready.machine.domain.value.counter.count == 0 && decide (ready.machine.domain.value.pending = false) && ready.machine.domain.value.serial == 0 && ready.machine.domain.transactions == 0 && ready.machine.held.isNone)
#eval do
  let (name, passed) := ("public-below-min",ByteArrayBridgeWitnesses.case_0)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("raw-truncated",ByteArrayBridgeWitnesses.case_1)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("initialize-both-exact",ByteArrayBridgeWitnesses.case_2)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("initialize-public-one-below",ByteArrayBridgeWitnesses.case_3)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("two-both-exact",ByteArrayBridgeWitnesses.case_4)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("two-public-one-below",ByteArrayBridgeWitnesses.case_5)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("two-held-one-below",ByteArrayBridgeWitnesses.case_6)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("two-both-one-below",ByteArrayBridgeWitnesses.case_7)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("increment-both-exact",ByteArrayBridgeWitnesses.case_8)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("two-publicOnly-both-exact",ByteArrayBridgeWitnesses.case_9)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("ack-exact-public",ByteArrayBridgeWitnesses.case_10)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("ack-capacity-retry",ByteArrayBridgeWitnesses.case_11)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("generic-rejection-map-fault",ByteArrayBridgeWitnesses.case_12)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("preparation-fault-sentinel",ByteArrayBridgeWitnesses.case_13)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("legacy-observation-wrong-generation",ByteArrayBridgeWitnesses.case_14)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("legacy-observation",ByteArrayBridgeWitnesses.case_15)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
end ByteArrayBridgeWitnesses
