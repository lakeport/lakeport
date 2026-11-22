/-! `Components.Hint` — Android variant (same signature as `Hint.lp`). -/
namespace Components
open LakeportStyle

def Hint {E F : Type} : StyledView E F :=
  <p class="hint">Long-press a card, then drag it to another column</p>

end Components
