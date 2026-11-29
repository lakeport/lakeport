import LakeportStyle.App
import LakeportDataCodec.Payload
import LakeportEffects.Types
/-!
# `LakeportEffects.Codec` — LPDT Wire Payloads & `StyledApp` Command/Named Codecs

Bridges typed `EffectReq` / `EffectResp` values to:
* `Lakeport.Signals.Term` command carriers (`effectTermTypeId = 0x4C504546`) for `StyledApp`
* Canonical LPDT `DataCodec` wire payloads (`moduleEpoch = 1`, `effectLimits`)
* `StyledApp.commandImage` (`effectCommandImage`, `EffectReq.withFallbackCommandImage`)
* `StyledApp.decodeNamed` (`decodeEffectNamed?` on `EFFECT_RESPONSE_ID = 5`)
-/

namespace Lakeport.Signals

/-- UTF-8 string `DataCode` alias (LPDT wire tag 4, `.string`). -/
abbrev DataCode.utf8 : DataCode := .string

end Lakeport.Signals

namespace LakeportEffects

/-- UTF-8 string `DataCode` alias in `LakeportEffects` scope. -/
abbrev utf8 : Lakeport.Signals.DataCode := Lakeport.Signals.DataCode.utf8

/-- Explicit LPDT `DataCodec.Limits` for effect requests and responses:
    `maxBytes = 1048576` (1 MiB), `maxDepth = 32`, `maxNatBytes = 16` (matching `EFFECT_LIMITS`
    in `web-runtime/messages.mjs`). Exceeding this limit returns an encoding error rather than
    truncating. Outbound commands are also subject to `StyledApp.profile` (`Session2.Profile`)
    per-step `BatchBounds` (`maxCount` and `maxTotalBytes`). -/
def effectLimits : Lakeport.DataCodec.Limits := ⟨1048576, 32, 16, by decide⟩

/-- Outbound wire `DataCode`: `(opTag : Nat) × (reqId : Nat) × (arg1 : String) × (arg2 : String)`. -/
def effectReqCode : Lakeport.Signals.DataCode :=
  .prod .nat (.prod .nat (.prod .string .string))

theorem effectReqCode_eq_utf8 :
    effectReqCode = .prod .nat (.prod .nat (.prod Lakeport.Signals.DataCode.utf8 Lakeport.Signals.DataCode.utf8)) :=
  rfl

/-- Inbound wire `DataCode`: `(kindTag : Nat) × (reqId : Nat) × (statusOrFound : Nat) × (payload : String)`. -/
def effectRespCode : Lakeport.Signals.DataCode :=
  .prod .nat (.prod .nat (.prod .nat .string))

/-! ## Structured `Signals.Term` Representation for `StyledApp` Commands -/

/-- Distinct `Term.ctor` type identifier (`"LPEF"`, `0x4C504546`) for effect request commands. -/
def effectTermTypeId : Nat := 0x4C504546

namespace EffectReq

/-- Embed a typed `EffectReq` into `Lakeport.Signals.Term` (`Term.ctor effectTermTypeId opTag payload`). -/
def toTerm : EffectReq → Lakeport.Signals.Term
  | .httpGet reqId url =>
    .ctor effectTermTypeId 1 (.pair (.nat reqId) (.string url))
  | .httpPost reqId url body =>
    .ctor effectTermTypeId 2 (.pair (.nat reqId) (.pair (.string url) (.string body)))
  | .kvGet reqId key =>
    .ctor effectTermTypeId 3 (.pair (.nat reqId) (.string key))
  | .kvSet reqId key value =>
    .ctor effectTermTypeId 4 (.pair (.nat reqId) (.pair (.string key) (.string value)))
  | .kvDelete reqId key =>
    .ctor effectTermTypeId 5 (.pair (.nat reqId) (.string key))
  | .sleepMs reqId ms =>
    .ctor effectTermTypeId 6 (.pair (.nat reqId) (.nat ms))
  | .clipboardWrite reqId text =>
    .ctor effectTermTypeId 7 (.pair (.nat reqId) (.string text))
  | .haptic reqId style =>
    .ctor effectTermTypeId 8 (.pair (.nat reqId) (.nat style.toTag))
  | .wsConnect reqId url protocol =>
    .ctor effectTermTypeId 9 (.pair (.nat reqId) (.pair (.string url) (.string protocol)))
  | .wsSend reqId connId payload =>
    .ctor effectTermTypeId 10 (.pair (.nat reqId) (.pair (.nat connId) (.string payload)))
  | .wsClose reqId connId reason =>
    .ctor effectTermTypeId 11 (.pair (.nat reqId) (.pair (.nat connId) (.string reason)))
  | .httpRequest reqId method url headers body =>
    .ctor effectTermTypeId 12
      (.pair (.nat reqId) (.pair (.nat method.toTag)
        (.pair (.string url) (.pair (.string (WirePack.encodeHeaders headers)) (.string body)))))
  | .httpStream reqId method url headers body =>
    .ctor effectTermTypeId 13
      (.pair (.nat reqId) (.pair (.nat method.toTag)
        (.pair (.string url) (.pair (.string (WirePack.encodeHeaders headers)) (.string body)))))
  | .httpCancel reqId targetReqId =>
    .ctor effectTermTypeId 14 (.pair (.nat reqId) (.nat targetReqId))
  | .wsSendBytes reqId connId base64 =>
    .ctor effectTermTypeId 15 (.pair (.nat reqId) (.pair (.nat connId) (.string base64)))
  | .pluginInvoke reqId pluginId method payload =>
    .ctor effectTermTypeId 16
      (.pair (.nat reqId) (.pair (.string pluginId) (.pair (.string method) (.string payload))))
  | .pluginSubscribe reqId pluginId event payload =>
    .ctor effectTermTypeId 17
      (.pair (.nat reqId) (.pair (.string pluginId) (.pair (.string event) (.string payload))))
  | .pluginUnsubscribe reqId subId =>
    .ctor effectTermTypeId 18 (.pair (.nat reqId) (.nat subId))

/-- Extract an `EffectReq` from a `Lakeport.Signals.Term` if it carries `effectTermTypeId`. -/
def ofTerm? : Lakeport.Signals.Term → Option EffectReq
  | .ctor id 1 (.pair (.nat reqId) (.string url)) =>
    if id = effectTermTypeId then some (.httpGet reqId url) else none
  | .ctor id 2 (.pair (.nat reqId) (.pair (.string url) (.string body))) =>
    if id = effectTermTypeId then some (.httpPost reqId url body) else none
  | .ctor id 3 (.pair (.nat reqId) (.string key)) =>
    if id = effectTermTypeId then some (.kvGet reqId key) else none
  | .ctor id 4 (.pair (.nat reqId) (.pair (.string key) (.string value))) =>
    if id = effectTermTypeId then some (.kvSet reqId key value) else none
  | .ctor id 5 (.pair (.nat reqId) (.string key)) =>
    if id = effectTermTypeId then some (.kvDelete reqId key) else none
  | .ctor id 6 (.pair (.nat reqId) (.nat ms)) =>
    if id = effectTermTypeId then some (.sleepMs reqId ms) else none
  | .ctor id 7 (.pair (.nat reqId) (.string text)) =>
    if id = effectTermTypeId then some (.clipboardWrite reqId text) else none
  | .ctor id 8 (.pair (.nat reqId) (.nat styleTag)) =>
    if id = effectTermTypeId then
      (HapticStyle.ofTag? styleTag).map (.haptic reqId)
    else none
  | .ctor id 9 (.pair (.nat reqId) (.pair (.string url) (.string protocol))) =>
    if id = effectTermTypeId then some (.wsConnect reqId url protocol) else none
  | .ctor id 10 (.pair (.nat reqId) (.pair (.nat connId) (.string payload))) =>
    if id = effectTermTypeId then some (.wsSend reqId connId payload) else none
  | .ctor id 11 (.pair (.nat reqId) (.pair (.nat connId) (.string reason))) =>
    if id = effectTermTypeId then some (.wsClose reqId connId reason) else none
  | .ctor id 12 (.pair (.nat reqId) (.pair (.nat mTag) (.pair (.string url) (.pair (.string hsStr) (.string body))))) =>
    if id = effectTermTypeId then
      match HttpMethod.ofTag? mTag, WirePack.decodeHeaders hsStr with
      | some m, some hs => some (.httpRequest reqId m url hs body)
      | _, _ => none
    else none
  | .ctor id 13 (.pair (.nat reqId) (.pair (.nat mTag) (.pair (.string url) (.pair (.string hsStr) (.string body))))) =>
    if id = effectTermTypeId then
      match HttpMethod.ofTag? mTag, WirePack.decodeHeaders hsStr with
      | some m, some hs => some (.httpStream reqId m url hs body)
      | _, _ => none
    else none
  | .ctor id 14 (.pair (.nat reqId) (.nat targetReqId)) =>
    if id = effectTermTypeId then some (.httpCancel reqId targetReqId) else none
  | .ctor id 15 (.pair (.nat reqId) (.pair (.nat connId) (.string base64))) =>
    if id = effectTermTypeId then some (.wsSendBytes reqId connId base64) else none
  | .ctor id 16 (.pair (.nat reqId) (.pair (.string pluginId) (.pair (.string method) (.string payload)))) =>
    if id = effectTermTypeId then some (.pluginInvoke reqId pluginId method payload) else none
  | .ctor id 17 (.pair (.nat reqId) (.pair (.string pluginId) (.pair (.string event) (.string payload)))) =>
    if id = effectTermTypeId then some (.pluginSubscribe reqId pluginId event payload) else none
  | .ctor id 18 (.pair (.nat reqId) (.nat subId)) =>
    if id = effectTermTypeId then some (.pluginUnsubscribe reqId subId) else none
  | _ => none

/-- Exact `Term` round-trip for every `EffectReq`. -/
theorem ofTerm_toTerm (r : EffectReq) : EffectReq.ofTerm? r.toTerm = some r := by
  cases r with
  | haptic reqId style => cases style <;> rfl
  | httpRequest reqId method url headers body =>
    simp [EffectReq.toTerm, EffectReq.ofTerm?, HttpMethod.ofTag_toTag, WirePack.decodeHeaders_encodeHeaders]
  | httpStream reqId method url headers body =>
    simp [EffectReq.toTerm, EffectReq.ofTerm?, HttpMethod.ofTag_toTag, WirePack.decodeHeaders_encodeHeaders]
  | _ => rfl

end EffectReq

/-! ## Outbound `EffectReq` Wire Payloads & Command Images -/

/-- Wire tuple encoded as a nested `Signals.Term` pair matching `effectReqCode`. -/
def effectReqWireTerm (r : EffectReq) : Lakeport.Signals.Term :=
  let (op, reqId, arg1, arg2) := r.toWireTuple
  .pair (.nat op) (.pair (.nat reqId) (.pair (.string arg1) (.string arg2)))

/-- LPDT `DataCodec.Payload` for an outbound `EffectReq` (`moduleEpoch = 1`). -/
def effectReqPayload (r : EffectReq) : Lakeport.DataCodec.Payload :=
  ⟨moduleEpoch, effectReqCode, effectReqWireTerm r⟩

/-- Encode an outbound `EffectReq` into LPDT wire bytes (`moduleEpoch = 1`, `effectLimits`). -/
def encodeEffectReqBytes (r : EffectReq) :
    Except Lakeport.DataCodec.Error Lakeport.DataCodec.Bytes :=
  Lakeport.DataCodec.encodePayload effectLimits (effectReqPayload r)

/-- Decode an outbound `EffectReq` from LPDT wire bytes (`moduleEpoch = 1`, `effectLimits`). -/
def decodeEffectReqBytes (bytes : Lakeport.DataCodec.Bytes) :
    Except LakeportStyle.InboundError EffectReq :=
  match Lakeport.DataCodec.decodePayload effectLimits bytes with
  | .error err => .error (.codec err)
  | .ok p =>
    if p.moduleEpoch ≠ moduleEpoch then
      .error .wrongModuleEpoch
    else
      match p.code, p.term with
      | .prod .nat (.prod .nat (.prod .string .string)),
        .pair (.nat op) (.pair (.nat reqId) (.pair (.string arg1) (.string arg2))) =>
        match EffectReq.ofWireTuple? (op, reqId, arg1, arg2) with
        | some req => .ok req
        | none => .error (.codec .badTag)
      | _, _ => .error (.codec .badTag)

/-- `StyledApp.commandImage` encoder exclusively for `EffectReq` command terms. -/
def effectCommandImage (t : Lakeport.Signals.Term) :
    Except LakeportStyle.CommandError Lakeport.DataCodec.Bytes :=
  match EffectReq.ofTerm? t with
  | some r => (encodeEffectReqBytes r).mapError .codec
  | none => .error .notCommand

/-- Compose `effectCommandImage` ahead of an application fallback command encoder. -/
def EffectReq.withFallbackCommandImage
    (fallback : Lakeport.Signals.Term → Except LakeportStyle.CommandError Lakeport.DataCodec.Bytes :=
      LakeportStyle.Named.natCommandImage)
    (t : Lakeport.Signals.Term) :
    Except LakeportStyle.CommandError Lakeport.DataCodec.Bytes :=
  match EffectReq.ofTerm? t with
  | some r => (encodeEffectReqBytes r).mapError .codec
  | none => fallback t

/-! ## Inbound `EffectResp` Wire Payloads & Named-Message Decoder -/

/-- Inbound response tuple encoded as a nested `Signals.Term` pair matching `effectRespCode`. -/
def effectRespWireTerm (resp : EffectResp) : Lakeport.Signals.Term :=
  let (op, reqId, statusOrFound, body) := resp.toTuple
  .pair (.nat op) (.pair (.nat reqId) (.pair (.nat statusOrFound) (.string body)))

/-- LPDT `DataCodec.Payload` for an inbound `EffectResp` (`moduleEpoch = 1`). -/
def effectRespPayload (resp : EffectResp) : Lakeport.DataCodec.Payload :=
  ⟨moduleEpoch, effectRespCode, effectRespWireTerm resp⟩

/-- Encode an inbound `EffectResp` into LPDT wire bytes (`moduleEpoch = 1`, `effectLimits`). -/
def encodeEffectRespBytes (resp : EffectResp) :
    Except Lakeport.DataCodec.Error Lakeport.DataCodec.Bytes :=
  Lakeport.DataCodec.encodePayload effectLimits (effectRespPayload resp)

/-- Decode an inbound `EffectResp` from LPDT wire bytes (`moduleEpoch = 1`, `effectLimits`). -/
def decodeEffectRespBytes (bytes : Lakeport.DataCodec.Bytes) :
    Except LakeportStyle.InboundError EffectResp :=
  match Lakeport.DataCodec.decodePayload effectLimits bytes with
  | .error err => .error (.codec err)
  | .ok p =>
    if p.moduleEpoch ≠ moduleEpoch then
      .error .wrongModuleEpoch
    else
      match p.code, p.term with
      | .prod .nat (.prod .nat (.prod .nat .string)),
        .pair (.nat op) (.pair (.nat reqId) (.pair (.nat statusOrFound) (.string body))) =>
        match EffectResp.ofTuple? (op, reqId, statusOrFound, body) with
        | some resp => .ok resp
        | none => .error (.codec .badTag)
      | _, _ => .error (.codec .badTag)

/-- Decode inbound `named` message `EFFECT_RESPONSE_ID` (`5`); returns `none` for all other IDs. -/
def decodeEffectNamed? (id : Nat) (bytes : Lakeport.DataCodec.Bytes) :
    Option (Except LakeportStyle.InboundError EffectResp) :=
  if id = EFFECT_RESPONSE_ID then
    some (decodeEffectRespBytes bytes)
  else
    none

end LakeportEffects
