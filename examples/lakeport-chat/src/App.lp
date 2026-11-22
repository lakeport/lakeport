import Domain.AccountState
import LakeportRouter
import LakeportEffects
import LakeportStyle.Memo
import Routes
import Domain.ChatState
import Domain.ContractClient
import Domain.MediaAttachments
import Domain.AttachmentTransfer
import Domain.AttachmentMessage
import Domain.VoiceNote
set_option synthInstance.maxSize 4096
/-!
# Harbor Chat v3

The application shell around `Harbor.step`: it decodes button presses and edits into `ChatAction`s,
runs the verified reducer, memoises the timeline and renders every surface. All state transitions
live in `Domain.ChatState`; `Domain.StateLaws.step_preserves_wellFormed` covers each of them.
-/
namespace App
open Lakeport.Signals LakeportStyle LakeportRouter LakeportEffects Harbor
abbrev Event := Nat × String
abbrev V := StyledView Event Nat
@[default_instance] instance {E F : Type} : ToChildren (List (StyledView E F)) E F :=
  ⟨fun xs => xs.zipIdx.map fun (v,i) => (some i,v)⟩

/-! ## Vector icons

Typed SVG roots with `path` / `circle` / `rect` children using only `M L H V C Z`, so every
target draws identical crisp glyphs. Buttons are label-only; glyphs sit over them. -/
namespace Icon
def line (d : String) : V :=
  <path d={d} stroke="currentColor" fill="none" strokeWidth="2" />
def solid (d : String) : V :=
  <path d={d} fill="currentColor" stroke="none" />
def white (d : String) : V :=
  <path d={d} stroke="#ffffff" fill="none" strokeWidth="2.4" />
def ring (cx cy r : String) : V :=
  <circle cx={cx} cy={cy} r={r} stroke="currentColor" fill="none" strokeWidth="2" />
def disc (cx cy r : String) : V :=
  <circle cx={cx} cy={cy} r={r} fill="currentColor" stroke="none" />
def frame (x y w h rx : String) : V :=
  <rect x={x} y={y} width={w} height={h} rx={rx} stroke="currentColor" fill="none" strokeWidth="2" />

def bubble : List V := [line "M6 4.5H18C19.7 4.5 21 5.8 21 7.5V14C21 15.7 19.7 17 18 17H11.5L7 20.5V17H6C4.3 17 3 15.7 3 14V7.5C3 5.8 4.3 4.5 6 4.5Z"]
def hash : List V := [line "M9.5 4L7.5 20M16.5 4L14.5 20M4.5 9H20M4 15H19.5"]
def megaphone : List V := [line "M4 10V14H7.5L14.5 18.5V5.5L7.5 10H4ZM17.5 9C18.8 10.6 18.8 13.4 17.5 15"]
def forum : List V := [line "M5.5 4.5H18.5C19.6 4.5 20.5 5.4 20.5 6.5V14.5C20.5 15.6 19.6 16.5 18.5 16.5H12L7.5 20V16.5H5.5C4.4 16.5 3.5 15.6 3.5 14.5V6.5C3.5 5.4 4.4 4.5 5.5 4.5Z", line "M7.5 9H16.5M7.5 12.5H13"]
def speaker : List V := [solid "M3.5 9.5V14.5H7L11.5 18.5V5.5L7 9.5H3.5Z", line "M15 9.2C16.2 10.6 16.2 13.4 15 14.8M17.8 6.5C20.5 9.4 20.5 14.6 17.8 17.5"]
def thread : List V := [line "M8 2.5L6.5 13M13.5 2.5L12 13M3.5 6H15.5M3 9.5H15", line "M16 13.5H20.5C21.3 13.5 22 14.2 22 15V18.5C22 19.3 21.3 20 20.5 20H19.5V22L17 20H16C15.2 20 14.5 19.3 14.5 18.5V15C14.5 14.2 15.2 13.5 16 13.5Z"]
def pin : List V := [line "M9 3.5H15M10 3.5V9.5L6.5 13.5H17.5L14 9.5V3.5M12 13.5V20.5"]
def users : List V := [ring "9" "8" "3.5", line "M2.5 20C2.5 16.4 5.4 14 9 14C12.6 14 15.5 16.4 15.5 20M16 4.9C17.6 5.3 18.8 6.7 18.8 8.5C18.8 10.3 17.6 11.7 16 12.1M18 14.4C20.1 15.2 21.5 17.3 21.5 20"]
def search : List V := [ring "10.5" "10.5" "6.5", line "M15.5 15.5L20.5 20.5"]
def sun : List V := [ring "12" "12" "4", line "M12 2.5V5M12 19V21.5M2.5 12H5M19 12H21.5M5.3 5.3L7 7M17 17L18.7 18.7M5.3 18.7L7 17M17 7L18.7 5.3"]
def moon : List V := [line "M20 14.2C18.9 14.8 17.6 15.1 16.3 15.1C12.2 15.1 8.9 11.8 8.9 7.7C8.9 6.4 9.2 5.1 9.8 4C6.2 5 3.5 8.2 3.5 12.1C3.5 16.7 7.3 20.5 11.9 20.5C15.8 20.5 19 17.8 20 14.2Z"]
def menu : List V := [line "M4 6.5H20M4 12H20M4 17.5H20"]
def close : List V := [line "M6 6L18 18M18 6L6 18"]
def reply : List V := [line "M9.5 6.5L4 12L9.5 17.5M4.5 12H14C17.6 12 20 14.4 20 18V19"]
def smile : List V := [ring "12" "12" "8.5", line "M8.6 14.3C9.4 15.4 10.6 16 12 16C13.4 16 14.6 15.4 15.4 14.3", disc "9.2" "10" "1.15", disc "14.8" "10" "1.15"]
def plus : List V := [line "M12 5V19M5 12H19"]
def compass : List V := [ring "12" "12" "8.5", solid "M15.6 8.4L13.3 13.3L8.4 15.6L10.7 10.7Z"]
def mic : List V := [frame "9" "3.5" "6" "10.5" "3", line "M6 11.5C6 14.8 8.7 17.5 12 17.5C15.3 17.5 18 14.8 18 11.5M12 17.5V20.5M9 20.5H15"]
def micOff : List V := mic ++ [line "M4.5 3.5L19.5 20.5"]
def headphones : List V := [line "M4.5 15V12.5C4.5 8.4 7.9 5 12 5C16.1 5 19.5 8.4 19.5 12.5V15", frame "3.5" "13.5" "4" "6" "1.5", frame "16.5" "13.5" "4" "6" "1.5"]
def headphonesOff : List V := headphones ++ [line "M4 3.5L20 20.5"]
def gear : List V := [line "M10.1 5.1L10.4 2.5L13.6 2.5L13.9 5.1L15.5 5.7L17.6 4.2L19.8 6.4L18.3 8.5L18.9 10.1L21.5 10.4L21.5 13.6L18.9 13.9L18.3 15.5L19.8 17.6L17.6 19.8L15.5 18.3L13.9 18.9L13.6 21.5L10.4 21.5L10.1 18.9L8.5 18.3L6.4 19.8L4.2 17.6L5.7 15.5L5.1 13.9L2.5 13.6L2.5 10.4L5.1 10.1L5.7 8.5L4.2 6.4L6.4 4.2L8.5 5.7Z", ring "12" "12" "3.2"]
def check : List V := [line "M5 12.5L10 17.5L19.5 7"]
def checkCircle : List V := [ring "12" "12" "8.5", line "M8 12.3L11 15.3L16.2 9.2"]
def chevronDown : List V := [line "M7 10L12 15L17 10"]
def arrowLeft : List V := [line "M19.5 12H5M11 6L5 12L11 18"]
def verified : List V := [solid "M12 2.5L14.2 4.4L17.1 4.1L17.9 6.9L20.5 8.3L19.6 11.1L20.5 13.9L17.9 15.3L17.1 18.1L14.2 17.8L12 19.7L9.8 17.8L6.9 18.1L6.1 15.3L3.5 13.9L4.4 11.1L3.5 8.3L6.1 6.9L6.9 4.1L9.8 4.4Z", white "M8.4 11.2L10.9 13.7L15.6 9"]
def send : List V := [solid "M3 20.5L21.5 12L3 3.5V10L16 12L3 14Z"]
def flame : List V := [solid "M12.2 2.5C12.8 5.8 15 7.6 16.6 10C18 12.1 18.6 14.2 18 16.4C17.3 19.2 14.8 21.2 12 21.2C9.2 21.2 6.7 19.2 6 16.4C5.6 14.5 6 12.6 7.1 11.1C7.6 12.4 8.4 13.1 9.4 13.4C9 9.6 10.1 5.6 12.2 2.5Z"]
def rocket : List V := [solid "M12 2C15.2 4.6 16.8 8.3 16.8 12.4V16H7.2V12.4C7.2 8.3 8.8 4.6 12 2Z", solid "M6.2 12.8L3.6 16.4V19.6H6.2V12.8Z", solid "M17.8 12.8L20.4 16.4V19.6H17.8V12.8Z", solid "M9.8 17.4H14.2L12 22Z"]
def eyes : List V := [line "M7.5 5.5C10 5.5 12 8.4 12 12C12 15.6 10 18.5 7.5 18.5C5 18.5 3 15.6 3 12C3 8.4 5 5.5 7.5 5.5Z", line "M16.5 5.5C19 5.5 21 8.4 21 12C21 15.6 19 18.5 16.5 18.5C14 18.5 12 15.6 12 12C12 8.4 14 5.5 16.5 5.5Z", disc "8.6" "13.6" "2.1", disc "17.6" "13.6" "2.1"]
def flask : List V := [line "M9.5 3.5H14.5M10.5 3.5V9.2L5.4 18C4.8 19.1 5.6 20.5 6.9 20.5H17.1C18.4 20.5 19.2 19.1 18.6 18L13.5 9.2V3.5M7.6 15H16.4"]
def ruler : List V := [line "M4.5 19.5V4.5L19.5 19.5H4.5ZM8.5 15.5V12.6L11.4 15.5H8.5Z"]
def bug : List V := [frame "7.5" "7.5" "9" "12.5" "4.5", line "M12 10V20M9.8 4.5L10.6 7.5M14.2 4.5L13.4 7.5M3.5 12H7.5M16.5 12H20.5M4.5 17H7.5M16.5 17H19.5"]
def bolt : List V := [solid "M13.5 2L4.5 13.5H11L10 22L19.5 10H13L13.5 2Z"]
def palette : List V := [line "M12 3.5C7.3 3.5 3.5 7.3 3.5 12C3.5 16.7 7.3 20.5 12 20.5C13.2 20.5 13.7 19.5 13.1 18.6C12.5 17.7 13.2 16.4 14.4 16.4H16.4C18.7 16.4 20.5 14.6 20.5 12.3C20.5 7.4 16.7 3.5 12 3.5Z", disc "7.8" "11.6" "1.25", disc "10.6" "7.6" "1.25", disc "15.3" "8.3" "1.25"]
def hangup : List V := [solid "M3 13.6C8 9.1 16 9.1 21 13.6L19.1 16.4L15.8 15V12.6C13.3 11.8 10.7 11.8 8.2 12.6V15L4.9 16.4L3 13.6Z"]
def signal : List V := [line "M5.5 18V15M9.5 18V12M13.5 18V9M17.5 18V6"]
def shield : List V := [line "M12 3L19.5 6V11.5C19.5 16 16.3 19.6 12 21C7.7 19.6 4.5 16 4.5 11.5V6L12 3Z", line "M8.8 12L11 14.2L15.4 9.8"]
def bell : List V := [line "M6 16.5V11C6 7.7 8.7 5 12 5C15.3 5 18 7.7 18 11V16.5L19.5 18H4.5L6 16.5ZM10 20.5C10.5 21.2 11.2 21.5 12 21.5C12.8 21.5 13.5 21.2 14 20.5"]
end Icon

def svg (size : String) (shapes : List V) : V :=
  <svg class="svg" data-size={size} viewBox="0 0 24 24">{shapes}</svg>

def kindIcon : ChannelKind → List V
  | .text => Icon.hash
  | .announcement => Icon.megaphone
  | .forum => Icon.forum
  | .voice => Icon.speaker

def tagIcon : ForumTag → List V
  | .proof => Icon.flask
  | .rfc => Icon.ruler
  | .bug => Icon.bug
  | .perf => Icon.bolt
  | .nativeUi => Icon.palette

def reactionPalette : List String := ["fire", "check", "rocket", "eyes"]

def reactionIcon (code : String) : List V :=
  if code == "fire" then Icon.flame else if code == "rocket" then Icon.rocket
  else if code == "check" then Icon.checkCircle else if code == "eyes" then Icon.eyes else Icon.smile

def reactionName (code : String) : String :=
  if code == "fire" then "Fire" else if code == "rocket" then "Rocket"
  else if code == "check" then "Check" else if code == "eyes" then "Eyes" else code

/-! ## People -/

/-- Darker variant of a persona colour for legible names on light surfaces. -/
def lightColor (c : String) : String :=
  if c == "#f59e0b" then "#b45309" else if c == "#60a5fa" then "#2563eb" else if c == "#a78bfa" then "#7c3aed"
  else if c == "#f472b6" then "#db2777" else if c == "#34d399" then "#047857" else if c == "#818cf8" then "#4f46e5"
  else if c == "#22d3ee" then "#0e7490" else if c == "#2dd4bf" then "#0f766e" else c

def fallbackMember (id : String) : Member :=
  { id, name := id, short := id, title := "", role := "", color := "#949ba4", avatar := "", presence := .offline }

def memberIn (ms : List Member) (id : String) : Member := (ms.find? fun m => m.id == id).getD (fallbackMember id)

/-- A true circle showing the member's portrait (typed image properties), or initials for unknown people. -/
def avatar (m : Member) (size : String) : V :=
  if m.avatar.isEmpty then
    <div class="av av-fallback" data-size={size} --c={m.color}><span class="av-initials">{initials m.name}</span></div>
  else
    <img class="av" data-size={size} src={m.avatar} alt={m.name} />

/-- Portrait plus a surface-coloured presence cutout. -/
def avatarP (m : Member) (size : String) : V :=
  <div class="avp" data-size={size}>
    {avatar m size}
    <div class="presence" data-p={m.presence.slug} />
  </div>

/-- Icon-only control with ordinary glyph children and a typed accessible label. -/
def iconBtn (kind label : String) (ev : Event) (shapes : List V) (on : Bool := false) : V :=
  <div class="ib" data-kind={kind} data-on={on}>
    <button class="ib-btn" onClick={ev} label={label}><div class="ib-ic">{svg "20" shapes}</div></button>
  </div>

/-! ## Message rendering -/

/-- Rendering context shared by timeline, thread and post views. -/
structure Ctx where
  me : String
  members : List Member
  today : Nat
  threads : List Thread
  messages : List Message
  box : List Pending
  picker : Option String
  allowThreads : Bool
  firstNew : String

def Ctx.member (c : Ctx) (id : String) : Member := memberIn c.members id

def pendingMessage (e : Pending) : Option Message :=
  match e.payload with
  | .send ch cid th rt au body =>
    some { id := cid, channel := ch, client := cid, thread := if th.isEmpty then none else some th, replyTo := rt,
           author := au, created := "Just now", body }
  | _ => none

def statusOf (box : List Pending) (m : Message) : Option DeliveryStatus :=
  (box.find? fun e => e.channelId == m.channel && e.clientMsgId == m.client).map (·.status)

def inlineView (c : Ctx) (x : Inline) : V :=
  match x with
  | .text s => <span class="tx">{s}</span>
  | .code s => <span class="ic-code">{s}</span>
  | .mention w => <span class="mention" data-me={w == c.me}>{"@" ++ (c.member w).short}</span>
  | .channel n => <span class="chan-ref">{"#" ++ n}</span>

def wordViewsAux : List String → List V
  | [] => []
  | [""] => []
  | [last] => [<span class="tx">{last}</span>]
  | w :: rest =>
    if w.isEmpty then wordViewsAux rest
    else <span class="tx">{w ++ " "}</span> :: wordViewsAux rest

def wordViews (s : String) : List V :=
  if s.isEmpty then [] else wordViewsAux (s.splitOn " ")

def richInlineViews (c : Ctx) : List Inline → List V
  | [] => []
  | .text s :: rest => wordViews s ++ richInlineViews c rest
  | pill :: .text s :: rest =>
    if s.isEmpty then inlineView c pill :: richInlineViews c rest
    else
      match s.splitOn " " with
      | [] => inlineView c pill :: richInlineViews c rest
      | "" :: tail =>
        <span class="pill-run">{inlineView c pill}<span class="tx">{" "}</span></span> ::
          (wordViews (" ".intercalate tail) ++ richInlineViews c rest)
      | [only] =>
        <span class="pill-run">{inlineView c pill}<span class="tx">{only}</span></span> ::
          richInlineViews c rest
      | first :: tail =>
        <span class="pill-run">{inlineView c pill}<span class="tx">{first ++ " "}</span></span> ::
          (wordViews (" ".intercalate tail) ++ richInlineViews c rest)
  | pill :: rest => inlineView c pill :: richInlineViews c rest

def plainOf (xs : List Inline) : String :=
  String.join (xs.map fun x => match x with
    | .text s => s
    | .code s => s
    | .mention w => "@" ++ w
    | .channel n => "#" ++ n)

def blockView (c : Ctx) (b : Block) : V :=
  match b with
  | .para xs =>
    if hasPills xs then <div class="body body-rich">{richInlineViews c xs}</div> else <p class="body">{plainOf xs}</p>
  | .quote xs =>
    <div class="quote">
      <div class="quote-bar" />
      {if hasPills xs then <div class="body body-rich">{richInlineViews c xs}</div> else <p class="body">{plainOf xs}</p>}
    </div>
  | .code lang text =>
    <div class="code">
      <div class="code-head"><div class="code-dot" /><span class="code-lang">{lang}</span></div>
      <p class="code-text">{text}</p>
    </div>

def reactionPill (mid : String) (r : Reaction) : V :=
  <div class="rx" data-kind={r.1} data-mine={r.2.2}>
    <button class="rx-btn" onClick={(13, mid ++ "|" ++ r.1)}>{toString r.2.1}</button>
    <div class="rx-ic">{svg "16" (reactionIcon r.1)}</div>
  </div>

def pickerRow (mid : String) : V :=
  <div class="picker">
    {reactionPalette.map fun code =>
      <div class="pick" data-kind={code}>
        <button class="pick-btn" onClick={(13, mid ++ "|" ++ code)} label={reactionName code}><div class="pick-ic">{svg "20" (reactionIcon code)}</div></button>
      </div>}
  </div>

def reactionsRow (c : Ctx) (m : Message) : V :=
  <div class="rxs">
    {(reactionPills m.reactions).map (reactionPill m.id)}
    <div class="rx-add" data-open={c.picker == some m.id}>
      <button class="rx-add-btn" onClick={(40, m.id)} label="Add reaction"><div class="rx-add-ic">{svg "16" Icon.smile}</div></button>
    </div>
    {showIf (c.picker == some m.id) (pickerRow m.id)}
  </div>

def deliveryStrip (st : DeliveryStatus) : V :=
  match st with
  | .sending => <div class="delivery" data-state="sending"><span class="delivery-text">Sending…</span></div>
  | .delivered _ => <div class="delivery" data-state="delivered"><span class="delivery-text">Delivered</span></div>
  | .unknownOutcome _ reason =>
    <div class="delivery" data-state="queued">
      <span class="delivery-text">{if reason == "Offline" then "Offline · queued in the durable outbox" else "Not confirmed · queued for retry"}</span>
      <button class="delivery-retry" onClick={(39, "")}>Retry now</button>
    </div>

/-- Replies (delivered and pending) and recent participants of a thread. -/
def threadStats (c : Ctx) (t : Thread) : Nat × List String :=
  let replies := threadReplies t.id c.messages
  let pending := c.box.filter fun e => e.status.isPending &&
    (match e.payload with
      | .send _ _ th _ _ _ => th == t.id
      | _ => false)
  let authors := dedupStrings (replies.reverse.map (·.author) ++ pending.filterMap fun e => (pendingMessage e).map (·.author))
  (replies.length + pending.length, authors)

def spine (c : Ctx) (t : Thread) : V :=
  let stats := threadStats c t
  <div class="spine">
    <div class="spine-curve" />
    <div class="spine-card" onClick={(5, t.id)} label={"Open thread " ++ t.title}>
      <div class="spine-avs">{(stats.2.take 3).map fun a => avatar (c.member a) "20"}</div>
      <span class="spine-title">{t.title}</span>
      <span class="spine-count">{countLabel stats.1 "reply" "replies"}</span>
      <span class="spine-last">{"Last reply " ++ t.lastActive}</span>
      <span class="spine-view">View Thread ›</span>

    </div>
  </div>

def replyRef (c : Ctx) (mid : String) : V :=
  match c.messages.find? (fun x => x.id == mid) with
  | some p =>
    <div class="replyref">
      <div class="replyref-curve" />
      {avatar (c.member p.author) "20"}
      <span class="replyref-name" --c={(c.member p.author).color} --cl={lightColor (c.member p.author).color}>{"@" ++ (c.member p.author).short}</span>
      <span class="replyref-text">{excerpt p.body 96}</span>
    </div>
  | none =>
    <div class="replyref">
      <div class="replyref-curve" />
      <span class="replyref-text">Original message unavailable</span>
    </div>

def act (kind label : String) (ev : Event) (shapes : List V) : V :=
  <div class="act" data-kind={kind}>
    <button class="act-btn" onClick={ev} label={label}><div class="act-ic">{svg "18" shapes}</div></button>
  </div>

def actionBar (c : Ctx) (m : Message) : V :=
  <div class="msg-actions">
    {act "react" "Add reaction" (40, m.id) Icon.smile}
    {act "reply" "Reply" (10, m.id) Icon.reply}
    {showIf (c.allowThreads && m.thread.isNone) (act "thread" "Create thread" (6, m.id) Icon.thread)}
    {act "pin" (if m.pinned then "Unpin message" else "Pin message") (14, m.id) Icon.pin}
  </div>

def msgHead (c : Ctx) (m : Message) : V :=
  <div class="msg-head">
    <span class="msg-author" --c={(c.member m.author).color} --cl={lightColor (c.member m.author).color}>{(c.member m.author).name}</span>
    {showIf (!(c.member m.author).role.isEmpty) <span class="role" data-role={(c.member m.author).role}>{(c.member m.author).role}</span>}
    <span class="msg-time">{if m.created.isEmpty then stampLabel c.today m.stamp else m.created}</span>
    {showIf m.pinned <div class="msg-pin">{svg "14" Icon.pin}</div>}
  </div>

/-- One message row. Continuation rows (same author within five minutes) drop the portrait and
    header, showing a compact hover timestamp in the gutter instead. -/
def msgRow (c : Ctx) (m : Message) (st : Option DeliveryStatus) (cont : Bool) (actions : Bool) : V :=
  let pending := (st.map (·.isPending)).getD false
  <section class="msg" data-cont={cont} data-mention={mentionsUser c.me m.body} data-pending={pending}>
    <div class="msg-gutter">
      {if cont then <span class="msg-hover-time">{clock m.stamp}</span> else avatar (c.member m.author) "40"}
    </div>
    <div class="msg-main">
      {showIf (!cont && !m.replyTo.isEmpty) (replyRef c m.replyTo)}
      {showIf (!cont) (msgHead c m)}
      {(blocks m.body).map (blockView c)}
      {showIf (!(reactionPills m.reactions).isEmpty || c.picker == some m.id) (reactionsRow c m)}
      {if pending then st.map deliveryStrip else none}
      {if m.thread.isNone then (threadForParent c.threads m.channel m.id).map (spine c) else none}
    </div>
    {showIf (actions && !pending && isKnown c.messages m) (actionBar c m)}
  </section>

def sameGroup (prev m : Message) : Bool :=
  prev.author == m.author && prev.stamp ≤ m.stamp && m.stamp - prev.stamp < 5 && m.replyTo.isEmpty &&
    prev.stamp / 1440 == m.stamp / 1440

def dayDivider (today stamp : Nat) : V :=
  <div class="day-div">
    <div class="day-line" />
    <span class="day-label">{dayLabel today stamp}</span>
    <div class="day-line" />
  </div>

def newDivider : V :=
  <div class="new-div">
    <div class="new-line" />
    <span class="new-pill">NEW</span>
  </div>

/-- Rows with day dividers, the NEW divider and Discord-style grouping. -/
def renderRows (c : Ctx) (actions firstDay : Bool) : List (Message × Option DeliveryStatus) → Option Message → List V
  | [], _ => []
  | (m, st) :: rest, prev =>
    let isNew := c.firstNew == m.id
    let newDay := match prev with
      | some p => p.stamp / 1440 != m.stamp / 1440
      | none => firstDay
    let cont := match prev with
      | some p => sameGroup p m && !isNew && !newDay
      | none => false
    (if newDay then [dayDivider c.today m.stamp] else []) ++ (if isNew then [newDivider] else []) ++
      [msgRow c m st cont actions] ++ renderRows c actions firstDay rest (some m)

def bySeq (xs : List Message) : List Message := xs.mergeSort fun a b => decide (a.seq ≤ b.seq)

/-- Known messages (hiding ones still pending in the outbox) followed by optimistic outbox entries. -/
def rowsFor (c : Ctx) (known : List Message) (ch : String) (thread : Option String) :
    List (Message × Option DeliveryStatus) :=
  let knownRows := known.filterMap fun m =>
    let st := statusOf c.box m
    if (st.map (·.isPending)).getD false then none else some (m, st)
  let stamp := lastStamp c.messages
  let optimistic := c.box.filterMap fun e =>
    if e.channelId != ch then none else
      match pendingMessage e with
      | some m =>
        if m.thread == thread && (e.status.isPending || !(isKnown c.messages m)) then some ({ m with stamp }, some e.status)
        else none
      | none => none
  knownRows ++ optimistic

/-- `(channel, messages, threads, outbox, banner, picker, members, me, allowThreads)` -/
abbrev TimelineInput :=
  String × List Message × List Thread × List Pending × Option Banner × Option String × List Member × String × Bool

def ctxOf (x : TimelineInput) : Ctx :=
  let (ch, messages, threads, box, banner, picker, members, me, allowThreads) := x
  { me, members, today := lastStamp messages / 1440, threads, messages, box, picker, allowThreads,
    firstNew := match banner with
      | some b => if b.channel == ch then b.firstId else ""
      | none => "" }

/-- The memoised main timeline. -/
def timelineView (x : TimelineInput) : V :=
  let c := ctxOf x
  <div class="timeline">{renderRows c true true (rowsFor c (bySeq (rootTimeline x.1 c.messages)) x.1 none) none}</div>

/-! ## State -/

def timelineInput (c : ChatState) : TimelineInput :=
  (c.channel, c.messages, c.threads, c.outbox, c.banner, c.picker, c.members, c.me,
   c.activeKind != .voice && c.guild != dmGuild)

def ctx (c : ChatState) : Ctx := ctxOf (timelineInput c)

structure AppState where
  chat : ChatState := initialState
  mediaMotion : Bool := false
  pushSubscription : Option Nat := none
  pushPending : Option Nat := none
  pushStatus : String := "Notifications not enabled"
  media : Harbor.MediaAttachments.State := {}
  voice : Harbor.VoiceNote.State := {}
  transfer : Harbor.AttachmentTransfer.State := {}
  attachmentConsent : String := ""
  attachmentConsumed : Option Harbor.AttachmentMessage.Receipt := none
  attachmentMessageStatus : String := "Uploaded objects are not sent messages"
  storageStatus : String := "Storage restoration pending"
  accountStatus : String := "Credential storage not checked"
  accountPending : Option Nat := none
  accountEndpoint : String := ""
  contract : Contract.Client.Gate := {}
  memo : MemoCell TimelineInput V timelineView := MemoCell.init timelineView (timelineInput initialState)

def refresh (s : AppState) : AppState := { s with memo := s.memo.refresh (timelineInput s.chat) }

def dmMember (cid : String) : String := if cid.startsWith "dm-" then String.ofList (cid.toList.drop 3) else cid

def currentRoute (c : ChatState) : Option Routes.ChatRoute :=
  if c.guild == dmGuild then Routes.dmRoute (dmMember c.channel)
  else match c.openPost, c.pane with
    | some p, _ => Routes.postRoute c.guild c.channel p
    | none, .thread t => Routes.threadRoute c.guild c.channel t
    | none, _ => Routes.channelRoute c.guild c.channel

def currentUrl (c : ChatState) : String :=
  match c.location with
  | some l => Routes.routeCodec.formatUrl l
  | none => ((currentRoute c).map Routes.formatRoute).getD "/"


/-- Run actions through the verified reducer, then refresh the timeline cell. -/
def run (s : AppState) (acts : List ChatAction) : AppState × List Term :=
  let r := acts.foldl (fun (acc : ChatState × List EffectReq) a =>
    let n := step acc.1 a
    (n.1, acc.2 ++ n.2)) (s.chat, [])
  let gated := s.contract.prepare r.1.endpoint r.2
  let resetAttachments := r.1.endpoint != s.transfer.endpoint || acts.any (fun a => match a with
    | .boot | .connect | .applyEndpoint | .wsClosed .. | .simulateDrop => true
    | _ => false)
  let (transfer, extra, next) := if resetAttachments then
      Harbor.AttachmentTransfer.step s.transfer (.configure r.1.endpoint) r.1.next
    else (s.transfer, [], r.1.next)
  (refresh { s with
      chat := { r.1 with next, location := if currentRoute r.1 == currentRoute s.chat then s.chat.location else none }
      contract := gated.1
      transfer
      attachmentConsent := if resetAttachments then "" else s.attachmentConsent },
    (gated.2 ++ extra).map EffectReq.toTerm)

/-- The first interaction boots the client: restore the durable outbox and connect. -/
def withBoot (s : AppState) (acts : List ChatAction) : List ChatAction :=
  if s.chat.booted then acts else .boot :: acts

def paneOfSlug : String → Option RightPane
  | "members" => some .members
  | "pins" => some .pins
  | "threads" => some .threads
  | _ => none

def mobileOfSlug : String → Option MobilePane
  | "nav" => some .nav
  | "sheet" => some .sheet
  | "chat" => some .chat
  | _ => none

def actionOf : Event → Option ChatAction
  | (0, g) => some (.selectGuild g)
  | (1, c) => some (.selectChannel c)
  | (2, k) => some (.toggleCategory k)
  | (3, p) => (paneOfSlug p).map .togglePane
  | (4, _) => some .closePane
  | (5, t) => some (.openThread t)
  | (6, m) => some (.startThread m)
  | (7, _) => some .createThread
  | (8, _) => some .sendThreadReply
  | (9, t) => some (.toggleFollow t)
  | (10, m) => some (.setReply m)
  | (11, _) => some .cancelReply
  | (12, _) => some .sendMessage
  | (13, spec) => match spec.splitOn "|" with
    | [m, e] => some (.toggleReaction m e)
    | _ => none
  | (14, m) => some (.togglePin m)
  | (15, t) => some (.copyText t)
  | (16, t) => some (.openPost t)
  | (17, _) => some .closePost
  | (18, _) => some .toggleNewPost
  | (19, t) => (ForumTag.ofSlug? t).map .toggleDraftTag
  | (20, _) => some .publishPost
  | (21, _) => some .sendPostReply
  | (22, t) => (ForumTag.ofSlug? t).map .toggleForumTag
  | (23, _) => some .clearForumFilters
  | (24, _) => some .toggleSolvedFilter
  | (25, o) => (ForumSort.ofSlug? o).map .setForumSort
  | (26, t) => some (.toggleSolved t)
  | (27, r) => some (.joinVoice r)
  | (28, _) => some .leaveVoice
  | (29, _) => some .toggleMute
  | (30, _) => some .toggleDeafen
  | (31, _) => some .markRead
  | (32, g) => some (.markGuildRead g)
  | (33, o) => (Overlay.ofSlug? o).map .setOverlay
  | (34, _) => some .toggleTheme
  | (35, m) => (mobileOfSlug m).map .setMobile
  | (36, _) => some .connect
  | (37, _) => some .applyEndpoint
  | (38, _) => some .simulateDrop
  | (39, _) => some .retryOutbox
  | (40, m) => some (.togglePicker m)
  | _ => none

def fieldOf : Nat → Option Field
  | 0 => some .composer
  | 1 => some .threadDraft
  | 2 => some .threadName
  | 3 => some .postTitle
  | 4 => some .postBody
  | 5 => some .postReply
  | 6 => some .forumQuery
  | 7 => some .switcherQuery
  | 8 => some .endpoint
  | _ => none

/-- Native credential input never passes through the Lean event/effect payload. -/
def accountCommand (s : AppState) (method : String) : AppState × List Term :=
  if s.accountPending.isSome then (s, []) else
  let id := s.chat.next
  let req : EffectReq := .pluginInvoke id "dev.lakeport.harbor.account" method s.chat.endpoint
  ({ s with
      accountStatus := "Waiting for platform…"
      accountPending := some id
      accountEndpoint := s.chat.endpoint
      chat := { s.chat with next := id + 1 } }, [req.toTerm])

/-- Local attachment commands share the application's monotonic effect allocator. -/
def mediaCommand (s : AppState) (event : Harbor.MediaAttachments.Event) : AppState × List Term :=
  let (media, commands, next) := Harbor.MediaAttachments.step s.media event s.chat.next
  ({ s with media, chat := { s.chat with next } }, commands.map EffectReq.toTerm)

def voiceCommand (s : AppState) (event : Harbor.VoiceNote.Event) : AppState × List Term :=
  let (voice, commands, next) := Harbor.VoiceNote.step s.voice event s.chat.next
  ({ s with voice, chat := { s.chat with next } }, commands.map EffectReq.toTerm)

def transferCommand (s : AppState) (event : Harbor.AttachmentTransfer.Event) : AppState × List Term :=
  let (transfer, commands, next) := Harbor.AttachmentTransfer.step s.transfer event s.chat.next
  ({ s with transfer, chat := { s.chat with next } }, commands.map EffectReq.toTerm)

def attachmentEffect (s : AppState) (response : EffectResp) : AppState × List Term :=
  let (media, localCommands, next) := Harbor.MediaAttachments.step s.media (.effect response) s.chat.next
  let (transfer, netCommands, next) := Harbor.AttachmentTransfer.step s.transfer (.effect response) next
  let (voice, voiceCommands, next) := Harbor.VoiceNote.step s.voice (.effect response) next
  let composer := media.restoredText.getD s.chat.composer
  ({ s with
      media := { media with restoredText := none }
      transfer := transfer
      voice := voice
      chat := { s.chat with next, composer } }, (localCommands ++ netCommands ++ voiceCommands).map EffectReq.toTerm)

def pushEnable (s : AppState) : AppState × List Term :=
  if s.pushPending.isSome then (s, []) else
  let id := s.chat.next
  let subscribe := if s.pushSubscription.isNone then
    [EffectReq.pluginSubscribe id "dev.lakeport.harbor.push" "events.v1" ""] else []
  let reqId := id + subscribe.length
  let request := EffectReq.pluginInvoke reqId "dev.lakeport.harbor.push" "request.v1" ""
  ({ s with
      pushSubscription := s.pushSubscription.or (some id)
      pushPending := some reqId
      pushStatus := "Waiting for notification permission and APNs registration"
      chat := { s.chat with next := reqId + 1 } }, (subscribe ++ [request]).map EffectReq.toTerm)

/-- Compose once before the existing proved send/outbox transition. A retry never
passes here, and a rejected/no-op send never consumes the attachment receipt. -/
def sendWithAttachmentReady (s : AppState) : AppState × List Term :=
  let prepared := s.media.file.bind fun f => Harbor.AttachmentMessage.prepare
    s.chat.endpoint s.attachmentConsent s.transfer
    ⟨f.id, f.name, f.mime, f.base64, f.byteLength⟩ s.attachmentConsumed
  match prepared with
  | none => run s (withBoot s [.sendMessage])
  | some (receipt, link) =>
    let body := Harbor.AttachmentMessage.append s.chat.composer link
    let result := run { s with chat := { s.chat with composer := body } }
      (withBoot s [.sendMessage])
    let queued := result.1.chat.outbox.any fun entry =>
      !s.chat.outbox.any (fun old => old.channelId == entry.channelId && old.clientMsgId == entry.clientMsgId) &&
      match entry.payload with
      | .send ch cid thread _ _ stored => ch == s.chat.channel && cid == entry.clientMsgId &&
          thread.isEmpty && stored == Harbor.trimBlank body
      | _ => false
    if queued then
      ({ result.1 with
          attachmentConsumed := some receipt
          attachmentMessageStatus := "Attachment link queued in message; delivery and recipient download are separate" }, result.2)
    else ({ result.1 with chat := { result.1.chat with composer := s.chat.composer } }, result.2)

def sendWithAttachment (s : AppState) : AppState × List Term :=
  let initialized := if s.chat.booted then (s, []) else run s [.boot]
  let sent := sendWithAttachmentReady initialized.1
  (sent.1, initialized.2 ++ sent.2)

def press (s : AppState) (e : Event) : AppState × List Term :=
  if e.1 == 12 then sendWithAttachment s
  else if e.1 == 120 then voiceCommand s .check
  else if e.1 == 121 then voiceCommand s (.command .record)
  else if e.1 == 122 then voiceCommand s (.command .pauseRecord)
  else if e.1 == 123 then voiceCommand s (.command .resumeRecord)
  else if e.1 == 124 then voiceCommand s (.command .stopRecord)
  else if e.1 == 125 then voiceCommand s (.command .cancelRecord)
  else if e.1 == 126 then
    if s.voice.phase == .playing then voiceCommand s (.command .pausePlay)
    else if s.voice.phase == .playbackPaused then voiceCommand s (.command .resumePlay)
    else voiceCommand s (.command (.play (s.voice.file.map (·.handle) |>.getD "")))
  else if e.1 == 127 then voiceCommand s (.command .stopPlay)
  else if e.1 == 128 then voiceCommand s (.command (.save (s.voice.file.map (·.handle) |>.getD "")))
  else if e.1 == 129 then voiceCommand s (.command .restore)
  else if e.1 == 130 then voiceCommand s (.command (.seek 0))
  else if e.1 == 131 then voiceCommand s .close
  else if e.1 == 132 then voiceCommand s (.command .chooseFile)
  else if e.1 == 93 then
    ({ s with
        attachmentConsent := if s.attachmentConsent == s.chat.endpoint then "" else s.chat.endpoint
        attachmentMessageStatus := "Origin confirmation is required again after an endpoint change" }, [])
  else if e.1 == 70 then mediaCommand s (.open "camera-thumbnail")
  else if e.1 == 71 then mediaCommand s (.open "library")
  else if e.1 == 72 then mediaCommand s (.save s.chat.composer)
  else if e.1 == 73 then mediaCommand s (.open "restore")
  else if e.1 == 74 then mediaCommand s .cancel
  else if e.1 == 75 then
    let configured := if s.transfer.endpoint != s.chat.endpoint then transferCommand s (.configure s.chat.endpoint) else (s, [])
    let probed := transferCommand configured.1 .probe
    (probed.1, configured.2 ++ probed.2)
  else if e.1 == 76 then
    match s.media.file with
    | none => (s, [])
    | some f => transferCommand s (.upload { id := f.id, name := f.name, mime := f.mime, base64 := f.base64 })
  else if e.1 == 77 then transferCommand s .cancel
  else if e.1 == 78 then transferCommand s (.download s.transfer.uploadedId)
  else if e.1 == 79 then
    match s.transfer.downloaded with
    | none => (s, [])
    | some f => mediaCommand s (.importFile f.name f.mime f.base64)
  else if e.1 == 92 then ({ s with mediaMotion := !s.mediaMotion }, [])
  else if e.1 == 90 then pushEnable s
  else if e.1 == 91 then
    match s.pushSubscription with
    | none => (s, [])
    | some id =>
      ({ s with
          pushSubscription := none
          pushPending := none
          pushStatus := "Notification listener stopped"
          chat := { s.chat with next := s.chat.next + 1 } },
        [(EffectReq.pluginUnsubscribe s.chat.next id).toTerm])
  else if e.1 == 80 then accountCommand s "credential.status.v1"
  else if e.1 == 81 then accountCommand s "credential.edit.v1"
  else if e.1 == 82 then accountCommand s "credential.delete.v1"
  else if e.1 == 83 then accountCommand s "iap.reconcile.v1"
  else if e.1 == 84 then accountCommand s "iap.restore.v1"
  else match actionOf e with
  | some a => run s (withBoot s [a])
  | none => (s, [])

def edit (s : AppState) (f : Nat) (v : String) : AppState × List Term :=
  match fieldOf f with
  | some fld => run s [.edit fld v]
  | none => (s, [])

/-! ## Routes -/

def canBack (c : ChatState) : Bool := c.openPost.isSome || c.pane.isChannelBound || c.overlay != .none

/-- Actions that bring the client to a parsed URL (deep links, history back/forward). -/
def routeActions (c : ChatState) (route : Routes.ChatRoute) : List ChatAction :=
  let enter (ch : String) : List ChatAction := if ch == c.channel then [] else [.selectChannel ch]
  match route with
  | .home => []
  | (.channel _ ch) =>
    if ch.val == c.channel then
      (if c.openPost.isSome then [.closePost] else []) ++ (if c.pane.isChannelBound then [.closePane] else [])
    else [.selectChannel ch.val]
  | (.thread _ ch t) => enter ch.val ++ [.openThread t.val]
  | (.post _ f p) => enter f.val ++ [.openPost p.val]
  | (.dm d) => enter ("dm-" ++ d.val)

def backActions (c : ChatState) : List ChatAction :=
  if c.overlay != .none then [.setOverlay c.overlay]
  else if c.openPost.isSome then [.closePost]
  else if c.pane.isChannelBound then [.closePane]
  else []

/-! ## Rail -/

def guildCount (c : ChatState) (t : Tally) (gid : String) : Nat :=
  (c.channels.filter fun ch => ch.guild == gid).foldl (fun acc ch => acc + tallyGet t ch.id) 0

def railBadge (n : Nat) : Option V :=
  if n == 0 then none else some <span class="rail-badge">{if n > 99 then "99+" else toString n}</span>

def guildItem (c : ChatState) (g : Guild) : V :=
  <div class="rail-item" data-kind="guild" data-active={c.guild == g.id} data-unread={guildCount c c.unread g.id != 0} --accent={g.accent}>
    <div class="rail-pill" />
    <button class="rail-btn" onClick={(0, g.id)}>{g.code}</button>
    {railBadge (guildCount c c.mentions g.id)}
  </div>

def rail (c : ChatState) : V :=
  <nav class="rail">
    <div class="rail-item" data-kind="home" data-active={c.guild == dmGuild} data-unread={guildCount c c.unread dmGuild != 0}>
      <div class="rail-pill" />
      <button class="rail-btn" onClick={(0, dmGuild)} label="Direct Messages"><div class="rail-ic">{svg "24" Icon.bubble}</div></button>
      {railBadge (guildCount c c.mentions dmGuild)}
    </div>
    <div class="rail-sep" />
    {c.guilds.map (guildItem c)}
    <div class="rail-spacer" />
    <div class="rail-item" data-kind="util" data-active={c.overlay == .switcher}>
      <button class="rail-btn" onClick={(33, "switcher")} label="Jump to a conversation"><div class="rail-ic">{svg "24" Icon.plus}</div></button>
    </div>
    <div class="rail-item" data-kind="util" data-active={c.overlay == .inspector}>
      <button class="rail-btn" onClick={(33, "inspector")} label="Proof and telemetry inspector"><div class="rail-ic">{svg "24" Icon.compass}</div></button>
    </div>
  </nav>

/-! ## Sidebar -/

def channelRow (c : ChatState) (ch : Channel) : V :=
  let unread := tallyGet c.unread ch.id
  let mentions := tallyGet c.mentions ch.id
  let posts := (c.threads.filter fun t => t.channel == ch.id).length
  <div class="ch" data-active={c.channel == ch.id} data-unread={unread != 0} data-kind={ch.kind.slug}>
    <button class="ch-btn" onClick={(1, ch.id)}>{ch.name}</button>
    <div class="ch-ic">{svg "20" (kindIcon ch.kind)}</div>
    {if mentions != 0 then some <span class="ch-badge">{toString mentions}</span>
     else if ch.kind == .forum && unread == 0 then some <span class="ch-hint">{toString posts}</span>
     else if unread != 0 && c.channel != ch.id then some <div class="ch-dot" />
     else none}
  </div>

def voiceUsers (c : ChatState) (rid : String) : List String :=
  ((c.voice.find? fun p => p.1 == rid).map (·.2)).getD []

def voiceUserRow (c : ChatState) (id : String) : V :=
  <div class="vu">
    {avatar (memberIn c.members id) "20"}
    <span class="vu-name">{(memberIn c.members id).short}</span>
    {showIf (id == c.me && c.audio.deafened) <div class="vu-ic">{svg "14" Icon.headphonesOff}</div>}
    {showIf (id == c.me && c.audio.micMuted && !c.audio.deafened) <div class="vu-ic">{svg "14" Icon.micOff}</div>}
  </div>

def voiceRow (c : ChatState) (ch : Channel) : V :=
  <div class="vroom">
    <div class="ch" data-active={c.channel == ch.id} data-kind="voice" data-joined={c.audio.room == some ch.id}>
      <button class="ch-btn" onClick={(1, ch.id)}>{ch.name}</button>
      <div class="ch-ic">{svg "20" Icon.speaker}</div>
    </div>
    {(voiceUsers c ch.id).map (voiceUserRow c)}
  </div>

def category (c : ChatState) (chans : List Channel) (cat : String) : V :=
  let key := c.guild ++ "/" ++ cat
  let collapsed := c.collapsed.contains key
  let inCat := chans.filter fun ch => ch.category == cat
  let shown := if collapsed then inCat.filter fun ch => ch.id == c.channel else inCat
  <div class="cat">
    <div class="cat-head" data-collapsed={collapsed}>
      <button class="cat-btn" onClick={(2, key)}>{cat}</button>
      <div class="cat-chev">{svg "12" Icon.chevronDown}</div>
    </div>
    {shown.map fun ch => if ch.kind == .voice then voiceRow c ch else channelRow c ch}
  </div>

def dmRow (c : ChatState) (ch : Channel) : V :=
  let m := memberIn c.members (dmMember ch.id)
  let unread := tallyGet c.unread ch.id
  <div class="dm" data-active={c.channel == ch.id} data-unread={unread != 0}>
    <button class="dm-btn" onClick={(1, ch.id)}>{m.name}</button>
    <div class="dm-av">{avatarP m "32"}</div>
    <span class="dm-sub">{if m.status.isEmpty then m.presence.label else m.status}</span>
    {showIf (unread != 0) <span class="ch-badge">{toString unread}</span>}
  </div>

def guildOf (c : ChatState) : Option Guild := c.guilds.find? fun g => g.id == c.guild

def voicePanel (c : ChatState) : Option V :=
  c.audio.room.bind fun rid => (c.findChannel rid).map fun ch =>
    <div class="vc">
      <div class="vc-ic">{svg "20" Icon.signal}</div>
      <div class="vc-text">
        <span class="vc-title">Voice Connected</span>
        <span class="vc-sub">{ch.name ++ " / " ++ ((c.guilds.find? fun g => g.id == ch.guild).map (·.name)).getD "Direct Messages"}</span>
      </div>
      {iconBtn "leave" "Disconnect" (28, "") Icon.hangup}
    </div>

def selfBar (c : ChatState) : V :=
  let me := memberIn c.members c.me
  <footer class="selfbar">
    {avatarP me "32"}
    <div class="self-text">
      <span class="self-name">{me.short}</span>
      <span class="self-status">{if c.live then "Online · Live" else "Online · v0.4"}</span>
    </div>
    {iconBtn "mic" (if c.audio.micMuted then "Unmute" else "Mute") (29, "") (if c.audio.micMuted then Icon.micOff else Icon.mic) c.audio.micMuted}
    {iconBtn "deafen" (if c.audio.deafened then "Undeafen" else "Deafen") (30, "") (if c.audio.deafened then Icon.headphonesOff else Icon.headphones) c.audio.deafened}
    {iconBtn "settings" "User settings" (33, "settings") Icon.gear (c.overlay == .settings)}
  </footer>

def sidebar (c : ChatState) : V :=
  <aside class="sidebar">
    {if c.guild == dmGuild then
      <header class="side-head" data-kind="dm">
        <div class="dm-search">
          <button class="dm-search-btn" onClick={(33, "switcher")}>Find or start a conversation</button>
        </div>
      </header>
    else
      <header class="side-head">
        <div class="side-badge" --accent={((guildOf c).map (·.accent)).getD "#5865f2"}>
          <span class="side-badge-text">{((guildOf c).map (·.code)).getD ""}</span>
        </div>
        <h2 class="side-name">{((guildOf c).map (·.name)).getD ""}</h2>
        <div class="side-verified">{svg "16" Icon.verified}</div>
        <div class="side-spacer" />
        {iconBtn "guild-menu" "Community menu" (33, "guild-menu") Icon.chevronDown (c.overlay == .guildMenu)}
      </header>}
    {showIf (c.overlay == .guildMenu)
      <div class="guild-menu">
        <div class="gm-item">
          <button class="gm-btn" onClick={(32, c.guild)}>Mark All as Read</button>
          <div class="gm-ic">{svg "16" Icon.checkCircle}</div>
        </div>
        <div class="gm-item">
          <button class="gm-btn" onClick={(33, "inspector")}>Proof &amp; Telemetry Inspector</button>
          <div class="gm-ic">{svg "16" Icon.shield}</div>
        </div>
      </div>}
    <div class="side-scroll">
      {if c.guild == dmGuild then
        <div class="dms">
          <p class="cat-label">Direct Messages</p>
          {(c.channels.filter fun ch => ch.guild == dmGuild).map (dmRow c)}
        </div>
      else
        <div class="cats">
          {(categoriesOf (c.channels.filter fun ch => ch.guild == c.guild)).map
            (category c (c.channels.filter fun ch => ch.guild == c.guild))}
        </div>}
    </div>
    {voicePanel c}
    {selfBar c}
  </aside>

/-! ## Header -/

def pinCount (c : ChatState) : Nat := (c.messages.filter fun m => m.channel == c.channel && m.pinned).length

def topBar (c : ChatState) : V :=
  let ch := c.activeChannel
  let kind := c.activeKind
  let isDm := c.guild == dmGuild
  <header class="top">
    {iconBtn "menu" "Open navigation" (35, "nav") Icon.menu}
    {if isDm then
      <div class="top-av">{avatarP (memberIn c.members (dmMember c.channel)) "24"}</div>
    else
      <div class="top-ic">{svg "24" (kindIcon kind)}</div>}
    <h1 class="top-name">{(ch.map (·.name)).getD c.channel}</h1>
    <div class="top-div" />
    <p class="top-topic">{(ch.map (·.topic)).getD ""}</p>
    <div class="top-spacer" />
    <div class="top-tools">
      {showIf (kind == .text || kind == .announcement) (iconBtn "threads" "Threads" (3, "threads") Icon.thread (c.pane == .threads || c.pane.isChannelBound))}
      {showIf (kind != .voice && kind != .forum)
        <div class="tool-pin">
          {iconBtn "pins" "Pinned messages" (3, "pins") Icon.pin (c.pane == .pins)}
          {showIf (pinCount c != 0) <span class="tool-count">{toString (pinCount c)}</span>}
        </div>}
      {iconBtn "members" (if isDm then "User profile" else "Member list") (3, "members") Icon.users (c.pane == .members)}
      <div class="search-pill">
        <button class="search-btn" onClick={(33, "switcher")}>Search</button>
        <div class="search-ic">{svg "16" Icon.search}</div>
      </div>
      {iconBtn "theme" (if c.light then "Dark theme" else "Light theme") (34, "") (if c.light then Icon.moon else Icon.sun)}
    </div>
  </header>

/-! ## Chat body -/

def bannerBar (c : ChatState) : Option V :=
  c.banner.bind fun b =>
    if b.channel != c.channel then none else
      some <div class="banner">
        <span class="banner-text">{countLabel b.count "new message" "new messages" ++ " since " ++ b.since}</span>
        <button class="banner-btn" onClick={(31, "")}>Mark as read</button>
      </div>

def welcome (c : ChatState) : V :=
  let ch := c.activeChannel
  if c.guild == dmGuild then
    let m := memberIn c.members (dmMember c.channel)
    <div class="welcome">
      {avatar m "80"}
      <h2 class="welcome-title">{m.name}</h2>
      <p class="welcome-sub">{"This is the beginning of your direct message history with @" ++ m.short ++ "."}</p>
    </div>
  else
    <div class="welcome">
      <div class="welcome-ic">{svg "40" (kindIcon c.activeKind)}</div>
      <h2 class="welcome-title">{"Welcome to #" ++ ((ch.map (·.name)).getD c.channel) ++ "!"}</h2>
      <p class="welcome-sub">{"This is the start of the #" ++ ((ch.map (·.name)).getD c.channel) ++ " channel. " ++ ((ch.map (·.topic)).getD "")}</p>
    </div>

def attachmentBytesMatch (s : AppState) : Bool :=
  match s.transfer.file, s.transfer.downloaded with
  | some a, some b =>
    match LakeportTransport.decodeBase64 a.base64, LakeportTransport.decodeBase64 b.base64 with
    | some x, some y => x == y
    | _, _ => false
  | _, _ => false

def voiceCard (s : AppState) : V :=
  let recording := s.voice.phase == .recording || s.voice.phase == .recordingPaused
  let playing := s.voice.phase == .playing || s.voice.phase == .playbackPaused
  <div class="voice-note-card">
    <div class="attachment-tools"><button onClick={(120, "")}>Local voice notes</button></div>
    {showIf s.voice.visible <div class="voice-note-body">
      <p class="attachment-status">{s.voice.status}</p>
      <p class="attachment-status">Up to 8 seconds. Voice notes stay on this device.</p>
      <div class="attachment-tools">
        {showIf (s.voice.caps.any (·.record) && !recording && s.voice.pending.isNone)
          <button onClick={(121, "")}>Record voice note</button>}
        {showIf (s.voice.phase == .recording && s.voice.pending.isNone)
          <button onClick={(122, "")}>Pause recording</button>}
        {showIf (s.voice.phase == .recordingPaused && s.voice.pending.isNone)
          <button onClick={(123, "")}>Resume recording</button>}
        {showIf (recording && s.voice.pending.isNone) <button onClick={(124, "")}>Stop recording</button>}
        {showIf (recording && s.voice.pending.isNone) <button onClick={(125, "")}>Discard recording</button>}
        {showIf (s.voice.file.isSome && !recording && s.voice.pending.isNone && s.voice.caps.any (·.playback))
          <button onClick={(126, "")}>{if s.voice.phase == .playing then "Pause voice playback" else if s.voice.phase == .playbackPaused then "Resume voice playback" else "Play voice note"}</button>}
        {showIf (playing && s.voice.pending.isNone) <button onClick={(127, "")}>Stop voice playback</button>}
        {showIf (playing && s.voice.pending.isNone) <button onClick={(130, "")}>Replay from beginning</button>}
        {showIf (s.voice.file.isSome && !recording && s.voice.pending.isNone && s.voice.caps.any (·.persistence))
          <button onClick={(128, "")}>Save voice note privately</button>}
        {showIf (!recording && s.voice.pending.isNone && s.voice.caps.any (·.persistence))
          <button onClick={(129, "")}>Restore saved voice note</button>}
        {showIf (!recording && s.voice.pending.isNone && s.voice.caps.any (·.chooseFile))
          <button onClick={(132, "")}>Choose local audio file</button>}
        <button onClick={(131, "")}>Close voice session</button>
      </div>
      {s.voice.file.map fun file => <p class="attachment-status">{file.name ++ " · " ++ toString file.byteLength ++ " bytes · " ++ toString s.voice.positionMs ++ "/" ++ toString file.durationMs ++ " ms"}</p>}
    </div>}
  </div>

def composer (s : AppState) : V :=
  let c := s.chat
  let ch := c.activeChannel
  let target := if c.guild == dmGuild then "@" ++ (memberIn c.members (dmMember c.channel)).short
    else "#" ++ ((ch.map (·.name)).getD c.channel)
  <div class="composer-wrap">
    <div class="attachment-tools">
      <button onClick={(70, "")}>Take thumbnail (160px)</button>
      <button onClick={(71, "")}>Attach photo (up to 32 KiB)</button>
      <button onClick={(72, "")}>Save draft</button>
      <button onClick={(73, "")}>Restore draft</button>
      <button onClick={(74, "")}>Cancel media</button>
      <button onClick={(75, "")}>Check upload support</button>
      <button onClick={(92, "")}>{if s.mediaMotion then "Disable preview motion" else "Animate photo preview"}</button>
      <button onClick={(90, "")}>Enable notifications</button>
      <button onClick={(91, "")}>Stop notification listener</button>
      {showIf (Harbor.AttachmentTransfer.ready s.transfer && s.media.file.any (fun f => !f.id.isEmpty))
        <button onClick={(76, "")}>Upload attachment</button>}
      {showIf (!s.transfer.uploadedId.isEmpty && Harbor.AttachmentTransfer.ready s.transfer)
        <button onClick={(78, "")}>Download uploaded attachment</button>}
      {showIf (!s.transfer.uploadedId.isEmpty && Harbor.AttachmentTransfer.ready s.transfer)
        <button onClick={(93, "")}>{if s.attachmentConsent == s.chat.endpoint then "Remove attachment link from Send" else "Include link in Send: confirm recipients can access this origin (loopback is local test only)"}</button>}
      {showIf s.transfer.downloaded.isSome <button onClick={(79, "")}>Keep downloaded photo</button>}
      {showIf s.transfer.pending.isSome <button onClick={(77, "")}>Cancel upload</button>}
    </div>
    <p class="attachment-status">{s.media.status}</p>
    <p class="attachment-status">{s.pushStatus}</p>
    {voiceCard s}
    {s.media.file.bind fun f => if f.id.isEmpty || s.media.offset != f.byteLength then none else some
      <img class="attachment-preview" data-motion={s.mediaMotion} src={"data:" ++ f.mime ++ ";base64," ++ f.base64} alt={f.name} />}
    <p class="attachment-status">{s.transfer.status}</p>
    <p class="attachment-status">{s.attachmentMessageStatus}</p>
    {showIf s.transfer.downloaded.isSome <p class="attachment-status">{if attachmentBytesMatch s then "Downloaded bytes match the uploaded photo exactly" else "Downloaded bytes differ; do not trust this attachment"}</p>}
    {c.replyingTo.bind fun mid => (c.messages.find? fun m => m.id == mid).map fun m =>
      <div class="replybar">
        <span class="replybar-text">Replying to <span class="replybar-name">{(memberIn c.members m.author).name}</span></span>
        {iconBtn "cancel-reply" "Cancel reply" (11, "") Icon.close}
      </div>}
    <div class="composer" data-replying={c.replyingTo.isSome}>
      <input class="composer-input" label="Message" placeholder={"Message " ++ target} value={c.composer} field={0} onKeyDown={(12, "")} />
      <div class="send">
        <button class="send-btn" data-action="send" onClick={(12, "")} label="Send"><div class="send-ic">{svg "20" Icon.send}</div></button>
      </div>
    </div>
  </div>

def chatBody (s : AppState) : V :=
  let c := s.chat
  <div class="chat">
    {bannerBar c}
    <div class="feed">
      <div class="feed-inner">
        {welcome c}
        {s.memo}
      </div>
    </div>
    <p class="typing">{c.typing}</p>
    {composer s}
  </div>

/-! ## Forum channels -/

def starterOf (c : ChatState) (t : Thread) : Option Message :=
  c.messages.find? fun m => m.id == t.parent && m.channel == t.channel

def postScore (c : ChatState) (t : Thread) : Nat := ((starterOf c t).map fun m => reactionTotal m.reactions).getD 0

/-- The most used reaction of a message (shown on forum cards). -/
def topReaction (spec : String) : Option Reaction :=
  (reactionPills spec).foldl (fun acc r => match acc with
    | some a => if r.2.1 > a.2.1 then some r else acc
    | none => some r) none

def tagPill (t : ForumTag) : V :=
  <div class="tag" data-tag={t.slug}>
    <div class="tag-ic">{svg "12" (tagIcon t)}</div>
    <span class="tag-label">{t.label}</span>
  </div>

def solvedPill : V :=
  <div class="tag" data-tag="solved">
    <div class="tag-ic">{svg "12" Icon.check}</div>
    <span class="tag-label">SOLVED</span>
  </div>

def postCard (c : ChatState) (t : Thread) : V :=
  let ctx := ctx c
  let stats := threadStats ctx t
  let author := memberIn c.members t.author
  let starter := starterOf c t
  <div class="post" data-solved={t.solved} data-pinned={t.pinned} onClick={(16, t.id)} label={"Open post " ++ t.title}>
    <div class="post-main">
      {showIf (t.solved || !t.tags.isEmpty || t.pinned)
        <div class="post-meta">
          {showIf t.solved solvedPill}
          {t.tags.map tagPill}
          {showIf t.pinned <div class="post-pin">{svg "14" Icon.pin}</div>}
        </div>}
      <h3 class="post-title">{t.title}</h3>
      <p class="post-by"><span class="post-author" --c={author.color} --cl={lightColor author.color}>{author.name ++ ":"}</span><span class="post-preview">{" " ++ (starter.map fun m => excerpt m.body 160).getD ""}</span></p>
      <div class="post-foot">
        <div class="pf">
          <div class="pf-ic">{svg "14" Icon.bubble}</div>
          <span class="pf-text">{countLabel stats.1 "reply" "replies"}</span>
        </div>
        {(starter.bind fun m => topReaction m.reactions).map fun r =>
          <div class="pf">
            <div class="pf-ic" data-kind={r.1}>{svg "14" (reactionIcon r.1)}</div>
            <span class="pf-text">{toString r.2.1}</span>
          </div>}
        <span class="pf-active">{"Active " ++ t.lastActive}</span>
        <div class="pf-avs">{(stats.2.take 3).map fun a => avatar (memberIn c.members a) "18"}</div>
      </div>
    </div>
    {avatar author "44"}

  </div>

def newPostCard (c : ChatState) : V :=
  <div class="newpost">
    <p class="np-label">Post title</p>
    <input class="np-title" label="Post title" placeholder="Give the post a clear, searchable title" value={c.postTitle} field={3} />
    <p class="np-label">Tags</p>
    <div class="np-tags">
      {ForumTag.all.map fun t =>
        <div class="chip" data-tag={t.slug} data-on={c.postTags.contains t}>
          <button class="chip-btn" onClick={(19, t.slug)}>{t.label}</button>
          <div class="chip-ic">{svg "14" (tagIcon t)}</div>
        </div>}
    </div>
    <p class="np-label">Starter message</p>
    <textarea class="np-body" label="Starter message" placeholder="Describe the proof, proposal or bug. Code fences and > quotes work." value={c.postBody} field={4} />
    <div class="np-actions">
      <button class="btn" onClick={(18, "")}>Cancel</button>
      <button class="btn-primary" onClick={(20, "")}>Publish Post</button>
    </div>
  </div>

def forumView (c : ChatState) : V :=
  let chName := ((c.activeChannel).map (·.name)).getD c.channel
  let posts := c.threads.filter fun t => t.channel == c.channel
  let shown := pinnedFirst (sortPosts c.forumSort (postScore c) (filterForumPosts posts c.forumTags c.forumSolved c.forumQuery))
  let noFilter := c.forumTags.isEmpty && !c.forumSolved
  <div class="forum">
    <div class="forum-bar">
      <div class="forum-search">
        <input class="forum-input" label="Search posts" placeholder={"Search or create a post in #" ++ chName ++ "…"} value={c.forumQuery} field={6} onKeyDown={(18, "")} />
        <div class="forum-search-ic">{svg "16" Icon.search}</div>
      </div>
      <div class="newpost-btn" data-open={c.newPost}>
        <button class="btn-primary" data-action="new-post" onClick={(18, "")}>{if c.newPost then "Close Draft" else "New Post"}</button>
        <div class="newpost-ic">{svg "16" (if c.newPost then Icon.close else Icon.plus)}</div>
      </div>
    </div>
    {showIf c.newPost (newPostCard c)}
    <div class="tagbar">
      <div class="chips">
        <div class="chip" data-tag="all" data-on={noFilter}>
          <button class="chip-btn" onClick={(23, "")}>All Posts</button>
          <div class="chip-ic">{svg "14" Icon.forum}</div>
        </div>
        <div class="chip" data-tag="solved" data-on={c.forumSolved}>
          <button class="chip-btn" onClick={(24, "")}>Solved</button>
          <div class="chip-ic">{svg "14" Icon.check}</div>
        </div>
        {ForumTag.all.map fun t =>
          <div class="chip" data-tag={t.slug} data-on={c.forumTags.contains t}>
            <button class="chip-btn" onClick={(22, t.slug)}>{t.label}</button>
            <div class="chip-ic">{svg "14" (tagIcon t)}</div>
          </div>}
      </div>
    </div>
    <div class="posts">
      <div class="posts-head">
        <p class="posts-count">{countLabel shown.length "post" "posts" ++ (if noFilter && c.forumQuery.isEmpty then "" else " match")}</p>
        <div class="sort">
          {[ForumSort.recent, ForumSort.newest, ForumSort.top].map fun o =>
            <button class="sort-btn" data-on={c.forumSort == o} onClick={(25, o.slug)}>{o.label}</button>}
        </div>
      </div>
      {shown.map (postCard c)}
      {showIf shown.isEmpty
        <div class="empty">
          <div class="empty-ic">{svg "32" Icon.forum}</div>
          <p class="empty-title">No posts match these filters</p>
          <p class="empty-sub">Clear a tag or start a new post. Posts are threads, so every reply stays in context.</p>
        </div>}
    </div>
  </div>

def postView (c : ChatState) (tid : String) : V :=
  match threadOf c.threads tid with
  | none => forumView c
  | some t =>
    let ctx := ctx c
    let author := memberIn c.members t.author
    let chName := ((c.activeChannel).map (·.name)).getD c.channel
    let replies := rowsFor ctx (bySeq (threadReplies t.id c.messages)) t.channel (some t.id)
    <div class="postview">
      <div class="pv-bar">
        <div class="crumb">
          <button class="crumb-btn" onClick={(17, "")}>{"Back to #" ++ chName}</button>
          <div class="crumb-ic">{svg "16" Icon.arrowLeft}</div>
        </div>
        <div class="pv-spacer" />
        <button class="pv-follow" data-on={t.following} onClick={(9, t.id)}>{if t.following then "Following" else "Follow"}</button>
        <div class="pv-solve" data-solved={t.solved}>
          <button class="pv-solve-btn" onClick={(26, t.id)}>{if t.solved then "Reopen" else "Mark Solved"}</button>
          <div class="pv-solve-ic">{svg "16" Icon.checkCircle}</div>
        </div>
      </div>
      <div class="pv-scroll">
        <div class="pv-head">
          {showIf (t.solved || !t.tags.isEmpty)
            <div class="post-meta">
              {showIf t.solved solvedPill}
              {t.tags.map tagPill}
            </div>}
          <h2 class="pv-title">{t.title}</h2>
          <div class="pv-author">
            {avatar author "44"}
            <div class="pv-author-text">
              <span class="pv-name" --c={author.color} --cl={lightColor author.color}>{author.name}</span>
              <span class="pv-time">{((starterOf c t).map fun m => if m.created.isEmpty then stampLabel ctx.today m.stamp else m.created).getD ""}</span>
            </div>
          </div>
        </div>
        {(starterOf c t).map fun m =>
          <div class="pv-starter">
            {(blocks m.body).map (blockView ctx)}
            {reactionsRow ctx m}
          </div>}
        <div class="pv-divider">
          <div class="pv-line" />
          <span class="pv-count">{if replies.isEmpty then "No replies yet" else countLabel replies.length "reply" "replies"}</span>
          <div class="pv-line" />
        </div>
        <div class="pv-replies">{renderRows ctx false false replies none}</div>
      </div>
      <div class="composer-wrap">
        <div class="composer">
          <input class="composer-input" label="Reply to post" placeholder="Reply to post…" value={c.postReply} field={5} onKeyDown={(21, "")} />
          <div class="send">
            <button class="send-btn" data-action="post-reply" onClick={(21, "")} label="Send reply"><div class="send-ic">{svg "20" Icon.send}</div></button>
          </div>
        </div>
      </div>
    </div>

/-! ## Voice stage -/

def voiceStage (c : ChatState) : V :=
  let users := voiceUsers c c.channel
  let joined := c.audio.room == some c.channel
  <div class="stage">
    <div class="stage-head">
      <span class="stage-title">{((c.activeChannel).map (·.name)).getD c.channel}</span>
      <span class="stage-sub">{if joined then "Voice connected · " ++ countLabel users.length "person" "people" else countLabel users.length "person" "people" ++ " here"}</span>
    </div>
    <div class="stage-grid">
      {users.map fun id =>
        <div class="tile" data-me={id == c.me}>
          {avatar (memberIn c.members id) "80"}
          <span class="tile-name">{(memberIn c.members id).name}</span>
          <span class="tile-sub">{if id == c.me then (if c.audio.deafened then "Deafened" else if c.audio.micMuted then "Muted" else "Speaking enabled") else (memberIn c.members id).title}</span>
        </div>}
      {showIf users.isEmpty
        <div class="empty">
          <div class="empty-ic">{svg "32" Icon.speaker}</div>
          <p class="empty-title">Nobody is here yet</p>
          <p class="empty-sub">Join and the room lights up for everyone in the sidebar.</p>
        </div>}
    </div>
    {showIf (!joined)
      <div class="stage-actions">
        <button class="btn-primary" onClick={(27, c.channel)}>Join Voice</button>
      </div>}
  </div>

def mainBody (s : AppState) : V :=
  let c := s.chat
  match c.activeKind with
  | .forum => match c.openPost with
    | some p => postView c p
    | none => forumView c
  | .voice => voiceStage c
  | _ => chatBody s

/-! ## Right pane -/

def paneHead (title : String) (shapes : List V) (extra : List V) : V :=
  <header class="pane-head">
    <div class="pane-ic">{svg "20" shapes}</div>
    <h2 class="pane-title">{title}</h2>
    {extra}
    <div class="pane-spacer" />
    {iconBtn "close-pane" "Close" (4, "") Icon.close}
  </header>

def memberRow (m : Member) : V :=
  <div class="mem" data-offline={!m.presence.isOnline}>
    {avatarP m "32"}
    <div class="mem-text">
      <span class="mem-name" --c={m.color} --cl={lightColor m.color}>{m.name}</span>
      {showIf (!m.status.isEmpty) <span class="mem-status">{m.status}</span>}
    </div>
  </div>

def membersPane (c : ChatState) : V :=
  let online := c.members.filter fun m => m.presence.isOnline
  let offline := c.members.filter fun m => !m.presence.isOnline
  <div class="pane-inner">
    {paneHead "Members" Icon.users []}
    <div class="pane-body">
      <p class="pane-cat">{"Online — " ++ toString online.length}</p>
      {online.map memberRow}
      <p class="pane-cat">{"Offline — " ++ toString offline.length}</p>
      {offline.map memberRow}
    </div>
  </div>

/-- In a direct message the member slot shows the other person's profile. -/
def dmProfilePane (c : ChatState) : V :=
  let m := memberIn c.members (dmMember c.channel)
  <div class="pane-inner">
    {paneHead "Profile" Icon.users []}
    <div class="pane-body" data-kind="profile">
      <div class="dmp-banner" --accent={m.color} />
      <div class="dmp-av">{avatarP m "80"}</div>
      <span class="dmp-name">{m.name}</span>
      <span class="dmp-handle">{"@" ++ m.id ++ " · " ++ m.presence.label}</span>
      {showIf (!m.status.isEmpty) <p class="dmp-status">{m.status}</p>}
      <p class="pane-cat">Role</p>
      <div class="dmp-role">
        <span class="role" data-role={m.role}>{m.role}</span>
        <span class="dmp-title">{m.title}</span>
      </div>
      <p class="pane-cat">Mutual communities</p>
      {c.guilds.map fun g =>
        <div class="dmp-guild">
          <div class="side-badge" --accent={g.accent}><span class="side-badge-text">{g.code}</span></div>
          <span class="dmp-guild-name">{g.name}</span>
        </div>}
    </div>
  </div>

def pinsPane (c : ChatState) : V :=
  let ctx := ctx c
  let pins := bySeq (c.messages.filter fun m => m.channel == c.channel && m.pinned)
  <div class="pane-inner">
    {paneHead "Pinned Messages" Icon.pin []}
    <div class="pane-body">
      {pins.map fun m =>
        <div class="pin-card">
          <div class="pin-head">
            {avatar (ctx.member m.author) "32"}
            <span class="pin-name" --c={(ctx.member m.author).color} --cl={lightColor (ctx.member m.author).color}>{(ctx.member m.author).name}</span>
            <span class="pin-time">{stampLabel ctx.today m.stamp}</span>
          </div>
          {(blocks m.body).map (blockView ctx)}
        </div>}
      {showIf pins.isEmpty
        <div class="empty">
          <div class="empty-ic">{svg "32" Icon.pin}</div>
          <p class="empty-title">No pins yet</p>
          <p class="empty-sub">Hover a message and press the pin to keep it here.</p>
        </div>}
    </div>
  </div>

def threadsPane (c : ChatState) : V :=
  let ctx := ctx c
  let ts := (c.threads.filter fun t => t.channel == c.channel).mergeSort fun a b => decide (b.activity ≤ a.activity)
  <div class="pane-inner">
    {paneHead "Threads" Icon.thread []}
    <div class="pane-body">
      {ts.map fun t =>
        <div class="tcard" data-following={t.following} onClick={(5, t.id)} label={"Open thread " ++ t.title}>
          <span class="tcard-title">{t.title}</span>
          <div class="tcard-meta">
            <div class="tcard-avs">{((threadStats ctx t).2.take 3).map fun a => avatar (ctx.member a) "20"}</div>
            <span class="tcard-count">{countLabel (threadStats ctx t).1 "reply" "replies"}</span>
            <span class="tcard-last">{t.lastActive}</span>
          </div>

        </div>}
      {showIf ts.isEmpty
        <div class="empty">
          <div class="empty-ic">{svg "32" Icon.thread}</div>
          <p class="empty-title">No threads yet</p>
          <p class="empty-sub">Hover a message and press the thread icon to branch a conversation.</p>
        </div>}
    </div>
  </div>

def threadPane (c : ChatState) (tid : String) : V :=
  match threadOf c.threads tid with
  | none => membersPane c
  | some t =>
    let ctx := ctx c
    let chName := ((c.findChannel t.channel).map (·.name)).getD t.channel
    let replies := rowsFor ctx (bySeq (threadReplies t.id c.messages)) t.channel (some t.id)
    <div class="pane-inner" data-kind="thread">
      <header class="pane-head">
        <div class="pane-ic">{svg "20" Icon.thread}</div>
        <div class="pane-titles">
          <h2 class="pane-title">{t.title}</h2>
          <span class="pane-sub">{"#" ++ chName ++ " · " ++ countLabel replies.length "reply" "replies"}</span>
        </div>
        <div class="pane-spacer" />
        <button class="follow" data-on={t.following} onClick={(9, t.id)}>{if t.following then "Following" else "Follow"}</button>
        {iconBtn "close-pane" "Close" (4, "") Icon.close}
      </header>
      <div class="pane-body" data-kind="thread">
        {(c.messages.find? fun m => m.id == t.parent && m.channel == t.channel).map fun p =>
          <div class="tp-parent">{msgRow { ctx with threads := [] } p none false false}</div>}
        <div class="pv-divider">
          <div class="pv-line" />
          <span class="pv-count">{if replies.isEmpty then "No replies yet" else countLabel replies.length "reply" "replies"}</span>
          <div class="pv-line" />
        </div>
        <div class="tp-replies">{renderRows { ctx with firstNew := "" } false false replies none}</div>
      </div>
      <div class="pane-compose">
        <div class="composer">
          <input class="composer-input" label="Message in thread" placeholder="Message in thread…" value={c.threadDraft} field={1} onKeyDown={(8, "")} />
          <div class="send">
            <button class="send-btn" data-action="thread-send" onClick={(8, "")} label="Send to thread"><div class="send-ic">{svg "20" Icon.send}</div></button>
          </div>
        </div>
      </div>
    </div>

def newThreadPane (c : ChatState) (mid : String) : V :=
  let ctx := ctx c
  <div class="pane-inner" data-kind="thread">
    {paneHead "New Thread" Icon.thread []}
    <div class="pane-body" data-kind="thread">
      {(c.messages.find? fun m => m.id == mid).map fun p =>
        <div class="tp-parent">{msgRow { ctx with threads := [] } p none false false}</div>}
      <p class="np-label">Thread name</p>
      <input class="np-title" label="Thread name" placeholder="Name this thread" value={c.threadName} field={2} />
      <p class="np-label">Starter message</p>
      <input class="np-title" label="Starter message" placeholder="Say something to kick it off (optional)" value={c.threadDraft} field={1} onKeyDown={(7, "")} />
      <div class="np-actions">
        <button class="btn-primary" data-action="thread-create" onClick={(7, "")}>Create Thread</button>
      </div>
    </div>
  </div>

def pane (c : ChatState) : V :=
  <aside class="pane" data-kind={c.pane.slug}>
    {match c.pane with
      | .hidden => none
      | .members => some (if c.guild == dmGuild then dmProfilePane c else membersPane c)
      | .pins => some (pinsPane c)
      | .threads => some (threadsPane c)
      | .thread tid => some (threadPane c tid)
      | .newThread mid => some (newThreadPane c mid)}
  </aside>

/-! ## Overlays -/

def swRow (kind label sub : String) (shapes : List V) (ev : Event) : V :=
  <div class="sw-row" data-kind={kind} onClick={ev} label={label}>
    <div class="sw-ic">{svg "18" shapes}</div>
    <span class="sw-label">{label}</span>
    <span class="sw-sub">{sub}</span>

  </div>

def guildName (c : ChatState) (gid : String) : String :=
  if gid == dmGuild then "Direct Messages" else ((c.guilds.find? fun g => g.id == gid).map (·.name)).getD gid

def whereLabel (c : ChatState) (cid : String) : String :=
  match c.findChannel cid with
  | some ch => if ch.guild == dmGuild then "Direct message" else "#" ++ ch.name
  | none => cid

def switcher (c : ChatState) : V :=
  let q := c.switcherQuery
  let chans := (c.channels.filter fun ch => ch.guild != dmGuild && (containsCI ch.name q || containsCI ch.topic q)).take 7
  let people := (c.channels.filter fun ch => ch.guild == dmGuild && containsCI ch.name q).take 4
  let posts := (c.threads.filter fun t => containsCI t.title q).take 5
  let hits := if q.isEmpty then [] else (c.messages.filter fun m => containsCI m.body q).take 6
  <div class="ov-card" data-kind="switcher">
    <div class="sw-input-wrap">
      <input class="sw-input" label="Quick switcher" placeholder="Where would you like to go?" value={q} field={7} />
      <div class="sw-input-ic">{svg "20" Icon.search}</div>
    </div>
    <div class="sw-results">
      {showIf (!chans.isEmpty) <p class="sw-cat">Channels</p>}
      {chans.map fun ch => swRow "channel" ch.name (guildName c ch.guild) (kindIcon ch.kind) (1, ch.id)}
      {showIf (!posts.isEmpty) <p class="sw-cat">Threads &amp; forum posts</p>}
      {posts.map fun t => swRow "post" t.title ("#" ++ (((c.findChannel t.channel).map (·.name)).getD t.channel)) Icon.forum (5, t.id)}
      {showIf (!people.isEmpty) <p class="sw-cat">Direct messages</p>}
      {people.map fun ch => swRow "dm" ch.name ch.topic Icon.bubble (1, ch.id)}
      {showIf (!hits.isEmpty) <p class="sw-cat">Messages</p>}
      {hits.map fun m => swRow "message" (excerpt m.body 64) ((memberIn c.members m.author).short ++ " · " ++ whereLabel c m.channel) Icon.bubble (1, m.channel)}
      {showIf (chans.isEmpty && posts.isEmpty && people.isEmpty && hits.isEmpty)
        <p class="sw-empty">Nothing matches. Try a channel, a post title, a person or words from a message.</p>}
    </div>
    <p class="sw-tip">Protip: channels, posts, people and message text are all searchable from here.</p>
  </div>

def settingsCard (c : ChatState) (accountStatus : String) : V :=
  let me := memberIn c.members c.me
  let pending := (c.outbox.filter fun e => e.status.isPending).length
  <div class="ov-card" data-kind="settings">
    <div class="ov-head">
      <h2 class="ov-title">User Settings</h2>
      {iconBtn "close-overlay" "Close settings" (33, "settings") Icon.close}
    </div>
    <div class="profile">
      <div class="profile-banner" --accent={me.color} />
      <div class="profile-row">
        {avatarP me "80"}
        <div class="profile-text">
          <span class="profile-name">{me.name}</span>
          <span class="profile-title">{me.title}</span>
          <span class="profile-status">{me.status}</span>
        </div>
      </div>
    </div>
    <p class="np-label">Device credential</p>
    <p class="ov-sub">{accountStatus}</p>
    <p class="ov-sub">Credentials remain in the platform secure store. This demo backend does not yet authenticate with them.</p>
    <div class="account-actions">
      <button class="btn" onClick={(80, "")}>Check saved credential</button>
      <button class="btn" onClick={(81, "")}>Store credential securely</button>
      <button class="btn" onClick={(82, "")}>Delete credential</button>
    </div>
    <p class="np-label">Store purchases</p>
    <p class="ov-sub">No purchase product is configured. Store actions report unavailable until sandbox configuration is supplied.</p>
    <div class="account-actions">
      <button class="btn" onClick={(83, "")}>Reconcile purchases</button>
      <button class="btn" onClick={(84, "")}>Restore purchases</button>
    </div>
    <p class="np-label">Connection</p>
    <div class="conn">
      <div class="conn-state" data-live={c.live}>
        <div class="conn-dot" />
        <span class="conn-text">{if c.live then "Live · LP1 v2 over WebSocket" else "Offline · changes wait in the durable outbox"}</span>
      </div>
      <span class="conn-count" data-pending={pending != 0}>{if pending == 0 then "Outbox clear" else countLabel pending "queued command" "queued commands"}</span>
    </div>
    <input class="np-title" label="Worker endpoint" placeholder="https://your-worker.workers.dev" value={c.endpoint} field={8} onKeyDown={(37, "")} />
    <div class="np-actions">
      <button class="btn" onClick={(38, "")}>Simulate Drop</button>
      <button class="btn" onClick={(39, "")}>Retry Outbox</button>
      <button class="btn-primary" data-action="apply-endpoint" onClick={(37, "")}>Apply &amp; Connect</button>
    </div>
  </div>

def lawRow (name count summary : String) : V :=
  <div class="law">
    <span class="law-name">{name}</span>
    <span class="law-count">{count}</span>
    <span class="law-sum">{summary}</span>
  </div>

def statTile (label value : String) : V :=
  <div class="stat">
    <span class="stat-value">{value}</span>
    <span class="stat-label">{label}</span>
  </div>

def inspectorCard (c : ChatState) : V :=
  let pending := (c.outbox.filter fun e => e.status.isPending).length
  <div class="ov-card" data-kind="inspector">
    <div class="ov-head">
      <div class="ov-head-ic">{svg "20" Icon.shield}</div>
      <h2 class="ov-title">Proof &amp; Telemetry Inspector</h2>
      {iconBtn "close-overlay" "Close inspector" (33, "inspector") Icon.close}
    </div>
    <p class="ov-sub">Every transition in this window runs through Harbor.step, the reducer these laws are about. Law modules contain only theorems and compile to zero bytes of C; the wire codec runs iterative loops that kernel-checked csimp equalities swap in for its specifications.</p>
    <div class="stats">
      {statTile "kernel-checked theorems" "214"}
      {statTile "sorryAx" "0"}
      {statTile "custom axioms" "0"}
      {statTile "proof-only modules" "7"}
    </div>
    <p class="np-label">Source audit · 2026-11-17 · every *Laws module is [proof-only, 0 B C]</p>
    <div class="laws">
      {lawRow "StateLaws" "95" "step_preserves_wellFormed for every ChatAction, reachable_wellFormed"}
      {lawRow "ThreadLaws" "14" "timeline / thread partition, reply frame law, pane history safety"}
      {lawRow "ForumLaws" "20" "filter iff, identity, narrowing, tag and solved involutions"}
      {lawRow "NavigationLaws" "24" "string-level route bijection, no cross-channel leaks, unread frames"}
      {lawRow "CodecLaws" "27" "escaping, split/join, 21-kind frame and batch round trips"}
      {lawRow "ChatLaws" "25" "idempotent merge, outbox convergence, memo exactness"}
      {lawRow "ContractLaws" "2" "versioned request and response round trips"}
      {lawRow "HarborContract.Wire" "7" "csimp: iterative split, escape and unescape equal their specifications"}
    </div>
    <p class="np-label">Live telemetry</p>
    <div class="stats">
      {statTile "messages" (toString c.messages.length)}
      {statTile "threads & posts" (toString c.threads.length)}
      {statTile "outbox pending" (toString pending)}
      {statTile "transport" (if c.live then "live" else "offline")}
    </div>
  </div>

def overlay (c : ChatState) (accountStatus : String) : Option V :=
  let card : Option V := match c.overlay with
    | .switcher => some (switcher c)
    | .settings => some (settingsCard c accountStatus)
    | .inspector => some (inspectorCard c)
    | _ => none
  card.map fun body =>
    <div class="ov">
      <button class="ov-backdrop" onClick={(33, c.overlay.slug)}>Close dialog</button>
      {body}
    </div>

/-! ## Root view -/

def view (s : AppState) : V :=
  let c := s.chat
  <RouterShell url={currentUrl c} canBack={canBack c}>
    <div class="harbor" onKeyDown={(33, c.overlay.slug)} data-theme={if c.light then "light" else "dark"} data-mobile={c.mobile.slug} data-pane={c.pane.slug} data-kind={c.activeKind.slug}>
      <native-view view="dev.lakeport.media.attachment-host" props={[]} class="attachment-host" />
      <div class="app">
        {rail c}
        {sidebar c}
        <main class="main">
          {topBar c}
          {showIf (!s.contract.error.isEmpty) <div class="banner">{s.contract.error}</div>}
          {mainBody s}
        </main>
        {pane c}
      </div>
      {showIf (c.mobile == .nav) <button class="scrim" onClick={(35, "nav")}>Close navigation</button>}
      {overlay c ((Harbor.Account.statusForEndpoint s.accountEndpoint c.endpoint s.accountStatus) ++ " · " ++ s.storageStatus)}
    </div>
  </RouterShell>

inductive Msg where
  | effect (r : EffectResp)
  | router (r : RouterMsg)

def decodeNamed (id : Nat) (bytes : Lakeport.DataCodec.Bytes) : Except InboundError Msg :=
  match decodeEffectNamed? id bytes with
  | some r => r.map Msg.effect
  | none => match decodeRouterNamed? id bytes with
    | some r => r.map Msg.router
    | none => .error (.codec .badTag)

def message (s : AppState) : Msg → AppState × List Term
  | .router (.navigate url) =>
    match Routes.parseLocation url with
    | none => (s, [])
    | some l =>
      let result := run s (withBoot s (routeActions s.chat l.route))
      ({ result.1 with chat := { result.1.chat with location := some l } }, result.2)
  | .router .back => run s (backActions s.chat)
  | .effect (.wsOpened conn _) => run s [.wsOpened conn]
  | .effect (.wsMessage conn _ body) => run s [.wsMessage conn body]
  | .effect (.wsClosed conn _ reason) => run s [.wsClosed conn reason]
  | .effect (.httpResult id status body) =>
    if s.contract.pending == some id then
      let gated := s.contract.complete id status body s.chat.next
      let chat := if s.contract.probingLegacy && gated.1.ready then
        (Harbor.step s.chat (.httpResult id true body)).1 else s.chat
      (refresh { s with contract := gated.1, chat := { chat with next := chat.next + 1 } },
        gated.2.map EffectReq.toTerm)
    else run s [.httpResult id (status >= 200 && status < 300) body]
  | .effect (.pluginResult id value) =>
    if s.pushPending == some id then
      ({ s with
          pushPending := none
          pushStatus := if value == "registration-pending" then
            "Permission granted; APNs registration pending. Delivery service not configured." else "Unknown notification response" }, [])
    else if s.accountPending == some id then
      if s.accountEndpoint != s.chat.endpoint then
        ({ s with accountPending := none, accountStatus := "Endpoint changed; check its saved credential again" }, [])
      else
      let result := Harbor.Account.settle { pending := s.accountPending, status := s.accountStatus } id (.ok value)
      ({ s with accountPending := result.pending, accountStatus := result.status }, [])
    else attachmentEffect s (.pluginResult id value)
  | .effect (.pluginError id code reason) =>
    if s.pushPending == some id || s.pushSubscription == some id then
      ({ s with
          pushPending := none
          pushStatus := if code == .permissionDenied then "Notifications denied in Settings" else "Push unavailable: " ++ reason }, [])
    else if s.accountPending == some id then
      if s.accountEndpoint != s.chat.endpoint then
        ({ s with accountPending := none, accountStatus := "Endpoint changed; check its saved credential again" }, [])
      else
      let result := Harbor.Account.settle { pending := s.accountPending, status := s.accountStatus } id (.error code)
      ({ s with accountPending := result.pending, accountStatus := result.status }, [])
    else attachmentEffect s (.pluginError id code reason)
  | .effect (.pluginEvent id seq value) =>
    if s.pushSubscription == some id then
      ({ s with pushStatus := if value == "registered" then "APNs token obtained; delivery service not configured"
          else if value == "registrationError" then "APNs registration failed; check provisioning/service"
          else if value == "tap" || value == "launch" then "Notification opened the linked conversation"
          else s.pushStatus }, [])
    else attachmentEffect s (.pluginEvent id seq value)
  | .effect (.kvValue id (.ok value)) =>
    run { s with storageStatus := "Storage read completed" } [.kvValue id value.isSome (value.getD "")]
  | .effect (.kvAck _ _ (.ok ())) =>
    ({ s with storageStatus := "Storage API accepted the operation" }, [])
  | .effect (.kvValue _ (.error e)) | .effect (.kvAck _ _ (.error e)) =>
    ({ s with storageStatus := s!"Storage refused: {repr e}" }, [])
  | _ => (s, [])

def app : StyledApp AppState Msg Event Nat Term where
  initial := fun _ => {}
  view := view
  handleEvent := fun s handler event => match event with
    | ⟨.click, _⟩ => some (press s handler)
    | ⟨.keyDown, key⟩ =>
      if key.«repeat» then none
      else if key.key == "Escape" && s.chat.overlay != .none
      then some (press s (33, s.chat.overlay.slug))
      else if key.key == "Enter" && handler.1 != 33 then some (press s handler)
      else none
    | _ => none
  edit := fun s f v => some (edit s f v)
  message := message
  decodeNamed := decodeNamed
  commandImage := fun _ => effectCommandImage
  appCommit := fun s => s.chat.next
  descriptor := "harbor-chat/3"
  profile := ⟨⟨32, 65536⟩, ⟨32, 65536⟩⟩
end App
