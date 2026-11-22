import LakeportPrimitives.Core

/-!
# `LakeportPrimitives.Toast` — Accessible Toast Queue Primitive

Headless toast notification queue supporting:
- Bounded visible queue (`maxVisible`, evicting oldest when full)
- Per-toast remaining duration countdown (`tick`)
- Global `pauseOnHover` pause/resume preserving exact remaining time
- Swipe-to-dismiss tracking (`swipeOffsetPx` vs `swipeThresholdPx`)
- First-class WAI-ARIA `role := .status` / `ariaLive := .polite` (or `.assertive` for destructive toasts)
-/

namespace LakeportPrimitives

open LakeportStyle ViewApi

inductive ToastVariant where
  | default
  | destructive
  | success
  deriving Repr, DecidableEq, Inhabited

structure ToastItem where
  id : Nat
  title : String
  description : Option String := none
  actionLabel : Option String := none
  variant : ToastVariant := .default
  durationMs : Nat := 5000
  remainingMs : Nat := 5000
  swipeOffsetPx : Int := 0
  deriving Repr, DecidableEq, Inhabited

structure ToastQueueState where
  toasts : List ToastItem := []
  nextId : Nat := 1
  maxVisible : Nat := 5
  paused : Bool := false
  swipeThresholdPx : Int := 50
  deriving Repr, DecidableEq, Inhabited

namespace Toast

def enqueue (s : ToastQueueState) (title : String) (description : Option String := none)
    (variant : ToastVariant := .default) (durationMs : Nat := 5000)
    (actionLabel : Option String := none) : ToastQueueState × Nat :=
  let id := s.nextId
  let item : ToastItem := {
    id, title, description, actionLabel, variant,
    durationMs, remainingMs := durationMs, swipeOffsetPx := 0
  }
  let combined := s.toasts ++ [item]
  let trimmed :=
    if s.maxVisible == 0 then []
    else if combined.length > s.maxVisible then combined.drop (combined.length - s.maxVisible)
    else combined
  ({ s with toasts := trimmed, nextId := id + 1 }, id)

def dismiss (s : ToastQueueState) (id : Nat) : ToastQueueState :=
  { s with toasts := s.toasts.filter (·.id != id) }

def clearAll (s : ToastQueueState) : ToastQueueState :=
  { s with toasts := [] }

def pauseAll (s : ToastQueueState) : ToastQueueState :=
  { s with paused := true }

def resumeAll (s : ToastQueueState) : ToastQueueState :=
  { s with paused := false }

/-- Advance toast timers by `deltaMs`; paused queues retain remaining time unchanged. -/
def tick (s : ToastQueueState) (deltaMs : Nat) : ToastQueueState :=
  if s.paused then s
  else
    let nextToasts := s.toasts.filterMap fun t =>
      if t.durationMs == 0 then some t
      else if t.remainingMs <= deltaMs then none
      else some { t with remainingMs := t.remainingMs - deltaMs }
    { s with toasts := nextToasts }

/-- Update swipe drag offset for a single toast. -/
def swipeMove (s : ToastQueueState) (id : Nat) (deltaX : Int) : ToastQueueState :=
  { s with toasts := s.toasts.map fun t => if t.id == id then { t with swipeOffsetPx := deltaX } else t }

/-- Complete swipe gesture: dismiss toast if `|swipeOffsetPx| >= swipeThresholdPx`, else snap back. -/
def swipeEnd (s : ToastQueueState) (id : Nat) : ToastQueueState :=
  let nextToasts := s.toasts.filterMap fun t =>
    if t.id != id then some t
    else
      let dist := Int.natAbs t.swipeOffsetPx
      let thresh := Int.natAbs s.swipeThresholdPx
      if dist >= thresh then none
      else some { t with swipeOffsetPx := 0 }
  { s with toasts := nextToasts }

def viewport {E F : Type} (label : String := "Notifications") (attrs : Attrs := {})
    (slots : List (List (Child E F)))
    (onPointerEnter : Option E := none) (onPointerLeave : Option E := none) : StyledView E F :=
  containerEl .div attrs
    { role := some .region
      label := some label
      live := some .polite }
    (optBinding .pointerEnter onPointerEnter ++ optBinding .pointerLeave onPointerLeave)
    true slots

def root {E F : Type} (t : ToastItem) (onSwipe : Option E := none) (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  let liveMode : ViewApi.AriaLive := match t.variant with | .destructive => .assertive | _ => .polite
  let mergedAttrs : Attrs := {
    attrs with
    styleVars := mergePairs [("--lp-toast-swipe-x", s!"{t.swipeOffsetPx}px")] attrs.styleVars
  }
  containerEl .div mergedAttrs
    { role := some .status
      live := some liveMode
      atomic := some true
      dataState := some "open" }
    (optBinding .swipe onSwipe) true slots

end Toast

end LakeportPrimitives
