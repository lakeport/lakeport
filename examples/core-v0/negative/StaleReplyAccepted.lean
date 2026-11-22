import App
open AppSlice
example : (send reloaded (.reply (current waiting) 42)).state.answer = some 42 := by decide
