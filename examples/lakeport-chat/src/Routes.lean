import LakeportRouter
import Domain.WireLp1
/-!
# Harbor Chat routes

* `/` — home (the landing channel)
* `/g/<guild>/<channel>` — a channel of a community
* `/g/<guild>/<channel>/t/<thread>` — a thread open in the right pane
* `/g/<guild>/<forum>/p/<post>` — a forum post discussion
* `/dm/<member>` — a direct-message conversation

Every segment is a typed `Slug` (non-empty, ASCII letters, digits and `-`), so the codec is lawful
(`LawfulUrlCodec routeCodec` below) and `formatRoute` / `parseAppUrl` are inverse at the string level
(`Domain.NavigationLaws.parseAppUrl_formatRoute`).
-/
namespace Routes
open LakeportRouter

def safeSlug (s : String) : Bool := !s.isEmpty && s.toList.all (fun c => c.isAlphanum || c == '-')
abbrev Slug := { s : String // safeSlug s = true }
def slug? (s : String) : Option Slug := if h : safeSlug s = true then some ⟨s, h⟩ else none

inductive ChatRoute where
  | home
  | channel (guildId channelId : Slug)
  | thread (guildId channelId threadId : Slug)
  | post (guildId forumId postId : Slug)
  | dm (memberId : Slug)
  deriving DecidableEq

instance : Inhabited ChatRoute := ⟨.home⟩

def routeCodec : UrlCodec ChatRoute where
  toSegments
    | .home => []
    | .channel g c => ["g", g.val, c.val]
    | .thread g c t => ["g", g.val, c.val, "t", t.val]
    | .post g f p => ["g", g.val, f.val, "p", p.val]
    | .dm d => ["dm", d.val]
  ofSegments
    | [] => some .home
    | ["g", g, c] => do return .channel (← slug? g) (← slug? c)
    | ["g", g, c, "t", t] => do return .thread (← slug? g) (← slug? c) (← slug? t)
    | ["g", g, f, "p", p] => do return .post (← slug? g) (← slug? f) (← slug? p)
    | ["dm", d] => (slug? d).map .dm
    | _ => none

instance : LawfulUrlCodec routeCodec where
  ofSegments_toSegments := by
    intro r
    cases r with
    | home => rfl
    | channel g c => simp [routeCodec, slug?, g.property, c.property]
    | thread g c t => simp [routeCodec, slug?, g.property, c.property, t.property]
    | post g f p => simp [routeCodec, slug?, g.property, f.property, p.property]
    | dm d => simp [routeCodec, slug?, d.property]

/-- A URL segment: non-empty, ASCII letters, digits and `-` only (a `Prop`; erased). -/
def SegOk (s : String) : Prop := s.toList ≠ [] ∧ ∀ c ∈ s.toList, c.isAlphanum = true ∨ c = '-'

/-- Canonical URL path of a route (`/` joined segments). -/
def formatRoute (r : ChatRoute) : String :=
  String.ofList ('/' :: Harbor.Wire.joinSep '/' ((routeCodec.toSegments r).map String.toList))

def parseLocation : String → Option (Location ChatRoute) := routeCodec.parseUrl

/-- Application domain handling explicitly projects the typed route. -/
def parseAppUrl : String → Option ChatRoute := fun raw => (parseLocation raw).map (·.route)

/-- Route for a channel, thread or post by raw ids (`none` when an id is not URL-safe). -/
def channelRoute (g c : String) : Option ChatRoute := do return .channel (← slug? g) (← slug? c)
def threadRoute (g c t : String) : Option ChatRoute := do return .thread (← slug? g) (← slug? c) (← slug? t)
def postRoute (g f p : String) : Option ChatRoute := do return .post (← slug? g) (← slug? f) (← slug? p)
def dmRoute (d : String) : Option ChatRoute := (slug? d).map .dm

end Routes
