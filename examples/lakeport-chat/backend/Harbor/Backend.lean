import Harbor.AttachmentPolicy
import HarborContract.Api

/-! Pure authorization and normalization for the trusted D1 effect interpreter.
The snapshot is supplied by the adapter; this is not a proof of SQL isolation or authentication.
String lengths use UTF-16 code units to retain the public Worker limits.
-/
namespace Harbor.Backend

def utf16Length (s : String) : Nat := s.toList.foldl (fun n c => n + if c.toNat > 65535 then 2 else 1) 0

def safeId (s : String) : Bool :=
  !s.isEmpty && utf16Length s <= 120 && s.toList.all (fun c => c.isAlphanum && c.toNat < 128 || c == '_' || c == ':' || c == '-')
def safeEmoji (s : String) : Bool :=
  !s.isEmpty && utf16Length s <= 32 && s.toList.all (fun c => (c >= 'a' && c <= 'z') || c.isDigit || c == '_' || c == '-')
def present (s : String) : Bool := !s.trimAscii.toString.isEmpty

def allowedTag (s : String) : Bool := ["proof", "rfc", "bug", "perf", "native-ui"].contains s
def normalizeTags (s : String) : String :=
  String.intercalate "," ((s.splitOn ",").filter allowedTag).eraseDups

structure Command where
  kind : String
  channel : String
  clientId : String
  author : String
  body : String
  thread : String
  reply : String
  id : String
  parent : String
  title : String
  emoji : String
  user : String
  tags : String
  deriving Repr

structure Snapshot where
  channelKind : String
  threadExists : Bool
  threadChannel : String
  parentExists : Bool
  parentThread : String
  existingExists : Bool
  existingChannel : String
  existingParent : String
  replyExists : Bool
  messageExists : Bool
  messageChannel : String
  messageId : String
  authorName : String
  authorRole : String
  authorColor : String
  deriving Repr

inductive Effect where
  | insertMessage | createThread | createPost | toggleReaction | togglePin | toggleSolved
  deriving BEq, Repr
structure Plan where
  effect : Effect
  thread : String := ""
  reply : String := ""
  preferredId : Bool := false
  tags : String := ""
  reuse : Bool := false
  deriving Repr

def required (c : Command) (fields : List (String × String)) : Except String Unit := do
  for (key, value) in fields do
    if !present value then Except.error ("Missing " ++ key)
  let _ := c

def decidePlan (c : Command) (s : Snapshot) : Except String Plan := do
  if c.kind == "send" then
    if s.channelKind.isEmpty then Except.error "Unknown channel"
    required c [("clientMsgId", c.clientId), ("authorId", c.author), ("body", c.body)]
    if utf16Length c.body > 8000 || utf16Length c.clientId > 200 then Except.error "Message too large"
    if s.channelKind == "voice" then Except.error "Voice channels have no timeline"
    if !c.thread.isEmpty then
      if !s.threadExists || s.threadChannel != c.channel then Except.error "Unknown thread"
    else if s.channelKind == "forum" then Except.error "Start forum posts with POST_NEW"
    return { effect := .insertMessage, thread := c.thread, reply := if s.replyExists then c.reply else "", preferredId := safeId c.clientId }
  else if c.kind == "thread_new" then
    required c [("id", c.id), ("channelId", c.channel), ("parentId", c.parent), ("title", c.title), ("authorId", c.author)]
    if !safeId c.id || utf16Length c.title > 200 then Except.error "Invalid thread"
    if s.channelKind.isEmpty then Except.error "Unknown channel"
    if s.channelKind != "text" && s.channelKind != "announcement" then Except.error "Threads live in text channels"
    if !s.parentExists || !s.parentThread.isEmpty then Except.error "Unknown parent message"
    if s.existingExists && (s.existingChannel != c.channel || s.existingParent != c.parent) then Except.error "Thread id in use"
    return { effect := .createThread, reuse := s.existingExists }
  else if c.kind == "post_new" then
    required c [("id", c.id), ("channelId", c.channel), ("clientMsgId", c.clientId), ("title", c.title), ("authorId", c.author), ("body", c.body)]
    if !safeId c.id || utf16Length c.title > 200 || utf16Length c.body > 8000 || utf16Length c.clientId > 200 then Except.error "Invalid post"
    if s.channelKind.isEmpty then Except.error "Unknown channel"
    if s.channelKind != "forum" then Except.error "Posts live in forum channels"
    return { effect := .createPost, preferredId := safeId c.clientId, tags := normalizeTags c.tags }
  else if c.kind == "post_finish" then
    if s.existingExists && s.existingParent != s.messageId then Except.error "Thread id in use"
    return { effect := .createPost, reuse := s.existingExists }
  else if c.kind == "toggle_react" then
    if !safeEmoji c.emoji || c.user.isEmpty then Except.error "Invalid reaction"
    if !s.messageExists || s.messageChannel != c.channel then Except.error "Unknown message"
    return { effect := .toggleReaction }
  else if c.kind == "toggle_pin" then
    if !s.messageExists || s.messageChannel != c.channel then Except.error "Unknown message"
    return { effect := .togglePin }
  else if c.kind == "toggle_solved" then
    if !s.threadExists || s.threadChannel != c.channel then Except.error "Unknown thread"
    return { effect := .toggleSolved }
  else Except.error ("Unsupported command " ++ c.kind)

/-- Acceptance predicates are checked on the production path after constructing a plan. -/
def admission (c : Command) (s : Snapshot) : Bool :=
  if c.kind == "send" then
    present c.clientId && present c.author && present c.body && utf16Length c.body <= 8000 && utf16Length c.clientId <= 200 &&
    !s.channelKind.isEmpty && s.channelKind != "voice" &&
    (if c.thread.isEmpty then s.channelKind != "forum" else s.threadExists && s.threadChannel == c.channel)
  else if c.kind == "thread_new" then
    safeId c.id && present c.channel && present c.parent && present c.title && present c.author && utf16Length c.title <= 200 &&
    (s.channelKind == "text" || s.channelKind == "announcement") && s.parentExists && s.parentThread.isEmpty &&
    (!s.existingExists || (s.existingChannel == c.channel && s.existingParent == c.parent))
  else if c.kind == "post_new" then
    safeId c.id && present c.channel && present c.clientId && present c.title && present c.author && present c.body &&
    utf16Length c.title <= 200 && utf16Length c.body <= 8000 && utf16Length c.clientId <= 200 && s.channelKind == "forum"
  else if c.kind == "post_finish" then !s.existingExists || s.existingParent == s.messageId
  else if c.kind == "toggle_react" then safeEmoji c.emoji && !c.user.isEmpty && s.messageExists && s.messageChannel == c.channel
  else if c.kind == "toggle_pin" then s.messageExists && s.messageChannel == c.channel
  else if c.kind == "toggle_solved" then s.threadExists && s.threadChannel == c.channel
  else false

def authorize (c : Command) (s : Snapshot) : Except String Plan := do
  let p ← decidePlan c s
  if admission c s && (!p.preferredId || safeId c.clientId) then return p
  else .error "Policy admission failed"

/-- Every accepted plan satisfies the gate that is executed in Wasm. -/
theorem authorization_admission (c : Command) (s : Snapshot) (p : Plan)
    (ok : authorize c s = .ok p) : admission c s = true ∧ (p.preferredId = true → safeId c.clientId = true) := by
  unfold authorize at ok
  cases h : decidePlan c s with
  | error e =>
    rw [h] at ok
    change Except.error e = Except.ok p at ok
    cases ok
  | ok result =>
    rw [h] at ok
    change (if admission c s && (!result.preferredId || safeId c.clientId) then Except.ok result else Except.error "Policy admission failed") = Except.ok p at ok
    split at ok
    · rename_i gate
      have same : result = p := Except.ok.inj ok
      subst result
      constructor
      · exact (Bool.and_eq_true_iff.mp gate).1
      · intro preferred
        have valid := (Bool.and_eq_true_iff.mp gate).2
        simpa [preferred] using valid
    · cases ok

theorem send_authority (c : Command) (s : Snapshot) (p : Plan)
    (kind : c.kind = "send") (ok : authorize c s = .ok p) :
    present c.clientId = true ∧ present c.author = true ∧ present c.body = true ∧
    utf16Length c.body <= 8000 ∧ utf16Length c.clientId <= 200 ∧
    s.channelKind.isEmpty = false ∧ s.channelKind ≠ "voice" ∧
    (if c.thread.isEmpty then s.channelKind != "forum" else s.threadExists && s.threadChannel == c.channel) = true := by
  have h := (authorization_admission c s p ok).1
  simpa [admission, kind, Bool.and_assoc] using h

theorem thread_authority (c : Command) (s : Snapshot) (p : Plan)
    (kind : c.kind = "thread_new") (ok : authorize c s = .ok p) :
    safeId c.id = true ∧ present c.channel = true ∧ present c.parent = true ∧ present c.title = true ∧ present c.author = true ∧
    utf16Length c.title <= 200 ∧ (s.channelKind = "text" ∨ s.channelKind = "announcement") ∧
    s.parentExists = true ∧ s.parentThread.isEmpty = true ∧
    (s.existingExists = false ∨ (s.existingChannel = c.channel ∧ s.existingParent = c.parent)) := by
  have h := (authorization_admission c s p ok).1
  simpa [admission, kind, Bool.and_assoc] using h

theorem post_authority (c : Command) (s : Snapshot) (p : Plan)
    (kind : c.kind = "post_new") (ok : authorize c s = .ok p) :
    safeId c.id = true ∧ present c.channel = true ∧ present c.clientId = true ∧ present c.title = true ∧
    present c.author = true ∧ present c.body = true ∧ utf16Length c.title <= 200 ∧
    utf16Length c.body <= 8000 ∧ utf16Length c.clientId <= 200 ∧ s.channelKind = "forum" := by
  have h := (authorization_admission c s p ok).1
  simpa [admission, kind, Bool.and_assoc] using h

theorem pin_authority (c : Command) (s : Snapshot) (p : Plan)
    (kind : c.kind = "toggle_pin") (ok : authorize c s = .ok p) :
    s.messageExists = true ∧ s.messageChannel = c.channel := by
  have h := (authorization_admission c s p ok).1
  simpa [admission, kind] using h

theorem reaction_authority (c : Command) (s : Snapshot) (p : Plan)
    (kind : c.kind = "toggle_react") (ok : authorize c s = .ok p) :
    safeEmoji c.emoji = true ∧ c.user.isEmpty = false ∧ s.messageExists = true ∧ s.messageChannel = c.channel := by
  have h := (authorization_admission c s p ok).1
  simpa [admission, kind, Bool.and_assoc] using h

theorem solved_authority (c : Command) (s : Snapshot) (p : Plan)
    (kind : c.kind = "toggle_solved") (ok : authorize c s = .ok p) :
    s.threadExists = true ∧ s.threadChannel = c.channel := by
  have h := (authorization_admission c s p ok).1
  simpa [admission, kind] using h

theorem unknown_thread_denied (c : Command) (s : Snapshot) (p : Plan)
    (kind : c.kind = "send") (nonempty : c.thread.isEmpty = false) (missing : s.threadExists = false) :
    authorize c s ≠ .ok p := by
  intro ok
  have h := (send_authority c s p kind ok).2.2.2.2.2.2.2
  simp [nonempty, missing] at h

theorem thread_collision_denied (c : Command) (s : Snapshot) (p : Plan)
    (kind : c.kind = "thread_new") (existing : s.existingExists = true)
    (other : s.existingChannel ≠ c.channel) : authorize c s ≠ .ok p := by
  intro ok
  have h := (thread_authority c s p kind ok).2.2.2.2.2.2.2.2.2
  simp [existing, other] at h

def witnessCommand : Command := ⟨"send", "general", "client-1", "walter", "Hello", "", "", "", "", "", "", "", ""⟩
def witnessSnapshot : Snapshot := ⟨"text", false, "", false, "", false, "", "", false, false, "", "", "", "", ""⟩
theorem send_productive : (authorize witnessCommand witnessSnapshot).isOk = true := by cbv

theorem allowed_normalized_tag (s tag : String)
    (h : tag ∈ ((s.splitOn ",").filter allowedTag).eraseDups) : allowedTag tag = true := by
  have member := List.mem_eraseDups.mp h
  exact (List.mem_filter.mp member).2

/-- Every supported request version has an explicit backend projection. New version constructors
force this match and the client request family to be revisited by the compiler. -/
def supportedVersion : Harbor.Contract.Version → Bool
  | .v1 => true
  | .v2 => true

/-- This projection consumes the shared request constructors, rather than a second command schema. -/
def fromV2 : Harbor.Wire.Frame → Option Command
  | .send channel client thread reply author body => some ⟨"send", channel, client, author, body, thread, reply, "", "", "", "", "", ""⟩
  | .threadNew id channel parent title author => some ⟨"thread_new", channel, "", author, "", "", "", id, parent, title, "", "", ""⟩
  | .postNew id channel client title tags author body => some ⟨"post_new", channel, client, author, body, "", "", id, "", title, "", "", Harbor.Wire.encodeTags tags⟩
  | .toggleReact channel _ emoji user => some ⟨"toggle_react", channel, "", "", "", "", "", "", "", "", emoji, user, ""⟩
  | .togglePin channel _ user => some ⟨"toggle_pin", channel, "", "", "", "", "", "", "", "", "", user, ""⟩
  | .toggleSolved channel thread user => some ⟨"toggle_solved", channel, "", "", "", thread, "", "", "", "", "", user, ""⟩
  | .user .. | .guild .. | .chan .. | .msg .. | .thread .. | .react .. | .pin .. | .solved .. | .ack .. | .typing .. | .presence .. | .error .. | .pong | .sub .. | .ping => none

/-- Dependent request families bind each protocol version to its own shared input type. -/
def fromRequest : (v : Harbor.Contract.Version) → Harbor.Contract.Request v → Option Command
  | .v2, request => fromV2 request
  | .v1, .send channel client reply author _ _ _ body => fromV2 (.send channel client "" reply author body)
  | .v1, .toggleReact channel message emoji user => fromV2 (.toggleReact channel message emoji user)
  | .v1, .typing .. | .v1, .sub .. | .v1, .ping => none

def get (xs : Array String) (i : Nat) : String := xs[i]?.getD ""
def command (xs : Array String) : Command :=
  ⟨get xs 0, get xs 1, get xs 2, get xs 3, get xs 4, get xs 5, get xs 6, get xs 7,
    get xs 8, get xs 9, get xs 10, get xs 11, get xs 12⟩
def sharedCommand (xs : Array String) : Command :=
  let c := command xs
  let request : Option Harbor.Wire.Frame :=
    if c.kind == "send" then some (.send c.channel c.clientId c.thread c.reply c.author c.body)
    else if c.kind == "thread_new" then some (.threadNew c.id c.channel c.parent c.title c.author)
    else if c.kind == "post_new" then (Harbor.Wire.decodeTags (normalizeTags c.tags)).map (.postNew c.id c.channel c.clientId c.title · c.author c.body)
    else if c.kind == "toggle_react" then some (.toggleReact c.channel (get xs 25) c.emoji c.user)
    else if c.kind == "toggle_pin" then some (.togglePin c.channel (get xs 25) c.user)
    else if c.kind == "toggle_solved" then some (.toggleSolved c.channel c.thread c.user)
    else none
  (request.bind (fromRequest .v2)).getD c

def snapshot (xs : Array String) : Snapshot :=
  ⟨get xs 13, get xs 14 == "1", get xs 15, get xs 16 == "1", get xs 17,
    get xs 18 == "1", get xs 19, get xs 20, get xs 21 == "1", get xs 22 == "1",
    get xs 23, get xs 24, get xs 25, get xs 26, get xs 27⟩
def effectName : Effect → String
  | .insertMessage => "send" | .createThread => "thread_new" | .createPost => "post_new"
  | .toggleReaction => "toggle_react" | .togglePin => "toggle_pin" | .toggleSolved => "toggle_solved"
def bit (b : Bool) : String := if b then "1" else "0"

/-- FFI surface: an arity-checked vector of strings; no parser or executable policy in JS. -/
@[export harbor_policy]
def evaluate (xs : Array String) : Array String :=
  if (xs[0]?.getD "").startsWith "attachment-" then Harbor.AttachmentPolicy.evaluate xs else
  if xs == #["capabilities"] then Harbor.Contract.capabilitiesFields.toArray else
  if xs.size != 28 then #["error", "Invalid policy ABI arity"] else
  match authorize (sharedCommand xs) (snapshot xs) with
  | .error e => #["error", e]
  | .ok p => #["ok", effectName p.effect, p.thread, p.reply, bit p.preferredId, p.tags, bit p.reuse]
end Harbor.Backend
