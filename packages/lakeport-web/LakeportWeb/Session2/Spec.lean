import LakeportHost.Protocol
import Lakeport.Producer.Neutral
import Lakeport.Producer.CommandBytes.Batch
namespace Lakeport.Web.Session2
open ProducerNeutral DataCodec Signals

/-- Monotonic application-level state commit counter reported to the host. -/
structure AppCommit where
  /-- Non-negative commit counter value. -/
  value : Nat
  deriving Repr, DecidableEq

/-- Session2 command handling mode: `publicOnly` emits no held commands; `coordinator` stages held commands until host acknowledgement. -/
inductive Mode where
  /-- Public presentation updates only (no coordinator command staging). -/
  | publicOnly
  /-- Coordinator mode staging outbound commands for delivery after host acknowledgement. -/
  | coordinator
  deriving Repr, DecidableEq

/-- Classification of a Session2 dispatch step used to select `Profile.input` or `Profile.drain` bounds. -/
inductive CallClass where
  /-- External input step (element event, text edit, or inbound named message). -/
  | input
  /-- Deferred drain step flushing queued work. -/
  | drain
  deriving Repr, DecidableEq

/-- Per-step command batch limits for Session2 input and drain steps.
    Override `StyledApp.profile` when an app emits more commands or larger payloads (e.g. HTTP/KV effects) than the default caps. -/
structure Profile where
  /-- Command count and total encoded byte limits for external input steps (`handleEvent`, `edit`, `message`). -/
  input : Producer.CommandBytes.BatchBounds
  /-- Command count and total encoded byte limits for drain steps. -/
  drain : Producer.CommandBytes.BatchBounds

/-- Select the `BatchBounds` for `CallClass.input` or `CallClass.drain`. -/
def Profile.bounds (profile : Profile) : CallClass → Producer.CommandBytes.BatchBounds
  | .input => profile.input
  | .drain => profile.drain

/-- Failure returned when encoding an outbound command batch against `BatchBounds`. -/
inductive BatchFailure (ε : Type) where
  /-- Command count exceeded `BatchBounds.maxCount` (wire reject `commandTooMany`). -/
  | tooMany
  /-- Command encoder returned `error` at 0-based `index`. -/
  | command (index : Nat) (error : ε)
  /-- Sum of encoded command bytes exceeded `BatchBounds.maxTotalBytes` (wire reject `commandTotalTooLarge`). -/
  | totalTooLarge
  deriving Repr, DecidableEq

/-- One traversal derives all ordered batches from the common command image. -/
def encodeItems (image : C → Except ε Bytes) (cap index used : Nat) :
    List C → Except (BatchFailure ε) (List Bytes)
  | [] => .ok []
  | term::terms => do
      let bytes ← (image term).mapError (BatchFailure.command index)
      if used + bytes.length > cap then .error .totalTooLarge else do
        let rest ← encodeItems image cap (index+1) (used+bytes.length) terms
        pure (bytes::rest)

/-- Encode `terms` using `image`, failing with `.tooMany` if `terms.length > bounds.maxCount`
    or `.totalTooLarge` if total encoded bytes exceed `bounds.maxTotalBytes`. -/
def encodeBatch (image : C → Except ε Bytes)
    (bounds : Producer.CommandBytes.BatchBounds) (terms : List C) :
    Except (BatchFailure ε) (List Bytes) :=
  if terms.length > bounds.maxCount then .error .tooMany
  else encodeItems image bounds.maxTotalBytes 0 0 terms

namespace Spec
/-- Reason an input was consumed without committing new state. -/
inductive ConsumedCause where
  /-- Input was explicitly denied/ignored by the application handler. -/
  | denied
  /-- No handler was bound for the input. -/
  | noHandler
  deriving Repr, DecidableEq
end Spec

/-- Trusted static operations. No correctness or retained-data laws are assumed. -/
structure Spec (D Message Metadata Refusal CommandError InboundError E F C : Type) where
  producer : Interface D E F C Message Metadata Refusal
  unready : Readiness → Refusal
  emptyDrain : Refusal
  consumedCause : Metadata → Spec.ConsumedCause
  commandImage : Host.Protocol.CommandId → C → Except CommandError Bytes
  decodeNamed : Nat → Bytes → Except InboundError Message
  fuel : Nat
  profile : Profile
  mode : Mode
  appCommit : D → AppCommit
  descriptor : Bytes

theorem encodeItems_map (image : B → Except ε Bytes) (f : A → B)
    (cap index used : Nat) (terms : List A) :
    encodeItems image cap index used (terms.map f) =
      encodeItems (fun term => image (f term)) cap index used terms := by
  induction terms generalizing index used with
  | nil => rfl
  | cons term terms ih => simp only [List.map_cons, encodeItems, ih]

theorem encodeBatch_map (image : B → Except ε Bytes) (f : A → B)
    (bounds : Producer.CommandBytes.BatchBounds) (terms : List A) :
    encodeBatch image bounds (terms.map f) =
      encodeBatch (fun term => image (f term)) bounds terms := by
  simp only [encodeBatch, List.length_map, encodeItems_map]

/-- Assign once using the commit actually earned by stageCommit. -/
def assignedTerms (commit : Host.Protocol.CommitId) (terms : List C) :
    List (Host.Protocol.CommandId × C) :=
  terms.zipIdx.map fun (term,index) => (⟨commit,index⟩,term)

@[simp] theorem assignedTerms_length (commit : Host.Protocol.CommitId) (terms : List C) :
    (assignedTerms commit terms).length = terms.length := by simp [assignedTerms]

@[simp] theorem assignedTerms_values (commit : Host.Protocol.CommitId) (terms : List C) :
    (assignedTerms commit terms).map Prod.snd = terms := by
  simp only [assignedTerms,List.map_map,Function.comp_def]
  exact List.zipIdx_map_fst 0 terms

/-- ID-independent applications keep their exact prior command payload bytes. -/
theorem encodeBatch_ignore_id (image : C → Except ε Bytes)
    (bounds : Producer.CommandBytes.BatchBounds) (commit : Host.Protocol.CommitId) (terms : List C) :
    encodeBatch (fun pair : Host.Protocol.CommandId × C => image pair.2) bounds
      (assignedTerms commit terms) = encodeBatch image bounds terms := by
  rw [← encodeBatch_map image Prod.snd, assignedTerms_values]

/-- Apply `spec.commandImage` to a `(CommandId, C)` pair assigned by `assignedTerms`. -/
def Spec.assignedImage (spec : Spec D Msg Meta Ref CE IE E F C)
    (term : Host.Protocol.CommandId × C) : Except CE Bytes :=
  spec.commandImage term.1 term.2

/-- Encode outbound commands for `kind` (`CallClass.input` or `CallClass.drain`) under `spec.profile`. -/
def Spec.batch (spec : Spec D Msg Meta Ref CE IE E F C) (kind : CallClass)
    (commit : Host.Protocol.CommitId) (terms : List C) :=
  encodeBatch spec.assignedImage (spec.profile.bounds kind) (assignedTerms commit terms)
end Lakeport.Web.Session2
