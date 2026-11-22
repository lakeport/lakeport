import LakeportWeb.Entry2.ByteArrayBridge
import Init.Data.ByteArray.Lemmas
import Init.Data.Array.Basic
import LakeportWeb.Entry2.EmptyLaws
import LakeportWeb.Wire2.SnapshotLaws
namespace Lakeport.Web.Entry2.ByteArrayBridge
variable {D Msg Meta Ref CE IE : Type} {spec : Session2.Spec D Msg Meta Ref CE IE E F C}

theorem list_roundtrip (bytes : List UInt8) : bytes.toByteArray.data.toList = bytes :=
  List.toList_data_toByteArray

theorem request_roundtrip (request : ByteArray) : request.data.toList.toByteArray = request := by
  apply ByteArray.ext
  rw [List.data_toByteArray,Array.toArray_toList]

theorem erase_state (prior : Session2.State spec) (result : Lakeport.Web.Entry2.Result spec) :
    (erase prior result).1 = (Lakeport.Web.Entry2.erase prior result).1 := rfl

theorem erase_public_def (prior : Session2.State spec) (result : Lakeport.Web.Entry2.Result spec) :
    (erase prior result).2.1 = (Lakeport.Web.Entry2.erase prior result).2.1.toByteArray := rfl

theorem erase_held_def (prior : Session2.State spec) (result : Lakeport.Web.Entry2.Result spec) :
    (erase prior result).2.2 = (Lakeport.Web.Entry2.erase prior result).2.2.toByteArray := rfl

theorem erase_lists_exact (prior : Session2.State spec) (result : Lakeport.Web.Entry2.Result spec) :
    let out := erase prior result
    (out.1,(out.2.1.data.toList,out.2.2.data.toList)) = Lakeport.Web.Entry2.erase prior result := by
  simp only [erase,List.toList_data_toByteArray]

theorem erase_sizes (prior : Session2.State spec) (result : Lakeport.Web.Entry2.Result spec) :
    (erase prior result).2.1.size = (Lakeport.Web.Entry2.erase prior result).2.1.length ∧
    (erase prior result).2.2.size = (Lakeport.Web.Entry2.erase prior result).2.2.length := by
  simp only [erase,List.size_toByteArray,and_self]

theorem enter_def (adapter : Lakeport.Web.Entry2.Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : ByteArray) (caps : Lakeport.Web.Entry2.Caps) :
    enter adapter spec prior request caps =
      erase prior (Lakeport.Web.Entry2.enter adapter spec prior request.data.toList caps) := rfl

theorem enter_state (adapter : Lakeport.Web.Entry2.Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : ByteArray) (caps : Lakeport.Web.Entry2.Caps) :
    (enter adapter spec prior request caps).1 =
      (Lakeport.Web.Entry2.enter adapter spec prior request.data.toList caps).state prior := rfl

theorem enter_lists_exact (adapter : Lakeport.Web.Entry2.Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : ByteArray) (caps : Lakeport.Web.Entry2.Caps) :
    let out := enter adapter spec prior request caps
    (out.1,(out.2.1.data.toList,out.2.2.data.toList)) =
      Lakeport.Web.Entry2.erase prior (Lakeport.Web.Entry2.enter adapter spec prior request.data.toList caps) :=
  erase_lists_exact prior _

theorem enter_sizes (adapter : Lakeport.Web.Entry2.Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : ByteArray) (caps : Lakeport.Web.Entry2.Caps) :
    (enter adapter spec prior request caps).2.1.size =
      (Lakeport.Web.Entry2.enter adapter spec prior request.data.toList caps).outputs.publicBytes.length ∧
    (enter adapter spec prior request caps).2.2.size =
      (Lakeport.Web.Entry2.enter adapter spec prior request.data.toList caps).outputs.heldBytes.length :=
  erase_sizes prior _

theorem enter_list_request (adapter : Lakeport.Web.Entry2.Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (raw : List UInt8) (caps : Lakeport.Web.Entry2.Caps) :
    enter adapter spec prior raw.toByteArray caps =
      erase prior (Lakeport.Web.Entry2.enter adapter spec prior raw caps) := by
  simp only [enter,List.toList_data_toByteArray]

theorem output_empty_iff (bytes : List UInt8) : bytes.toByteArray = ByteArray.empty ↔ bytes = [] := by
  rw [← ByteArray.size_eq_zero_iff,List.size_toByteArray,List.length_eq_zero_iff]

theorem enter_public_empty_iff (adapter : Lakeport.Web.Entry2.Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : ByteArray) (caps : Lakeport.Web.Entry2.Caps) :
    (enter adapter spec prior request caps).2.1 = ByteArray.empty ↔
      (Lakeport.Web.Entry2.enter adapter spec prior request.data.toList caps).outputs.publicBytes = [] :=
  output_empty_iff _

theorem enter_held_empty_iff (adapter : Lakeport.Web.Entry2.Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : ByteArray) (caps : Lakeport.Web.Entry2.Caps) :
    (enter adapter spec prior request caps).2.2 = ByteArray.empty ↔
      (Lakeport.Web.Entry2.enter adapter spec prior request.data.toList caps).outputs.heldBytes = [] :=
  output_empty_iff _

theorem enter_public_empty_iff_terminal (adapter : Lakeport.Web.Entry2.Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : ByteArray) (caps : Lakeport.Web.Entry2.Caps)
    (validCaps : Lakeport.Web.Entry2.allowed caps = true) :
    (enter adapter spec prior request caps).2.1 = ByteArray.empty ↔
      ∃ cause, Lakeport.Web.Entry2.enter adapter spec prior request.data.toList caps = .terminal cause := by
  rw [enter_public_empty_iff]
  exact Lakeport.Web.Entry2.enter_empty_iff_terminal adapter spec prior request.data.toList caps validCaps

theorem enter_preflight_exact (adapter : Lakeport.Web.Entry2.Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : ByteArray) (caps : Lakeport.Web.Entry2.Caps)
    (gated : Lakeport.Web.Entry2.allowed caps = false) :
    enter adapter spec prior request caps = (prior,(ByteArray.empty,ByteArray.empty)) := by
  unfold enter
  rw [Lakeport.Web.Entry2.enter_preflight adapter spec prior request.data.toList caps gated]
  rfl

theorem absent_snapshot :
    Wire2.Snapshot.encodeOptional none = .ok [] ∧
    ([] : List UInt8).toByteArray = ByteArray.empty := ⟨rfl,rfl⟩

theorem present_empty_snapshot (binding : Wire2.Snapshot.Binding) :
    ∃ bytes, Wire2.Snapshot.encodeOptional (some ⟨{binding with count := 0,imageBytes := 0},[]⟩) = .ok bytes ∧
      bytes.toByteArray.size = 68 ∧ bytes.toByteArray ≠ ByteArray.empty := by
  obtain ⟨bytes,done,size⟩ := Wire2.Snapshot.present_empty_size binding
  refine ⟨bytes,done,by simpa only [List.size_toByteArray] using size,?_⟩
  intro empty
  have same := congrArg ByteArray.size empty
  simp only [List.size_toByteArray,ByteArray.size_empty] at same
  omega
end Lakeport.Web.Entry2.ByteArrayBridge
