import ViewApi
open ViewApi
def bad : CheckedView Counter.Event Empty :=
  ⟨.group [.element {} [(.keyed ⟨7, 0, 1⟩, .text "first"), (.keyed ⟨7, 0, 1⟩, .text "second")]], by simp [View.valid, View.group, ElementProps.valid, ElementContent.allowsChildren]⟩
