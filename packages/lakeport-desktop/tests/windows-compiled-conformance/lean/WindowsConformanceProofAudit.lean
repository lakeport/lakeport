import WindowsConformanceShared

/-!
Axiom audit for `WindowsConformance` theorems (Gate 4).
Must report only standard Lean 4 axioms (`propext`, `Quot.sound`, `Classical.choice` if any)
and ZERO `sorryAx`, ZERO `Lean.ofReduceBool`, ZERO `Lean.trustCompiler`, and ZERO custom axioms.
-/

#print axioms WindowsConformance.inc_adds_delta
#print axioms WindowsConformance.disabled_noop_preserves_state
#print axioms WindowsConformance.submit_enter_increments
#print axioms WindowsConformance.readonly_edit_preserves_state
#print axioms WindowsConformance.text_edit_preserves_secret_and_readonly
#print axioms WindowsConformance.secret_edit_isolates_plaintext_fields
#print axioms WindowsConformance.banner_independent_of_secret
#print axioms WindowsConformance.toggle_native_view_involutive
#print axioms WindowsConformance.decodeState_encodeState
#print axioms WindowsConformance.decodeState_rejects_empty
#print axioms WindowsConformance.decodeState_rejects_bad_magic
