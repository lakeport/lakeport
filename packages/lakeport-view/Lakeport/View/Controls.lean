import Lakeport.Core.View

namespace Lakeport.View.Controls
open ViewApi

structure TextProps where
  value : String

def Text (props : TextProps) : View E F := .text props.value
/-- All typed subscriptions and presentation properties remain available. -/
def Button (props : ElementProps E F) : View E F :=
  .element { props with content := .button } [(.position 0, .text props.label)]
def Input (props : ElementProps E F) : View E F := .element props []
def Group (children : List (View E F)) : View E F := .group children

theorem text_exact (props : TextProps) : Text (E := E) (F := F) props = .text props.value := rfl
theorem button_exact (props : ElementProps E F) : Button props =
    .element { props with content := .button } [(.position 0, .text props.label)] := rfl
theorem input_exact (props : ElementProps E F) : Input props = .element props [] := rfl
theorem group_exact (children : List (View E F)) : Group children = .group children := rfl
end Lakeport.View.Controls
