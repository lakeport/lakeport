import LakeportRouter
/-!
# `Routes` — typed Workspace Board routes and verified URL codec

Defines `AppRoute`, its canonical `UrlCodec`, the `LawfulUrlCodec` round-trip proof, presentation
classification (`.tab`, `.push`, `.sheet`), and pure URL/route navigation helpers (`Init` +
`LakeportRouter` only, axiom-free).
-/
namespace Routes
open LakeportRouter

inductive AppRoute where
  | board
  | taskDetail (id : Nat)
  | motion
  | router
  | routerStep (depth : Nat)
  deriving DecidableEq, Inhabited

def routeCodec : UrlCodec AppRoute where
  toSegments
    | .board => ["board"]
    | .taskDetail id => ["board", "task", encodeNatSeg id]
    | .motion => ["motion"]
    | .router => ["router"]
    | .routerStep depth => ["router", "stack", encodeNatSeg depth]
  ofSegments
    | ["board"] => some .board
    | ["board", "task", raw] => (decodeNatSeg raw).map .taskDetail
    | ["motion"] => some .motion
    | ["router"] => some .router
    | ["router", "stack", raw] => (decodeNatSeg raw).map .routerStep
    | _ => none

instance : LawfulUrlCodec routeCodec where
  ofSegments_toSegments := by
    intro r
    cases r <;> simp [routeCodec, decodeNatSeg_encodeNatSeg]

def classifyRoute : AppRoute → Presentation
  | .board => .tab
  | .motion => .tab
  | .router => .tab
  | .taskDetail _ => .sheet
  | .routerStep _ => .push

def routeTitle : AppRoute → String
  | .board => "Workspace Board"
  | .taskDetail id => s!"Task #{id} Details"
  | .motion => "Motion Lab"
  | .router => "Router Architecture"
  | .routerStep depth => s!"Stack Screen #{depth}"

def routeSubtitle : AppRoute → String
  | .board => "Kanban workflow with drag-and-drop and FLIP card transitions"
  | .taskDetail id => s!"Responsive sheet bound to /board/task/{id}"
  | .motion => "Shared-identity FLIP grid, cubic-bezier transforms, and live @keyframes"
  | .router => "Verified URL codecs, navigation stacks, responsive sheets, and drawers"
  | .routerStep depth => s!"Pushed stack screen at depth {depth} (/router/stack/{depth})"

def presentationName : Presentation → String
  | .tab => "Tab Root"
  | .push => "Stack Push"
  | .sheet => "Modal Sheet"

/-- Runtime witness of the proved `LawfulUrlCodec` round-trip property on a concrete route. -/
def roundTripVerified (r : AppRoute) : Bool :=
  routeCodec.ofSegments (routeCodec.toSegments r) == some r

theorem roundTripVerified_eq_true (r : AppRoute) : roundTripVerified r = true := by
  cases r <;> simp [roundTripVerified, routeCodec, decodeNatSeg_encodeNatSeg]

def stripUrlSuffixChars : List Char → List Char
  | [] => []
  | '?' :: _ => []
  | '#' :: _ => []
  | c :: cs => c :: stripUrlSuffixChars cs

def isRootUrl (url : String) : Bool :=
  let base := String.ofList (stripUrlSuffixChars url.toList)
  base == "" || base == "/" || base == "/index.html" || base == "lakeport://" || base == "lakeport:///"

/-- Parse any incoming browser path or `lakeport://` deep link, falling back `"/"` to `.board`. -/
def parseLocation (url : String) : Option (Location AppRoute) :=
  match routeCodec.parseUrl url with
  | some location => some location
  | none => if isRootUrl (stripHashRoute url) then
      some ⟨.board, (urlSuffixes url).1, (urlSuffixes url).2⟩ else none

def nextStackDepth (s : RouterState AppRoute) : Nat :=
  match s.stackTop with
  | .routerStep d => d + 1
  | _ => 1

/-- Apply an `AppRoute` transition to `RouterState`, handling tabs, sheets, and forward/pop stack steps. -/
def navigateAppRoute (s : RouterState AppRoute) (r : AppRoute) : RouterState AppRoute :=
  match r with
  | .board => s.switchTab .board
  | .motion => s.switchTab .motion
  | .router => s.switchTab .router
  | .taskDetail id => (s.setDrawer false).openSheet (.taskDetail id)
  | .routerStep d =>
    let clean := (s.setDrawer false).closeSheet
    if d == 0 then s.switchTab .router
    else if clean.stackTop == .routerStep d then clean
    else if clean.canPopStack && clean.popStack.stackTop == .routerStep d then clean.popStack
    else if clean.root.route == .router then clean.push (.routerStep d)
    else (s.switchTab .router).push (.routerStep d)


/-! ## Pre-rendered routes (`[lakeport.web].ssgRoutes = ["/", "/motion", "/router"]`)

The SSG pre-renderer sends `NAMED_NAVIGATE(route)` for every route except `"/"`, which renders the
initial `.board` state directly. Each listed path parses to the intended route; `"/"` is not a codec
path (no segments) and resolves through the `isRootUrl` fallback. -/

/-- These are the same route guarantees with the removed projection helper unfolded. -/
theorem parseAppUrl_root : (parseLocation "/").map (·.route) = some .board := by decide
theorem parseAppUrl_motion : (parseLocation "/motion").map (·.route) = some .motion := by decide
theorem parseAppUrl_router : (parseLocation "/router").map (·.route) = some .router := by decide
theorem routeCodec_ssg_paths :
    routeCodec.formatPath .motion = "/motion" ∧ routeCodec.formatPath .router = "/router" := by decide

end Routes
