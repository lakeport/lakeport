import_css BadgeCss from "./Badge.css"
/-!
# `UiKit.Badge` — a reusable pill

A small rounded label whose colour comes from `data-tone`
(`neutral`, `info`, `success`, `warning`, `danger`, `accent`). The tone palette lives in
`Badge.css` as `--badge-*` custom properties, so apps can re-theme it from their own stylesheet.

The component is polymorphic in the event and field types, so any app can embed it.
-/
namespace UiKit
open LakeportStyle

/-- Tone names understood by `Badge.css`. -/
def tones : List String := ["neutral", "info", "success", "warning", "danger", "accent"]

/-- A pill with an optional leading dot. -/
def Badge {E F : Type} (label : String) (tone : String := "neutral") (dot : Bool := false) : StyledView E F :=
  <span class={cx [BadgeCss.badge, "inline-flex items-center"]} data-tone={tone}>
    {showIf dot <span class={BadgeCss.dot} />}
    {label}
  </span>

end UiKit
