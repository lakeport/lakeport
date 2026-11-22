import LakeportStyle.App
/-!
# `LakeportRouter.Protocol` — Wire2 named-message codecs for host navigation

Standard inbound named messages dispatched by `boot.mjs` (web) and `LakeportSession.java` (Android):
* `navigateId = 3`: DataCodec payload, module epoch `0`, code `.string`, term `.string url`.
* `backId = 4`: DataCodec payload, module epoch `0`, code `.unit`, term `.unit`.
-/
namespace LakeportRouter
open Lakeport
open Lakeport.Signals

/-- Payload limits for router named messages (`⟨2048, 32, 16⟩`). -/
def routerLimits : DataCodec.Limits := ⟨2048, 32, 16, by decide⟩

/-- Inbound named-message id for deep-link / URL navigation (`named` 3). -/
def navigateId : Nat := 3

/-- Inbound named-message id for host back navigation (`named` 4). -/
def backId : Nat := 4

/-- Decoded inbound host navigation message. -/
inductive RouterMsg where
  | navigate (url : String)
  | back
  deriving DecidableEq, Inhabited

/-- Encode a `navigate` DataCodec payload (`moduleEpoch = 0`, `.string`). -/
def encodeNavigate (url : String) : Except DataCodec.Error DataCodec.Bytes :=
  DataCodec.encodePayload routerLimits ⟨0, .string, .string url⟩

/-- Decode a `navigate` DataCodec payload (`named` 3). -/
def decodeNavigate (bytes : DataCodec.Bytes) : Except LakeportStyle.InboundError String := do
  let p ← (DataCodec.decodePayload routerLimits bytes).mapError .codec
  if p.moduleEpoch != 0 then throw .wrongModuleEpoch
  match p.code, p.term with
  | .string, .string url => pure url
  | _, _ => throw (.codec .badTag)

/-- Encode a `back` DataCodec payload (`moduleEpoch = 0`, `.unit`). -/
def encodeBack : Except DataCodec.Error DataCodec.Bytes :=
  DataCodec.encodePayload routerLimits ⟨0, .unit, .unit⟩

/-- Decode a `back` DataCodec payload (`named` 4). -/
def decodeBack (bytes : DataCodec.Bytes) : Except LakeportStyle.InboundError Unit := do
  let p ← (DataCodec.decodePayload routerLimits bytes).mapError .codec
  if p.moduleEpoch != 0 then throw .wrongModuleEpoch
  match p.code, p.term with
  | .unit, .unit => pure ()
  | _, _ => throw (.codec .badTag)

/-- Decode `navigateId` (3) or `backId` (4); returns `none` for application-specific message ids. -/
def decodeRouterNamed? (id : Nat) (bytes : DataCodec.Bytes) :
    Option (Except LakeportStyle.InboundError RouterMsg) :=
  if id == navigateId then
    some (match decodeNavigate bytes with
      | .ok url => .ok (.navigate url)
      | .error err => .error err)
  else if id == backId then
    some (match decodeBack bytes with
      | .ok () => .ok .back
      | .error err => .error err)
  else
    none

end LakeportRouter
