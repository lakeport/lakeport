import AppSchema
import Lakeport.App.ViewPlan
namespace ReactiveApp
open ViewApi Lakeport.App

theorem list_view_valid (s : KeyedList.State) : (KeyedList.view s).valid = true := by
  have unique := KeyedList.unique_children s
  simp only [KeyedList.view, keyed, View.valid, ElementProps.valid,
    ElementContent.allowsChildren, Bool.true_or, Bool.true_and,
    unique, decide_true]
  apply List.all_eq_true.mpr
  intro pair _
  obtain ⟨row, _, eq⟩ := List.mem_map.mp pair.property
  simp [← eq, KeyedList.children, KeyedList.rowView, View.valid, View.group,
    ElementProps.valid, ElementContent.allowsChildren]

theorem app_view_valid (s : AppSlice.State) : (AppSlice.view s).valid = true := by
  simp [AppSlice.view, View.group, View.valid, ElementProps.valid,
    ElementContent.allowsChildren, List.all_map, View.map_valid,
    ElementProps.map, ElementContent.map, Counter.view, Form.view, list_view_valid]
end ReactiveApp
