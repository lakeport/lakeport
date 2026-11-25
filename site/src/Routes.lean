import LakeportRouter
import docs.CatalogGen
/-!
# `Site.Routes` : Typed Site Routes & `LawfulUrlCodec` Proof

Defines every public URL of `lakeport.dev` and proves `LawfulUrlCodec routeCodec`
so internal navigation links and SSG routes stay in lockstep.
-/
namespace Site
open LakeportRouter Site.Docs

inductive SiteRoute where
  | home
  | whyLean
  | ecosystem
  | showcase
  | docsIndex
  | docsPage (slug : DocSlug)
  deriving DecidableEq, Repr, Inhabited

namespace DocSlug

theorem parse_slug (s : DocSlug) : DocSlug.parse? s.slug = some s := by
  cases s <;> rfl

end DocSlug

def routeCodec : UrlCodec SiteRoute where
  toSegments
    | .home => []
    | .whyLean => ["why-lean"]
    | .ecosystem => ["ecosystem"]
    | .showcase => ["showcase"]
    | .docsIndex => ["docs"]
    | .docsPage s => ["docs", s.slug]
  ofSegments
    | [] => some .home
    | ["why-lean"] => some .whyLean
    | ["ecosystem"] => some .ecosystem
    | ["showcase"] => some .showcase
    | ["docs"] => some .docsIndex
    | ["docs", raw] => (DocSlug.parse? raw).map .docsPage
    | _ => none

instance : LawfulUrlCodec routeCodec where
  ofSegments_toSegments := by
    intro r
    cases r with
    | home => rfl
    | whyLean => rfl
    | ecosystem => rfl
    | showcase => rfl
    | docsIndex => rfl
    | docsPage s => simp [routeCodec, DocSlug.parse_slug]

def classifyRoute : SiteRoute → Presentation
  | _ => .tab

def routePath (r : SiteRoute) : String :=
  routeCodec.formatPath r

def routeTitle : SiteRoute → String
  | .home => "Lakeport | Apps your agents can prove"
  | .whyLean => "Why Lean? | Lakeport"
  | .ecosystem => "Packages & SDKs | Lakeport"
  | .showcase => "Examples & Architecture | Lakeport"
  | .docsIndex => "Documentation Manual | Lakeport Docs"
  | .docsPage slug => slug.title ++ " | Lakeport Docs"

def parseSiteUrl (raw : String) : SiteRoute :=
  ((routeCodec.parseUrl raw).map (·.route)).getD .home

end Site
