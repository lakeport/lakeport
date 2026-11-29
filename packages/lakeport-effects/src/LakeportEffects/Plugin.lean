import LakeportEffects.Types
/-!
# `LakeportEffects.Plugin` — Capacitor / Expo-Modules Style Typed Native Plugin SDK

Provides a pure, kernel-verified Lean 4 authoring contract (`PluginMethod`, `PluginEvent`,
`PluginError`, `PluginOutcome`) for wrapping platform-specific native code (Swift / Kotlin-Java /
C / C++ / Web ESM) behind typed Lean modules such as `@lakeport/on-device-ai`.

Key Capacitor-style guarantees:
* Every native plugin method decodes into `PluginOutcome Resp`:
  - `.ok value` when the platform implements the plugin and returns a valid wire payload
  - `.rejected err` (`err.code = .unsupportedPlatform`, `.unavailable`, `.permissionDenied`, …)
    when invoked on a platform that does not implement the plugin or when the native call fails
* Response decode failures map deterministically to `.runtimeError`.
  Native code, OS APIs, and host lifecycle enforcement remain trusted boundaries;
  these pure descriptors do not prove that a plugin cannot crash.
-/
namespace LakeportEffects

/-- Structured native plugin failure surfaced to application state machines. -/
structure PluginError where
  code : PluginErrorCode
  message : String
  deriving DecidableEq, Repr, Inhabited

/-- Typed outcome of a native plugin invocation (`pluginInvoke`). -/
inductive PluginOutcome (α : Type) where
  | ok (value : α)
  | rejected (error : PluginError)
  deriving DecidableEq, Repr

instance [Inhabited α] : Inhabited (PluginOutcome α) := ⟨.ok default⟩

namespace PluginOutcome

/-- True iff the plugin call resolved with `.ok _`. -/
def isOk : PluginOutcome α → Bool
  | .ok _ => true
  | .rejected _ => false

/-- True iff the plugin call was rejected with `PluginErrorCode.unsupportedPlatform`. -/
def isUnsupportedPlatform : PluginOutcome α → Bool
  | .rejected e => e.code == .unsupportedPlatform
  | .ok _ => false

/-- Map a function over a successful `.ok` plugin result, leaving `.rejected` unchanged. -/
def map (f : α → β) : PluginOutcome α → PluginOutcome β
  | .ok v => .ok (f v)
  | .rejected e => .rejected e

end PluginOutcome

/-- Lawful typed RPC method descriptor for a Lakeport native plugin (`pluginId`, `method`). -/
structure PluginMethod (Req Resp : Type) where
  pluginId : String
  method : String
  encodeReq : Req → String
  decodeResp : String → Option Resp

namespace PluginMethod

/-- Build a typed `EffectReq.pluginInvoke` and advance `EffectIdGen`. -/
def invoke (m : PluginMethod Req Resp) (g : EffectIdGen) (req : Req) : EffectReq × EffectIdGen :=
  g.pluginInvoke m.pluginId m.method (m.encodeReq req)

/-- Match an inbound `EffectResp` for `expectedReqId` into a typed `PluginOutcome Resp`. -/
def settle? (m : PluginMethod Req Resp) (expectedReqId : Nat) : EffectResp → Option (PluginOutcome Resp)
  | .pluginResult id raw =>
    if id = expectedReqId then
      match m.decodeResp raw with
      | some v => some (.ok v)
      | none => some (.rejected ⟨.runtimeError, "invalid native plugin response payload"⟩)
    else none
  | .pluginError id code msg =>
    if id = expectedReqId then
      some (.rejected ⟨code, msg⟩)
    else none
  | _ => none

theorem settle?_unsupported (m : PluginMethod Req Resp) (id : Nat) (msg : String) :
    m.settle? id (.pluginError id .unsupportedPlatform msg) =
      some (.rejected ⟨.unsupportedPlatform, msg⟩) := by
  simp [settle?]

theorem settle?_ok {m : PluginMethod Req Resp} {id : Nat} {raw : String} {v : Resp}
    (h : m.decodeResp raw = some v) :
    m.settle? id (.pluginResult id raw) = some (.ok v) := by
  simp [settle?, h]

theorem settle?_other_id (m : PluginMethod Req Resp) {expected actual : Nat}
    (hne : actual ≠ expected) (code : PluginErrorCode) (msg : String) :
    m.settle? expected (.pluginError actual code msg) = none := by
  simp [settle?, hne]

end PluginMethod

/-- Lawful typed streaming event descriptor for a Lakeport native plugin (`pluginId`, `event`). -/
structure PluginStream (Cfg Ev : Type) where
  pluginId : String
  event : String
  encodeCfg : Cfg → String
  decodeEvent : String → Option Ev

namespace PluginStream

/-- Allocate a `pluginSubscribe` request (`subId = req.reqId`). -/
def subscribe (s : PluginStream Cfg Ev) (g : EffectIdGen) (cfg : Cfg) : EffectReq × EffectIdGen :=
  g.pluginSubscribe s.pluginId s.event (s.encodeCfg cfg)

/-- Decode an inbound `EffectResp` matching `subId` (either a streaming `pluginEvent` or a subscription `pluginError`). -/
def matchEvent? (s : PluginStream Cfg Ev) (subId : Nat) :
    EffectResp → Option (Nat × PluginOutcome Ev)
  | .pluginEvent id seq raw =>
    if id = subId then
      match s.decodeEvent raw with
      | some ev => some (seq, .ok ev)
      | none => some (seq, .rejected ⟨.runtimeError, "invalid native plugin event payload"⟩)
    else none
  | .pluginError id code msg =>
    if id = subId then
      some (0, .rejected ⟨code, msg⟩)
    else none
  | _ => none

end PluginStream

end LakeportEffects
