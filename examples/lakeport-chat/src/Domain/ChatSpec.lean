import Domain.ChatState
/-!
# Harbor Chat v3 — specification predicates

`Prop`-valued predicates only; they erase completely and this module is outside the runtime import
closure. `WellFormedState` is the master invariant preserved by every `ChatAction`
(`Domain.StateLaws.step_preserves_wellFormed`). Its slices:

* `CatalogValid` — every channel belongs to a known community or to direct messages;
* `ActiveValid` — the focused channel exists and belongs to the focused community;
* `AudioLaw` — Discord's law: deafened implies muted;
* `OutboxUnique` — outbox idempotency keys `(channel, clientId)` are pairwise distinct;
* `MessagesUnique` — message keys `(channel, clientId)` and identities `(channel, id)` are distinct;
* `ThreadsValid` — thread ids are distinct, every thread hangs off a root message of its channel, and
  every thread reply names an existing thread of its own channel;
* `PaneValid`, `ReplyValid`, `PostValid` — a thread pane, a pending thread, a reply target and an
  open forum post always belong to the focused channel (no cross-channel leaks);
* `TagsNodup` — draft and filter tag lists never repeat a tag;
* `FocusRead` — the focused channel has zero unread messages and zero mentions.
-/
namespace Harbor
open LakeportEffects

def CatalogValid (s : ChatState) : Prop :=
  ∀ c ∈ s.channels, c.guild = dmGuild ∨ ∃ g ∈ s.guilds, g.id = c.guild

def ActiveValid (s : ChatState) : Prop :=
  ∃ c ∈ s.channels, c.id = s.channel ∧ c.guild = s.guild

def AudioLaw (s : ChatState) : Prop :=
  s.audio.deafened = true → s.audio.micMuted = true

def OutboxUnique (s : ChatState) : Prop :=
  (s.outbox.map Outbox.keyOf).Nodup

def MessagesUnique (s : ChatState) : Prop :=
  (s.messages.map Message.key).Nodup ∧ (s.messages.map Message.idKey).Nodup

def ThreadsValid (s : ChatState) : Prop :=
  (s.threads.map Thread.id).Nodup ∧
  (∀ t ∈ s.threads, ∃ m ∈ s.messages, m.id = t.parent ∧ m.channel = t.channel ∧ m.thread = none) ∧
  (∀ m ∈ s.messages, ∀ tid, m.thread = some tid → ∃ t ∈ s.threads, t.id = tid ∧ t.channel = m.channel)

def PaneValid (s : ChatState) : Prop :=
  (∀ tid, s.pane = .thread tid → ∃ t ∈ s.threads, t.id = tid ∧ t.channel = s.channel) ∧
  (∀ mid, s.pane = .newThread mid → ∃ m ∈ s.messages, m.id = mid ∧ m.channel = s.channel ∧ m.thread = none)

def ReplyValid (s : ChatState) : Prop :=
  ∀ mid, s.replyingTo = some mid → ∃ m ∈ s.messages, m.id = mid ∧ m.channel = s.channel

def PostValid (s : ChatState) : Prop :=
  ∀ tid, s.openPost = some tid → ∃ t ∈ s.threads, t.id = tid ∧ t.channel = s.channel

def TagsNodup (s : ChatState) : Prop :=
  s.postTags.Nodup ∧ s.forumTags.Nodup

def FocusRead (s : ChatState) : Prop :=
  tallyGet s.unread s.channel = 0 ∧ tallyGet s.mentions s.channel = 0

/-- The master invariant. -/
def WellFormedState (s : ChatState) : Prop :=
  CatalogValid s ∧ ActiveValid s ∧ AudioLaw s ∧ OutboxUnique s ∧ MessagesUnique s ∧ ThreadsValid s ∧
  PaneValid s ∧ ReplyValid s ∧ PostValid s ∧ TagsNodup s ∧ FocusRead s

/-- Message identity seen by the invariant: `(id, channel, client, thread)`. -/
def Message.sig (m : Message) : String × String × String × Option String := (m.id, m.channel, m.client, m.thread)

/-- Thread identity seen by the invariant: `(id, channel, parent)`. -/
def Thread.sig (t : Thread) : String × String × String := (t.id, t.channel, t.parent)

end Harbor
