import LakeportWeb.Session2.Spec
import Lakeport.Producer.AppAdapter
import Lakeport.Producer.CommandBytes
namespace Lakeport.Web.Session2.App
open Lakeport.App Signals DataCodec Producer

inductive InboundError where
  | codec (error : DataCodec.Error)
  | wrongModuleEpoch
  deriving Repr, DecidableEq
inductive MountError where
  | command (error : CommandBytes.MountError)
  | descriptor (error : DataCodec.Error)
  deriving Repr, DecidableEq

def decodeNamed (s : Schema) (limits : Limits) (id : Nat) (bytes : Bytes) :
    Except InboundError AppAdapter.Message := do
  let payload ← (decodePayload limits bytes).mapError InboundError.codec
  if payload.moduleEpoch ≠ s.moduleEpoch.value then .error .wrongModuleEpoch
  else .ok (.named id payload.code payload.term)

def unready : ProducerNeutral.Readiness → Producer.Refusal
  | .acceptExternal => .deferred
  | .drainObserver => .busy
  | .halted => .halted

abbrev AppSpec (s : Schema) (plan : RuntimePlan s) :=
  Spec (Aggregate plan) AppAdapter.Message AppAdapter.Metadata Producer.Refusal
    CommandBytes.EncodeError InboundError Term Term Term

/-- Static concrete operations built from an actually checked mount. -/
def specification (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes)
    (profile : Profile) (fuel : Nat) (mode : Mode) : AppSpec s plan where
  producer := AppAdapter.interface s plan companion
  unready := unready
  emptyDrain := .deferred
  consumedCause := fun _ => .denied
  commandImage := fun _ => CommandBytes.encodeCommand mounted
  decodeNamed := decodeNamed s mounted.limits
  fuel := fuel
  profile := profile
  mode := mode
  appCommit := fun domain => ⟨domain.commitId.value⟩
  descriptor := descriptor

/-- Mount earns command schema/minimal envelope checks and descriptor encoding.
    It does not establish grants or registry identity. -/
def mount (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (commandLimits descriptorLimits : Limits) (profile : Profile) (fuel : Nat) (mode : Mode) :
    Except MountError (AppSpec s plan) := do
  let mounted ← (CommandBytes.mount s commandLimits).mapError MountError.command
  let descriptor ← (CommandBytes.encodeDescriptor descriptorLimits
    (CommandBytes.configurationOf s mounted.limits)).mapError MountError.descriptor
  pure (specification s plan companion mounted descriptor profile fuel mode)

def liftBatchError : CommandBytes.BatchError → BatchFailure CommandBytes.EncodeError
  | .tooMany => .tooMany
  | .command index error => .command index error
  | .totalTooLarge => .totalTooLarge

theorem items_correspondence (mounted : CommandBytes.Mounted s)
    (cap index used : Nat) (terms : List Term) :
    Session2.encodeItems (CommandBytes.encodeCommand mounted) cap index used terms =
      (CommandBytes.encodeItems mounted cap index used terms).mapError liftBatchError := by
  induction terms generalizing index used with
  | nil => rfl
  | cons term terms ih =>
      simp only [Session2.encodeItems, CommandBytes.encodeItems]
      cases command : CommandBytes.encodeCommand mounted term with
      | error error => simp [command, Except.mapError, Except.bind, liftBatchError]
      | ok bytes =>
          change (if used + bytes.length > cap then Except.error .totalTooLarge
            else (do
              let rest ← Session2.encodeItems (CommandBytes.encodeCommand mounted)
                cap (index+1) (used+bytes.length) terms
              pure (bytes::rest))) =
            (if used + bytes.length > cap then Except.error (ε := CommandBytes.BatchError) .totalTooLarge
            else (do
              let rest ← CommandBytes.encodeItems mounted cap (index+1) (used+bytes.length) terms
              pure (bytes::rest))).mapError liftBatchError
          by_cases exceeds : used + bytes.length > cap
          · simp [exceeds, Except.mapError, liftBatchError]
          · simp only [if_neg exceeds]
            rw [ih]
            cases CommandBytes.encodeItems mounted cap (index+1) (used+bytes.length) terms <;> rfl

theorem batch_correspondence (mounted : CommandBytes.Mounted s)
    (bounds : CommandBytes.BatchBounds) (terms : List Term) :
    Session2.encodeBatch (CommandBytes.encodeCommand mounted) bounds terms =
      (CommandBytes.encodeBatch mounted bounds terms).mapError liftBatchError := by
  unfold Session2.encodeBatch CommandBytes.encodeBatch
  by_cases exceeds : terms.length > bounds.maxCount
  · simp [exceeds, Except.mapError, liftBatchError]
  · simp only [if_neg exceeds]
    exact items_correspondence mounted bounds.maxTotalBytes 0 0 terms
/-- The concrete application intentionally ignores assigned host IDs in its
    payload; assigned envelopes remain owned by Session2. -/
theorem specification_batch (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile)
    (fuel : Nat) (mode : Mode) (kind : CallClass) (commit : Host.Protocol.CommitId)
    (terms : List Term) :
    (specification s plan companion mounted descriptor profile fuel mode).batch kind commit terms =
      (CommandBytes.encodeBatch mounted (profile.bounds kind) terms).mapError liftBatchError := by
  change Session2.encodeBatch (fun pair : Host.Protocol.CommandId × Term =>
      CommandBytes.encodeCommand mounted pair.2) (profile.bounds kind) (assignedTerms commit terms) = _
  rw [encodeBatch_ignore_id]
  exact batch_correspondence mounted (profile.bounds kind) terms

end Lakeport.Web.Session2.App
