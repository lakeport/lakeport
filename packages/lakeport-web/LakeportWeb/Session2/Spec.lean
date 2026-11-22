import LakeportHost.Protocol
import Lakeport.Producer.Neutral
import Lakeport.Producer.CommandBytes.Batch
namespace Lakeport.Web.Session2
open ProducerNeutral DataCodec Signals

structure AppCommit where
  value : Nat
  deriving Repr, DecidableEq
inductive Mode where
  | publicOnly | coordinator
  deriving Repr, DecidableEq
inductive CallClass where
  | input | drain
  deriving Repr, DecidableEq
structure Profile where
  input : Producer.CommandBytes.BatchBounds
  drain : Producer.CommandBytes.BatchBounds

def Profile.bounds (profile : Profile) : CallClass → Producer.CommandBytes.BatchBounds
  | .input => profile.input
  | .drain => profile.drain

inductive BatchFailure (ε : Type) where
  | tooMany | command (index : Nat) (error : ε) | totalTooLarge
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

def encodeBatch (image : C → Except ε Bytes)
    (bounds : Producer.CommandBytes.BatchBounds) (terms : List C) :
    Except (BatchFailure ε) (List Bytes) :=
  if terms.length > bounds.maxCount then .error .tooMany
  else encodeItems image bounds.maxTotalBytes 0 0 terms

namespace Spec
inductive ConsumedCause where
  | denied | noHandler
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

def Spec.assignedImage (spec : Spec D Msg Meta Ref CE IE E F C)
    (term : Host.Protocol.CommandId × C) : Except CE Bytes :=
  spec.commandImage term.1 term.2

def Spec.batch (spec : Spec D Msg Meta Ref CE IE E F C) (kind : CallClass)
    (commit : Host.Protocol.CommitId) (terms : List C) :=
  encodeBatch spec.assignedImage (spec.profile.bounds kind) (assignedTerms commit terms)
end Lakeport.Web.Session2
