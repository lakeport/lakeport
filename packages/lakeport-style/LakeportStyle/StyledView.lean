import LakeportStyle.StyledView.Attrs
import LakeportStyle.StyledView.VirtualWindow
import LakeportStyle.StyledView.KeyDedup
import LakeportStyle.StyledView.Elements
/-!
# `LakeportStyle.StyledView` — Checked Semantic Views & Presentation

Umbrella module re-exporting:
* `LakeportStyle.StyledView.Attrs`: class lists, semantic presentation attributes, event policies,
  imperative `NodeRef`, `LifecycleHooks`, and child-splicing typeclasses.
* `LakeportStyle.StyledView.VirtualWindow`: fixed-height virtualized list window arithmetic and proofs.
* `LakeportStyle.StyledView.KeyDedup`: `O(n)` hash-indexed key deduplication and equivalence proofs.
* `LakeportStyle.StyledView.Elements`: smart element constructors (containers, buttons, rich text/IME
  inputs, extended event bindings, SVG, images, native views, and checked `ErrorBoundary` helpers).
-/
