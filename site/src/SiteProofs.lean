import Routes
import State
import Example.Checkout
import LakeportMdx.MdxLaws
/-!
# `Site.Proofs` : Proof-Only Site Invariants (`[proof-only, 0 B C]`)

Checked by `lakeport check` and stripped before WebAssembly code generation.
-/
namespace Site.Proofs
open LakeportRouter Site Site.Docs

theorem navigateToUrl_closes_mobile_nav (s : AppState) (rawUrl : String) :
    (navigateToUrl s rawUrl).mobileNavOpen = false := by
  rfl

theorem clearDocsSearch_empties_query (s : AppState) :
    (handlePress s .clearDocsSearch).1.docsSearch = "" := by
  rfl

theorem routeCodec_roundtrip (r : SiteRoute) :
    routeCodec.ofSegments (routeCodec.toSegments r) = some r :=
  LawfulUrlCodec.ofSegments_toSegments r

theorem checkout_valid_preserved (o : Example.Checkout.Order) (a : Example.Checkout.Action)
    (h : o.valid) : (Example.Checkout.step o a).valid :=
  Example.Checkout.step_preserves_valid o a h

end Site.Proofs
