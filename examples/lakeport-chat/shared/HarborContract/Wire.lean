import LakeportEffects.Types
import HarborContract.Types
/-!
# LP1 v2 — escaped, tab-delimited, newline-framed wire records

A record is a tag followed by fields. Inside a field, backslash, tab and newline are written as the
two-character escapes `\\`, `\t` and `\n`, so an encoded field never contains a delimiter. Records
are joined by newlines. Splitting and joining are defined on `List Char` (not on byte positions), so
the round-trip laws in `Domain.CodecLaws` are ordinary structural inductions:

* `unescapeField (escapeField s) = s` and escaped fields contain no tab or newline;
* `decodeFields (encodeFields fs) = fs` for every non-empty field list;
* `decode (encode f) = some f` for every structured `Frame`;
* `decodeLines (encodeLines fs) = fs` for every batch of frames.

Numbers use `Nat.repr` / `parseDecimalNat?` (round trip proved in `LakeportEffects`), booleans are
`1` / `0`, and forum tag lists are comma-joined slugs (`""` is the empty list).
-/
namespace Harbor.Wire
open LakeportEffects

/-! ## Field escaping -/

def escapeChar (c : Char) : List Char :=
  if c = '\\' then ['\\', '\\'] else if c = '\t' then ['\\', 't'] else if c = '\n' then ['\\', 'n'] else [c]

def escapeChars : List Char → List Char
  | [] => []
  | c :: cs => escapeChar c ++ escapeChars cs

def unescapeChars : List Char → List Char
  | '\\' :: c :: cs => (if c = 't' then '\t' else if c = 'n' then '\n' else c) :: unescapeChars cs
  | c :: cs => c :: unescapeChars cs
  | [] => []

/-! ### Iterative implementations

The structural definitions above are what the laws in `Domain.CodecLaws` talk about. Compiled Wasm
has a 1 MiB stack, so a 40 KB bootstrap body must not recurse once per character: the tail-recursive
versions below are proved equal to the structural ones and registered with `@[csimp]`, so the
compiler runs the loops while every law still applies. -/

def escapeCharsTR.go : List Char → List Char → List Char
  | [], acc => acc.reverse
  | c :: cs, acc => escapeCharsTR.go cs ((escapeChar c).reverse ++ acc)

def escapeCharsTR (cs : List Char) : List Char := escapeCharsTR.go cs []

theorem escapeCharsTR_go (cs acc : List Char) : escapeCharsTR.go cs acc = acc.reverse ++ escapeChars cs := by
  induction cs generalizing acc with
  | nil => simp [escapeCharsTR.go, escapeChars]
  | cons c cs ih => simp [escapeCharsTR.go, escapeChars, ih, List.reverse_append, List.append_assoc]

theorem escapeChars_eq_TR : @escapeChars = @escapeCharsTR := by
  funext cs; simp [escapeCharsTR, escapeCharsTR_go]

def unescapeChar (c : Char) : Char := if c = 't' then '\t' else if c = 'n' then '\n' else c

def unescapeCharsTR.go : List Char → List Char → List Char
  | '\\' :: c :: cs, acc => unescapeCharsTR.go cs (unescapeChar c :: acc)
  | c :: cs, acc => unescapeCharsTR.go cs (c :: acc)
  | [], acc => acc.reverse

def unescapeCharsTR (cs : List Char) : List Char := unescapeCharsTR.go cs []

theorem unescapeCharsTR_go (cs acc : List Char) : unescapeCharsTR.go cs acc = acc.reverse ++ unescapeChars cs := by
  induction cs using unescapeChars.induct generalizing acc with
  | case1 c cs ih => simp [unescapeCharsTR.go, unescapeChars, unescapeChar, ih]
  | case2 c cs hne ih =>
    rw [unescapeCharsTR.go.eq_2 acc c cs hne, unescapeChars.eq_2 c cs hne, ih]
    simp
  | case3 => simp [unescapeCharsTR.go, unescapeChars]

theorem unescapeChars_eq_TR : @unescapeChars = @unescapeCharsTR := by
  funext cs; simp [unescapeCharsTR, unescapeCharsTR_go]



attribute [csimp] escapeChars_eq_TR unescapeChars_eq_TR

def escapeField (s : String) : String := String.ofList (escapeChars s.toList)
def unescapeField (s : String) : String := String.ofList (unescapeChars s.toList)

/-! ## Separator splitting on character lists -/

/-- Prepend `c` to the first chunk. -/
def consHead (c : Char) : List (List Char) → List (List Char)
  | [] => [[c]]
  | x :: xs => (c :: x) :: xs

/-- Split on every `sep`; always returns at least one (possibly empty) chunk. -/
def splitSep (sep : Char) : List Char → List (List Char)
  | [] => [[]]
  | c :: cs => if c = sep then [] :: splitSep sep cs else consHead c (splitSep sep cs)

/-- Prepend `p` to the first chunk. -/
def prependFirst (p : List Char) : List (List Char) → List (List Char)
  | [] => [p]
  | x :: xs => (p ++ x) :: xs

def splitSepTR.go (sep : Char) : List Char → List Char → List (List Char) → List (List Char)
  | [], cur, acc => acc.reverse ++ [cur.reverse]
  | c :: cs, cur, acc => if c = sep then splitSepTR.go sep cs [] (cur.reverse :: acc) else splitSepTR.go sep cs (c :: cur) acc

def splitSepTR (sep : Char) (cs : List Char) : List (List Char) := splitSepTR.go sep cs [] []

theorem splitSep_ne_nil' (sep : Char) (cs : List Char) : splitSep sep cs ≠ [] := by
  cases cs with
  | nil => simp [splitSep]
  | cons c cs =>
    unfold splitSep
    split
    · simp
    · generalize splitSep sep cs = r
      cases r <;> simp [consHead]

theorem splitSepTR_go (sep : Char) (cs cur : List Char) (acc : List (List Char)) :
    splitSepTR.go sep cs cur acc = acc.reverse ++ prependFirst cur.reverse (splitSep sep cs) := by
  induction cs generalizing cur acc with
  | nil => simp [splitSepTR.go, splitSep, prependFirst]
  | cons c cs ih =>
    by_cases hc : c = sep
    · simp only [splitSepTR.go, hc, ite_true, splitSep, ih, prependFirst, List.reverse_cons, List.append_nil]
      generalize hr : splitSep sep cs = r
      cases r with
      | nil => exact absurd hr (splitSep_ne_nil' sep cs)
      | cons y ys => simp
    · simp only [splitSepTR.go, hc, ite_false, splitSep, ih]
      generalize hr : splitSep sep cs = r
      cases r with
      | nil => exact absurd hr (splitSep_ne_nil' sep cs)
      | cons y ys => simp [prependFirst, consHead, List.reverse_cons, List.append_assoc]

theorem splitSep_eq_TR : @splitSep = @splitSepTR := by
  funext sep cs
  simp only [splitSepTR, splitSepTR_go, List.reverse_nil, List.nil_append]
  generalize hr : splitSep sep cs = r
  cases r with
  | nil => exact absurd hr (splitSep_ne_nil' sep cs)
  | cons y ys => simp [prependFirst]

attribute [csimp] splitSep_eq_TR

/-- Join chunks with `sep` between neighbours. -/
def joinSep (sep : Char) : List (List Char) → List Char
  | [] => []
  | [x] => x
  | x :: y :: ys => x ++ sep :: joinSep sep (y :: ys)

/-! ## Fields, records and batches -/

def encodeFields (fs : List String) : String :=
  String.ofList (joinSep '\t' (fs.map fun f => escapeChars f.toList))

def decodeFields (s : String) : List String :=
  (splitSep '\t' s.toList).map fun cs => String.ofList (unescapeChars cs)

def boolField (b : Bool) : String := if b then "1" else "0"

def parseBool? : String → Option Bool
  | "1" => some true
  | "0" => some false
  | _ => none

def encodeTags (ts : List ForumTag) : String :=
  String.ofList (joinSep ',' (ts.map fun t => t.slug.toList))

def decodeTags (s : String) : Option (List ForumTag) :=
  match s.toList with
  | [] => some []
  | cs => (splitSep ',' cs).mapM fun x => ForumTag.ofSlug? (String.ofList x)

/-- One LP1 v2 record. Server events and client commands share the type so both directions are
    covered by the same round-trip law. -/
inductive Frame where
  | user (id name short title role color avatar presence status : String)
  | guild (id name code accent tagline : String)
  | chan (id guild category name topic kind : String)
  | msg (seq : Nat) (id channel client thread replyTo author : String) (stamp : Nat)
      (created reactions : String) (pinned : Bool) (body : String)
  | thread (id channel parent title author : String) (tags : List ForumTag) (solved pinned : Bool)
      (activity created : Nat) (lastActive : String)
  | react (channel message spec : String)
  | pin (channel message : String) (pinned : Bool)
  | solved (channel thread : String) (isSolved : Bool)
  | ack (channel client : String) (seq : Nat) (message : String)
  | typing (channel user name : String) (active : Bool)
  | presence (channel : String) (count : Nat) (names : String)
  | error (text : String)
  | pong
  | send (channel client thread replyTo author body : String)
  | threadNew (id channel parent title author : String)
  | postNew (id channel client title : String) (tags : List ForumTag) (author body : String)
  | toggleReact (channel message emoji user : String)
  | togglePin (channel message user : String)
  | toggleSolved (channel thread user : String)
  | sub (channel user name : String)
  | ping
  deriving DecidableEq, Repr

def Frame.fields : Frame → List String
  | .user a b c d e f g h i => ["USER", a, b, c, d, e, f, g, h, i]
  | .guild a b c d e => ["GUILD", a, b, c, d, e]
  | .chan a b c d e f => ["CHAN", a, b, c, d, e, f]
  | .msg seq a b c d e f stamp g h pn body =>
    ["MSG", Nat.repr seq, a, b, c, d, e, f, Nat.repr stamp, g, h, boolField pn, body]
  | .thread a b c d e tags sv pn activity created lastActive =>
    ["THREAD", a, b, c, d, e, encodeTags tags, boolField sv, boolField pn,
      Nat.repr activity, Nat.repr created, lastActive]
  | .react a b c => ["REACT", a, b, c]
  | .pin a b pn => ["PIN", a, b, boolField pn]
  | .solved a b isSolved => ["SOLVED", a, b, boolField isSolved]
  | .ack a b seq c => ["ACK", a, b, Nat.repr seq, c]
  | .typing a b c active => ["TYPING", a, b, c, boolField active]
  | .presence a count b => ["PRESENCE", a, Nat.repr count, b]
  | .error a => ["ERROR", a]
  | .pong => ["PONG"]
  | .send a b c d e f => ["SEND", a, b, c, d, e, f]
  | .threadNew a b c d e => ["THREAD_NEW", a, b, c, d, e]
  | .postNew a b c d tags e f => ["POST_NEW", a, b, c, d, encodeTags tags, e, f]
  | .toggleReact a b c d => ["TOGGLE_REACT", a, b, c, d]
  | .togglePin a b c => ["TOGGLE_PIN", a, b, c]
  | .toggleSolved a b c => ["TOGGLE_SOLVED", a, b, c]
  | .sub a b c => ["SUB", a, b, c]
  | .ping => ["PING"]

def Frame.ofFields : List String → Option Frame
  | ["USER", a, b, c, d, e, f, g, h, i] => some (.user a b c d e f g h i)
  | ["GUILD", a, b, c, d, e] => some (.guild a b c d e)
  | ["CHAN", a, b, c, d, e, f] => some (.chan a b c d e f)
  | ["MSG", seq, a, b, c, d, e, f, stamp, g, h, pn, body] =>
    match parseDecimalNat? seq, parseDecimalNat? stamp, parseBool? pn with
    | some seq, some stamp, some pn => some (.msg seq a b c d e f stamp g h pn body)
    | _, _, _ => none
  | ["THREAD", a, b, c, d, e, tags, sv, pn, activity, created, lastActive] =>
    match decodeTags tags, parseBool? sv, parseBool? pn, parseDecimalNat? activity,
        parseDecimalNat? created with
    | some tags, some sv, some pn, some activity, some created =>
      some (.thread a b c d e tags sv pn activity created lastActive)
    | _, _, _, _, _ => none
  | ["REACT", a, b, c] => some (.react a b c)
  | ["PIN", a, b, pn] => (parseBool? pn).map (.pin a b)
  | ["SOLVED", a, b, isSolved] => (parseBool? isSolved).map (.solved a b)
  | ["ACK", a, b, seq, c] => (parseDecimalNat? seq).map fun n => .ack a b n c
  | ["TYPING", a, b, c, active] => (parseBool? active).map (.typing a b c)
  | ["PRESENCE", a, count, b] => (parseDecimalNat? count).map fun n => .presence a n b
  | ["ERROR", a] => some (.error a)
  | ["PONG"] => some .pong
  | ["SEND", a, b, c, d, e, f] => some (.send a b c d e f)
  | ["THREAD_NEW", a, b, c, d, e] => some (.threadNew a b c d e)
  | ["POST_NEW", a, b, c, d, tags, e, f] => (decodeTags tags).map fun ts => .postNew a b c d ts e f
  | ["TOGGLE_REACT", a, b, c, d] => some (.toggleReact a b c d)
  | ["TOGGLE_PIN", a, b, c] => some (.togglePin a b c)
  | ["TOGGLE_SOLVED", a, b, c] => some (.toggleSolved a b c)
  | ["SUB", a, b, c] => some (.sub a b c)
  | ["PING"] => some .ping
  | _ => none

/-- Encode one record. -/
def encode (f : Frame) : String := encodeFields f.fields

/-- Decode one record; malformed or unknown records are `none`. -/
def decode (s : String) : Option Frame := Frame.ofFields (decodeFields s)

/-- Encode a batch: one record per line. -/
def encodeLines (fs : List Frame) : String :=
  String.ofList (joinSep '\n' (fs.map fun f => (encode f).toList))

/-- Decode a batch, skipping blank and malformed lines. -/
def decodeLines (s : String) : List Frame :=
  (splitSep '\n' s.toList).filterMap fun cs => decode (String.ofList cs)

end Harbor.Wire
