import LakeportWeb.Entry2.AppComposition
import LakeportWeb.Wire2.ReplySemanticDecode
import LakeportWeb.Entry2.PublishedLaws
import LakeportWeb.Entry2.EmptyLaws
import Entry2LegacyLaws
import FirstPath
namespace EntryWitnesses
open Lakeport Lakeport.Web Lakeport.Web.Entry2 Lakeport.Web.Wire2 Lakeport.Host Lakeport.Host.Renderer
open Lakeport.Web.Session2
def maximum : Caps := ⟨2147483647,2147483647⟩
def raw_initialize : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,7,36,0,0,5,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
def raw_boot_ack : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,1,36,0,0,7,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
def raw_two_requests : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,11,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,10,0,0,0,14,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
def raw_increment : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,11,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,7,0,0,0,14,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
def raw_matching_ack : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,1,36,0,0,7,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,3,0,0,0,0,0,0,0,2,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]
def raw_empty_drain : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,5,36,0,0,5,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
def raw_retire : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,6,36,0,0,5,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
def raw_malformed_named : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,8,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,7,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]
def raw_payload_invalid_click : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,2,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0,88,0,0,0,0]
def raw_malformed_named_await_ack : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,8,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]
def raw_payload_invalid_click_wrong_epoch : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,92,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,2,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0,88,0,0,0,0]
def raw_payload_invalid_click_wrong_sequence : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,3,0,0,0,0,0,0,0,2,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0,88,0,0,0,0]
def raw_invalid_kind : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,2,0,0,0,1,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]
def raw_wrong_schema_and_empty_records : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,1,0,0,0,0,0,0,0]
def raw_truncated : Wire.Raw.Bytes := [1]
def raw_legacy_id0_wrong_code : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,23,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,64,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,6,2,2,8,3,1,0,0,0,23,8,3,1,0,0,0,29,8,3,1,0,0,0,31,8,3,1,0,0,0,37,8,3,1,0,0,0,41,3,1,0,0,0,43,0,0,0,0,0,0,0,0]
def raw_legacy_id1_wrong_code : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,21,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,1,0,0,0,55,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,2,8,3,1,0,0,0,7,8,3,1,0,0,0,11,8,3,1,0,0,0,13,8,3,1,0,0,0,17,3,1,0,0,0,19,0,0,0,0,0,0,0,0,0]
def raw_legacy_unknown_id : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,21,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,2,0,0,0,55,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,2,8,3,1,0,0,0,7,8,3,1,0,0,0,11,8,3,1,0,0,0,13,8,3,1,0,0,0,17,3,1,0,0,0,19,0,0,0,0,0,0,0,0,0]
def raw_legacy_id0_malformed : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,14,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,26,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,2,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
def raw_legacy_id1_malformed : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,14,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,1,0,0,0,28,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,6,2,2,3,0,0,0,0,0,0,0,0,0,0,0,0]
def raw_legacy_code_before_shape : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,14,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,28,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,6,2,2,3,0,0,0,0,0,0,0,0,0,0,0,0]
def raw_legacy_epoch_before_unknown_id : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,21,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,7,0,0,0,56,0,0,0,76,80,68,84,1,0,0,0,1,0,0,0,1,6,2,6,2,6,2,6,2,2,8,3,1,0,0,0,7,8,3,1,0,0,0,11,8,3,1,0,0,0,13,8,3,1,0,0,0,17,3,1,0,0,0,19,0,0,0,0,0,0,0,0]
def raw_legacy_codec_before_id : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,8,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,7,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]
def raw_legacy_denied : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,21,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,54,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,2,8,3,2,0,0,0,231,3,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,3,1,0,0,0,7,0,0,0,0,0,0,0,0,0,0]
def raw_legacy_noHandler : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,23,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,1,0,0,0,62,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,6,2,2,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,8,3,1,0,0,0,1,3,1,0,0,0,7,0,0,0,0,0,0,0,0,0,0]
def raw_legacy_observation : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,1,0,0,0,6,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]
def raw_legacy_observation_wrong_generation : Wire.Raw.Bytes := [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]

/-- Finite retained-data projection; no whole-State equality or proof-field comparison. -/
def sameReadyFields [Repr E] [Repr F] [Repr C] (spec : Spec D Msg Meta Ref CE IE E F C) (sameDomain : D → D → Bool)
    (old next : Ready spec) : Bool :=
  sameDomain old.machine.domain next.machine.domain &&
  reprStr old.machine.replica.replica.committed.tree == reprStr next.machine.replica.replica.committed.tree &&
  old.machine.replica.replica.lastValueWriteGen == next.machine.replica.replica.lastValueWriteGen &&
  reprStr old.machine.replica.replica.mounted == reprStr next.machine.replica.replica.mounted &&
  reprStr old.machine.replica.replica.allocation == reprStr next.machine.replica.replica.allocation &&
  reprStr old.machine.replica.replica.textRecords == reprStr next.machine.replica.replica.textRecords &&
  old.machine.epoch == next.machine.epoch && old.machine.commitId == next.machine.commitId &&
  old.machine.generation == next.machine.generation && decide (old.machine.phase = next.machine.phase) &&
  reprStr old.machine.held == reprStr next.machine.held && old.machine.nextTransportSeq == next.machine.nextTransportSeq &&
  old.machine.releasedThrough == next.machine.releasedThrough && old.machine.remountAttempted == next.machine.remountAttempted &&
  reprStr old.machine.undispatched == reprStr next.machine.undispatched && old.genesisAppCommit.value == next.genesisAppCommit.value

def sameStateFields [Repr E] [Repr F] [Repr C] (spec : Spec D Msg Meta Ref CE IE E F C) (sameDomain : D → D → Bool)
    (old next : State spec) : Bool :=
  match old,next with
  | .ready a,.ready b => sameReadyFields spec sameDomain a b
  | .pending a,.pending b => a.epoch == b.epoch && a.capacity == b.capacity && sameDomain a.genesis b.genesis
  | _,_ => false

def status : Result spec → Nat
  | .preflight => 0 | .undecoded .. => 1 | .refused .. => 2 | .installed .. => 3
  | .terminal (.fault _) => 4 | .terminal (.encoder _) => 5
  | .terminal (.rejectionMapping ..) => 6 | .terminal (.requestMapping _) => 7

def coreKind (prior : State spec) (value : Result spec) : Nat :=
  match value.core prior with
  | none => 0 | some (.preflight _) => 1 | some (.installed _) => 2
  | some (.rejected ..) => 3 | some (.internalFault ..) => 4

def capacityCore (prior : State spec) (value : Result spec) (p h : Nat) : Bool :=
  match value.core prior with
  | some (.rejected _ (.capacity actualP actualH)) => actualP == p && actualH == h
  | _ => false

def check [Repr E] [Repr F] [Repr C] (spec : Spec D Msg Meta Ref CE IE E F C) (sameDomain : D → D → Bool)
    (prior : State spec) (value : Result spec) (expectedStatus expectedCore : Nat)
    (verdict : Option EncodeVerdict) (publicBytes heldBytes : Wire.Raw.Bytes)
    (capacity : Option (Nat × Nat) := none) : Bool :=
  status value == expectedStatus && coreKind prior value == expectedCore &&
  decide (value.verdict = verdict) && decide (value.outputs.publicBytes = publicBytes) &&
  decide (value.outputs.heldBytes = heldBytes) &&
  (if expectedStatus == 3 then true else sameStateFields spec sameDomain prior (value.state prior)) &&
  (match capacity with | none => true | some (p,h) => capacityCore prior value p h) &&
  (match value with
   | .installed .. => match Reply2.decode value.outputs.publicBytes with
     | .ok checked => checked.fields.valid
     | .error _ => false
   | _ => true)

def bootState (adapter : Adapter Meta Ref CE IE) (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec) : State spec :=
  (enter adapter spec initial raw_initialize maximum).state initial

def idleState (adapter : Adapter Meta Ref CE IE) (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec) : State spec :=
  let boot := bootState adapter spec initial
  (enter adapter spec boot raw_boot_ack maximum).state boot

def committedState (spec : FirstPath.TestSpec) (initial : State spec) : State spec :=
  let idle := idleState appAdapter spec initial
  (enter appAdapter spec idle raw_two_requests maximum).state idle

def retiredState (spec : FirstPath.TestSpec) (initial : State spec) : State spec :=
  let idle := idleState appAdapter spec initial
  (enter appAdapter spec idle raw_retire maximum).state idle

def appSame (old next : Lakeport.App.Aggregate (AppEvidence.plan 0)) : Bool := AppEvidence.sameAggregate old next

def legacySame (old next : LegacyDifferential.Domain) : Bool :=
  reprStr old.value == reprStr next.value && reprStr old.mapped.tree == reprStr next.mapped.tree && old.transactions == next.transactions

/-- Generic defensive static maps; not evidence for concrete App/Legacy mapper correctness. -/
def invalidMetadata : Adapter Lakeport.Producer.AppAdapter.Metadata Lakeport.Producer.Refusal
    Lakeport.Producer.CommandBytes.EncodeError App.InboundError :=
  {appAdapter with metadata := fun _ => .error .invalidSnapshot}
def invalidRejection : Adapter Lakeport.Producer.AppAdapter.Metadata Lakeport.Producer.Refusal
    Lakeport.Producer.CommandBytes.EncodeError App.InboundError :=
  {appAdapter with rejection := fun _ => .error .invalidSnapshot}

def case_0 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := initial
  let value := enter appAdapter spec prior raw_truncated ⟨55,0⟩
  check spec appSame prior value 0 1 (some (.preflight)) [] [] (none)
def case_1 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := initial
  let value := enter appAdapter spec prior raw_truncated ⟨2147483648,0⟩
  check spec appSame prior value 0 1 (some (.preflight)) [] [] (none)
def case_2 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := initial
  let value := enter appAdapter spec prior raw_truncated ⟨56,2147483648⟩
  check spec appSame prior value 0 1 (some (.preflight)) [] [] (none)
def case_3 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := initial
  let value := enter appAdapter spec prior raw_truncated ⟨4294967295,4294967295⟩
  check spec appSame prior value 0 1 (some (.preflight)) [] [] (none)
def case_4 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := initial
  let value := enter appAdapter spec prior raw_truncated ⟨56,0⟩
  check spec appSame prior value 1 0 (none) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none)
def case_5 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := initial
  let value := enter appAdapter spec prior raw_wrong_schema_and_empty_records ⟨56,0⟩
  check spec appSame prior value 1 0 (none) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none)
def case_6 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := retiredState spec initial
  let value := enter appAdapter spec prior raw_invalid_kind ⟨56,0⟩
  check spec appSame prior value 1 0 (none) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none)
def case_7 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := retiredState spec initial
  let value := enter appAdapter spec prior raw_payload_invalid_click ⟨56,0⟩
  check spec appSame prior value 2 3 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none)
def case_8 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_payload_invalid_click_wrong_epoch ⟨56,0⟩
  check spec appSame prior value 2 3 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none)
def case_9 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_payload_invalid_click_wrong_sequence ⟨56,0⟩
  check spec appSame prior value 2 3 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none)
def case_10 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_payload_invalid_click ⟨56,0⟩
  check spec appSame prior value 2 3 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none)
def case_11 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := bootState appAdapter spec initial
  let value := enter appAdapter spec prior raw_malformed_named_await_ack ⟨56,0⟩
  check spec appSame prior value 2 3 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none)
def case_12 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_empty_drain ⟨56,0⟩
  check spec appSame prior value 2 3 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none)
def case_13 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := committedState spec initial
  let value := enter appAdapter spec prior raw_matching_ack ⟨264,0⟩
  check spec appSame prior value 3 2 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,2,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,1,0,0,0,4,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,1,0,0,0,0,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,1,0,0,0,1,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0,0,0,0,0,0,0,0,0] [] (none) && (match value with | .installed next _ => decide (next.outcome = (.presented 1)) && decide (next.next.machine.phase = (.idle)) && next.next.machine.generation == 2 && next.next.machine.commitId == 1 && next.next.machine.nextTransportSeq == 4 && next.next.machine.releasedThrough == 1 && next.next.machine.epoch == FirstPath.host.toCore && next.next.machine.replica.replica.lastValueWriteGen == 0 && next.next.genesisAppCommit.value == 0 && next.ops.length == 0 && decide (next.inputConsumed = false) && decide (next.readiness = (.acceptExternal)) && next.next.machine.domain.staged.canonical.decoded.counter.count == 0 && decide (next.next.machine.domain.staged.canonical.decoded.pending = true) && next.next.machine.domain.staged.canonical.decoded.serial == 2 && next.next.machine.domain.commitId.value == 1 && next.next.machine.held.isNone && decide (next.presented.map (fun image => (image.id.commitId,image.id.index)) = [(1,0),(1,1)]) && decide (next.presented.map (fun image => image.bytes) = [[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0],[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0]]) && next.app.isNone && next.snapshot.isNone | _ => false)
def case_14 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := committedState spec initial
  let value := enter appAdapter spec prior raw_matching_ack ⟨263,0⟩
  check spec appSame prior value 2 3 (some (.capacity 264 0)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,8,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (some (264,0))
def case_15 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := committedState spec initial
  let failed := enter appAdapter spec prior raw_matching_ack ⟨263,0⟩
  let retryPrior := failed.state prior
  let value := enter appAdapter spec retryPrior raw_matching_ack ⟨264,0⟩
  check spec appSame prior failed 2 3 (some (.capacity 264 0)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,8,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (some (264,0)) && sameStateFields spec appSame prior retryPrior && check spec appSame prior value 3 2 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,2,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,1,0,0,0,4,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,1,0,0,0,0,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,1,0,0,0,1,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0,0,0,0,0,0,0,0,0] [] (none) && (match value with | .installed next _ => decide (next.outcome = (.presented 1)) && decide (next.next.machine.phase = (.idle)) && next.next.machine.generation == 2 && next.next.machine.commitId == 1 && next.next.machine.nextTransportSeq == 4 && next.next.machine.releasedThrough == 1 && next.next.machine.epoch == FirstPath.host.toCore && next.next.machine.replica.replica.lastValueWriteGen == 0 && next.next.genesisAppCommit.value == 0 && next.ops.length == 0 && decide (next.inputConsumed = false) && decide (next.readiness = (.acceptExternal)) && next.next.machine.domain.staged.canonical.decoded.counter.count == 0 && decide (next.next.machine.domain.staged.canonical.decoded.pending = true) && next.next.machine.domain.staged.canonical.decoded.serial == 2 && next.next.machine.domain.commitId.value == 1 && next.next.machine.held.isNone && decide (next.presented.map (fun image => (image.id.commitId,image.id.index)) = [(1,0),(1,1)]) && decide (next.presented.map (fun image => image.bytes) = [[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0],[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0]]) && next.app.isNone && next.snapshot.isNone | _ => false)
def case_16 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_retire ⟨104,0⟩
  check spec appSame prior value 3 2 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,4,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,3,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none) && (match value with | .installed next _ => decide (next.outcome = (.retired)) && decide (next.next.machine.phase = (.retired)) && next.next.machine.generation == 1 && next.next.machine.commitId == 0 && next.next.machine.nextTransportSeq == 3 && next.next.machine.releasedThrough == 0 && next.next.machine.epoch == FirstPath.host.toCore && next.next.machine.replica.replica.lastValueWriteGen == 0 && next.next.genesisAppCommit.value == 0 && next.ops.length == 0 && decide (next.inputConsumed = false) && decide (next.readiness = (.acceptExternal)) && next.next.machine.domain.staged.canonical.decoded.counter.count == 0 && decide (next.next.machine.domain.staged.canonical.decoded.pending = false) && next.next.machine.domain.staged.canonical.decoded.serial == 0 && next.next.machine.domain.commitId.value == 0 && next.next.machine.held.isNone && decide (next.presented.map (fun image => (image.id.commitId,image.id.index)) = []) && decide (next.presented.map (fun image => image.bytes) = []) && next.app.isNone && next.snapshot.isNone | _ => false)
def case_17 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_retire ⟨103,0⟩
  check spec appSame prior value 2 3 (some (.capacity 104 0)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,104,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (some (104,0))
def case_18 : Bool := FirstPath.withSession .publicOnly fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_increment ⟨2147483647,0⟩
  check spec appSame prior value 3 2 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,1,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,22,38,0,0,1,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,49,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none) && (match value with | .installed next _ => decide (next.outcome = (.committed 1)) && decide (next.next.machine.phase = (.awaitAck 2)) && next.next.machine.generation == 2 && next.next.machine.commitId == 1 && next.next.machine.nextTransportSeq == 3 && next.next.machine.releasedThrough == 0 && next.next.machine.epoch == FirstPath.host.toCore && next.next.machine.replica.replica.lastValueWriteGen == 0 && next.next.genesisAppCommit.value == 0 && next.ops.length == 1 && decide (next.inputConsumed = true) && decide (next.readiness = (.acceptExternal)) && next.next.machine.domain.staged.canonical.decoded.counter.count == 1 && decide (next.next.machine.domain.staged.canonical.decoded.pending = false) && next.next.machine.domain.staged.canonical.decoded.serial == 0 && next.next.machine.domain.commitId.value == 1 && (match next.next.machine.held with | none => false | some held => held.commitId == 1 && held.commands.length == 0 && (match (assignedTerms held.commitId held.commands).mapM spec.assignedImage with | .error _ => false | .ok bytes => decide (bytes = []))) && decide (next.presented.map (fun image => (image.id.commitId,image.id.index)) = []) && decide (next.presented.map (fun image => image.bytes) = []) && (match next.app with | some metadata => metadata.disposition == .external && metadata.diagnostic.isNone | none => false) && next.snapshot.isNone | _ => false)
def case_19 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_increment ⟨2147483647,68⟩
  check spec appSame prior value 3 2 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,1,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,22,38,0,0,1,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,49,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] (none) && (match value with | .installed next _ => decide (next.outcome = (.committed 1)) && decide (next.next.machine.phase = (.awaitAck 2)) && next.next.machine.generation == 2 && next.next.machine.commitId == 1 && next.next.machine.nextTransportSeq == 3 && next.next.machine.releasedThrough == 0 && next.next.machine.epoch == FirstPath.host.toCore && next.next.machine.replica.replica.lastValueWriteGen == 0 && next.next.genesisAppCommit.value == 0 && next.ops.length == 1 && decide (next.inputConsumed = true) && decide (next.readiness = (.acceptExternal)) && next.next.machine.domain.staged.canonical.decoded.counter.count == 1 && decide (next.next.machine.domain.staged.canonical.decoded.pending = false) && next.next.machine.domain.staged.canonical.decoded.serial == 0 && next.next.machine.domain.commitId.value == 1 && (match next.next.machine.held with | none => false | some held => held.commitId == 1 && held.commands.length == 0 && (match (assignedTerms held.commitId held.commands).mapM spec.assignedImage with | .error _ => false | .ok bytes => decide (bytes = []))) && decide (next.presented.map (fun image => (image.id.commitId,image.id.index)) = []) && decide (next.presented.map (fun image => image.bytes) = []) && (match next.app with | some metadata => metadata.disposition == .external && metadata.diagnostic.isNone | none => false) && (match next.snapshot with | none => false | some snapshot => snapshot.binding.hostEpoch == FirstPath.host && snapshot.binding.requestSeq == 2 && snapshot.binding.generation == 2 && snapshot.binding.presentationCommit == 1 && snapshot.binding.appCommit.value == 1 && snapshot.binding.count == 0 && snapshot.binding.imageBytes == 0 && decide (snapshot.images = [])) | _ => false)
def case_20 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_two_requests ⟨2147483647,212⟩
  check spec appSame prior value 3 2 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,1,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,22,38,0,0,1,0,0,0,20,0,0,0,1,0,0,0,7,0,0,0,80,101,110,100,105,110,103,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,39,0,0,9,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,2,0,0,0,104,0,0,0,0,0,0,0,0,0,0,0,1,39,0,0,14,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0,1,39,0,0,14,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0,0,0,0,0,0,0,0,0] (none) && (match value with | .installed next _ => decide (next.outcome = (.committed 1)) && decide (next.next.machine.phase = (.awaitAck 2)) && next.next.machine.generation == 2 && next.next.machine.commitId == 1 && next.next.machine.nextTransportSeq == 3 && next.next.machine.releasedThrough == 0 && next.next.machine.epoch == FirstPath.host.toCore && next.next.machine.replica.replica.lastValueWriteGen == 0 && next.next.genesisAppCommit.value == 0 && next.ops.length == 1 && decide (next.inputConsumed = true) && decide (next.readiness = (.acceptExternal)) && next.next.machine.domain.staged.canonical.decoded.counter.count == 0 && decide (next.next.machine.domain.staged.canonical.decoded.pending = true) && next.next.machine.domain.staged.canonical.decoded.serial == 2 && next.next.machine.domain.commitId.value == 1 && (match next.next.machine.held with | none => false | some held => held.commitId == 1 && held.commands.length == 2 && (match (assignedTerms held.commitId held.commands).mapM spec.assignedImage with | .error _ => false | .ok bytes => decide (bytes = [[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0],[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0]]))) && decide (next.presented.map (fun image => (image.id.commitId,image.id.index)) = []) && decide (next.presented.map (fun image => image.bytes) = []) && (match next.app with | some metadata => metadata.disposition == .external && metadata.diagnostic.isNone | none => false) && (match next.snapshot with | none => false | some snapshot => snapshot.binding.hostEpoch == FirstPath.host && snapshot.binding.requestSeq == 2 && snapshot.binding.generation == 2 && snapshot.binding.presentationCommit == 1 && snapshot.binding.appCommit.value == 1 && snapshot.binding.count == 2 && snapshot.binding.imageBytes == 104 && decide (snapshot.images = [[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0],[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0]])) | _ => false)
def case_21 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_increment ⟨2147483647,67⟩
  check spec appSame prior value 2 3 (some (.capacity 205 68)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,205,0,0,0,68,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (some (205,68))
def case_22 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_two_requests ⟨2147483647,211⟩
  check spec appSame prior value 2 3 (some (.capacity 211 212)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,211,0,0,0,212,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (some (211,212))
def case_23 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := initial
  let value := enter appAdapter spec prior raw_initialize ⟨2543,0⟩
  check spec appSame prior value 3 2 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,43,0,0,0,0,38,0,0,18,0,0,0,3,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,26,38,0,0,1,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,87,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,0,0,0,0,3,0,0,0,0,8,6,0,0,0,0,8,2,8,16,1,0,0,0,1,0,0,0,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,26,38,0,0,1,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,87,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,0,0,0,0,3,0,0,0,0,8,6,0,0,0,0,8,2,8,16,1,0,0,0,1,0,0,0,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,16,38,0,0,1,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,48,0,0,0,0,26,38,0,0,1,0,0,0,3,0,0,0,0,0,0,0,1,0,0,0,102,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,1,0,0,0,1,0,8,6,9,0,0,0,73,110,99,114,101,109,101,110,116,8,2,8,16,1,0,0,0,1,1,0,0,0,1,8,3,0,0,0,0,8,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,16,38,0,0,1,0,0,0,4,0,0,0,1,0,0,0,9,0,0,0,73,110,99,114,101,109,101,110,116,0,0,0,0,26,38,0,0,1,0,0,0,5,0,0,0,0,0,0,0,1,0,0,0,87,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,0,0,0,0,3,0,0,0,0,8,6,0,0,0,0,8,2,8,16,1,0,0,0,1,0,0,0,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,26,38,0,0,1,0,0,0,6,0,0,0,0,0,0,0,1,0,0,0,123,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,1,0,0,0,2,8,6,0,0,0,0,8,0,8,14,6,8,0,0,0,82,101,113,117,105,114,101,100,8,6,0,0,0,0,8,3,0,0,0,0,0,8,6,4,0,0,0,78,97,109,101,8,2,8,16,1,0,0,0,1,0,0,0,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,26,38,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0,99,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,1,0,0,0,1,0,8,6,6,0,0,0,83,117,98,109,105,116,8,2,8,16,1,0,0,0,1,1,0,0,0,1,8,3,0,0,0,0,8,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,16,38,0,0,1,0,0,0,8,0,0,0,1,0,0,0,6,0,0,0,83,117,98,109,105,116,0,0,0,0,26,38,0,0,1,0,0,0,9,0,0,0,0,0,0,0,1,0,0,0,87,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,0,0,0,0,3,0,0,0,0,8,6,0,0,0,0,8,2,8,16,1,0,0,0,1,0,0,0,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,26,38,0,0,1,0,0,0,10,0,0,0,0,0,0,0,1,0,0,0,87,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,0,0,0,0,3,0,0,0,0,8,6,0,0,0,0,8,2,8,16,1,0,0,0,1,0,0,0,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,16,38,0,0,1,0,0,0,11,0,0,0,1,0,0,0,3,0,0,0,79,110,101,0,0,0,0,26,38,0,0,1,0,0,0,12,0,0,0,0,0,0,0,1,0,0,0,99,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,1,0,0,0,1,0,8,6,6,0,0,0,82,101,109,111,118,101,8,2,8,16,1,0,0,0,1,1,0,0,0,1,8,3,0,0,0,0,8,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,16,38,0,0,1,0,0,0,13,0,0,0,1,0,0,0,6,0,0,0,82,101,109,111,118,101,0,0,0,0,26,38,0,0,1,0,0,0,14,0,0,0,0,0,0,0,1,0,0,0,87,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,0,0,0,0,3,0,0,0,0,8,6,0,0,0,0,8,2,8,16,1,0,0,0,1,0,0,0,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,16,38,0,0,1,0,0,0,15,0,0,0,1,0,0,0,3,0,0,0,84,119,111,0,0,0,0,26,38,0,0,1,0,0,0,16,0,0,0,0,0,0,0,1,0,0,0,99,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,1,0,0,0,1,0,8,6,6,0,0,0,82,101,109,111,118,101,8,2,8,16,1,0,0,0,1,1,0,0,0,1,8,3,0,0,0,0,8,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,16,38,0,0,1,0,0,0,17,0,0,0,1,0,0,0,6,0,0,0,82,101,109,111,118,101,0,0,0,0,26,38,0,0,1,0,0,0,18,0,0,0,0,0,0,0,1,0,0,0,99,0,0,0,16,1,0,0,0,4,0,0,0,0,8,16,1,0,0,0,3,1,0,0,0,1,0,8,6,6,0,0,0,83,101,97,114,99,104,8,2,8,16,1,0,0,0,1,1,0,0,0,1,8,3,0,0,0,0,8,0,0,8,13,8,13,8,8,6,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,8,16,1,0,0,0,1,0,0,0,0,0,0,8,13,8,13,0,16,38,0,0,1,0,0,0,19,0,0,0,1,0,0,0,6,0,0,0,83,101,97,114,99,104,0,0,0,0,16,38,0,0,1,0,0,0,20,0,0,0,1,0,0,0,4,0,0,0,110,111,110,101,0,0,0,0,21,38,0,0,4,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,5,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,9,0,0,0,1,0,0,0,0,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,18,0,0,0,1,0,0,0,0,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,20,0,0,0,1,0,0,0,0,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,3,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,4,0,0,0,1,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,6,0,0,0,1,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,7,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,8,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,10,0,0,0,1,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,14,0,0,0,1,0,0,0,9,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,11,0,0,0,1,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,12,0,0,0,1,0,0,0,10,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,13,0,0,0,1,0,0,0,12,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,15,0,0,0,1,0,0,0,14,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,16,0,0,0,1,0,0,0,14,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,17,0,0,0,1,0,0,0,16,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,19,0,0,0,1,0,0,0,18,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,23,0,0,0,1,0,0,0,82,0,0,0,8,6,25,0,0,0,76,97,107,101,112,111,114,116,46,67,111,109,109,97,110,100,83,99,104,101,109,97,46,118,49,8,3,1,0,0,0,1,8,3,0,0,0,0,8,11,8,7,9,0,0,0,6,2,6,2,6,2,6,2,4,8,3,2,0,0,0,0,2,8,3,1,0,0,0,32,3,1,0,0,0,16,0,0,0,0,0,0,0,0,0,0] [] (none) && (match value with | .installed next _ => decide (next.outcome = (.remounting 1)) && decide (next.next.machine.phase = (.awaitRemountAck 1)) && next.next.machine.generation == 1 && next.next.machine.commitId == 0 && next.next.machine.nextTransportSeq == 1 && next.next.machine.releasedThrough == 0 && next.next.machine.epoch == FirstPath.host.toCore && next.next.machine.replica.replica.lastValueWriteGen == 0 && next.next.genesisAppCommit.value == 0 && next.ops.length == 41 && decide (next.inputConsumed = false) && decide (next.readiness = (.acceptExternal)) && next.next.machine.domain.staged.canonical.decoded.counter.count == 0 && decide (next.next.machine.domain.staged.canonical.decoded.pending = false) && next.next.machine.domain.staged.canonical.decoded.serial == 0 && next.next.machine.domain.commitId.value == 0 && next.next.machine.held.isNone && decide (next.presented.map (fun image => (image.id.commitId,image.id.index)) = []) && decide (next.presented.map (fun image => image.bytes) = []) && next.app.isNone && next.snapshot.isNone | _ => false)
def case_24 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := initial
  let value := enter appAdapter spec prior raw_initialize ⟨2542,0⟩
  check spec appSame prior value 2 3 (some (.capacity 2543 0)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,239,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (some (2543,0))
def case_25 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_two_requests ⟨211,212⟩
  check spec appSame prior value 3 2 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,1,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,22,38,0,0,1,0,0,0,20,0,0,0,1,0,0,0,7,0,0,0,80,101,110,100,105,110,103,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,39,0,0,9,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,2,0,0,0,104,0,0,0,0,0,0,0,0,0,0,0,1,39,0,0,14,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0,1,39,0,0,14,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0,0,0,0,0,0,0,0,0] (none) && (match value with | .installed next _ => decide (next.outcome = (.committed 1)) && decide (next.next.machine.phase = (.awaitAck 2)) && next.next.machine.generation == 2 && next.next.machine.commitId == 1 && next.next.machine.nextTransportSeq == 3 && next.next.machine.releasedThrough == 0 && next.next.machine.epoch == FirstPath.host.toCore && next.next.machine.replica.replica.lastValueWriteGen == 0 && next.next.genesisAppCommit.value == 0 && next.ops.length == 1 && decide (next.inputConsumed = true) && decide (next.readiness = (.acceptExternal)) && next.next.machine.domain.staged.canonical.decoded.counter.count == 0 && decide (next.next.machine.domain.staged.canonical.decoded.pending = true) && next.next.machine.domain.staged.canonical.decoded.serial == 2 && next.next.machine.domain.commitId.value == 1 && (match next.next.machine.held with | none => false | some held => held.commitId == 1 && held.commands.length == 2 && (match (assignedTerms held.commitId held.commands).mapM spec.assignedImage with | .error _ => false | .ok bytes => decide (bytes = [[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0],[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0]]))) && decide (next.presented.map (fun image => (image.id.commitId,image.id.index)) = []) && decide (next.presented.map (fun image => image.bytes) = []) && (match next.app with | some metadata => metadata.disposition == .external && metadata.diagnostic.isNone | none => false) && (match next.snapshot with | none => false | some snapshot => snapshot.binding.hostEpoch == FirstPath.host && snapshot.binding.requestSeq == 2 && snapshot.binding.generation == 2 && snapshot.binding.presentationCommit == 1 && snapshot.binding.appCommit.value == 1 && snapshot.binding.count == 2 && snapshot.binding.imageBytes == 104 && decide (snapshot.images = [[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0],[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0]])) | _ => false)
def case_26 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_two_requests ⟨210,212⟩
  check spec appSame prior value 2 3 (some (.capacity 211 212)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,211,0,0,0,212,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (some (211,212))
def case_27 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_two_requests ⟨211,211⟩
  check spec appSame prior value 2 3 (some (.capacity 211 212)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,211,0,0,0,212,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (some (211,212))
def case_28 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_two_requests ⟨210,211⟩
  check spec appSame prior value 2 3 (some (.capacity 211 212)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,211,0,0,0,212,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (some (211,212))
def case_29 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_increment ⟨205,68⟩
  check spec appSame prior value 3 2 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,1,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,22,38,0,0,1,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,49,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] (none) && (match value with | .installed next _ => decide (next.outcome = (.committed 1)) && decide (next.next.machine.phase = (.awaitAck 2)) && next.next.machine.generation == 2 && next.next.machine.commitId == 1 && next.next.machine.nextTransportSeq == 3 && next.next.machine.releasedThrough == 0 && next.next.machine.epoch == FirstPath.host.toCore && next.next.machine.replica.replica.lastValueWriteGen == 0 && next.next.genesisAppCommit.value == 0 && next.ops.length == 1 && decide (next.inputConsumed = true) && decide (next.readiness = (.acceptExternal)) && next.next.machine.domain.staged.canonical.decoded.counter.count == 1 && decide (next.next.machine.domain.staged.canonical.decoded.pending = false) && next.next.machine.domain.staged.canonical.decoded.serial == 0 && next.next.machine.domain.commitId.value == 1 && (match next.next.machine.held with | none => false | some held => held.commitId == 1 && held.commands.length == 0 && (match (assignedTerms held.commitId held.commands).mapM spec.assignedImage with | .error _ => false | .ok bytes => decide (bytes = []))) && decide (next.presented.map (fun image => (image.id.commitId,image.id.index)) = []) && decide (next.presented.map (fun image => image.bytes) = []) && (match next.app with | some metadata => metadata.disposition == .external && metadata.diagnostic.isNone | none => false) && (match next.snapshot with | none => false | some snapshot => snapshot.binding.hostEpoch == FirstPath.host && snapshot.binding.requestSeq == 2 && snapshot.binding.generation == 2 && snapshot.binding.presentationCommit == 1 && snapshot.binding.appCommit.value == 1 && snapshot.binding.count == 0 && snapshot.binding.imageBytes == 0 && decide (snapshot.images = [])) | _ => false)
def case_30 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_increment ⟨204,68⟩
  check spec appSame prior value 2 3 (some (.capacity 205 68)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,205,0,0,0,68,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (some (205,68))
def case_31 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_increment ⟨205,67⟩
  check spec appSame prior value 2 3 (some (.capacity 205 68)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,205,0,0,0,68,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (some (205,68))
def case_32 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_increment ⟨204,67⟩
  check spec appSame prior value 2 3 (some (.capacity 205 68)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,205,0,0,0,68,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (some (205,68))
def case_33 : Bool := FirstPath.withSession .publicOnly fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_two_requests ⟨211,0⟩
  check spec appSame prior value 3 2 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,1,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,22,38,0,0,1,0,0,0,20,0,0,0,1,0,0,0,7,0,0,0,80,101,110,100,105,110,103,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none) && (match value with | .installed next _ => decide (next.outcome = (.committed 1)) && decide (next.next.machine.phase = (.awaitAck 2)) && next.next.machine.generation == 2 && next.next.machine.commitId == 1 && next.next.machine.nextTransportSeq == 3 && next.next.machine.releasedThrough == 0 && next.next.machine.epoch == FirstPath.host.toCore && next.next.machine.replica.replica.lastValueWriteGen == 0 && next.next.genesisAppCommit.value == 0 && next.ops.length == 1 && decide (next.inputConsumed = true) && decide (next.readiness = (.acceptExternal)) && next.next.machine.domain.staged.canonical.decoded.counter.count == 0 && decide (next.next.machine.domain.staged.canonical.decoded.pending = true) && next.next.machine.domain.staged.canonical.decoded.serial == 2 && next.next.machine.domain.commitId.value == 1 && (match next.next.machine.held with | none => false | some held => held.commitId == 1 && held.commands.length == 2 && (match (assignedTerms held.commitId held.commands).mapM spec.assignedImage with | .error _ => false | .ok bytes => decide (bytes = [[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0],[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0]]))) && decide (next.presented.map (fun image => (image.id.commitId,image.id.index)) = []) && decide (next.presented.map (fun image => image.bytes) = []) && (match next.app with | some metadata => metadata.disposition == .external && metadata.diagnostic.isNone | none => false) && next.snapshot.isNone | _ => false)
def case_34 : Bool := FirstPath.withSession .publicOnly fun spec initial =>
  let prior := idleState appAdapter spec initial
  let value := enter appAdapter spec prior raw_two_requests ⟨210,0⟩
  check spec appSame prior value 2 3 (some (.capacity 211 0)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,211,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (some (211,0))
def case_35 : Bool := (match narrowNeeds ⟨104,4294967296⟩ with | .error .outOfRange => true | _ => false)
def case_36 : Bool := (match narrowNeeds ⟨2147483648,0⟩ with | .ok words => words.publicWord.toNat == 2147483648 && words.heldWord.toNat == 0 | _ => false)
def case_37 : Bool := (match narrowNeeds ⟨4294967295,0⟩ with | .ok words => words.publicWord.toNat == 4294967295 && words.heldWord.toNat == 0 | _ => false)
def case_38 : Bool := (match narrowNeeds ⟨4294967296,0⟩ with | .error .outOfRange => true | _ => false)
def case_39 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := bootState appAdapter spec initial
  match Session2.prepare spec initial (FirstPath.request 0 .initialize) with
  | .prepared boot =>
    let snapshot : Session2.Snapshot := ⟨⟨FirstPath.host,0,1,0,⟨0⟩,1,0⟩,[]⟩
    let candidate := {boot with snapshot := some snapshot, presented := [⟨⟨0,4294967296⟩,[]⟩]}
    let value := admit appAdapter spec (FirstPath.request 0 .initialize) candidate ⟨56,0⟩
    check spec appSame prior value 5 4 (some (.fault)) [] [] (none) && (match value with | .terminal (.encoder (.shape .invalidSnapshot)) => true | _ => false)
  | _ => false
def case_40 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := bootState appAdapter spec initial
  match Session2.prepare spec initial (FirstPath.request 0 .initialize) with
  | .prepared boot =>
    let snapshot : Session2.Snapshot := ⟨⟨FirstPath.host,0,1,0,⟨0⟩,1,0⟩,[]⟩
    let candidate := {boot with snapshot := some snapshot, presented := [⟨⟨0,4294967296⟩,[]⟩], outcome := .replyTooLarge}
    let value := admit appAdapter spec (FirstPath.request 0 .initialize) candidate ⟨56,0⟩
    check spec appSame prior value 5 4 (some (.fault)) [] [] (none) && (match value with | .terminal (.encoder (.shape .invalidOutcome)) => true | _ => false)
  | _ => false
def case_41 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := bootState appAdapter spec initial
  match Session2.prepare spec initial (FirstPath.request 0 .initialize) with
  | .prepared boot =>
    let candidate := {boot with app := some ⟨.external,none⟩}
    let value := admit invalidMetadata spec (FirstPath.request 0 .initialize) candidate ⟨56,0⟩
    check spec appSame prior value 5 4 (some (.fault)) [] [] (none) && (match value with | .terminal (.encoder (.projection .invalidSnapshot)) => true | _ => false)
  | _ => false
def case_42 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := bootState appAdapter spec initial
  match Session2.prepare spec initial (FirstPath.request 0 .initialize) with
  | .prepared boot =>
    let candidate := {boot with app := some ⟨.external,none⟩, presented := [⟨⟨0,4294967296⟩,[]⟩]}
    let value := admit invalidMetadata spec (FirstPath.request 0 .initialize) candidate ⟨56,0⟩
    check spec appSame prior value 2 3 (some (.resource .wireValueOutOfRange)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none) && (match value.core prior with | some (.rejected _ (.resource .wireValueOutOfRange)) => true | _ => false)
  | _ => false
def case_43 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := bootState appAdapter spec initial
  let value := finish appAdapter spec (FirstPath.request 0 .initialize) (.rejected (.capacity 4294967296 0)) ⟨56,0⟩
  check spec appSame prior value 2 3 (some (.capacity 4294967296 0)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none) && capacityCore prior value 4294967296 0
def case_44 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := bootState appAdapter spec initial
  let value := finish appAdapter spec (FirstPath.request 0 .initialize) (.rejected (.command (.command 4294967296 .notCommand))) ⟨56,0⟩
  check spec appSame prior value 2 3 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none) && (match value.core prior with | some (.rejected _ (.command (.command index .notCommand))) => index == 4294967296 | _ => false)
def case_45 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := bootState appAdapter spec initial
  let value := finish invalidRejection spec (FirstPath.request 0 .initialize) (.rejected (.resource .allocationExhausted)) ⟨56,0⟩
  check spec appSame prior value 6 3 (some (.ok)) [] [] (none) && (match value with | .terminal (.rejectionMapping (.resource .allocationExhausted) .invalidSnapshot) => true | _ => false) && (match value.core prior with | some (.rejected _ (.resource .allocationExhausted)) => true | _ => false)
def case_46 : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let prior := bootState appAdapter spec initial
  let value := finish appAdapter spec (FirstPath.request 0 .initialize) (.internalFault (.renderer .missingTarget)) ⟨56,0⟩
  check spec appSame prior value 4 4 (some (.ok)) [] [] (none) && (match value with | .terminal (.fault (.renderer .missingTarget)) => true | _ => false)
def case_47 : Bool := LegacyDifferential.withInitial FirstPath.host 256 fun _ spec _ initial =>
  let prior := idleState LegacyWire.Entry2Laws.adapter spec initial
  let value := enter LegacyWire.Entry2Laws.adapter spec prior raw_legacy_id0_wrong_code ⟨56,0⟩
  check spec legacySame prior value 2 3 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none)
def case_48 : Bool := LegacyDifferential.withInitial FirstPath.host 256 fun _ spec _ initial =>
  let prior := idleState LegacyWire.Entry2Laws.adapter spec initial
  let value := enter LegacyWire.Entry2Laws.adapter spec prior raw_legacy_id1_wrong_code ⟨56,0⟩
  check spec legacySame prior value 2 3 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none)
def case_49 : Bool := LegacyDifferential.withInitial FirstPath.host 256 fun _ spec _ initial =>
  let prior := idleState LegacyWire.Entry2Laws.adapter spec initial
  let value := enter LegacyWire.Entry2Laws.adapter spec prior raw_legacy_unknown_id ⟨56,0⟩
  check spec legacySame prior value 2 3 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none)
def case_50 : Bool := LegacyDifferential.withInitial FirstPath.host 256 fun _ spec _ initial =>
  let prior := idleState LegacyWire.Entry2Laws.adapter spec initial
  let value := enter LegacyWire.Entry2Laws.adapter spec prior raw_legacy_id0_malformed ⟨56,0⟩
  check spec legacySame prior value 2 3 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none)
def case_51 : Bool := LegacyDifferential.withInitial FirstPath.host 256 fun _ spec _ initial =>
  let prior := idleState LegacyWire.Entry2Laws.adapter spec initial
  let value := enter LegacyWire.Entry2Laws.adapter spec prior raw_legacy_id1_malformed ⟨56,0⟩
  check spec legacySame prior value 2 3 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none)
def case_52 : Bool := LegacyDifferential.withInitial FirstPath.host 256 fun _ spec _ initial =>
  let prior := idleState LegacyWire.Entry2Laws.adapter spec initial
  let value := enter LegacyWire.Entry2Laws.adapter spec prior raw_legacy_code_before_shape ⟨56,0⟩
  check spec legacySame prior value 2 3 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none)
def case_53 : Bool := LegacyDifferential.withInitial FirstPath.host 256 fun _ spec _ initial =>
  let prior := idleState LegacyWire.Entry2Laws.adapter spec initial
  let value := enter LegacyWire.Entry2Laws.adapter spec prior raw_legacy_epoch_before_unknown_id ⟨56,0⟩
  check spec legacySame prior value 2 3 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none)
def case_54 : Bool := LegacyDifferential.withInitial FirstPath.host 256 fun _ spec _ initial =>
  let prior := idleState LegacyWire.Entry2Laws.adapter spec initial
  let value := enter LegacyWire.Entry2Laws.adapter spec prior raw_legacy_codec_before_id ⟨56,0⟩
  check spec legacySame prior value 2 3 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none)
def case_55 : Bool := LegacyDifferential.withInitial FirstPath.host 256 fun _ spec _ initial =>
  let prior := idleState LegacyWire.Entry2Laws.adapter spec initial
  let value := enter LegacyWire.Entry2Laws.adapter spec prior raw_legacy_denied ⟨180,0⟩
  check spec legacySame prior value 3 2 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,0,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none) && (match value with | .installed next _ => decide (next.outcome = (.noCommit .denied)) && decide (next.next.machine.phase = (.idle)) && next.next.machine.generation == 1 && next.next.machine.commitId == 0 && next.next.machine.nextTransportSeq == 3 && next.next.machine.releasedThrough == 0 && next.next.machine.epoch == FirstPath.host.toCore && next.next.machine.replica.replica.lastValueWriteGen == 0 && next.next.genesisAppCommit.value == 0 && next.ops.length == 0 && decide (next.inputConsumed = true) && decide (next.readiness = (.acceptExternal)) && next.next.machine.domain.value.counter.count == 0 && decide (next.next.machine.domain.value.pending = false) && next.next.machine.domain.value.serial == 0 && next.next.machine.domain.transactions == 0 && next.next.machine.held.isNone && decide (next.presented.map (fun image => (image.id.commitId,image.id.index)) = []) && decide (next.presented.map (fun image => image.bytes) = []) && (match next.app with | some .denied => true | _ => false) && next.snapshot.isNone | _ => false)
def case_56 : Bool := LegacyDifferential.withInitial FirstPath.host 256 fun _ spec _ initial =>
  let prior := idleState LegacyWire.Entry2Laws.adapter spec initial
  let value := enter LegacyWire.Entry2Laws.adapter spec prior raw_legacy_noHandler ⟨180,0⟩
  check spec legacySame prior value 3 2 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,0,0,0,0,1,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none) && (match value with | .installed next _ => decide (next.outcome = (.noCommit .noHandler)) && decide (next.next.machine.phase = (.idle)) && next.next.machine.generation == 1 && next.next.machine.commitId == 0 && next.next.machine.nextTransportSeq == 3 && next.next.machine.releasedThrough == 0 && next.next.machine.epoch == FirstPath.host.toCore && next.next.machine.replica.replica.lastValueWriteGen == 0 && next.next.genesisAppCommit.value == 0 && next.ops.length == 0 && decide (next.inputConsumed = true) && decide (next.readiness = (.acceptExternal)) && next.next.machine.domain.value.counter.count == 0 && decide (next.next.machine.domain.value.pending = false) && next.next.machine.domain.value.serial == 0 && next.next.machine.domain.transactions == 0 && next.next.machine.held.isNone && decide (next.presented.map (fun image => (image.id.commitId,image.id.index)) = []) && decide (next.presented.map (fun image => image.bytes) = []) && (match next.app with | some .noHandler => true | _ => false) && next.snapshot.isNone | _ => false)
def case_57 : Bool := LegacyDifferential.withInitial FirstPath.host 256 fun _ spec _ initial =>
  let prior := idleState LegacyWire.Entry2Laws.adapter spec initial
  let value := enter LegacyWire.Entry2Laws.adapter spec prior raw_legacy_observation_wrong_generation ⟨104,0⟩
  check spec legacySame prior value 2 3 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none)
def case_58 : Bool := LegacyDifferential.withInitial FirstPath.host 256 fun _ spec _ initial =>
  let prior := idleState LegacyWire.Entry2Laws.adapter spec initial
  let value := enter LegacyWire.Entry2Laws.adapter spec prior raw_legacy_observation ⟨104,0⟩
  check spec legacySame prior value 3 2 (some (.ok)) [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,0,0,0,0,2,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] [] (none) && (match value with | .installed next _ => decide (next.outcome = (.noCommit .observationOnly)) && decide (next.next.machine.phase = (.idle)) && next.next.machine.generation == 1 && next.next.machine.commitId == 0 && next.next.machine.nextTransportSeq == 3 && next.next.machine.releasedThrough == 0 && next.next.machine.epoch == FirstPath.host.toCore && next.next.machine.replica.replica.lastValueWriteGen == 0 && next.next.genesisAppCommit.value == 0 && next.ops.length == 0 && decide (next.inputConsumed = false) && decide (next.readiness = (.acceptExternal)) && next.next.machine.domain.value.counter.count == 0 && decide (next.next.machine.domain.value.pending = false) && next.next.machine.domain.value.serial == 0 && next.next.machine.domain.transactions == 0 && next.next.machine.held.isNone && decide (next.presented.map (fun image => (image.id.commitId,image.id.index)) = []) && decide (next.presented.map (fun image => image.bytes) = []) && next.app.isNone && next.snapshot.isNone | _ => false)
#eval do
  let (name, passed) := ("public-below-min", EntryWitnesses.case_0)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("public-above-max", EntryWitnesses.case_1)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("held-above-max", EntryWitnesses.case_2)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("both-caps-max-u32", EntryWitnesses.case_3)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("raw-truncated", EntryWitnesses.case_4)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("schema-before-count", EntryWitnesses.case_5)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("invalid-kind-before-retired", EntryWitnesses.case_6)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("retired-before-payload-valid", EntryWitnesses.case_7)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("epoch-before-payload-valid", EntryWitnesses.case_8)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("sequence-before-payload-valid", EntryWitnesses.case_9)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("semantic-payload-invalid", EntryWitnesses.case_10)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("phase-before-LPDT", EntryWitnesses.case_11)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("fixed-refusal-held-cap-zero", EntryWitnesses.case_12)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("ack-exact-public", EntryWitnesses.case_13)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("ack-one-below-public", EntryWitnesses.case_14)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("ack-capacity-retry", EntryWitnesses.case_15)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("retire-exact-public", EntryWitnesses.case_16)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("retire-one-below-public", EntryWitnesses.case_17)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("publicOnly-held-zero", EntryWitnesses.case_18)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("coordinator-empty-held-exact", EntryWitnesses.case_19)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("coordinator-two-held-exact", EntryWitnesses.case_20)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("coordinator-empty-held-one-below", EntryWitnesses.case_21)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("coordinator-two-held-one-below", EntryWitnesses.case_22)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("initialize-both-exact", EntryWitnesses.case_23)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("initialize-public-one-below", EntryWitnesses.case_24)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("two-both-exact", EntryWitnesses.case_25)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("two-public-one-below", EntryWitnesses.case_26)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("two-held-one-below", EntryWitnesses.case_27)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("two-both-one-below", EntryWitnesses.case_28)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("increment-both-exact", EntryWitnesses.case_29)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("increment-public-one-below", EntryWitnesses.case_30)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("increment-held-one-below", EntryWitnesses.case_31)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("increment-both-one-below", EntryWitnesses.case_32)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("two-publicOnly-both-exact", EntryWitnesses.case_33)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("two-publicOnly-public-one-below", EntryWitnesses.case_34)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("held-overflow-before-public-capacity", EntryWitnesses.case_35)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("need-above-Rawmax-representable", EntryWitnesses.case_36)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("public-need-max-u32", EntryWitnesses.case_37)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("public-need-over-u32", EntryWitnesses.case_38)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("shape-before-range", EntryWitnesses.case_39)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("outcome-before-snapshot", EntryWitnesses.case_40)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("generic-metadata-fault", EntryWitnesses.case_41)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("earlier-presented-overflow-masks-metadata", EntryWitnesses.case_42)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("actual-rejection-mapper-overflow", EntryWitnesses.case_43)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("actual-command-index-mapper-overflow", EntryWitnesses.case_44)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("generic-rejection-map-fault", EntryWitnesses.case_45)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("preparation-fault-sentinel", EntryWitnesses.case_46)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("legacy-id0-wrong-code", EntryWitnesses.case_47)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("legacy-id1-wrong-code", EntryWitnesses.case_48)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("legacy-unknown-id", EntryWitnesses.case_49)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("legacy-id0-malformed", EntryWitnesses.case_50)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("legacy-id1-malformed", EntryWitnesses.case_51)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("legacy-code-before-shape", EntryWitnesses.case_52)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("legacy-epoch-before-unknown-id", EntryWitnesses.case_53)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("legacy-codec-before-id", EntryWitnesses.case_54)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("legacy-denied", EntryWitnesses.case_55)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("legacy-noHandler", EntryWitnesses.case_56)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("legacy-observation-wrong-generation", EntryWitnesses.case_57)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
#eval do
  let (name, passed) := ("legacy-observation", EntryWitnesses.case_58)
  unless passed do throw (IO.userError s!"witness failed: {name}")
  IO.println s!"{name}: PASS"
end EntryWitnesses
