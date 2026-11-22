import FirstPath
import LakeportWeb.Session2.AppLaws
namespace ObserverPath
open Lakeport Lakeport.App Lakeport.Producer Lakeport.Signals Lakeport.Host Lakeport.Host.Protocol Lakeport.Host.Renderer
open Lakeport.DataCodec (Limits Bytes)
open Lakeport.Web.Session2
set_option maxRecDepth 20000
set_option maxHeartbeats 8000000

def smokeCompanion (jobs : Nat) : Companion RuntimeSmoke.schema (RuntimeSmoke.plan jobs) where
  field := fun field _ => eventProgram field
  registry := ⟨[⟨20,.unit,fun _ => RuntimeSmoke.event 2⟩],by decide,by decide⟩
def withSmoke (jobs parameter cap : Nat)
    (test : (spec : Web.Session2.App.AppSpec RuntimeSmoke.schema (RuntimeSmoke.plan jobs)) → State spec → Bool) : Bool :=
  (RuntimeSmoke.initial jobs parameter 0).toOption.any fun genesis =>
    (Web.Session2.App.mount _ _ (smokeCompanion jobs) FirstPath.limits FirstPath.limits
      ⟨⟨4,512⟩,⟨4,cap⟩⟩ 20 .coordinator).toOption.any fun spec =>
      test spec (.pending ⟨FirstPath.host,256,genesis⟩)
def idleSeed (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec) : State spec :=
  let boot := step spec initial (FirstPath.request 0 .initialize) .ok
  (step spec boot.state (FirstPath.request 1 (.ack 1 0)) .ok).state
def dirty (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec) : State spec :=
  let external := step spec (idleSeed spec initial) (FirstPath.request 2 (.named 20 FirstPath.unitBytes)) .ok
  (step spec external.state (FirstPath.request 3 (.ack 2 1)) .ok).state

def observerImage : Bytes := [76,80,68,84,1,0,0,0,0,0,0,0,2,3,2,0,0,0,234,3]
def drain (jobs parameter : Nat) (disposition : Disposition) (images : List Bytes) : Bool :=
  withSmoke jobs parameter 512 fun spec initial =>
    match step spec (dirty spec initial) (FirstPath.request 4 .drain) .ok with
    | .installed c =>
        c.next.machine.domain.commitId.value == 2 && c.next.machine.commitId == 2 &&
        c.next.machine.generation == 3 && c.next.machine.nextTransportSeq == 5 &&
        !c.inputConsumed && c.presented.isEmpty && decide (c.next.machine.phase = .awaitAck 3) &&
        c.next.machine.domain.jobsLeft == (if jobs == 0 then 0 else 2) &&
        c.next.machine.domain.observers.dirty.isEmpty &&
        c.next.machine.domain.observers.values.length == 1 &&
        c.next.machine.domain.observers.values.all (fun value => value.subId == 0 && value.lastSeen == .nat 2 &&
          value.lastAttempted == .nat (if jobs == 0 then 0 else 2)) &&
        (match c.next.machine.held with
         | some held => held.commitId == 2 && held.commands.length == images.length &&
             (match commonImages spec.assignedImage (assignedTerms held.commitId held.commands) with | .ok actual => decide (actual = images) | _ => false)
         | none => false) &&
        (match c.app with | some m => m.disposition == disposition | none => false) &&
        (match c.snapshot with | some snap => decide (snap.images = images) | none => false) &&
        (match step spec (.ready c.next) (FirstPath.request 5 (.ack 3 2)) .ok with
         | .installed ack => decide (ack.outcome = .presented 2) &&
             decide (ack.presented.map (·.bytes) = images) &&
             decide (ack.presented.map (·.id.index) = List.range images.length) &&
             ack.presented.all (fun image => image.id.commitId == 2) && ack.next.machine.nextTransportSeq == 6 &&
             ack.next.machine.held.isNone
         | _ => false)
    | _ => false

def repeatedFailure : Bool := withSmoke 3 0 19 fun spec initial =>
  match dirty spec initial with
  | .pending _ => false
  | .ready old =>
      [EncodeVerdict.ok,.capacity 1 2,.resource .wireValueOutOfRange,.fault].all fun verdict =>
        let first := step spec (.ready old) (FirstPath.request 4 .drain) verdict
        let second := step spec first.state (FirstPath.request 4 .drain) verdict
        [first,second].all fun delivery => match delivery with
        | .rejected (.ready prior) (.command .totalTooLarge) =>
            prior.machine.nextTransportSeq == 4 && prior.machine.commitId == 1 &&
            AppEvidence.sameAggregate prior.machine.domain old.machine.domain &&
            spec.producer.readiness prior.machine.domain == .drainObserver &&
            decide (prior.machine.replica.replica.textRecords = old.machine.replica.replica.textRecords)
        | _ => false

def busyNamed : Bool := withSmoke 3 0 19 fun spec initial =>
  match step spec (dirty spec initial) (FirstPath.request 4 (.named 999 [])) (.capacity 1 2) with
  | .rejected (.ready prior) (.refused .busy) => prior.machine.nextTransportSeq == 4
  | _ => false

def halted : Bool := (AppEvidence.initial 0).toOption.any fun genesis =>
  (Web.Session2.App.mount _ _ FirstPath.companion FirstPath.limits FirstPath.limits
    FirstPath.profile 128 .publicOnly).toOption.any fun spec =>
      let initial : State spec := .pending ⟨FirstPath.host,256,{genesis with terminal := true}⟩
      match step spec (idleSeed spec initial) (FirstPath.request 2 (.named 7 FirstPath.unitBytes)) .ok with
      | .rejected (.ready prior) (.refused .halted) => prior.machine.nextTransportSeq == 2 && prior.machine.domain.terminal
      | _ => false

def rowCompanion : Companion ReactiveApp.Rows.schema ReactiveApp.Rows.runtime where
  field := fun field text => .dispatch (.event ⟨field.epoch,.base (.form (.edit text))⟩) (.pure ())
  registry := ⟨[
    ⟨30,.unit,fun _ => do
      .dispatch (ReactiveApp.Rows.send (.request 1)) (.pure ())
      .dispatch (ReactiveApp.Rows.send (.request 1)) (.pure ())
      .dispatch (ReactiveApp.Rows.send (.reply ReactiveApp.Rows.ticketTwo 19)) (.pure ())⟩,
    ⟨31,.unit,fun _ => do
      .dispatch (ReactiveApp.Rows.send (.request 1)) (.pure ())
      .dispatch (ReactiveApp.Rows.send (.request 1)) (.pure ())
      .dispatch (ReactiveApp.Rows.send (.request 2)) (.pure ())⟩,
    ⟨32,.unit,fun _ => do
      .dispatch (ReactiveApp.Rows.send (.add "New")) (.pure ())
      .dispatch (ReactiveApp.Rows.send (.request 2)) (.pure ())⟩],by decide,by decide⟩
def withRows (test : (spec : Web.Session2.App.AppSpec ReactiveApp.Rows.schema ReactiveApp.Rows.runtime) → State spec → Bool) : Bool :=
  ReactiveApp.Rows.initialResult.toOption.any fun genesis =>
    (Web.Session2.App.mount _ _ rowCompanion FirstPath.limits FirstPath.limits
      ⟨⟨4,512⟩,⟨4,512⟩⟩ 128 .coordinator).toOption.any fun spec =>
        test spec (.pending ⟨FirstPath.host,256,genesis⟩)
def inputNode {spec : Spec D Msg Meta Ref CE IE E F C} (old : Ready spec) : Option (NodeId × String) :=
  (old.machine.replica.replica.mounted.labels.filterMap fun (id,_,node) =>
    match node with | .element props => props.input?.map (fun p => (id,p.value)) | _ => none).head?

def rowDirty (spec : Web.Session2.App.AppSpec ReactiveApp.Rows.schema ReactiveApp.Rows.runtime)
    (initial : State spec) : State spec :=
  match idleSeed spec initial with
  | .pending pending => .pending pending
  | .ready old =>
      match inputNode old with
      | none => .ready old
      | some (id,text) =>
          let edit := step spec (.ready old) (FirstPath.request 2 (.capture id.serial 1 .input 0 text .captured)) .ok
          let ack := step spec edit.state (FirstPath.request 3 (.ack 2 1)) .ok
          let changed := step spec ack.state (FirstPath.request 4 (.named 30 FirstPath.unitBytes)) .ok
          (step spec changed.state (FirstPath.request 5 (.ack 3 2)) .ok).state

def rowImage : Bytes := [76, 80, 68, 84, 1, 0, 0, 0, 0, 0, 0, 0, 7, 6, 2, 6, 2, 6, 2, 6, 2, 4, 6, 6, 2, 6, 2, 6, 2, 6, 2, 2, 4, 10, 8, 8, 3, 1, 0, 0, 0, 7, 8, 3, 0, 0, 0, 0, 8, 3, 0, 0, 0, 0, 8, 3, 1, 0, 0, 0, 2, 3, 1, 0, 0, 0, 3, 6, 3, 0, 0, 0, 84, 119, 111]
def rowCommands : Bool := withRows fun spec initial =>
  let committed := step spec (idleSeed spec initial) (FirstPath.request 2 (.named 31 FirstPath.unitBytes)) .ok
  match committed with
  | .installed c =>
      (match c.snapshot with | some snap => snap.images.length == 3 && decide (snap.images.getLast? = some rowImage) | none => false) &&
      (match step spec committed.state (FirstPath.request 3 (.ack 2 1)) .ok with
       | .installed ack => ack.presented.length == 3 && decide ((ack.presented.map (·.bytes)).getLast? = some rowImage)
       | _ => false)
  | _ => false

def busyEdit : Bool := withRows fun spec initial =>
  match rowDirty spec initial with
  | .pending _ => false
  | .ready old => match inputNode old with
    | none => false
    | some (id,_) =>
        match step spec (.ready old) (FirstPath.request 6 (.capture id.serial 3 .input 0 "Ada" .captured)) .ok with
        | .rejected (.ready prior) (.refused .busy) => prior.machine.nextTransportSeq == 6 &&
            AppEvidence.sameAggregate prior.machine.domain old.machine.domain &&
            decide (prior.machine.replica.replica.textRecords = old.machine.replica.replica.textRecords)
        | _ => false

def observation (capacity : Bool) : Bool := withRows fun spec initial =>
  match rowDirty spec initial with
  | .pending _ => false
  | .ready old => match inputNode old with
    | none => false
    | some (id,text) =>
        let delivery := step spec (.ready old)
          (FirstPath.request 6 (.capture id.serial 3 .compositionStart 1 text .captured))
          (if capacity then .capacity 100 0 else .ok)
        if capacity then match delivery with
          | .rejected (.ready prior) (.capacity 100 0) => prior.machine.nextTransportSeq == 6 &&
              decide (prior.machine.replica.replica.textRecords = old.machine.replica.replica.textRecords)
          | _ => false
        else match delivery with
          | .installed c => decide (c.outcome = .noCommit .observationOnly) &&
              c.next.machine.nextTransportSeq == 7 && c.next.machine.generation == 3 && c.next.machine.commitId == 2 &&
              AppEvidence.sameAggregate c.next.machine.domain old.machine.domain && !c.inputConsumed && c.app.isNone &&
              (match findText? c.next.machine.replica.replica.textRecords id with
               | some record => record.composing && record.compSeq == 1 && record.lastReported == ""
               | none => false)
          | _ => false

def normalEdit : Bool := FirstPath.withSession .publicOnly fun spec initial =>
  match idleSeed spec initial with
  | .pending _ => false
  | .ready old => match inputNode old with
    | none => false
    | some (id,_) => match step spec (.ready old) (FirstPath.request 2 (.capture id.serial 1 .input 0 "Ada" .captured)) .ok with
      | .installed c => c.inputConsumed && c.next.machine.domain.staged.canonical.decoded.form.draft == "Ada" &&
          c.next.machine.commitId == 1
      | _ => false

def submitCompanion : Companion ReactiveApp.schema (AppEvidence.plan 0) where
  field := FirstPath.companion.field
  registry := ⟨[⟨9,.unit,fun _ => AppEvidence.send (.form .submit)⟩],by decide,by decide⟩
def rejection (capacity : Bool) : Bool := (AppEvidence.initial 0).toOption.any fun genesis =>
  (Web.Session2.App.mount _ _ submitCompanion FirstPath.limits FirstPath.limits FirstPath.profile 128 .publicOnly).toOption.any fun spec =>
    match idleSeed spec (.pending ⟨FirstPath.host,256,genesis⟩) with
    | .pending _ => false
    | .ready old =>
        match step spec (.ready old) (FirstPath.request 2 (.named 9 FirstPath.unitBytes))
          (if capacity then .capacity 100 0 else .ok) with
        | .installed c => !capacity && c.inputConsumed && decide (c.outcome = .noCommit .denied) &&
            c.next.machine.commitId == 0 && c.next.machine.generation == 1 && c.next.machine.nextTransportSeq == 3 &&
            AppEvidence.sameAggregate old.machine.domain c.next.machine.domain &&
            (match c.app with | some m => m.disposition == .rejected && m.diagnostic.isSome | none => false)
        | .rejected (.ready prior) (.capacity 100 0) => capacity && prior.machine.nextTransportSeq == 2 &&
            AppEvidence.sameAggregate old.machine.domain prior.machine.domain
        | _ => false

def wrongEpoch : Bool := FirstPath.withSession .publicOnly fun spec initial =>
  let bytes : Bytes := [76,80,68,84,1,0,0,0,1,0,0,0,1,0,0]
  match step spec (idleSeed spec initial) (FirstPath.request 2 (.named 999 bytes)) .ok with
  | .rejected _ (.inbound .wrongModuleEpoch) => true
  | _ => false

def malformedNamed (bytes : Bytes) : Bool := FirstPath.withSession .publicOnly fun spec initial =>
  match step spec (idleSeed spec initial) (FirstPath.request 2 (.named 7 bytes)) .ok with
  | .rejected (.ready prior) (.inbound (.codec _)) => prior.machine.nextTransportSeq == 2
  | _ => false

def rendererFirst : Bool := ReactiveApp.Rows.initialResult.toOption.any fun genesis =>
  (Web.Session2.App.mount _ _ rowCompanion FirstPath.limits FirstPath.limits
    ⟨⟨4,0⟩,⟨4,512⟩⟩ 128 .publicOnly).toOption.any fun spec =>
      let cap := (lowerChecked genesis.tree).labels.length
      let initial : State spec := .pending ⟨FirstPath.host,cap,genesis⟩
      match step spec (idleSeed spec initial) (FirstPath.request 2 (.named 32 FirstPath.unitBytes)) .ok with
      | .rejected (.ready prior) (.resource .allocationExhausted) => prior.machine.nextTransportSeq == 2 &&
          prior.machine.domain.commitId.value == 0
      | _ => false

#eval (do
  let passed : Bool := drain 3 0 .observer [observerImage]
  IO.println s!"ObserverPath: drain 3 0 .observer [observerImage] {passed}"
  unless passed do throw (IO.userError "ObserverPath: drain 3 0 .observer [observerImage] failed") : IO Unit)
#eval (do
  let passed : Bool := drain 3 1 .adminConsumed []
  IO.println s!"ObserverPath: drain 3 1 .adminConsumed [] {passed}"
  unless passed do throw (IO.userError "ObserverPath: drain 3 1 .adminConsumed [] failed") : IO Unit)
#eval (do
  let passed : Bool := drain 0 0 .skipped []
  IO.println s!"ObserverPath: drain 0 0 .skipped [] {passed}"
  unless passed do throw (IO.userError "ObserverPath: drain 0 0 .skipped [] failed") : IO Unit)
#eval (do
  let passed : Bool := repeatedFailure
  IO.println s!"ObserverPath: repeatedFailure {passed}"
  unless passed do throw (IO.userError "ObserverPath: repeatedFailure failed") : IO Unit)
#eval (do
  let passed : Bool := busyNamed
  IO.println s!"ObserverPath: busyNamed {passed}"
  unless passed do throw (IO.userError "ObserverPath: busyNamed failed") : IO Unit)
#eval (do
  let passed : Bool := halted
  IO.println s!"ObserverPath: halted {passed}"
  unless passed do throw (IO.userError "ObserverPath: halted failed") : IO Unit)
#eval (do
  let passed : Bool := rowCommands
  IO.println s!"ObserverPath: rowCommands {passed}"
  unless passed do throw (IO.userError "ObserverPath: rowCommands failed") : IO Unit)
#eval (do
  let passed : Bool := busyEdit
  IO.println s!"ObserverPath: busyEdit {passed}"
  unless passed do throw (IO.userError "ObserverPath: busyEdit failed") : IO Unit)
#eval (do
  let passed : Bool := observation false
  IO.println s!"ObserverPath: observation false {passed}"
  unless passed do throw (IO.userError "ObserverPath: observation false failed") : IO Unit)
#eval (do
  let passed : Bool := observation true
  IO.println s!"ObserverPath: observation true {passed}"
  unless passed do throw (IO.userError "ObserverPath: observation true failed") : IO Unit)
#eval (do
  let passed : Bool := normalEdit
  IO.println s!"ObserverPath: normalEdit {passed}"
  unless passed do throw (IO.userError "ObserverPath: normalEdit failed") : IO Unit)
#eval (do
  let passed : Bool := rejection false
  IO.println s!"ObserverPath: rejection false {passed}"
  unless passed do throw (IO.userError "ObserverPath: rejection false failed") : IO Unit)
#eval (do
  let passed : Bool := rejection true
  IO.println s!"ObserverPath: rejection true {passed}"
  unless passed do throw (IO.userError "ObserverPath: rejection true failed") : IO Unit)
#eval (do
  let passed : Bool := wrongEpoch
  IO.println s!"ObserverPath: wrongEpoch {passed}"
  unless passed do throw (IO.userError "ObserverPath: wrongEpoch failed") : IO Unit)
#eval (do
  let passed : Bool := malformedNamed (FirstPath.unitBytes.take 13)
  IO.println s!"ObserverPath: malformedNamed (FirstPath.unitBytes.take 13) {passed}"
  unless passed do throw (IO.userError "ObserverPath: malformedNamed (FirstPath.unitBytes.take 13) failed") : IO Unit)
#eval (do
  let passed : Bool := malformedNamed (FirstPath.unitBytes ++ [0])
  IO.println s!"ObserverPath: malformedNamed (FirstPath.unitBytes ++ [0]) {passed}"
  unless passed do throw (IO.userError "ObserverPath: malformedNamed (FirstPath.unitBytes ++ [0]) failed") : IO Unit)
#eval (do
  let passed : Bool := rendererFirst
  IO.println s!"ObserverPath: rendererFirst {passed}"
  unless passed do throw (IO.userError "ObserverPath: rendererFirst failed") : IO Unit)
end ObserverPath
