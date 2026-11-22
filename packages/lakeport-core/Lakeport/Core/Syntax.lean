import Lakeport.Core.View

namespace ViewApi
/-- Raw syntax helper; button labels are ordinary positional text children. -/
def buttonElement (props : ElementProps E F) : View E F :=
  .element { props with content := .button } [(.position 0, .text props.label)]
syntax "<Text" "value=" "{" term "}" "/>" : term
syntax "<Button" "props=" "{" term "}" "/>" : term
syntax "<Input" "props=" "{" term "}" "/>" : term
syntax "<Group>" "{" term "}" "</Group>" : term
syntax "<Keyed" "children=" "{" term "}" "unique=" "{" term "}" "/>" : term
macro_rules
  | `(<Text value={$v}/>) => `(View.text $v)
  | `(<Button props={$p}/>) => `(buttonElement $p)
  | `(<Input props={$p}/>) => `(View.element $p [])
  | `(<Group>{$cs}</Group>) => `(View.group $cs)
  | `(<Keyed children={$cs} unique={$h}/>) => `(keyed ⟨$cs, $h⟩)
end ViewApi
