import LakeportRouter
/-!
# `Routes` — Verified route codec for `progressive-split-demo`

Defines `AppRoute` (`overview` on `/` and deferred `analytics` on `/analytics`), its `LawfulUrlCodec`
round-trip proof, and pure root/deep-link URL resolution.
-/
namespace Routes
open LakeportRouter

inductive AppRoute where
  | overview
  | analytics
  deriving DecidableEq, Inhabited

def routeCodec : UrlCodec AppRoute where
  toSegments
    | .overview => ["overview"]
    | .analytics => ["analytics"]
  ofSegments
    | ["overview"] => some .overview
    | ["analytics"] => some .analytics
    | _ => none

instance : LawfulUrlCodec routeCodec where
  ofSegments_toSegments := by
    intro r
    cases r <;> rfl

def roundTripVerified (r : AppRoute) : Bool :=
  routeCodec.ofSegments (routeCodec.toSegments r) == some r

theorem roundTripVerified_eq_true (r : AppRoute) : roundTripVerified r = true := by
  cases r <;> rfl

def stripUrlSuffixChars : List Char → List Char
  | [] => []
  | '?' :: _ => []
  | '#' :: _ => []
  | c :: cs => c :: stripUrlSuffixChars cs

def isRootUrl (url : String) : Bool :=
  let base := String.ofList (stripUrlSuffixChars url.toList)
  base == "" || base == "/" || base == "/index.html" || base == "lakeport://" || base == "lakeport:///"

/-- Parse incoming browser path or `lakeport://` deep link, resolving `"/"` to `.overview`. -/
def parseLocation (url : String) : Option (Location AppRoute) :=
  match routeCodec.parseUrl url with
  | some loc => some loc
  | none =>
    if isRootUrl (stripHashRoute url) then
      some ⟨.overview, (urlSuffixes url).1, (urlSuffixes url).2⟩
    else
      none

def displayPath : AppRoute → String
  | .overview => "/"
  | .analytics => "/analytics"

def navigateAppRoute (s : RouterState AppRoute) (r : AppRoute) : RouterState AppRoute :=
  match r with
  | .overview => s.switchTab .overview
  | .analytics => s.switchTab .analytics

theorem parseLocation_root : (parseLocation "/").map (·.route) = some .overview := by decide
theorem parseLocation_analytics : (parseLocation "/analytics").map (·.route) = some .analytics := by decide

end Routes
