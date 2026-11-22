import LakeportEffects.Outbox
/-!
# Harbor Chat v3 — core domain types

Everything the client knows is a plain value: people, communities, channels of four kinds,
messages (root timeline or thread replies), threads (which double as forum posts), voice audio,
and the mutually exclusive UI surfaces (`RightPane`, `Overlay`, `MobilePane`). Exclusivity is a
property of the *types*: there is exactly one right pane, one overlay and one mobile surface.
-/
namespace Harbor

/-! ## People -/

/-- Discord-style presence. `idle` and `dnd` still count as online. -/
inductive Presence where
  | online
  | idle
  | dnd
  | offline
  deriving DecidableEq, Repr, Inhabited

namespace Presence
def slug : Presence → String
  | .online => "online"
  | .idle => "idle"
  | .dnd => "dnd"
  | .offline => "offline"

def ofSlug? : String → Option Presence
  | "online" => some .online
  | "idle" => some .idle
  | "dnd" => some .dnd
  | "offline" => some .offline
  | _ => none

def isOnline : Presence → Bool
  | .offline => false
  | _ => true

def label : Presence → String
  | .online => "Online"
  | .idle => "Idle"
  | .dnd => "Do Not Disturb"
  | .offline => "Offline"
end Presence

/-- A team persona. `avatar` is an app-relative asset path rendered through `data-lp-img`. -/
structure Member where
  id : String
  name : String
  short : String
  title : String
  role : String
  color : String
  avatar : String
  presence : Presence := .online
  status : String := ""
  deriving DecidableEq, Repr

/-! ## Communities and channels -/

structure Guild where
  id : String
  name : String
  code : String
  accent : String
  tagline : String := ""
  deriving DecidableEq, Repr

/-- The four authentic channel kinds. -/
inductive ChannelKind where
  | text
  | announcement
  | forum
  | voice
  deriving DecidableEq, Repr, Inhabited

namespace ChannelKind
def slug : ChannelKind → String
  | .text => "text"
  | .announcement => "announcement"
  | .forum => "forum"
  | .voice => "voice"

def ofSlug? : String → Option ChannelKind
  | "text" => some .text
  | "announcement" => some .announcement
  | "forum" => some .forum
  | "voice" => some .voice
  | _ => none
end ChannelKind

/-- A channel or a direct-message conversation (`guild = dmGuild`). `name` is the display name. -/
structure Channel where
  id : String
  guild : String
  category : String
  name : String
  topic : String
  kind : ChannelKind := .text
  deriving DecidableEq, Repr

/-- The pseudo-guild that holds direct-message conversations. -/
def dmGuild : String := "@me"

/-! ## Forum tags and sorting -/

inductive ForumTag where
  | proof
  | rfc
  | bug
  | perf
  | nativeUi
  deriving DecidableEq, Repr, Inhabited

namespace ForumTag
def slug : ForumTag → String
  | .proof => "proof"
  | .rfc => "rfc"
  | .bug => "bug"
  | .perf => "perf"
  | .nativeUi => "native-ui"

def ofSlug? : String → Option ForumTag
  | "proof" => some .proof
  | "rfc" => some .rfc
  | "bug" => some .bug
  | "perf" => some .perf
  | "native-ui" => some .nativeUi
  | _ => none

def label : ForumTag → String
  | .proof => "Proof"
  | .rfc => "RFC"
  | .bug => "Bug"
  | .perf => "Perf"
  | .nativeUi => "Native UI"

/-- Every tag, in filter-strip order. -/
def all : List ForumTag := [.proof, .rfc, .bug, .perf, .nativeUi]
end ForumTag

inductive ForumSort where
  | recent
  | newest
  | top
  deriving DecidableEq, Repr, Inhabited

namespace ForumSort
def slug : ForumSort → String
  | .recent => "recent"
  | .newest => "newest"
  | .top => "top"

def ofSlug? : String → Option ForumSort
  | "recent" => some .recent
  | "newest" => some .newest
  | "top" => some .top
  | _ => none

def label : ForumSort → String
  | .recent => "Recent Activity"
  | .newest => "Newest"
  | .top => "Top Reactions"
end ForumSort

/-! ## Messages and threads -/

/-- A message. `thread = none` places it on the channel's root timeline; `thread = some t` makes it
    a reply inside thread `t`. `replyTo` is an inline reply reference (`""` when absent). The
    minute stamp (`stamp`) used for Discord-style grouping (same author within five minutes). -/
structure Message where
  seq : Nat := 0
  id : String
  channel : String
  client : String
  thread : Option String := none
  replyTo : String := ""
  author : String
  stamp : Nat := 0
  created : String := "Just now"
  body : String
  reactions : String := ""
  pinned : Bool := false
  deriving DecidableEq, Repr

/-- Idempotency key used by the service: `(channel, clientMsgId)`. -/
def Message.key (m : Message) : String × String := (m.channel, m.client)
/-- Identity key: `(channel, id)`. -/
def Message.idKey (m : Message) : String × String := (m.channel, m.id)

/-- A thread hanging off root message `parent` in `channel`. In a forum channel every post is a
    thread whose `parent` is the starter message, so text threads and forum posts share one model. -/
structure Thread where
  id : String
  channel : String
  parent : String
  title : String
  author : String
  tags : List ForumTag := []
  solved : Bool := false
  pinned : Bool := false
  following : Bool := false
  activity : Nat := 0
  created : Nat := 0
  lastActive : String := "just now"
  deriving DecidableEq, Repr

/-! ## Voice -/

/-- Local audio state. Discord's law: deafened implies muted (`AudioLaw` in `ChatSpec`). -/
structure VoiceAudio where
  micMuted : Bool := false
  deafened : Bool := false
  room : Option String := none
  deriving DecidableEq, Repr

/-! ## Mutually exclusive UI surfaces -/

/-- The single right contextual pane. Two right panels can never be open at once. -/
inductive RightPane where
  | hidden
  | members
  | pins
  | threads
  | thread (tid : String)
  | newThread (mid : String)
  deriving DecidableEq, Repr, Inhabited

namespace RightPane
def slug : RightPane → String
  | .hidden => "hidden"
  | .members => "members"
  | .pins => "pins"
  | .threads => "threads"
  | .thread _ => "thread"
  | .newThread _ => "new-thread"

/-- Is the pane bound to a particular thread or message of the active channel? -/
def isChannelBound : RightPane → Bool
  | .thread _ => true
  | .newThread _ => true
  | _ => false
end RightPane

/-- The single modal overlay. -/
inductive Overlay where
  | none
  | switcher
  | settings
  | inspector
  | guildMenu
  deriving DecidableEq, Repr, Inhabited

namespace Overlay
def slug : Overlay → String
  | .none => "none"
  | .switcher => "switcher"
  | .settings => "settings"
  | .inspector => "inspector"
  | .guildMenu => "guild-menu"

def ofSlug? : String → Option Overlay
  | "switcher" => some .switcher
  | "settings" => some .settings
  | "inspector" => some .inspector
  | "guild-menu" => some .guildMenu
  | "none" => some .none
  | _ => none
end Overlay

/-- Narrow-viewport surface: the conversation, the navigation drawer, or the right-pane sheet. -/
inductive MobilePane where
  | chat
  | nav
  | sheet
  deriving DecidableEq, Repr, Inhabited

namespace MobilePane
def slug : MobilePane → String
  | .chat => "chat"
  | .nav => "nav"
  | .sheet => "sheet"
end MobilePane

/-- Unread banner (Walt's Chat): `count` messages arrived in `channel` since `since`; the first
    unseen message is `firstId` (where the timeline draws its NEW divider). -/
structure Banner where
  channel : String
  count : Nat
  since : String
  firstId : String
  deriving DecidableEq, Repr

/-! ## Tallies: unread and mention counters with total lookup -/

abbrev Tally := List (String × Nat)

/-- Count for key `k` (`0` when absent). -/
def tallyGet : Tally → String → Nat
  | [], _ => 0
  | (a, n) :: t, k => if a = k then n else tallyGet t k

/-- Remove key `k`. -/
def tallyClear : Tally → String → Tally
  | [], _ => []
  | (a, n) :: t, k => if a = k then tallyClear t k else (a, n) :: tallyClear t k

/-- Remove every key in `ks`. -/
def tallyClearAll : Tally → List String → Tally
  | [], _ => []
  | (a, n) :: t, ks => if ks.contains a then tallyClearAll t ks else (a, n) :: tallyClearAll t ks

/-- Add `n` to key `k`. -/
def tallyBump (t : Tally) (k : String) (n : Nat) : Tally := (k, tallyGet t k + n) :: tallyClear t k

/-! ## Presentation helpers -/

/-- Kernel-reducible lowercase. -/
def lowerStr (s : String) : String := String.ofList (s.toList.map Char.toLower)

/-- Case-insensitive substring test (`""` matches everything). -/
def containsCI (hay needle : String) : Bool :=
  needle.isEmpty || ((lowerStr hay).splitOn (lowerStr needle)).length > 1

/-- Up to two upper-case initials (`"Maya Lin"` gives `"ML"`). -/
def initials (name : String) : String :=
  let letters := ((name.splitOn " ").filterMap fun w => w.toList.head?).take 2
  if letters.isEmpty then "?" else (String.ofList letters).toUpper

/-- Plural-aware count label: `countLabel 1 "reply" "replies" = "1 reply"`. -/
def countLabel (n : Nat) (one many : String) : String :=
  toString n ++ " " ++ (if n == 1 then one else many)

end Harbor
