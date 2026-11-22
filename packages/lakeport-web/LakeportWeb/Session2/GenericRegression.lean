import LakeportWeb.Session2.ConsumerBridge
import LakeportWeb.Entry2.Root
namespace Lakeport.Web.Session2.GenericRegression
open Host Host.Protocol Host.Renderer Signals DataCodec
inductive Event where
  | accept (text : String) | deny | absent
  deriving DecidableEq, Repr
inductive Field where
  | editor (index : Nat)
  deriving DecidableEq, Repr
inductive Command where
  | save (text : String) | notify
  deriving DecidableEq, Repr

def view (_ : Nat) : ViewApi.View Event Field :=
  .element {} [(.position 0, .element { content := .button, label := "save", bindings := .ofList [⟨.click, .accept "猫"⟩] } []), (.position 1, .element { content := .input { value := "", field := .editor 7 }, label := "editor" } [])]

def consumer : Reference.Consumer Nat Event Field Command Unit where
  initial := 0
  domainInv := fun _ => True
  initialInvariant := True.intro
  view := view
  initialViewValid := by simp [view, ViewApi.View.valid, ViewApi.ElementContent.allowsChildren]
  routeField := fun _ text => .accept text
  onEvent := fun n _ event => match event with
    | .accept text => .accepted ⟨n+1, True.intro, by simp [view, ViewApi.View.valid, ViewApi.ElementContent.allowsChildren], [.save text, Command.notify, Command.save text]⟩
    | .deny => .denied
    | .absent => .noHandler
  onExternal := fun _ _ _ => .noHandler

def image : Command → Except Unit Bytes
  | .save text => .ok text.toUTF8.data.toList
  | .notify => .ok [42]
def spec : Spec (Legacy.Domain consumer) Unit Legacy.Metadata Legacy.Refusal Unit Unit Event Field Command :=
  Legacy.specification consumer (fun _ => image) (fun _ _ => .ok ()) [] ⟨⟨10,1000⟩,⟨10,1000⟩⟩ 100 .publicOnly

def old : Legacy.Domain consumer :=
  ⟨0, True.intro, ⟨view 0, by simp [view, ViewApi.View.valid, ViewApi.ElementContent.allowsChildren]⟩, rfl, 0⟩

theorem typed_edit_order :
    (ProducerNeutral.publish old true (spec.producer.prepare old (.edit (.editor 7) "猫") 100)).commands =
      [.save "猫", Command.notify, Command.save "猫"] := rfl

theorem denied_preserves :
    (ProducerNeutral.publish old true (spec.producer.prepare old (.press .deny) 100)).state = old := rfl

theorem noHandler_preserves :
    (ProducerNeutral.publish old true (spec.producer.prepare old (.press .absent) 100)).state = old := rfl

theorem denied_source : spec.producer.prepare old (.press .deny) 100 = .consumedNoCommit .denied := rfl

theorem noHandler_source : spec.producer.prepare old (.press .absent) 100 = .consumedNoCommit .noHandler := rfl

theorem capacity_preserves :
    (ProducerNeutral.publish old false (spec.producer.prepare old (.press (.accept "猫")) 100)).state = old := rfl

theorem ordered_images : spec.batch .input 1 [.save "A", Command.notify, Command.save "A"] = .ok [[65],[42],[65]] := rfl

theorem private_handlers_same_host_props :
    (TargetNode.element { content := .button, label := "save", bindings := .ofList [⟨.click, .accept "猫"⟩] } : TargetNode Event Field).props =
    (TargetNode.element { content := .button, label := "save", bindings := .ofList [⟨.click, ()⟩] } : TargetNode Unit Unit).props := rfl

theorem private_fields_same_host_props :
    (TargetNode.element { content := .input { value := "猫", field := .editor 7 }, label := "editor" } : TargetNode Event Field).props =
    (TargetNode.element { content := .input { value := "猫", field := () }, label := "editor" } : TargetNode Unit Unit).props := rfl

#eval do
  let accepted := ProducerNeutral.publish old true (spec.producer.prepare old (.edit (.editor 99) "猫\x00✓") 100)
  unless accepted.state.value == 1 && accepted.commands == [Command.save "猫\x00✓", Command.notify, Command.save "猫\x00✓"] do
    throw (IO.userError "typed callback/order regression")
  match spec.batch .input 1 accepted.commands with
  | .error _ => throw (IO.userError "typed command image unexpectedly refused")
  | .ok bytes => unless bytes == ["猫\x00✓".toUTF8.data.toList, [42], "猫\x00✓".toUTF8.data.toList] do
      throw (IO.userError "ordered Unicode/NUL images changed")
  IO.println "generic ADT callback and ordered Unicode/NUL image regression passed"
end Lakeport.Web.Session2.GenericRegression
