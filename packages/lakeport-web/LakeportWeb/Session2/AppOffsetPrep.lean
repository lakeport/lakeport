import LakeportWeb.Session2.AppOffset
namespace Lakeport.Web.Session2.App
open Lakeport.App Producer Signals DataCodec Host Host.Protocol Host.Renderer
section
variable {s : Schema} {plan : RuntimePlan s} {companion : Companion s plan}
  {mounted : CommandBytes.Mounted s} {descriptor : Bytes} {profile : Profile} {fuel : Nat} {mode : Mode}
local notation "configured" => specification s plan companion mounted descriptor profile fuel mode

theorem noCommit_offset_all (old : Ready configured) (offset : Offset configured old)
    (records : List TextRecord) (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (cause : NoCommitCause)
    (metadata : Option AppAdapter.Metadata) (consumed : Bool) :
    AllPrepared (fun candidate => Offset configured candidate.next)
      (prepareNoCommit configured old records recordsExact consistent idle seq cause metadata consumed) := by
  dsimp only [prepareNoCommit]
  split
  · exact rendererFailure_allPrepared _ _
  · rename_i replica ops encoded
    cases ops <;> exact offset

theorem decision_offset_all (old : Ready configured) (offset : Offset configured old)
    (records : List TextRecord) (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (kind : CallClass)
    (outcome : Producer.Outcome s plan old.machine.domain) :
    AllPrepared (fun candidate => Offset configured candidate.next)
      (prepareDecision configured old records recordsExact consistent idle seq kind (AppAdapter.adapt old.machine.domain outcome)) := by
  cases done : prepareDecision configured old records recordsExact consistent idle seq kind (AppAdapter.adapt old.machine.domain outcome) with
  | rejected reason => trivial
  | internalFault error => trivial
  | prepared candidate => exact decision_offset configured old offset records recordsExact consistent idle seq kind outcome candidate done

theorem input_offset_all (old : Ready configured) (offset : Offset configured old)
    (records : List TextRecord) (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat)
    (input : ProducerNeutral.Input Term Term AppAdapter.Message) :
    AllPrepared (fun candidate => Offset configured candidate.next)
      (prepareInput configured old records recordsExact consistent idle seq input) := by
  cases readiness : (configured).producer.readiness old.machine.domain with
  | acceptExternal =>
      rw [prepareInput,readiness]
      change AllPrepared (fun candidate => Offset configured candidate.next)
        (prepareDecision configured old records recordsExact consistent idle seq .input
          (AppAdapter.adapt old.machine.domain (Producer.prepare s plan companion old.machine.domain (AppAdapter.inputRequest input) fuel)))
      exact decision_offset_all old offset records recordsExact consistent idle seq .input
        (Producer.prepare s plan companion old.machine.domain (AppAdapter.inputRequest input) fuel)
  | drainObserver => simp [prepareInput,readiness,AllPrepared]
  | halted => simp [prepareInput,readiness,AllPrepared]

theorem named_offset_all (old : Ready configured) (offset : Offset configured old)
    (idle : old.machine.phase = .idle) (seq id : Nat) (bytes : Bytes) :
    AllPrepared (fun candidate => Offset configured candidate.next) (prepareNamed configured old idle seq id bytes) := by
  cases readiness : (configured).producer.readiness old.machine.domain with
  | acceptExternal =>
      cases decoded : (configured).decodeNamed id bytes with
      | error error => simp [prepareNamed,readiness,decoded,AllPrepared]
      | ok message =>
          simpa only [prepareNamed,readiness,decoded] using input_offset_all old offset
            old.machine.replica.replica.textRecords old.machine.replica.replica.textExact
            old.machine.replica.consistent idle seq (.message message)
  | drainObserver => simp [prepareNamed,readiness,AllPrepared]
  | halted => simp [prepareNamed,readiness,AllPrepared]

theorem drain_offset_all (old : Ready configured) (offset : Offset configured old)
    (idle : old.machine.phase = .idle) (seq : Nat) :
    AllPrepared (fun candidate => Offset configured candidate.next) (prepareDrain configured old idle seq) := by
  cases readiness : (configured).producer.readiness old.machine.domain with
  | acceptExternal => simp [prepareDrain,readiness,AllPrepared]
  | halted => simp [prepareDrain,readiness,AllPrepared]
  | drainObserver =>
      rw [prepareDrain,readiness]
      change AllPrepared (fun candidate => Offset configured candidate.next)
        (prepareDecision configured old old.machine.replica.replica.textRecords old.machine.replica.replica.textExact
          old.machine.replica.consistent idle seq .drain
          (AppAdapter.adapt old.machine.domain (Producer.prepare s plan companion old.machine.domain .drain fuel)))
      exact decision_offset_all old offset old.machine.replica.replica.textRecords old.machine.replica.replica.textExact
        old.machine.replica.consistent idle seq .drain (Producer.prepare s plan companion old.machine.domain .drain fuel)
end
end Lakeport.Web.Session2.App
