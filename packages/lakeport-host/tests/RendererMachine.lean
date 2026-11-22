import LakeportHost.Renderer.Machine

namespace Lakeport.Host.Renderer.Machine.Test
open Lakeport.Host.Renderer.Machine
open Lakeport.Host.Protocol

private def epoch : Lakeport.Epoch := ⟨1, 2, 3⟩
private def start : State Nat String Nat :=
  { domain := 7, replica := 10, epoch, commitId := 0,
    generation := 0, phase := .idle, held := none,
    releasedThrough := 0, nextTransportSeq := 0,
    remountAttempted := false, undispatched := none }
private def send (seq : Nat) (fits : Bool) (p : Payload Nat String Nat) :
    Input Nat String Nat := ⟨⟨epoch, seq, fits⟩, p⟩
private def commit : Input Nat String Nat :=
  send 0 true (.preparedCommit (.ok (8, 11, [], ["save"])))
private def committed := (step start commit).state
private def ack := send 1 true (.ack 1 1)
private def presented := (step committed ack).state

example : committed.domain = 8 := rfl
example : committed.commitId = 1 := rfl
example : committed.phase = .awaitAck 1 := rfl
example : (step start commit).issued = [] := rfl
example : (step committed ack).issued.map (·.id) = [⟨1, 0⟩] := rfl
example : presented.phase = .idle ∧ presented.held = none := by decide
example : (step presented (send 2 true (.ack 1 1))).issued = [] := rfl
example : (step presented (send 2 true (.ack 1 1))).outcome =
    .transportRejected .wrongAckPhase := rfl

example : Invariant start := by simp [Invariant, start]
example : (runTrace start [commit, ack]).2 = [⟨1, 0⟩] := rfl
example : (runTrace start [commit, ack]).2.Nodup :=
  runTrace_commandIds_nodup start [commit, ack] (by simp [Invariant, start])
private def twoCommands := send 0 true (.preparedCommit (.ok (8, 11, [], ["a", "b"])))
example : (step (step start twoCommands).state ack).issued.map (·.id) =
    [⟨1, 0⟩, ⟨1, 1⟩] := rfl
example : (runTrace start [twoCommands, ack]).2.Nodup :=
  runTrace_commandIds_nodup start [twoCommands, ack] (by simp [Invariant, start])
private def equalDomain := send 0 true (.preparedCommit (.ok (7, 10, [], [])))
example : (step start equalDomain).state.commitId = 1 := rfl
example : (step start equalDomain).issued = [] := rfl

private def idleRecovery :=
  send 0 true (.preparedRecovery .hostInvariant 0 (.ok (21, [])))
private def recoveringIdle := (step start idleRecovery).state
example : recoveringIdle.domain = 7 := rfl
example : recoveringIdle.commitId = 0 := rfl
example : recoveringIdle.replica = 21 := rfl
example : recoveringIdle.phase = .awaitRemountAck 1 := rfl
example : recoveringIdle.held = none := rfl
example : Invariant recoveringIdle := step_invariant start idleRecovery (by simp [Invariant, start])
private def recoveryAck := send 1 true (.ack 1 0)
example : (step recoveringIdle recoveryAck).outcome = .presented 0 := rfl
example : (step recoveringIdle recoveryAck).issued = [] := rfl
example : (step recoveringIdle recoveryAck).state.releasedThrough = 0 := rfl
example : (step recoveringIdle recoveryAck).state.phase = .idle := rfl
example : (step recoveringIdle (send 1 true (.presentationFailed 1 (.ok (22, []))))).state.phase =
    .retired := rfl
example : (step recoveringIdle (send 1 true (.presentationFailed 1 (.ok (22, []))))).state.undispatched =
    none := rfl
private def staleRecovery := send 0 true (.preparedRecovery .hostInvariant 1 (.ok (21, [])))
example : (step start staleRecovery).outcome = .transportRejected .wrongRecoveryGeneration := rfl
example : (step start staleRecovery).state.nextTransportSeq = 0 := rfl
example : (step start (send 0 false (.preparedRecovery .hostInvariant 0 (.ok (21, []))))).state.replica = 10 := rfl
example : (step start (send 0 true (.preparedRecovery .hostInvariant 0 (.error .allocationExhausted)))).state.replica = 10 := rfl

private def bad := send 0 true (.ack 0 0)
example : (step start bad).state.nextTransportSeq = 0 := rfl
example : (step start commit).state.commitId = 1 := rfl

private def oversizeAck := send 1 false (.ack 1 1)
example : (step committed oversizeAck).outcome = .replyTooLarge := rfl
example : (step committed oversizeAck).state.held.isSome = true := rfl
example : (step (step committed oversizeAck).state ack).issued.map (·.id) =
    [⟨1, 0⟩] := rfl

private def failed := send 1 true (.presentationFailed 1 (.ok (12, [])))
private def remounting := (step committed failed).state
example : remounting.domain = 8 := rfl
example : remounting.phase = .awaitRemountAck 2 := rfl
example : (step committed failed).issued = [] := rfl
example : (step remounting (send 2 true (.ack 2 1))).issued.map (·.id) =
    [⟨1, 0⟩] := rfl
private def staleUnicodeReportDuringRemount :=
  send 2 true (.presentationFailed 1 (.ok (13, [])))
example : (step remounting staleUnicodeReportDuringRemount).outcome =
    .transportRejected .wrongAckGeneration := rfl
example : (step remounting staleUnicodeReportDuringRemount).state = remounting := rfl
example : (step remounting staleUnicodeReportDuringRemount).issued = [] := rfl
example : (step remounting staleUnicodeReportDuringRemount).ops = [] := rfl
example : (step remounting (send 2 true (.presentationFailed 1 (.error .wireValueOutOfRange)))).state =
    remounting := rfl
private def retired := (step remounting
  (send 2 true (.presentationFailed 2 (.error .allocationExhausted)))).state
example : retired.phase = .retired := rfl
example : retired.undispatched = some ⟨1, 1⟩ := rfl
example : (step retired (send 3 true (.ack 2 1))).issued = [] := rfl

private def denied := send 0 true (.preparedNoCommit .denied 12 [])
example : (step start denied).state.domain = 7 := rfl
example : (step start denied).state.commitId = 0 := rfl
example : (step start denied).outcome = .noCommit .denied := rfl
private def exhausted := send 0 true (.preparedCommit (.error .allocationExhausted))
example : (step start exhausted).outcome =
    .rendererResourceRejected .allocationExhausted := rfl
example : (step start exhausted).state.nextTransportSeq = 0 := rfl
example : (step start (send 0 true (.preparedCommit (.error .wireValueOutOfRange)))).state = start := rfl
example : (step start (send 0 true (.preparedCommit (.error .identifierExhausted)))).state = start := rfl
example : (step start (send 0 false (.preparedCommit (.ok (8,11,[],["save"]))))).state.domain = 7 := rfl
end Lakeport.Host.Renderer.Machine.Test
