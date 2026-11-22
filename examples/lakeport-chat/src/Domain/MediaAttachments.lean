import LakeportEffects.Plugin
import LakeportJson.Codec
/-! Harbor Chat local media state. OS/FS calls use an owner-scoped subscription.
No remote path is accepted; opaque handles only. This reducer executes in Lean. -/
namespace Harbor.MediaAttachments
open LakeportEffects LakeportJson

def plugin := "dev.lakeport.media-device"
structure File where
  handle : String
  name : String
  mime : String
  byteLength : Nat
  id : String := ""
  base64 : String := ""
  deriving Repr, DecidableEq, Inhabited
structure State where
  owner : String := ""
  subscription : Option Nat := none
  pending : Option (Nat × String) := none
  queued : String := ""
  file : Option File := none
  offset : Nat := 0
  status : String := "Attach a photo or restore a saved draft"
  restoredText : Option String := none
  deriving Repr, Inhabited
inductive Event where
  | open (source : String)
  | save (text : String)
  | importFile (name mime base64 : String)
  | cancel
  | effect (response : EffectResp)
  deriving Repr

def obj (fields : List (String × Json)) := (Json.mkObj fields).compress
private def call (s : State) (op : String) (fields : List (String × Json)) (n : Nat) : State × List EffectReq × Nat :=
  ({ s with pending := some (n, op) },
   [.pluginInvoke n plugin ("attachment." ++ op ++ ".v1") (obj (("owner", toJson s.owner) :: fields))], n + 1)
private def string (j : Json) (key : String) := (j.getObjValAs? String key).toOption
private def nat (j : Json) (key : String) := (j.getObjValAs? Nat key).toOption
private def decodeFile (j : Json) : Option File := do
  let h ← string j "handle"
  let name ← string j "name"
  let mime ← string j "mime"
  let size ← nat j "byteLength"
  if h.isEmpty || size == 0 || size > 32768 || !mime.startsWith "image/" then none
  else some ⟨h, name, mime, size, "", ""⟩
private def fail (s : State) (message : String) : State := { s with pending := none, status := message }
private def read (s : State) (f : File) (n : Nat) :=
  call s "read" [("handle", toJson f.handle), ("offset", toJson s.offset), ("maxBytes", toJson (24576 : Nat))] n

private def begin (s : State) (source : String) (n : Nat) : State × List EffectReq × Nat :=
  if s.file.any (fun f => !f.handle.isEmpty) then
    call { s with queued := source } "release" [("handle", toJson (s.file.map (·.handle) |>.getD ""))] n
  else if source == "restore" then call s "draft.load" [] n
  else if source == "camera" || source == "camera-thumbnail" || source == "library" then
    call { s with status := "Choose a photo", file := none, offset := 0 } "pick" [("source", toJson source)] n
  else (fail s "Unknown media action", [], n)

def step (s : State) (event : Event) (n : Nat) : State × List EffectReq × Nat :=
  match event with
  | .open source =>
    if s.pending.isSome || (s.subscription.isSome && s.owner.isEmpty) then (s, [], n) else
    if s.owner.isEmpty then
      ({ s with subscription := some n, queued := source, status := "Opening private media session" },
        [.pluginSubscribe n plugin "attachment.owner.v1" "{}"], n + 1)
    else begin s source n
  | .save text =>
    if s.owner.isEmpty || s.pending.isSome then (fail s "Finish selecting media before saving draft", [], n)
    else call s "draft.save" [("text", toJson text), ("attachment", (s.file.bind fun f => if f.id.isEmpty then none else some f.id).map toJson |>.getD Json.null)] n
  | .importFile name mime base64 =>
    if s.owner.isEmpty || s.pending.isSome then (fail s "Open a media session before importing", [], n)
    else call { s with file := none, offset := 0 } "import" [("name", toJson name), ("mime", toJson mime), ("base64", toJson base64)] n
  | .cancel =>
    let commands := s.subscription.toList.map fun id => EffectReq.pluginUnsubscribe n id
    ({ status := "Media session cancelled; saved draft retained" }, commands, n + commands.length)
  | .effect response =>
    match response with
    | .pluginEvent id _ raw =>
      if s.subscription != some id || !s.owner.isEmpty then (s, [], n) else
      match (Json.parse raw).toOption.bind (fun j => string j "owner") with
      | some owner => if owner.isEmpty then (fail s "Invalid media owner", [], n)
        else begin { s with owner } s.queued n
      | none => (fail s "Invalid media owner response", [], n)
    | .pluginError id _ message =>
      if s.pending.any (fun p => p.1 == id) || s.subscription == some id then
        (fail s message, [], n) else (s, [], n)
    | .pluginResult id raw =>
      match s.pending with
      | none => (s, [], n)
      | some (expected, op) =>
        if id != expected then (s, [], n) else
        match (Json.parse raw).toOption with
        | none => (fail s "Invalid media response", [], n)
        | some j =>
          let s := { s with pending := none }
          if op == "pick" || op == "restore" || op == "import" then
            match decodeFile j with
            | none => (fail s "Invalid or oversized photo descriptor", [], n)
            | some f =>
              let f := { f with id := if op == "restore" then s.file.map (·.id) |>.getD "" else "" }
              read { s with file := some f, offset := 0, status := "Reading photo" } f n
          else if op == "read" then
            match s.file, string j "base64", nat j "offset", nat j "byteLength", (j.getObjValAs? Bool "eof").toOption with
            | some f, some chunk, some offset, some size, some eof =>
              if offset != s.offset || size == 0 || size > 24576 || s.offset + size > f.byteLength ||
                  chunk.utf8ByteSize > 32768 || eof != (s.offset + size == f.byteLength) then
                (fail s "Invalid bounded photo read", [], n)
              else
                let f := { f with base64 := f.base64 ++ chunk }
                let s := { s with file := some f, offset := s.offset + size }
                if eof then
                  if f.id.isEmpty then call s "persist" [("handle", toJson f.handle)] n
                  else ({ s with status := "Saved photo restored" }, [], n)
                else read s f n
            | _, _, _, _, _ => (fail s "Invalid photo chunk", [], n)
          else if op == "persist" then
            match s.file, string j "id" with
            | some f, some pid => ({ s with file := some { f with id := pid }, status := "Photo ready. Save draft or upload." }, [], n)
            | _, _ => (fail s "Invalid saved attachment ID", [], n)
          else if op == "release" then begin { s with file := none, offset := 0 } s.queued n
          else if op == "draft.load" then
            match string j "text" with
            | none => (fail s "Invalid saved draft", [], n)
            | some text =>
              let s := { s with restoredText := some text, status := "Draft restored" }
              match string j "attachment" with
              | none => (s, [], n)
              | some pid => call { s with file := some ({ handle := "", name := "", mime := "", byteLength := 0, id := pid } : File) } "restore" [("id", toJson pid)] n
          else if op == "draft.save" then ({ s with status := "Draft saved on this device" }, [], n)
          else (s, [], n)
    | _ => (s, [], n)

-- The actual reducer discards pending identities before late callbacks arrive.
theorem cancel_retires (s : State) (n : Nat) : (step s .cancel n).1.pending = none := rfl
theorem cancel_revokes_owner (s : State) (n : Nat) : (step s .cancel n).1.owner = "" := rfl
theorem late_result_after_cancel (s : State) (n id : Nat) (raw : String) :
    step (step s .cancel n).1 (.effect (.pluginResult id raw)) n = ((step s .cancel n).1, [], n) := rfl
end Harbor.MediaAttachments
