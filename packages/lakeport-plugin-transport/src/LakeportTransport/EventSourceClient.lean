import LakeportTransport.EventSource
import LakeportTransport.ScopedStream
/-! Frontend EventSource decisions over negotiated subscription-owned HTTP.
The application executes returned effects and feeds responses back through step.
No native/EventSource fallback, implicit credentials or automatic message replay.
This phase explicitly rejects credentials and nonASCII reconnect header IDs. -/
namespace LakeportTransport.EventSource.Client
open LakeportEffects
structure Config where
  url : String
  headers : List (String × String) := []
  withCredentials : Bool := false
  timeoutMs : Nat := 300000
  maxConnectionBytes : Nat := 8388608
  deriving Repr, Inhabited
inductive Kind where
  | probe | opening | reading | reconnect
  deriving Repr, DecidableEq, Inhabited
structure Pending where
  id : Nat
  kind : Kind
  deriving Repr, DecidableEq, Inhabited
structure State where
  config : Option Config := none
  phase : Phase := .closed
  bytes : ByteParser := {}
  ownerSub : Option Nat := none
  owner : Option ScopedStream.Owner := none
  cursor : Option ScopedStream.Cursor := none
  pending : Option Pending := none
  deriving Repr, Inhabited
inductive Input where
  | start (config : Config)
  | close
  | effect (response : EffectResp)
  deriving Repr
inductive Notice where
  | opened
  | message (event : Event)
  | error (failure : PluginError) (reconnecting : Bool)
  deriving Repr
abbrev Result := State × List EffectReq × List Notice × Nat
private def noChange (s : State) (next : Nat) : Result := (s, [], [], next)
private def unsubscribe (s : State) (next : Nat) : List EffectReq × Nat :=
  match s.ownerSub with
  | none => ([], next)
  | some sub => let (effect, g) := (EffectIdGen.mk next).pluginUnsubscribe sub
                ([effect], g.nextId)
private def stopped (s : State) : State :=
  { s with phase := .closed, ownerSub := none, owner := none, cursor := none, pending := none }
private def fatal (s : State) (error : PluginError) (next : Nat) : Result :=
  let (effects, next) := unsubscribe s next
  (stopped s, effects, [.error error false], next)
/- Independent restricted-domain reference law for the historical plane.
The live API below uses canonical effect admission. -/
namespace RestrictedPlaneReference
def boundedOpen (owner : ScopedStream.Owner) (request : Request) : Option ScopedStream.Open :=
  let input : ScopedStream.Open := ⟨owner.epoch,request⟩
  if (ScopedStream.encodeOpen input).utf8ByteSize ≤ 60000 then some input else none

theorem boundedOpen_wire (owner : ScopedStream.Owner) (request : Request) (input : ScopedStream.Open)
    (h : boundedOpen owner request = some input) : (ScopedStream.encodeOpen input).utf8ByteSize ≤ 60000 := by
  unfold boundedOpen at h
  dsimp only at h
  split at h
  · cases h; assumption
  · contradiction

end RestrictedPlaneReference

private def beginOpen (s : State) (next : Nat) : Result :=
  match s.config, s.owner with
  | some cfg, some owner =>
    let lastId := s.bytes.parser.lastEventId
    if lastId.toList.any (fun c => c.toNat > 126 || (c.toNat < 32 && c != '\t')) then
      fatal s ⟨.unavailable, "LAST_EVENT_ID_HEADER_UNAVAILABLE"⟩ next
    else
    let headers := cfg.headers.filter (fun p => !["accept","last-event-id","cache-control"].contains p.1.toLower)
    let request : Request := {
      id := "eventsource-" ++ toString next, url := cfg.url,
      headers := [("Accept","text/event-stream"),("Cache-Control","no-store")] ++
          (if lastId.isEmpty then [] else [("Last-Event-ID",lastId)]) ++ headers,
      timeoutMs := cfg.timeoutMs, maxBytes := cfg.maxConnectionBytes, followRedirects := true }
    match ScopedStream.admittedOpen "http-pull-owned.v2" owner ⟨next⟩ ⟨owner.epoch, request⟩ with
    | none => fatal s ⟨.unavailable,"EVENTSOURCE_REQUEST_WIRE_LIMIT"⟩ next
    | some (effect, g) =>
      ({ s with
       phase := .connecting, cursor := none, pending := some ⟨next,.opening⟩,
       bytes := ⟨reconnectParser s.bytes.parser, {}, []⟩ }, [effect], [], g.nextId)
  | _, _ => fatal s ⟨.runtimeError,"MISSING_EVENTSOURCE_OWNER"⟩ next
private def read (s : State) (next : Nat) : Result :=
  match s.owner, s.cursor with
  | some owner, some cursor =>
    let count := min owner.maxReadBytes owner.maxBufferedBytes
    if count == 0 then fatal s ⟨.unavailable,"EVENTSOURCE_READ_UNAVAILABLE"⟩ next else
    let (effect,g) := ScopedStream.readStream.invoke ⟨next⟩
      ⟨owner.epoch,cursor.resource.id,cursor.base.offset,count⟩
    ({ s with pending := some ⟨next,.reading⟩ },[effect],[],g.nextId)
  | _, _ => fatal s ⟨.runtimeError,"MISSING_EVENTSOURCE_RESOURCE"⟩ next
private def reconnect (s : State) (error : PluginError) (next : Nat) : Result :=
  if s.bytes.parser.retryMs > 2147483647 then fatal s ⟨.unavailable,"RETRY_TIMER_UNAVAILABLE"⟩ next else
  let (effect,g) := (EffectIdGen.mk next).sleepMs s.bytes.parser.retryMs
  ({ s with
     phase := .waiting, cursor := none, pending := some ⟨next,.reconnect⟩,
     bytes := ⟨reconnectParser s.bytes.parser, {}, []⟩ },[effect],[.error error true],g.nextId)
private def failed (s : State) (error : PluginError) (next : Nat) : Result :=
  if error.code == .runtimeError && ["TIMEOUT_UNKNOWN_OUTCOME","NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME","TRUNCATED_HTTP_BODY"].contains error.message then
    reconnect s error next
  else fatal s error next
private def mime (headers : List (String × String)) : Bool :=
  match headers.find? (fun p => p.1.toLower == "content-type") with
  | none => false
  | some (_, value) => ((value.splitOn ";").head!).trimAscii.toString.toLower == "text/event-stream"
private def handlePending (s : State) (p : Pending) (response : EffectResp) (next : Nat) : Result :=
  match p.kind with
  | .probe => match ScopedStream.capabilities.settle? p.id response with
    | none => noChange s next
    | some (.rejected e) => fatal s e next
    | some (.ok cap) =>
      if !ScopedStream.admitsMethod cap .get then fatal s ⟨.unavailable,"SCOPED_EVENTSOURCE_UNAVAILABLE"⟩ next else
      let (effect,g) := ScopedStream.ownerSession.subscribe ⟨next⟩ ()
      ({ s with pending := none,ownerSub := some next },[effect],[],g.nextId)
  | .opening => match ScopedStream.openStream.settle? p.id response with
    | none => noChange s next
    | some (.rejected e) => failed s e next
    | some (.ok opened) =>
      if opened.status != 200 || !mime opened.headers then fatal s ⟨.runtimeError,"EVENTSOURCE_HTTP_STATUS_OR_MIME"⟩ next else
      match s.config, s.owner with
      | some cfg, some owner => match ScopedStream.start owner opened cfg.maxConnectionBytes with
        | none => fatal s ⟨.runtimeError,"INVALID_EVENTSOURCE_RESOURCE"⟩ next
        | some cursor =>
          let (state,effects,notices,next) := read { s with phase := .open,cursor := some cursor,pending := none } next
          (state,effects,.opened :: notices,next)
      | _,_ => fatal s ⟨.runtimeError,"MISSING_EVENTSOURCE_OWNER"⟩ next
  | .reading => match ScopedStream.readStream.settle? p.id response with
    | none => noChange s next
    | some (.rejected e) => failed s e next
    | some (.ok chunk) => match s.owner,s.cursor with
      | some owner,some cursor =>
        let count := min owner.maxReadBytes owner.maxBufferedBytes
        match ScopedStream.accept cursor ⟨owner.epoch,cursor.resource.id,cursor.base.offset,count⟩ chunk,decodeBase64 chunk.dataBase64 with
        | some cursor,some bytes =>
            let result := feedBytes s.bytes bytes
            let parser := result.state
            let s := { s with cursor := some cursor,bytes := parser,pending := none }
            let (state,effects,notices,next) := match result.failure with
              | some message => fatal s ⟨.runtimeError,message⟩ next
              | none => if chunk.eof then
              match finishBytes parser with
              | .error message => fatal s ⟨.runtimeError,message⟩ next
              | .ok parser => reconnect { s with bytes := ⟨parser,{},[]⟩ } ⟨.runtimeError,"EVENTSOURCE_EOF"⟩ next
              else read s next
            (state,effects,result.events.map Notice.message ++ notices,next)
        | _,_ => fatal s ⟨.runtimeError,"INVALID_EVENTSOURCE_CHUNK"⟩ next
      | _,_ => fatal s ⟨.runtimeError,"MISSING_EVENTSOURCE_RESOURCE"⟩ next
  | .reconnect => match response with
    | .timerFired id => if id == p.id && s.phase == .waiting then beginOpen { s with pending := none } next else noChange s next
    | _ => noChange s next

def step (s : State) (input : Input) (next : Nat) : Result :=
  match input with
  | .close =>
    let (effects,n) := unsubscribe s next
    (stopped s,effects,[],n)
  | .start cfg =>
    let (effects,n) := unsubscribe s next
    let state : State := { config := some cfg,phase := .connecting }
    if cfg.withCredentials then
      let (state,more,notices,n) := fatal state ⟨.unavailable,"EVENTSOURCE_CREDENTIALS_UNAVAILABLE"⟩ n
      (state,effects++more,notices,n)
    else if cfg.timeoutMs == 0 || cfg.timeoutMs > 300000 || cfg.maxConnectionBytes == 0 || cfg.maxConnectionBytes > 8388608 then
      let (state,more,notices,n) := fatal state ⟨.invalidArgs,"INVALID_EVENTSOURCE_BOUNDS"⟩ n
      (state,effects++more,notices,n)
    else
      let (effect,g) := ScopedStream.capabilities.invoke ⟨n⟩ ()
      ({ state with pending := some ⟨n,.probe⟩ },effects++[effect],[],g.nextId)
  | .effect response =>
    if s.phase == .closed then noChange s next else
    match s.ownerSub.bind (fun sub => ScopedStream.ownerSession.matchEvent? sub response) with
    | some (_, .rejected e) => fatal s e next
    | some (_, .ok owner) => if s.owner.isSome then noChange s next else beginOpen { s with owner := some owner } next
    | none => match s.pending with
      | none => noChange s next
      | some p => handlePending s p response next

theorem close_retires_pending (s : State) (n : Nat) : (step s .close n).1.pending = none := by
  simp [step,stopped]

theorem closed_ignores (s : State) (response : EffectResp) (n : Nat) (h : s.phase = .closed) :
    step s (.effect response) n = (s,[],[],n) := by simp [step,h,noChange]
end LakeportTransport.EventSource.Client
