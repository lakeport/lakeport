import LakeportStyle.StyledView
import LakeportStyle.Memo
import LakeportStyle.Reactive
import LakeportStyle.App
/-! `LakeportStyle`: checked semantic views, pure memoization (`MemoCell`, `MemoKeyedList`),
incremental reactive state (`ReactiveViewState`, `KeyedReactiveViewState`, `SignalMemoEngine`),
and the ordinary Entry2 `StyledApp` / `ReactiveStyledApp` builders. Runtime library:
no `Lean.*` / `Lake.*` import, no macros. -/
