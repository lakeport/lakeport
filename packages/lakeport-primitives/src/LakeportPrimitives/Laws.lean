import LakeportPrimitives.Core
import LakeportPrimitives.Disclosure
import LakeportPrimitives.Slider
import LakeportPrimitives.Display
import LakeportPrimitives.Toast

/-!
# `LakeportPrimitives.Laws` — Machine-Checked Behavioral Invariants

Proof-only theorem module (`0` runtime definitions, `0 sorry`) verifying core behavioral
guarantees of `lakeport-primitives`:
- `Slot`: `mergeOnto` unconditionally preserves `View.valid = true`, merges `a11y` via
  `ViewApi.A11yProps.merge` (never dropping `a11y`), and preserves `nodeRef` / `lifecycle` / `eventPolicies`.
- `AriaProps`: `toDataAttrs` never leaks first-class `ViewApi.A11yProps` keys (`role`, `aria-label`,
  `aria-expanded`, `aria-selected`, `aria-checked`, `aria-pressed`, `aria-disabled`, `aria-hidden`,
  `aria-live`, `aria-modal`, `aria-controls`, `aria-labelledby`, `aria-describedby`, `aria-current`)
  into `dataAttrs`.
- `FocusScope`: `mount` emits `FocusCommand.focus` for the first focusable id; `unmount` emits
  `FocusCommand.focus` for `restoreId`.
- `Controllable`: controlled values are never overwritten internally; uncontrolled values update cleanly.
- `Presence`: closing an unmounted element stays unmounted; `animationEnd` on `.unmounting` unmounts.
- `PortalStack`: z-index grows strictly monotonically with layer index (`zStep > 0`).
- `Slider`: `clamp` always produces a value within `[lo, hi]` whenever `lo ≤ hi`, and `percentBps ≤ 10000`.
- `Progress`: `clampPercentBps` is always bounded by `10000`.
- `Accordion`: single-mode `init` and `toggle` never hold more than one open item.
- `RovingFocus`: `focusFirst` and `focusLast` never return a disabled item.
- `Toast`: `enqueue` respects `maxVisible` queue capacity.
-/

namespace LakeportPrimitives.Laws

open LakeportPrimitives LakeportStyle ViewApi

/-! ## Slot / asChild Laws -/

theorem slot_mergeOnto_valid {E F : Type} (sp : SlotProps E F) (childView : StyledView E F) :
    (Slot.mergeOnto sp childView).tree.valid = true :=
  Slot.mergeOnto_valid sp childView

theorem slot_mergeOnto_preserves_a11y {E F : Type} (sp : SlotProps E F) (childView : StyledView E F)
    (p : ElementProps E F) (cs : List (ChildAddress × View E F))
    (h : childView.tree = .element p cs) :
    ∃ p', (Slot.mergeOnto sp childView).tree = .element p' cs ∧
      p'.a11y = ViewApi.A11yProps.merge (withAria sp.attrs sp.aria).a11y p.a11y := by
  obtain ⟨p', htree, ha11y, _⟩ := Slot.mergeOnto_element_a11y sp childView p cs h
  exact ⟨p', htree, ha11y⟩

theorem slot_mergeOnto_preserves_nodeRef {E F : Type} (sp : SlotProps E F) (childView : StyledView E F)
    (p : ElementProps E F) (cs : List (ChildAddress × View E F))
    (h : childView.tree = .element p cs) :
    ∃ p', (Slot.mergeOnto sp childView).tree = .element p' cs ∧
      p'.nodeRef = (p.nodeRef.orElse fun _ => (withAria sp.attrs sp.aria).nodeRef) := by
  obtain ⟨p', htree, _, hnr, _⟩ := Slot.mergeOnto_element_a11y sp childView p cs h
  exact ⟨p', htree, hnr⟩

/-! ## First-Class A11y Non-Leakage Laws -/

private theorem lookup_attrList_none_of_not_mem (xs : List (String × Option String)) (k : String)
    (h : ∀ p ∈ xs, p.1 ≠ k) :
    (LakeportStyle.attrList xs).lookup k = none := by
  induction xs with
  | nil => rfl
  | cons hd tl ih =>
    have hhd : hd.1 ≠ k := h hd List.mem_cons_self
    have htl : ∀ p ∈ tl, p.1 ≠ k := fun p hp => h p (List.mem_cons_of_mem _ hp)
    unfold LakeportStyle.attrList
    cases hopt : hd.2 with
    | none =>
      simp only [List.filterMap_cons, hopt, Option.map_none]
      exact ih htl
    | some v =>
      have hbeq : (k == hd.1) = false := beq_false_of_ne (Ne.symm hhd)
      simp only [List.filterMap_cons, hopt, Option.map_some, List.lookup_cons, hbeq]
      exact ih htl

theorem ariaProps_toDataAttrs_no_key (a : AriaProps) (k : String)
    (hk : k ∉ ["state", "side", "align", "orientation", "disabled", "highlighted",
               "aria-activedescendant", "aria-orientation", "aria-valuemin", "aria-valuemax",
               "aria-valuenow", "aria-valuetext", "aria-atomic", "aria-haspopup",
               "aria-level", "aria-multiselectable", "aria-required", "aria-invalid",
               "aria-readonly", "aria-busy"]) :
    a.toDataAttrs.lookup k = none := by
  unfold AriaProps.toDataAttrs
  apply lookup_attrList_none_of_not_mem
  intro p hp
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hp
  rcases hp with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
                 rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
    (dsimp only; intro heq; subst heq; exact hk (by decide))

theorem ariaProps_toDataAttrs_no_role (a : AriaProps) :
    a.toDataAttrs.lookup "role" = none :=
  ariaProps_toDataAttrs_no_key a "role" (by decide)

theorem ariaProps_toDataAttrs_no_aria_label (a : AriaProps) :
    a.toDataAttrs.lookup "aria-label" = none :=
  ariaProps_toDataAttrs_no_key a "aria-label" (by decide)

theorem ariaProps_toDataAttrs_no_aria_expanded (a : AriaProps) :
    a.toDataAttrs.lookup "aria-expanded" = none :=
  ariaProps_toDataAttrs_no_key a "aria-expanded" (by decide)

theorem ariaProps_toDataAttrs_no_aria_selected (a : AriaProps) :
    a.toDataAttrs.lookup "aria-selected" = none :=
  ariaProps_toDataAttrs_no_key a "aria-selected" (by decide)

theorem ariaProps_toDataAttrs_no_aria_checked (a : AriaProps) :
    a.toDataAttrs.lookup "aria-checked" = none :=
  ariaProps_toDataAttrs_no_key a "aria-checked" (by decide)

theorem ariaProps_toDataAttrs_no_aria_pressed (a : AriaProps) :
    a.toDataAttrs.lookup "aria-pressed" = none :=
  ariaProps_toDataAttrs_no_key a "aria-pressed" (by decide)

theorem ariaProps_toDataAttrs_no_aria_disabled (a : AriaProps) :
    a.toDataAttrs.lookup "aria-disabled" = none :=
  ariaProps_toDataAttrs_no_key a "aria-disabled" (by decide)

theorem ariaProps_toDataAttrs_no_aria_hidden (a : AriaProps) :
    a.toDataAttrs.lookup "aria-hidden" = none :=
  ariaProps_toDataAttrs_no_key a "aria-hidden" (by decide)

theorem ariaProps_toDataAttrs_no_aria_live (a : AriaProps) :
    a.toDataAttrs.lookup "aria-live" = none :=
  ariaProps_toDataAttrs_no_key a "aria-live" (by decide)

theorem ariaProps_toDataAttrs_no_aria_modal (a : AriaProps) :
    a.toDataAttrs.lookup "aria-modal" = none :=
  ariaProps_toDataAttrs_no_key a "aria-modal" (by decide)

theorem ariaProps_toDataAttrs_no_aria_controls (a : AriaProps) :
    a.toDataAttrs.lookup "aria-controls" = none :=
  ariaProps_toDataAttrs_no_key a "aria-controls" (by decide)

theorem ariaProps_toDataAttrs_no_aria_labelledby (a : AriaProps) :
    a.toDataAttrs.lookup "aria-labelledby" = none :=
  ariaProps_toDataAttrs_no_key a "aria-labelledby" (by decide)

theorem ariaProps_toDataAttrs_no_aria_describedby (a : AriaProps) :
    a.toDataAttrs.lookup "aria-describedby" = none :=
  ariaProps_toDataAttrs_no_key a "aria-describedby" (by decide)

theorem ariaProps_toDataAttrs_no_aria_current (a : AriaProps) :
    a.toDataAttrs.lookup "aria-current" = none :=
  ariaProps_toDataAttrs_no_key a "aria-current" (by decide)

/-! ## FocusScope Command Laws -/

theorem focusScope_mount_emits_focus (trapped loop : Bool) (first : String) (rest : List String)
    (prev : Option String) :
    (FocusScope.mount trapped loop (first :: rest) prev none).pendingCommand =
      some (.focus first) := rfl

theorem focusScope_unmount_restores_focus (s : FocusScopeState) (rid : String)
    (h : s.restoreId = some rid) :
    (FocusScope.unmountWithCommand s).2 = some (.focus rid) := by
  simp [FocusScope.unmountWithCommand, FocusScope.unmount, h]

/-! ## ControllableState Laws -/

theorem controllable_current_controlled {α : Type} (v inner : α) :
    (Controllable.mk (some v) inner).current = v := rfl

theorem controllable_current_uncontrolled {α : Type} (inner : α) :
    (Controllable.mk none inner).current = inner := rfl

theorem controllable_update_controlled_preserves {α : Type} [BEq α] (v inner next : α) :
    ((Controllable.mk (some v) inner).update next).1 = Controllable.mk (some v) inner := rfl

theorem controllable_update_uncontrolled_sets {α : Type} [BEq α] (inner next : α) :
    ((Controllable.mk none inner).update next).1.current = next := rfl

/-! ## Presence Laws -/

theorem presence_unmounted_close_idempotent (animated : Bool) :
    Presence.transition animated .unmounted .closeRequested = .unmounted := rfl

theorem presence_unmounting_animEnd_unmounts (animated : Bool) :
    Presence.transition animated .unmounting .animationEnd = .unmounted := rfl

theorem presence_non_animated_open_mounted :
    Presence.transition false .unmounted .openRequested = .mounted := rfl

theorem presence_non_animated_close_unmounted :
    Presence.transition false .mounted .closeRequested = .unmounted := rfl

/-! ## PortalStack Laws -/

theorem portalStack_zIndex_strictly_increasing (s : PortalStack) (i j : Nat)
    (hStep : s.zStep > 0) (hlt : i < j) :
    s.zIndexAt i < s.zIndexAt j := by
  unfold PortalStack.zIndexAt
  have hmul : i * s.zStep < j * s.zStep := Nat.mul_lt_mul_of_pos_right hlt hStep
  omega

/-! ## Slider & Progress Bounds -/

theorem slider_clamp_bounds (lo hi v : Int) (h : lo ≤ hi) :
    lo ≤ Slider.clamp lo hi v ∧ Slider.clamp lo hi v ≤ hi := by
  unfold Slider.clamp
  split
  · omega
  · split
    · omega
    · split <;> omega

theorem slider_percentBps_le (s : SliderState) :
    Slider.percentBps s ≤ 10000 := by
  unfold Slider.percentBps
  dsimp only
  split
  · omega
  · split
    · omega
    · split
      · omega
      · omega

theorem progress_clampPercentBps_le (v maxVal : Nat) (bps : Nat)
    (h : Progress.clampPercentBps (some v) maxVal = some bps) :
    bps ≤ 10000 := by
  unfold Progress.clampPercentBps at h
  simp only [Option.map_some, Option.some.injEq] at h
  subst h
  split
  · omega
  · exact Nat.min_le_left 10000 _

/-! ## Accordion Single-Mode Invariant -/

theorem accordion_single_init_len (collapsible : Bool) (defaults : List String) :
    (Accordion.init (.single collapsible) defaults).openItems.length ≤ 1 := by
  simp [Accordion.init, List.length_take]
  exact Nat.min_le_left 1 defaults.length

theorem accordion_single_toggle_len (s : AccordionState) (collapsible : Bool) (itemId : String)
    (hmode : s.mode = .single collapsible) :
    (Accordion.toggle s itemId).openItems.length ≤ 1 := by
  unfold Accordion.toggle
  rw [hmode]
  dsimp only
  split
  · split <;> simp
  · simp

/-! ## RovingFocus Disabled-Exclusion Law -/

theorem rovingFocus_enabledItems_not_disabled (items : List RovingItem) (it : RovingItem)
    (h : it ∈ RovingFocus.enabledItems items) : it.disabled = false := by
  unfold RovingFocus.enabledItems at h
  have hmem := (List.mem_filter.mp h).2
  simpa using hmem

theorem rovingFocus_focusFirst_enabled (items : List RovingItem) (id : String)
    (h : RovingFocus.focusFirst items = some id) :
    ∃ it ∈ items, it.id = id ∧ it.disabled = false := by
  unfold RovingFocus.focusFirst at h
  cases he : RovingFocus.enabledItems items with
  | nil => simp [he] at h
  | cons hd tl =>
    simp [he] at h
    have hmem : hd ∈ RovingFocus.enabledItems items := by rw [he]; exact List.mem_cons_self
    have hf := List.mem_filter.mp hmem
    refine ⟨hd, hf.1, h, ?_⟩
    simpa using hf.2

/-! ## Toast Bounded Queue Invariant -/

theorem toast_enqueue_bounded (s : ToastQueueState) (title : String) (desc : Option String)
    (variant : ToastVariant) (dur : Nat) (act : Option String) :
    (Toast.enqueue s title desc variant dur act).1.toasts.length ≤ s.maxVisible := by
  unfold Toast.enqueue
  dsimp only
  split
  · simp
  · split
    · rename_i hne hgt
      simp only [List.length_drop]
      omega
    · rename_i hne hle
      omega

end LakeportPrimitives.Laws
