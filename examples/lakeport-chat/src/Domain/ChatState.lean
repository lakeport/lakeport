import Routes
import Domain.ChatSeed
import Domain.ChatStore
/-!
# Harbor Chat v3 — the state machine

`ChatState` is the whole client model and `step` is the only way it changes: every button press,
text edit, socket event, HTTP result and key/value response becomes a `ChatAction`, and
`step : ChatState → ChatAction → ChatState × List EffectReq` returns the next state plus the host
effects to run. `App.lp` is a thin shell around `step` (event decoding, memoised timeline, view), so
`Domain.StateLaws.step_preserves_wellFormed` is a statement about the code that actually runs.

The outbox is a general idempotent command queue keyed by `(channel, clientId)`: chat messages,
thread replies, thread creation and forum posts all retry with their original identity.
-/
namespace Harbor
open LakeportEffects

/-- A queued command: the LP1 v2 frame to (re)send under its idempotency key. -/
abbrev Pending := OutboxEntry Wire.Frame

/-- Editable text fields. -/
inductive Field where
  | composer
  | threadDraft
  | threadName
  | postTitle
  | postBody
  | postReply
  | forumQuery
  | switcherQuery
  | endpoint
  deriving DecidableEq, Repr

structure ChatState where
  location : Option (LakeportRouter.Location Routes.ChatRoute) := none
  me : String := "walter"
  members : List Member := Seed.members
  guilds : List Guild := Seed.guilds
  channels : List Channel := Seed.channels
  messages : List Message := Seed.messages
  threads : List Thread := Seed.threads
  voice : List (String × List String) := Seed.voice
  guild : String := "lakeport"
  channel : String := "general"
  recent : List (String × String) := []
  pane : RightPane := .members
  openPost : Option String := none
  replyingTo : Option String := none
  collapsed : List String := []
  unread : Tally := Seed.unread
  mentions : Tally := Seed.mentions
  banner : Option Banner := Seed.banner
  composer : String := ""
  threadDraft : String := ""
  threadName : String := ""
  newPost : Bool := false
  postTitle : String := ""
  postBody : String := ""
  postReply : String := ""
  postTags : List ForumTag := []
  forumTags : List ForumTag := []
  forumSolved : Bool := false
  forumQuery : String := ""
  forumSort : ForumSort := .recent
  overlay : Overlay := .none
  switcherQuery : String := ""
  picker : Option String := none
  audio : VoiceAudio := {}
  light : Bool := false
  mobile : MobilePane := .chat
  outbox : List Pending := []
  next : Nat := 1000
  live : Bool := false
  conn : Nat := 0
  booted : Bool := false
  endpoint : String := "http://100.122.98.33:8787"
  typing : String := ""
  online : Nat := 0
  reqEndpoint : Nat := 0
  reqOutbox : Nat := 0
  reqNext : Nat := 0

/-- The initial state (seeded, offline, `#general` in Lakeport Core, member list open). -/
def initialState : ChatState := {}

/-- Every user intent and host event. -/
inductive ChatAction where
  | boot
  | selectGuild (gid : String)
  | selectChannel (cid : String)
  | toggleCategory (key : String)
  | togglePane (p : RightPane)
  | closePane
  | openThread (tid : String)
  | startThread (mid : String)
  | createThread
  | sendThreadReply
  | toggleFollow (tid : String)
  | setReply (mid : String)
  | cancelReply
  | sendMessage
  | toggleReaction (mid emoji : String)
  | togglePicker (mid : String)
  | togglePin (mid : String)
  | copyText (text : String)
  | openPost (tid : String)
  | closePost
  | toggleNewPost
  | toggleDraftTag (t : ForumTag)
  | publishPost
  | sendPostReply
  | toggleForumTag (t : ForumTag)
  | clearForumFilters
  | toggleSolvedFilter
  | setForumSort (s : ForumSort)
  | toggleSolved (tid : String)
  | joinVoice (rid : String)
  | leaveVoice
  | toggleMute
  | toggleDeafen
  | markRead
  | markGuildRead (gid : String)
  | setOverlay (o : Overlay)
  | toggleTheme
  | setMobile (m : MobilePane)
  | edit (f : Field) (value : String)
  | connect
  | applyEndpoint
  | simulateDrop
  | retryOutbox
  | wsOpened (conn : Nat)
  | wsMessage (conn : Nat) (body : String)
  | wsClosed (conn : Nat) (reason : String)
  | httpResult (req : Nat) (ok : Bool) (body : String)
  | kvValue (req : Nat) (found : Bool) (value : String)

namespace ChatState

/-! ## Lookups -/

def findChannel (s : ChatState) (cid : String) : Option Channel := s.channels.find? fun c => c.id == cid

def member? (s : ChatState) (id : String) : Option Member := s.members.find? fun m => m.id == id

def meName (s : ChatState) : String := ((s.member? s.me).map (·.short)).getD s.me

def activeChannel (s : ChatState) : Option Channel := s.findChannel s.channel

def activeKind (s : ChatState) : ChannelKind := ((s.activeChannel).map (·.kind)).getD .text

/-- The channel to land on when entering community `gid`: the last one visited there, else the
    first non-voice channel. -/
def rememberedChannel (s : ChatState) (gid : String) : Option Channel :=
  (s.recent.find? fun p => p.1 == gid).bind fun p => s.channels.find? fun c => c.id == p.2 && c.guild == gid

def landingChannel (s : ChatState) (gid : String) : Option Channel :=
  match s.rememberedChannel gid with
  | some c => some c
  | none => s.channels.find? fun c => c.guild == gid && c.kind != .voice

/-- Banner for a channel about to be focused, from its unread count. -/
def bannerFor (s : ChatState) (cid : String) : Option Banner :=
  let n := tallyGet s.unread cid
  if n == 0 then none else
    let roots := rootTimeline cid s.messages
    match roots.drop (roots.length - n) with
    | first :: _ => some { channel := cid, count := n, since := clock first.stamp, firstId := first.id }
    | [] => none

def clientId (s : ChatState) : String := "c-" ++ s.me ++ "-" ++ toString s.next

def wsBase (s : ChatState) : String := (s.endpoint.replace "https://" "wss://").replace "http://" "ws://"

def pendingFrames (s : ChatState) : List Wire.Frame :=
  (s.outbox.filter fun e => e.status.isPending).map (·.payload)

/-- Numeric suffix of one of my own client ids (`c-<me>-<n>`), else `0`. -/
def mySerial (s : ChatState) (cid : String) : Nat :=
  if cid.startsWith ("c-" ++ s.me ++ "-") then (((cid.splitOn "-").getLast?).getD "").toNat?.getD 0 else 0

/-! ## Focus: the one place that changes the active channel -/

/-- Focus channel `c`: clear its unread and mention counters, capture the unread banner, and drop
    every channel-bound surface (thread pane, reply target, open forum post, drafts). -/
def focus (s : ChatState) (c : Channel) : ChatState :=
  { s with
    guild := c.guild, channel := c.id,
    recent := if c.kind == .voice then s.recent else (c.guild, c.id) :: s.recent.filter (fun p => p.1 != c.guild),
    unread := tallyClear s.unread c.id, mentions := tallyClear s.mentions c.id,
    banner := s.bannerFor c.id,
    pane := if s.pane.isChannelBound then .members else s.pane,
    openPost := none, replyingTo := none, newPost := false,
    composer := "", threadDraft := "", threadName := "", postReply := "",
    overlay := .none, mobile := .chat, typing := "", picker := none }

/-! ## Voice -/

def toggleMuteA (a : VoiceAudio) : VoiceAudio :=
  if a.micMuted then { a with micMuted := false, deafened := false } else { a with micMuted := true }

def toggleDeafenA (a : VoiceAudio) : VoiceAudio :=
  if a.deafened then { a with deafened := false } else { a with deafened := true, micMuted := true }

def moveVoice (rooms : List (String × List String)) (me : String) (target : Option String) :
    List (String × List String) :=
  rooms.map fun (rid, ms) =>
    let rest := ms.filter (· != me)
    (rid, if target == some rid then rest ++ [me] else rest)

def joinVoiceS (s : ChatState) (rid : String) : ChatState :=
  match s.findChannel rid with
  | some c => if c.kind == .voice then
      { s with audio := { s.audio with room := some rid }, voice := moveVoice s.voice s.me (some rid) }
    else s
  | none => s

def leaveVoiceS (s : ChatState) : ChatState :=
  { s with audio := { s.audio with room := none }, voice := moveVoice s.voice s.me none }

/-! ## Navigation -/

def selectChannelS (s : ChatState) (cid : String) : ChatState :=
  match s.findChannel cid with
  | some c => if c.kind == .voice then (s.focus c).joinVoiceS c.id else s.focus c
  | none => s

def selectGuildS (s : ChatState) (gid : String) : ChatState :=
  match s.landingChannel gid with
  | some c => s.focus c
  | none => s

def togglePaneS (s : ChatState) (p : RightPane) : ChatState :=
  if p.isChannelBound then s else
    let nextPane := if s.pane == p then RightPane.hidden else p
    { s with pane := nextPane, mobile := if nextPane == .hidden then .chat else .sheet, overlay := .none }

def closePaneS (s : ChatState) : ChatState :=
  { s with pane := (match s.pane with | .thread _ => .members | .newThread _ => .members | _ => .hidden),
           mobile := .chat }

/-- Focus channel `cid` unless it is already focused (unknown ids are ignored). -/
def focusOn (s : ChatState) (cid : String) : ChatState :=
  if cid == s.channel then s else
    match s.findChannel cid with
    | some c => s.focus c
    | none => s

/-- Open thread `tid` (focusing its channel first when needed). Forum posts open in the main canvas. -/
def openThreadS (s : ChatState) (tid : String) : ChatState :=
  match threadOf s.threads tid with
  | some t =>
    let s' := s.focusOn t.channel
    if t.channel == s'.channel then
      if s'.activeKind == .forum then { s' with openPost := some tid, overlay := .none, mobile := .chat, postReply := "" }
      else { s' with pane := .thread tid, overlay := .none, mobile := .sheet, threadDraft := "" }
    else s'
  | none => s

def startThreadS (s : ChatState) (mid : String) : ChatState :=
  match threadForParent s.threads s.channel mid with
  | some t => { s with pane := .thread t.id, mobile := .sheet, overlay := .none }
  | none =>
    match s.messages.find? (fun m => m.id == mid && m.channel == s.channel && m.thread.isNone) with
    | some m => { s with pane := .newThread mid, threadName := excerpt m.body 48, threadDraft := "",
                          mobile := .sheet, overlay := .none }
    | none => s

def setReplyS (s : ChatState) (mid : String) : ChatState :=
  match s.messages.find? (fun m => m.id == mid && m.channel == s.channel) with
  | some _ => { s with replyingTo := some mid }
  | none => s

def openPostS (s : ChatState) (tid : String) : ChatState :=
  match threadOf s.threads tid with
  | some t =>
    let s' := s.focusOn t.channel
    if t.channel == s'.channel then { s' with openPost := some tid, overlay := .none, mobile := .chat, postReply := "" }
    else s'
  | none => s

/-! ## Outbox -/

def persistReqs (s : ChatState) (reqId : Nat) : List EffectReq :=
  [.kvSet reqId "harbor.outbox" (Wire.encodeLines s.pendingFrames),
   .kvSet (reqId + 1) "harbor.next" (toString s.next)]

/-- Queue command `f` under key `(ch, cid)`, send it when live, and persist the pending queue. -/
def enqueueCommand (s : ChatState) (ch cid : String) (f : Wire.Frame) : ChatState × List EffectReq :=
  let entry : Pending :=
    { clientMsgId := cid, channelId := ch, payload := f,
      status := if s.live then .sending else .unknownOutcome 1 "Offline", reqId := s.next, connId := s.conn }
  let s' := { s with outbox := Outbox.enqueue s.outbox entry, next := s.next + 3 }
  (s', (if s.live then [EffectReq.wsSend s.next s.conn (Wire.encode f)] else []) ++ s'.persistReqs (s.next + 1))

def sendMessageS (s : ChatState) : ChatState × List EffectReq :=
  let body := trimBlank s.composer
  if body.isEmpty || s.activeKind == .forum || s.activeKind == .voice then (s, []) else
    let cid := s.clientId
    enqueueCommand { s with composer := "", replyingTo := none } s.channel cid
      (.send s.channel cid "" (s.replyingTo.getD "") s.me body)

def sendReplyTo (s : ChatState) (tid body : String) : ChatState × List EffectReq :=
  let cid := s.clientId
  enqueueCommand { s with threads := touchThread s.threads tid (lastStamp s.messages) } s.channel cid
    (.send s.channel cid tid "" s.me body)

def sendThreadReplyS (s : ChatState) : ChatState × List EffectReq :=
  match s.pane with
  | .thread tid =>
    let body := trimBlank s.threadDraft
    if body.isEmpty then (s, []) else sendReplyTo { s with threadDraft := "" } tid body
  | _ => (s, [])

def sendPostReplyS (s : ChatState) : ChatState × List EffectReq :=
  match s.openPost with
  | some tid =>
    let body := trimBlank s.postReply
    if body.isEmpty then (s, []) else sendReplyTo { s with postReply := "" } tid body
  | none => (s, [])

/-- Insert a new thread and open it in the right pane. -/
def addThreadPane (s : ChatState) (t : Thread) : ChatState :=
  { s with threads := s.threads ++ [t], pane := .thread t.id, threadName := "", threadDraft := "", next := s.next + 1 }

def createThreadS (s : ChatState) : ChatState × List EffectReq :=
  match s.pane with
  | .newThread mid =>
    match s.messages.find? (fun m => m.id == mid && m.channel == s.channel && m.thread.isNone) with
    | some m =>
      let tid := "t-" ++ s.me ++ "-" ++ toString s.next
      if s.threads.any (fun t => t.id == tid) then (s, []) else
        let name := trimBlank s.threadName
        let title := if name.isEmpty then excerpt m.body 48 else name
        let stamp := lastStamp s.messages
        let t : Thread :=
          { id := tid, channel := s.channel, parent := mid, title, author := s.me,
            following := true, activity := stamp, created := stamp, lastActive := "just now" }
        let draft := trimBlank s.threadDraft
        let r1 := enqueueCommand (s.addThreadPane t) s.channel ("thread:" ++ tid) (.threadNew tid s.channel mid title s.me)
        if draft.isEmpty then r1 else
          let r2 := sendReplyTo r1.1 tid draft
          (r2.1, r1.2 ++ r2.2)
    | none => (s, [])
  | _ => (s, [])

/-- Insert a forum post (starter message plus thread), open it and reset the composer card. -/
def publishWith (s : ChatState) (starter : Message) (t : Thread) : ChatState :=
  { s with
    messages := s.messages ++ [starter], threads := s.threads ++ [t], newPost := false,
    postTitle := "", postBody := "", postTags := [], openPost := some t.id, forumTags := [], forumSolved := false,
    forumQuery := "" }

def publishPostS (s : ChatState) : ChatState × List EffectReq :=
  let title := trimBlank s.postTitle
  let body := trimBlank s.postBody
  if s.activeKind != .forum || title.isEmpty || body.isEmpty then (s, []) else
    let cid := s.clientId
    let tid := "p-" ++ s.me ++ "-" ++ toString s.next
    let stamp := lastStamp s.messages
    let starter : Message :=
      { id := cid, channel := s.channel, client := cid, author := s.me, stamp,
        created := "Just now", body }
    if isKnown s.messages starter || s.threads.any (fun t => t.id == tid) then (s, []) else
      let t : Thread :=
        { id := tid, channel := s.channel, parent := cid, title, author := s.me, tags := s.postTags,
          following := true, activity := stamp, created := stamp, lastActive := "just now" }
      enqueueCommand (s.publishWith starter t) s.channel cid (.postNew tid s.channel cid title s.postTags s.me body)

/-- Re-send every uncertain command with its original identity: over the socket when live, as
    HTTP POSTs otherwise. -/
def retryOutboxS (s : ChatState) : ChatState × List EffectReq :=
  let retry := s.outbox.filter fun e => e.status.isUnknown
  let box := retry.zipIdx.foldl (fun box (e, i) => Outbox.rearmRetry box e.channelId e.clientMsgId (s.next + i) s.conn) s.outbox
  let s' := { s with outbox := box, next := s.next + retry.length + 2 }
  let sends := retry.zipIdx.map fun (e, i) =>
    if s.live then EffectReq.wsSend (s.next + i) s.conn (Wire.encode e.payload)
    else EffectReq.httpPost (s.next + i) (s.endpoint ++ "/api/lp1") (Wire.encode e.payload)
  (s', sends ++ s'.persistReqs (s.next + retry.length))

/-! ## Transport -/

def connectS (s : ChatState) : ChatState × List EffectReq :=
  let id := s.next
  ({ s with next := id + 3, conn := id, live := false },
   [.wsClose (id + 1) s.conn "Reconnect",
    .httpGet (id + 2) (s.endpoint ++ "/api/bootstrap?format=lp1v2&user=" ++ s.me),
    .wsConnect id (s.wsBase ++ "/ws?format=lp1v2&user=" ++ s.me ++ "&name=" ++ s.meName) ""])

def bootS (s : ChatState) : ChatState × List EffectReq :=
  if s.booted then (s, []) else
    let id := s.next
    let r := connectS { s with
      booted := true, reqEndpoint := id, reqOutbox := id + 1, reqNext := id + 2, next := id + 3 }
    (r.1, [.kvGet id "harbor.endpoint", .kvGet (id + 1) "harbor.outbox", .kvGet (id + 2) "harbor.next"] ++ r.2)

def wsOpenedS (s : ChatState) (conn : Nat) : ChatState × List EffectReq :=
  if conn != s.conn then (s, []) else
    let retry := s.outbox.filter fun e => e.status.isUnknown
    let box := retry.zipIdx.foldl (fun box (e, i) => Outbox.rearmRetry box e.channelId e.clientMsgId (s.next + 1 + i) conn) s.outbox
    let s' := { s with live := true, outbox := box, next := s.next + retry.length + 3 }
    (s', [.wsSend s.next conn (Wire.encode (.sub "*" s.me s.meName))] ++
      retry.zipIdx.map (fun (e, i) => .wsSend (s.next + 1 + i) conn (Wire.encode e.payload)) ++
      s'.persistReqs (s.next + 1 + retry.length))

def simulateDropS (s : ChatState) : ChatState × List EffectReq :=
  ({ s with next := s.next + 1, live := false, outbox := Outbox.markSocketUnknown s.outbox s.conn "Simulated drop" },
   [.wsClose s.next s.conn "Simulated drop"])

/-! ## Server frames -/

def frameMessage (seq : Nat) (id ch cl th rt au : String) (st : Nat) (cr re : String) (pn : Bool) (bo : String) :
    Message :=
  { seq, id, channel := ch, client := cl, thread := if th.isEmpty then none else some th, replyTo := rt, author := au,
    stamp := st, created := cr, reactions := re, pinned := pn, body := bo }

/-- Append a fresh message, record activity on its thread and stay ahead of my own client serials. -/
def appendMessage (s : ChatState) (m : Message) : ChatState :=
  { s with messages := s.messages ++ [m], threads := touchThreadOpt s.threads m.thread m.stamp,
           next := max s.next (s.mySerial m.client + 1) }

/-- The service has the message: settle the matching outbox entry. -/
def ackMessage (s : ChatState) (m : Message) : ChatState :=
  { s with outbox := Outbox.ackDelivered s.outbox m.channel m.client m.seq }

/-- A fresh root message from someone else in another channel is unread (and maybe a mention). -/
def countMessage (s : ChatState) (m : Message) : ChatState :=
  if m.channel != s.channel && m.author != s.me && m.thread.isNone then
    { s with unread := tallyBump s.unread m.channel 1,
             mentions := if mentionsUser s.me m.body then tallyBump s.mentions m.channel 1 else s.mentions }
  else s

/-- Merge one server message: unknown channels and replies to unknown threads are ignored, known
    messages only acknowledge, fresh root messages elsewhere bump unread (and mentions). -/
def receiveMessage (s : ChatState) (m : Message) : ChatState :=
  if !(s.channels.any fun c => c.id == m.channel) || !(threadOk s.threads m) then s
  else if isKnown s.messages m then s.ackMessage m
  else ((s.appendMessage m).ackMessage m).countMessage m

def receiveThread (s : ChatState) (t : Thread) : ChatState :=
  match threadOf s.threads t.id with
  | some _ => { s with threads := refreshThread s.threads t }
  | none =>
    if s.messages.any (fun m => m.id == t.parent && m.channel == t.channel && m.thread.isNone) then
      { s with threads := s.threads ++ [t] }
    else s

def applyFrame (s : ChatState) : Wire.Frame → ChatState
  | .msg seq id ch cl th rt au st cr re pn bo => s.receiveMessage (frameMessage seq id ch cl th rt au st cr re pn bo)
  | .thread id ch parent title au tags sv pn act cr la =>
    s.receiveThread
      { id, channel := ch, parent, title, author := au, tags, solved := sv, pinned := pn,
        activity := act, created := cr, lastActive := la }
  | .react ch mid spec => { s with messages := setReactionsIn s.messages ch mid spec }
  | .pin ch mid b => { s with messages := setPinnedIn s.messages ch mid b }
  | .solved ch tid b => { s with threads := setSolvedIn s.threads ch tid b }
  | .ack ch cl seq _ => { s with outbox := Outbox.ackDelivered s.outbox ch cl seq }
  | .typing ch user name active =>
    if ch == s.channel && user != s.me then { s with typing := if active then name ++ " is typing…" else "" } else s
  | .presence _ count _ => { s with online := count }
  | .user id _ _ _ _ _ _ presence status =>
    { s with members := s.members.map fun m =>
        if m.id == id then { m with presence := (Presence.ofSlug? presence).getD m.presence, status } else m }
  | _ => s

def receiveFrames (s : ChatState) (fs : List Wire.Frame) : ChatState := fs.foldl applyFrame s

/-- The idempotency key of a queued command frame. -/
def commandKey : Wire.Frame → Option (String × String)
  | .send ch cid _ _ _ _ => some (ch, cid)
  | .postNew _ ch cid _ _ _ _ => some (ch, cid)
  | .threadNew tid ch _ _ _ => some (ch, "thread:" ++ tid)
  | _ => none

/-- Re-queue one persisted command as uncertain, keeping its identity. -/
def restoreStep (acc : ChatState) (f : Wire.Frame) : ChatState :=
  match commandKey f with
  | some (ch, cid) =>
    let entry : Pending :=
      { clientMsgId := cid, channelId := ch, payload := f,
        status := .unknownOutcome 1 "Restored durable outbox", reqId := acc.next, connId := acc.conn }
    { acc with outbox := Outbox.enqueue acc.outbox entry, next := max acc.next (acc.mySerial cid + 1) }
  | none => acc

/-- Restore persisted pending commands as uncertain, keeping their identities. -/
def restoreOutbox (s : ChatState) (body : String) : ChatState := (Wire.decodeLines body).foldl restoreStep s

def kvValueS (s : ChatState) (req : Nat) (found : Bool) (value : String) : ChatState × List EffectReq :=
  if !found then (s, [])
  else if req == s.reqEndpoint && !value.isEmpty && value != s.endpoint then connectS { s with endpoint := value }
  else if req == s.reqOutbox then (s.restoreOutbox value, [])
  else if req == s.reqNext then ({ s with next := max s.next (value.toNat?.getD 0) }, [])
  else (s, [])

/-! ## Edits -/

def editS (s : ChatState) (f : Field) (v : String) : ChatState × List EffectReq :=
  match f with
  | .composer =>
    ({ s with composer := v, next := s.next + 1 },
     if s.live then [.wsSend s.next s.conn (Wire.encode (.typing s.channel s.me s.meName (!v.isEmpty)))] else [])
  | .threadDraft => ({ s with threadDraft := v }, [])
  | .threadName => ({ s with threadName := v }, [])
  | .postTitle => ({ s with postTitle := v }, [])
  | .postBody => ({ s with postBody := v }, [])
  | .postReply => ({ s with postReply := v }, [])
  | .forumQuery => ({ s with forumQuery := v }, [])
  | .switcherQuery => ({ s with switcherQuery := v }, [])
  | .endpoint => ({ s with endpoint := v }, [])

/-! ## Optimistic toggles mirrored to the service -/

def lp1Url (s : ChatState) : String := s.endpoint ++ "/api/lp1"

def toggleReactionS (s : ChatState) (mid emoji : String) : ChatState × List EffectReq :=
  match s.messages.find? (fun m => m.id == mid && m.channel == s.channel) with
  | some m =>
    ({ s with messages := setReactionsIn s.messages s.channel mid (toggleSpec m.reactions emoji), next := s.next + 2,
              picker := none },
     [.httpPost s.next s.lp1Url (Wire.encode (.toggleReact s.channel mid emoji s.me)), .haptic (s.next + 1) .light])
  | none => (s, [])

def togglePinS (s : ChatState) (mid : String) : ChatState × List EffectReq :=
  if s.messages.any (fun m => m.id == mid && m.channel == s.channel) then
    ({ s with messages := togglePinIn s.messages s.channel mid, next := s.next + 1 },
     [.httpPost s.next s.lp1Url (Wire.encode (.togglePin s.channel mid s.me))])
  else (s, [])

def toggleSolvedS (s : ChatState) (tid : String) : ChatState × List EffectReq :=
  match threadOf s.threads tid with
  | some t =>
    ({ s with threads := togglePostSolved tid s.threads, next := s.next + 2 },
     [.httpPost s.next s.lp1Url (Wire.encode (.toggleSolved t.channel tid s.me)), .haptic (s.next + 1) .success])
  | none => (s, [])

def markGuildReadS (s : ChatState) (gid : String) : ChatState :=
  let ids := (s.channels.filter fun c => c.guild == gid).map (·.id)
  { s with unread := tallyClearAll s.unread ids, mentions := tallyClearAll s.mentions ids,
           banner := if ids.contains s.channel then none else s.banner, overlay := .none }

end ChatState

open ChatState in
/-- The total reducer. -/
def step (s : ChatState) : ChatAction → ChatState × List EffectReq
  | .boot => s.bootS
  | .selectGuild gid => (s.selectGuildS gid, [])
  | .selectChannel cid => (s.selectChannelS cid, [])
  | .toggleCategory key =>
    ({ s with collapsed := if s.collapsed.contains key then s.collapsed.erase key else s.collapsed ++ [key] }, [])
  | .togglePane p => (s.togglePaneS p, [])
  | .closePane => (s.closePaneS, [])
  | .openThread tid => (s.openThreadS tid, [])
  | .startThread mid => (s.startThreadS mid, [])
  | .createThread => s.createThreadS
  | .sendThreadReply => s.sendThreadReplyS
  | .toggleFollow tid => ({ s with threads := toggleFollowIn s.threads tid }, [])
  | .setReply mid => (s.setReplyS mid, [])
  | .cancelReply => ({ s with replyingTo := none }, [])
  | .sendMessage => s.sendMessageS
  | .toggleReaction mid emoji => s.toggleReactionS mid emoji
  | .togglePicker mid => ({ s with picker := if s.picker == some mid then none else some mid }, [])
  | .togglePin mid => s.togglePinS mid
  | .copyText text => ({ s with next := s.next + 1 }, [.clipboardWrite s.next text])
  | .openPost tid => (s.openPostS tid, [])
  | .closePost => ({ s with openPost := none, postReply := "" }, [])
  | .toggleNewPost =>
    ({ s with newPost := !s.newPost,
               postTitle := if !s.newPost && s.postTitle.isEmpty then trimBlank s.forumQuery else s.postTitle }, [])
  | .toggleDraftTag t => ({ s with postTags := toggleTag t s.postTags }, [])
  | .publishPost => s.publishPostS
  | .sendPostReply => s.sendPostReplyS
  | .toggleForumTag t => ({ s with forumTags := toggleTag t s.forumTags }, [])
  | .clearForumFilters => ({ s with forumTags := [], forumSolved := false, forumQuery := "" }, [])
  | .toggleSolvedFilter => ({ s with forumSolved := !s.forumSolved }, [])
  | .setForumSort o => ({ s with forumSort := o }, [])
  | .toggleSolved tid => s.toggleSolvedS tid
  | .joinVoice rid => (s.joinVoiceS rid, [])
  | .leaveVoice => (s.leaveVoiceS, [])
  | .toggleMute => ({ s with audio := toggleMuteA s.audio }, [])
  | .toggleDeafen => ({ s with audio := toggleDeafenA s.audio }, [])
  | .markRead => ({ s with banner := none }, [])
  | .markGuildRead gid => (s.markGuildReadS gid, [])
  | .setOverlay o => ({ s with overlay := if s.overlay == o then .none else o, switcherQuery := "" }, [])
  | .toggleTheme => ({ s with light := !s.light }, [])
  | .setMobile m => ({ s with mobile := if s.mobile == m then .chat else m }, [])
  | .edit f v => s.editS f v
  | .connect => s.connectS
  | .applyEndpoint =>
    let r := s.connectS
    ({ r.1 with next := r.1.next + 1 }, .kvSet r.1.next "harbor.endpoint" s.endpoint :: r.2)
  | .simulateDrop => s.simulateDropS
  | .retryOutbox => s.retryOutboxS
  | .wsOpened conn => s.wsOpenedS conn
  | .wsMessage conn body => if conn == s.conn then (s.receiveFrames (Wire.decodeLines body), []) else (s, [])
  | .wsClosed conn reason =>
    if conn == s.conn then ({ s with live := false, outbox := Outbox.markSocketUnknown s.outbox conn reason }, [])
    else (s, [])
  | .httpResult req ok body =>
    -- Connection IDs are allocated monotonically from next. A reconnect retires
    -- every earlier HTTP request, including bootstrap and uncertain writes.
    if req < s.conn then (s, []) else
    if ok then (s.receiveFrames (Wire.decodeLines body), [])
    else ({ s with outbox := Outbox.markReqUnknown s.outbox req "HTTP outcome unknown" }, [])
  | .kvValue req found value => s.kvValueS req found value

end Harbor
