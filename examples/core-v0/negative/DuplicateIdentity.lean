import ViewApi
open ViewApi
def bad : KeyedChildren Counter.Event Empty :=
  ⟨[(.keyed ⟨7, 0, 1⟩, .text "first"), (.keyed ⟨7, 0, 1⟩, .text "second")], by decide⟩
