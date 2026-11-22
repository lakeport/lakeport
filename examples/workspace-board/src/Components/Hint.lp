/-! `Components.Hint` — the footer hint (web and default). `Hint.android.lp` overrides it on Android. -/
namespace Components
open LakeportStyle

def Hint {E F : Type} : StyledView E F :=
  <p class="hint">Drag cards between columns · Press Esc to close task details</p>

end Components
