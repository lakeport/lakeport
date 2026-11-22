import Domain.WireLp1
/-!
# Harbor Chat v3 — pure collection operations

The functions the state machine (`Domain.ChatState`) is built from and the laws
(`Domain.ThreadLaws`, `Domain.ForumLaws`, `Domain.ChatLaws`) are stated about: idempotent message
merge, the root-timeline / thread-reply partition, forum filtering, sorting and solved toggles,
reaction specs, rich-text blocks and time labels. No partial functions, no `!` accessors.
-/
namespace Harbor
open LakeportEffects

/-! ## Messages -/

/-- Is `m` already present (same channel and same client id or same id)? -/
def isKnown (xs : List Message) (m : Message) : Bool :=
  xs.any fun x => x.channel == m.channel && (x.client == m.client || x.id == m.id)

/-- Idempotent history / echo merge: a known message is never duplicated. -/
def mergeMessage (xs : List Message) (m : Message) : List Message :=
  if isKnown xs m then xs else xs ++ [m]

def setReactionsIn (xs : List Message) (ch mid spec : String) : List Message :=
  xs.map fun m => if m.channel == ch && m.id == mid then { m with reactions := spec } else m

def setPinnedIn (xs : List Message) (ch mid : String) (b : Bool) : List Message :=
  xs.map fun m => if m.channel == ch && m.id == mid then { m with pinned := b } else m

def togglePinIn (xs : List Message) (ch mid : String) : List Message :=
  xs.map fun m => if m.channel == ch && m.id == mid then { m with pinned := !m.pinned } else m

/-- Latest minute stamp seen (`0` for none). -/
def lastStamp (xs : List Message) : Nat := xs.foldl (fun acc m => max acc m.stamp) 0

/-! ## Thread partition -/

/-- The channel's main timeline: its messages that are not thread replies. -/
def rootTimeline (ch : String) (xs : List Message) : List Message :=
  xs.filter fun m => m.channel == ch && m.thread.isNone

/-- The replies of thread `tid`. -/
def threadReplies (tid : String) (xs : List Message) : List Message :=
  xs.filter fun m => m.thread == some tid

def threadOf (ts : List Thread) (tid : String) : Option Thread := ts.find? fun t => t.id == tid

def threadForParent (ts : List Thread) (ch mid : String) : Option Thread :=
  ts.find? fun t => t.channel == ch && t.parent == mid

/-- Does the thread a message claims to belong to exist in its channel? -/
def threadOk (ts : List Thread) (m : Message) : Bool :=
  match m.thread with
  | none => true
  | some tid => ts.any fun t => t.id == tid && t.channel == m.channel

/-- Record activity on thread `tid`. -/
def touchThread (ts : List Thread) (tid : String) (stamp : Nat) : List Thread :=
  ts.map fun t => if t.id == tid then { t with activity := max t.activity stamp, lastActive := "just now" } else t

/-- Record activity on the thread a message belongs to (no-op for root messages). -/
def touchThreadOpt (ts : List Thread) (tid : Option String) (stamp : Nat) : List Thread :=
  ts.map fun t => if some t.id == tid then { t with activity := max t.activity stamp, lastActive := "just now" } else t

def toggleFollowIn (ts : List Thread) (tid : String) : List Thread :=
  ts.map fun t => if t.id == tid then { t with following := !t.following } else t

/-- Replace thread `t.id` with server metadata, keeping identity (id, channel, parent) and the local
    follow flag. -/
def refreshThread (ts : List Thread) (t : Thread) : List Thread :=
  ts.map fun x => if x.id == t.id && x.channel == t.channel && x.parent == t.parent then { t with following := x.following } else x

def setSolvedIn (ts : List Thread) (ch tid : String) (b : Bool) : List Thread :=
  ts.map fun t => if t.id == tid && t.channel == ch then { t with solved := b } else t

/-! ## Forum channels -/

/-- Post search: case-insensitive title or author-id match. -/
def matchesSearch (p : Thread) (q : String) : Bool := containsCI p.title q || containsCI p.author q

/-- Does the post carry every tag in `tags`? -/
def hasTags (p : Thread) (tags : List ForumTag) : Bool := tags.all fun t => p.tags.contains t

/-- Forum filter: every active tag, the solved filter and the search query. -/
def filterForumPosts (posts : List Thread) (tags : List ForumTag) (solvedOnly : Bool) (q : String) :
    List Thread :=
  posts.filter fun p => hasTags p tags && (!solvedOnly || p.solved) && matchesSearch p q

/-- Toggle membership of tag `t`. -/
def toggleTag (t : ForumTag) (xs : List ForumTag) : List ForumTag :=
  if xs.contains t then xs.erase t else xs ++ [t]

/-- Flip the solved bit of post `pid`. -/
def togglePostSolved (pid : String) (posts : List Thread) : List Thread :=
  posts.map fun p => if p.id == pid then { p with solved := !p.solved } else p

def sortKey (s : ForumSort) (score : Thread → Nat) (p : Thread) : Nat :=
  match s with
  | .recent => p.activity
  | .newest => p.created
  | .top => score p

/-- Stable descending sort by the selected key. -/
def sortPosts (s : ForumSort) (score : Thread → Nat) (posts : List Thread) : List Thread :=
  posts.mergeSort fun a b => decide (sortKey s score b ≤ sortKey s score a)

/-- Pinned posts first, then the rest, each group in sorted order. -/
def pinnedFirst (posts : List Thread) : List Thread :=
  posts.filter (fun p => p.pinned) ++ posts.filter (fun p => !p.pinned)

/-! ## Reaction specs (`code:count:mine,…`) -/

abbrev Reaction := String × Nat × Bool

def parseReactions (spec : String) : List Reaction :=
  (spec.splitOn ",").filterMap fun part => match part.splitOn ":" with
    | [code, count, active] => some (code, count.toNat?.getD 0, active == "1")
    | _ => none

def encodeReactions (rs : List Reaction) : String :=
  ",".intercalate (rs.map fun (code, count, mine) => code ++ ":" ++ toString count ++ ":" ++ (if mine then "1" else "0"))

/-- Optimistically toggle the local user's `emoji` reaction. -/
def toggleSpec (spec emoji : String) : String :=
  let rs := parseReactions spec
  if rs.any (fun r => r.1 == emoji) then
    encodeReactions ((rs.map fun (code, count, mine) =>
      if code == emoji then (code, (if mine then count - 1 else count + 1), !mine) else (code, count, mine)).filter
        fun r => r.2.1 != 0)
  else encodeReactions (rs ++ [(emoji, 1, true)])

/-- Total reaction count (forum "Top Reactions" sort). -/
def reactionTotal (spec : String) : Nat := (parseReactions spec).foldl (fun acc r => acc + r.2.1) 0

/-- Counted reactions in wire order. -/
def reactionPills (spec : String) : List Reaction := (parseReactions spec).filter fun r => r.2.1 != 0

/-! ## Rich text -/

inductive Inline where
  | text (s : String)
  | code (s : String)
  | mention (who : String)
  | channel (name : String)
  deriving DecidableEq, Repr

inductive Block where
  | para (xs : List Inline)
  | quote (xs : List Inline)
  | code (lang text : String)
  deriving DecidableEq, Repr

def trimBlank (s : String) : String :=
  String.ofList ((s.toList.dropWhile Char.isWhitespace).reverse.dropWhile Char.isWhitespace).reverse

def isWordChar (c : Char) : Bool := c.isAlphanum || c == '-' || c == '_'

def flushText (acc : List Char) : List Inline :=
  if acc.isEmpty then [] else [.text (String.ofList acc.reverse)]

/-- Inline tokens: `` `code` `` pills, `@mention` and `#channel` pills (after whitespace or at the
    start), and plain text. `fuel` bounds the scan; `acc` holds pending text in reverse. -/
def inlineGo : Nat → Char → List Char → List Char → List Inline
  | 0, _, _, acc => flushText acc
  | _ + 1, _, [], acc => flushText acc
  | fuel + 1, _, '`' :: cs, acc =>
    let code := cs.takeWhile (· != '`')
    if code.isEmpty || code.length == cs.length then inlineGo fuel '`' cs ('`' :: acc)
    else flushText acc ++ [.code (String.ofList code)] ++ inlineGo fuel '`' (cs.drop (code.length + 1)) []
  | fuel + 1, prev, '@' :: cs, acc =>
    let w := cs.takeWhile isWordChar
    if w.isEmpty || !prev.isWhitespace then inlineGo fuel '@' cs ('@' :: acc)
    else flushText acc ++ [.mention (String.ofList w)] ++ inlineGo fuel 'x' (cs.drop w.length) []
  | fuel + 1, prev, '#' :: cs, acc =>
    let w := cs.takeWhile isWordChar
    if w.isEmpty || !prev.isWhitespace then inlineGo fuel '#' cs ('#' :: acc)
    else flushText acc ++ [.channel (String.ofList w)] ++ inlineGo fuel 'x' (cs.drop w.length) []
  | fuel + 1, _, c :: cs, acc => inlineGo fuel c cs (c :: acc)

def parseInline (s : String) : List Inline := inlineGo (s.length + 1) ' ' s.toList []

/-- Does the paragraph carry any pill (code, mention, channel)? -/
def hasPills (xs : List Inline) : Bool := xs.any fun | .text _ => false | _ => true

def isQuoteLine (l : String) : Bool := l.startsWith "> " || l == ">"

def unquote (l : String) : String := if l.startsWith "> " then String.ofList (l.toList.drop 2) else ""

def startsLean (paragraph : String) : Bool :=
  ["theorem ", "lemma ", "def ", "example ", "instance ", "structure ", "inductive "].any fun k => paragraph.startsWith k

/-- Group lines into quote and paragraph blocks (blank lines separate paragraphs). -/
def groupLines : Nat → List String → List Block
  | 0, _ => []
  | _ + 1, [] => []
  | fuel + 1, l :: rest =>
    if (trimBlank l).isEmpty then groupLines fuel rest
    else if isQuoteLine l then
      let qs := rest.takeWhile isQuoteLine
      .quote (parseInline ("\n".intercalate ((l :: qs).map unquote))) :: groupLines fuel (rest.drop qs.length)
    else
      let ps := rest.takeWhile fun x => !(trimBlank x).isEmpty && !isQuoteLine x
      let text := "\n".intercalate (l :: ps)
      (if startsLean text then Block.code "lean4" text else .para (parseInline text)) ::
        groupLines fuel (rest.drop ps.length)

def proseBlocks (text : String) : List Block :=
  let lines := text.splitOn "\n"
  groupLines (lines.length + 1) lines

/-- Drop leading and trailing blank lines but keep the first code line's indentation. -/
def trimLines (s : String) : String :=
  "\n".intercalate (((s.splitOn "\n").dropWhile fun l => (trimBlank l).isEmpty).reverse.dropWhile fun l => (trimBlank l).isEmpty).reverse

def codeBlock (part : String) : List Block :=
  match part.splitOn "\n" with
  | [single] => if (trimBlank single).isEmpty then [] else [.code "code" (trimBlank single)]
  | tag :: rest =>
    let text := trimLines ("\n".intercalate rest)
    if text.isEmpty then [] else [.code (if (trimBlank tag).isEmpty then "code" else trimBlank tag) text]
  | [] => []

/-- Message body blocks: fenced code (``` with an optional language tag), `>` quotes, paragraphs. -/
def blocks (body : String) : List Block :=
  let parts := body.splitOn "```"
  if parts.length > 1 then
    parts.zipIdx.flatMap fun (part, i) => if i % 2 == 1 then codeBlock part else proseBlocks part
  else proseBlocks body

/-- First prose line, cut to `limit` characters (reply references, previews, thread names). -/
def excerpt (body : String) (limit : Nat := 84) : String :=
  let line := trimBlank (((body.splitOn "```").headD "").splitOn "\n" |>.headD "")
  let line := if line.startsWith "> " then String.ofList (line.toList.drop 2) else line
  let line := String.ofList (line.toList.filter (· != '`'))
  let line := if line.isEmpty then "Code snippet" else line
  if line.length > limit then String.ofList (line.toList.take limit) ++ "…" else line

/-- Does `body` mention `@me`? -/
def mentionsUser (me body : String) : Bool := (body.splitOn ("@" ++ me)).length > 1

/-! ## Time labels (minute stamps since the seed epoch) -/

def twoDigits (n : Nat) : String := (if n < 10 then "0" else "") ++ toString n

/-- `"10:05 AM"`. -/
def clock (stamp : Nat) : String :=
  let mins := stamp % 1440
  let h := mins / 60
  let h12 := if h % 12 == 0 then 12 else h % 12
  toString h12 ++ ":" ++ twoDigits (mins % 60) ++ (if h < 12 then " AM" else " PM")

/-- `"Today"`, `"Yesterday"` or `"N days ago"` relative to day `today`. -/
def dayLabel (today stamp : Nat) : String :=
  let d := stamp / 1440
  if d ≥ today then "Today" else if d + 1 == today then "Yesterday" else toString (today - d) ++ " days ago"

def stampLabel (today stamp : Nat) : String := dayLabel today stamp ++ " at " ++ clock stamp

/-- Distinct categories of a channel list, in first-appearance order. -/
def categoriesOf (cs : List Channel) : List String :=
  cs.foldl (fun acc c => if acc.contains c.category then acc else acc ++ [c.category]) []

/-- Distinct values in first-appearance order. -/
def dedupStrings (xs : List String) : List String :=
  xs.foldl (fun acc x => if acc.contains x then acc else acc ++ [x]) []

end Harbor
