import LakeportMediaDevice.Audio

/-! Actual local-note frontend reducer. Capture/encoder/decoder/FS are trusted
native glue; this reducer admits commands and retires cancelled identities. -/
namespace Harbor.VoiceNote
open LakeportEffects LakeportJson LakeportMediaDevice.Audio

inductive Phase where
  | idle | recording | recordingPaused | loading | playing | playbackPaused | ready
  deriving Repr, DecidableEq, Inhabited
structure State where
  visible : Bool := false
  caps : Option Capabilities := none
  owner : String := ""
  subscription : Option Nat := none
  pending : Option (Nat × String) := none
  queued : Option Command := none
  file : Option File := none
  phase : Phase := .idle
  positionMs : Nat := 0
  status : String := "Local voice notes have not been checked"
  deriving Repr, Inhabited
inductive Event where
  | check | command (value : Command) | close | effect (response : EffectResp)
  deriving Repr

private def fail (s : State) (message : String) : State :=
  { s with pending := none, queued := none, phase := if s.file.isSome then .ready else .idle, status := message }

private def allowed (s : State) : Command → Bool
  | .record => s.phase != .recording && s.phase != .recordingPaused
  | .pauseRecord => s.phase == .recording
  | .resumeRecord => s.phase == .recordingPaused
  | .stopRecord | .cancelRecord => s.phase == .recording || s.phase == .recordingPaused
  | .play .. | .save _ => s.file.isSome && s.phase != .recording && s.phase != .recordingPaused
  | .pausePlay => s.phase == .playing
  | .resumePlay => s.phase == .playbackPaused
  | .stopPlay | .seek _ => s.phase == .playing || s.phase == .playbackPaused
  | .restore | .chooseFile => s.phase != .recording && s.phase != .recordingPaused

private def issue (s : State) (command : Command) (n : Nat) : State × List EffectReq × Nat :=
  if !allowed s command then (fail s "Voice-note command is not available in this state", [], n) else
  match admit s.caps s.owner command ⟨n⟩ with
  | .error e => (fail s e.message, [], n)
  | .ok (request, next) =>
    ({ s with
        pending := some (n, command.name)
        queued := none
        phase := match command with | .play .. => .loading | _ => s.phase
        status := match command with | .record => "Waiting for microphone permission and native recorder" | _ => "Voice-note operation pending" },
      [request], next.nextId)

private def begin (s : State) (command : Command) (n : Nat) : State × List EffectReq × Nat :=
  if s.owner.isEmpty then
    ({ s with subscription := some n, queued := some command, status := "Opening local voice-note session" },
      [.pluginSubscribe n plugin ownerEvent "{}"], n+1)
  else issue s command n

def step (s : State) (event : Event) (n : Nat) : State × List EffectReq × Nat :=
  match event with
  | .close =>
    let commands := s.subscription.toList.map fun id => EffectReq.pluginUnsubscribe n id
    ({ status := "Voice session closed; saved note retained" }, commands, n+commands.length)
  | .check =>
    if s.pending.isSome || (s.subscription.isSome && s.owner.isEmpty) then (s, [], n)
    else ({ s with visible := true, pending := some (n, "capabilities"), queued := none, status := "Checking local voice-note support" },
      [.pluginInvoke n plugin "audio.capabilities.v1" "{}"], n+1)
  | .command command =>
    if s.pending.isSome || (s.subscription.isSome && s.owner.isEmpty) then (s, [], n)
    else if s.caps.isNone then
      ({ s with visible := true, pending := some (n, "capabilities"), queued := some command, status := "Checking local voice-note support" },
        [.pluginInvoke n plugin "audio.capabilities.v1" "{}"], n+1)
    else if !(s.caps.any command.supported) then (fail s "This host does not advertise the requested voice-note capability", [], n)
    else begin s command n
  | .effect response =>
    match response with
    | .pluginError id _ message =>
      if s.pending.any (fun p => p.1 == id) then (fail s message, [], n)
      else if s.subscription == some id then
        ({ status := message }, [], n)
      else (s, [], n)
    | .pluginEvent id _ raw =>
      if s.subscription != some id then (s, [], n) else
      match decodeEvent raw with
      | some (.owner token) =>
        if !s.owner.isEmpty then (s, [], n) else
        let s := { s with owner := token }
        match s.queued with
        | some command => issue s command n
        | none => ({ s with status := "Local voice-note session ready" }, [], n)
      | some (.recorded file) =>
        ({ s with file := some file, phase := .ready, positionMs := 0, status := "Voice note ready on this device" }, [], n)
      | some (.state kind) =>
        let phase := if kind == "recording" then Phase.recording else if kind == "recordingPaused" then .recordingPaused
          else if kind == "playing" then .playing else if kind == "playbackPaused" then .playbackPaused
          else if s.file.isSome then .ready else .idle
        let status := if kind == "recording" then "Recording a local voice note (up to8 seconds)"
          else if kind == "recordingPaused" then "Recording paused"
          else if kind == "playing" then "Playing local voice note"
          else if kind == "playbackPaused" then "Voice playback paused"
          else if kind == "ended" then "Voice playback ended"
          else if kind == "recordingCancelled" then "Recording cancelled; saved note retained"
          else "Voice playback stopped"
        ({ s with phase, status }, [], n)
      | some (.progress position duration) =>
        if s.file.any (fun f => f.durationMs == duration) then ({ s with positionMs := position }, [], n)
        else (s, [], n)
      | some (.error _ message) => (fail s message, [], n)
      | none => (fail s "Invalid native voice-note event", [], n)
    | .pluginResult id raw =>
      match s.pending with
      | none => (s, [], n)
      | some (expected, op) =>
        if id != expected then (s, [], n) else
        let s := { s with pending := none }
        if op == "capabilities" then
          match decodeCapabilities raw with
          | none => (fail s "Unsupported or malformed voice-note capabilities", [], n)
          | some caps =>
            let s := { s with caps := some caps }
            match s.queued with
            | some command => if command.supported caps then begin s command n
                else (fail s "This host does not advertise the requested voice-note capability", [], n)
            | none => ({ s with status := if caps.record then "Local voice notes available:32KiB,8 seconds,foreground only" else "Recording unavailable; saved-note playback may be available" }, [], n)
        else if op == "note.save" || op == "note.restore" || op == "note.choose" then
          match (Json.parse raw).toOption with
          | none => (fail s "Invalid saved voice-note response", [], n)
          | some j =>
            if op == "note.restore" && (j.getObjValAs? Bool "absent").toOption == some true then
              ({ s with status := "No saved voice note on this device" }, [], n)
            else match decodeFile j with
              | some file =>
                if op != "note.choose" && file.id.isEmpty then
                  (fail s "Saved voice-note response is missing a persistent ID", [], n)
                else if op == "note.save" && !s.file.any (fun old => old.handle == file.handle &&
                    old.byteLength == file.byteLength && old.durationMs == file.durationMs && old.mime == file.mime) then
                  (fail s "Saved note does not match selected voice note", [], n)
                else ({ s with
                    file := some file
                    phase := .ready
                    positionMs := 0
                    status := if op == "note.save" then "Voice note saved privately" else if op == "note.choose" then "Selected audio file ready on this device" else "Saved voice note restored" }, [], n)
              | none => (fail s "Invalid saved voice-note descriptor", [], n)
        else (s, [], n)
    | _ => (s, [], n)

theorem close_retires (s : State) (n : Nat) : (step s .close n).1.pending = none := rfl
theorem close_revokes (s : State) (n : Nat) : (step s .close n).1.owner = "" := rfl
theorem late_result_after_close (s : State) (n id : Nat) (raw : String) :
    step (step s .close n).1 (.effect (.pluginResult id raw)) n = ((step s .close n).1, [], n) := rfl
theorem late_event_after_close (s : State) (n id seq : Nat) (raw : String) :
    step (step s .close n).1 (.effect (.pluginEvent id seq raw)) n = ((step s .close n).1, [], n) := rfl
end Harbor.VoiceNote
