import LakeportWeb.Wire2.Request2
open Lakeport.Web ViewApi
def main : IO Unit := do
  let pointer : PointerData := ⟨1,-2,3,1,5,⟨false,true,false,false⟩⟩
  let key : KeyData := ⟨"λ","KeyL",false,⟨false,false,false,false⟩⟩
  let gesture : GestureData := ⟨1,2,3,4,100⟩
  let events : List ElementEvent := [⟨.click,()⟩,
    ⟨.pointerDown,pointer⟩,⟨.pointerMove,pointer⟩,⟨.pointerUp,pointer⟩,⟨.pointerCancel,pointer⟩,
    ⟨.keyDown,key⟩,⟨.keyUp,key⟩,⟨.focus,()⟩,⟨.blur,()⟩,⟨.scroll,⟨1,2,-3,4⟩⟩,
    ⟨.touchStart,[pointer]⟩,⟨.touchMove,[pointer]⟩,⟨.touchEnd,[pointer]⟩,⟨.touchCancel,[]⟩,
    ⟨.pan,gesture⟩,⟨.pinch,gesture⟩,⟨.swipe,gesture⟩]
  for event in events do
    let request ← match Wire2.Request2.check ⟨⟨1,2,3⟩,4,.elementCapture 5 6 event⟩ with
      | .ok request => pure request
      | .error e => throw (IO.userError s!"event admission: {repr e}")
    match Wire2.Request2.encode request with
    | .error e => throw (IO.userError s!"{repr e}")
    | .ok bytes => IO.println (String.intercalate "," (bytes.map (fun b => toString b.toNat)))
