import LakeportEffects
import LakeportStyle
/-!
# `@lakeport/on-device-ai` (`LakeportOnDeviceAi`)

Reference Capacitor / Expo-Modules style cross-platform native plugin for Lakeport:
* **macOS & iOS (`native/apple/OnDeviceAiPlugin.swift`)**: Uses Apple FoundationModels
  `SystemLanguageModel.default.availability`, `LanguageModelSession.respond` and `streamResponse`
  on macOS 26 / iOS 26+. Unsupported hardware, disabled Intelligence and unready models reject
  explicitly. No NaturalLanguage/string heuristic substitution.
* **Android (`native/android/OnDeviceAiPlugin.java`)**: Native badge is implemented; AI operations
  return `UNAVAILABLE` until an ML Kit GenAI adapter is linked. AICore installation alone does
  not establish model access.
* **Web (`native/web/on-device-ai.mjs`)**: Requires `LanguageModel.availability() == "available"`;
  reports streaming only when the created session exposes `promptStreaming`. No model downloads,
  heuristic, legacy experimental API or remote execution fallback.
* **Linux & Windows**: Zero native plugin linked — host deterministically settles every invocation
  with `PluginOutcome.rejected ⟨.unsupportedPlatform, …⟩` and renders `<IntelligenceBadge>`'s
  pure `.lp` fallback children without crashing.
-/
namespace LakeportOnDeviceAi

open LakeportEffects

/-- Canonical plugin identifier matching `[lakeport.plugin].id`. -/
def pluginId : String := "dev.lakeport.on-device-ai"

/-- Canonical native view identifier mounted by `IntelligenceBadge`. -/
def badgeViewType : String := "dev.lakeport.on-device-ai.badge"

/-- Underlying native on-device intelligence runtime selected by the host. -/
inductive AiBackend where
  | appleIntelligence
  | appleNaturalLanguage
  | androidAiCore
  | webBuiltInAi
  | unavailable
  deriving DecidableEq, Repr, Inhabited

namespace AiBackend

def toWire : AiBackend → String
  | .appleIntelligence => "apple-intelligence"
  | .appleNaturalLanguage => "apple-nl"
  | .androidAiCore => "android-aicore"
  | .webBuiltInAi => "web-builtin-ai"
  | .unavailable => "unavailable"

def ofWire? : String → Option AiBackend
  | "apple-intelligence" => some .appleIntelligence
  | "apple-nl" => some .appleNaturalLanguage
  | "android-aicore" => some .androidAiCore
  | "web-builtin-ai" => some .webBuiltInAi
  | "unavailable" => some .unavailable
  | _ => none

theorem ofWire_toWire (b : AiBackend) : ofWire? (toWire b) = some b := by
  cases b <;> rfl

end AiBackend

/-- Structured capability report from `availabilityMethod`. -/
structure Availability where
  available : Bool
  backend : AiBackend
  modelName : String
  supportsStreaming : Bool
  deriving DecidableEq, Repr, Inhabited

/-- Tone selector for `rewriteMethod`. -/
inductive RewriteTone where
  | concise
  | friendly
  | professional
  | proofread
  deriving DecidableEq, Repr, Inhabited

namespace RewriteTone

def toWire : RewriteTone → String
  | .concise => "concise"
  | .friendly => "friendly"
  | .professional => "professional"
  | .proofread => "proofread"

def ofWire? : String → Option RewriteTone
  | "concise" => some .concise
  | "friendly" => some .friendly
  | "professional" => some .professional
  | "proofread" => some .proofread
  | _ => none

theorem ofWire_toWire (t : RewriteTone) : ofWire? (toWire t) = some t := by
  cases t <;> rfl

end RewriteTone

/-- Request payload for `summarizeMethod`. -/
structure SummarizeReq where
  text : String
  maxSentences : Nat := 2
  deriving DecidableEq, Repr, Inhabited

/-- Request payload for `rewriteMethod`. -/
structure RewriteReq where
  text : String
  tone : RewriteTone := .concise
  deriving DecidableEq, Repr, Inhabited

/-- Structured output from `summarizeMethod` and `rewriteMethod`. -/
structure TextOutput where
  output : String
  backend : AiBackend
  deriving DecidableEq, Repr, Inhabited

/-- Streaming token delta emitted by `streamPrompt`. -/
structure StreamChunk where
  delta : String
  done : Bool
  deriving DecidableEq, Repr, Inhabited

/-! ## WirePack Codecs & Kernel-Verified Round-Trip Proofs -/

private def encodeBoolWire (b : Bool) : String := if b then "1" else "0"

private def decodeBoolWire? : String → Option Bool
  | "1" => some true
  | "0" => some false
  | _ => none

private theorem decodeBoolWire_encodeBoolWire (b : Bool) :
    decodeBoolWire? (encodeBoolWire b) = some b := by
  cases b <;> rfl

def encodeAvailability (a : Availability) : String :=
  WirePack.packPair (encodeBoolWire a.available)
    (WirePack.packPair a.backend.toWire
      (WirePack.packPair (encodeBoolWire a.supportsStreaming) a.modelName))

def decodeAvailability? (raw : String) : Option Availability :=
  match WirePack.unpackPair raw with
  | none => none
  | some (availStr, r1) =>
    match WirePack.unpackPair r1 with
    | none => none
    | some (backendStr, r2) =>
      match WirePack.unpackPair r2 with
      | none => none
      | some (streamStr, modelName) =>
        match decodeBoolWire? availStr, AiBackend.ofWire? backendStr, decodeBoolWire? streamStr with
        | some avail, some backend, some supStream =>
          some { available := avail, backend := backend, modelName := modelName, supportsStreaming := supStream }
        | _, _, _ => none

theorem decodeAvailability_encodeAvailability (a : Availability) :
    decodeAvailability? (encodeAvailability a) = some a := by
  rcases a with ⟨avail, backend, modelName, supStream⟩
  simp [encodeAvailability, decodeAvailability?, WirePack.unpackPair_packPair,
    decodeBoolWire_encodeBoolWire, AiBackend.ofWire_toWire]

def encodeSummarizeReq (r : SummarizeReq) : String :=
  WirePack.packPair (Nat.repr r.maxSentences) r.text

def decodeSummarizeReq? (raw : String) : Option SummarizeReq :=
  match WirePack.unpackPair raw with
  | none => none
  | some (nStr, txt) =>
    match String.toNat? nStr with
    | some n => some { text := txt, maxSentences := n }
    | none => none

def encodeRewriteReq (r : RewriteReq) : String :=
  WirePack.packPair r.tone.toWire r.text

def decodeRewriteReq? (raw : String) : Option RewriteReq :=
  match WirePack.unpackPair raw with
  | none => none
  | some (toneStr, txt) =>
    match RewriteTone.ofWire? toneStr with
    | some tone => some { text := txt, tone := tone }
    | none => none

theorem decodeRewriteReq_encodeRewriteReq (r : RewriteReq) :
    decodeRewriteReq? (encodeRewriteReq r) = some r := by
  rcases r with ⟨txt, tone⟩
  simp [encodeRewriteReq, decodeRewriteReq?, WirePack.unpackPair_packPair, RewriteTone.ofWire_toWire]

def encodeTextOutput (o : TextOutput) : String :=
  WirePack.packPair o.backend.toWire o.output

def decodeTextOutput? (raw : String) : Option TextOutput :=
  match WirePack.unpackPair raw with
  | none => none
  | some (bStr, out) =>
    match AiBackend.ofWire? bStr with
    | some b => some { output := out, backend := b }
    | none => none

theorem decodeTextOutput_encodeTextOutput (o : TextOutput) :
    decodeTextOutput? (encodeTextOutput o) = some o := by
  rcases o with ⟨out, b⟩
  simp [encodeTextOutput, decodeTextOutput?, WirePack.unpackPair_packPair, AiBackend.ofWire_toWire]

def encodeStreamChunk (c : StreamChunk) : String :=
  WirePack.packPair (encodeBoolWire c.done) c.delta

def decodeStreamChunk? (raw : String) : Option StreamChunk :=
  match WirePack.unpackPair raw with
  | none => none
  | some (doneStr, delta) =>
    match decodeBoolWire? doneStr with
    | some d => some { delta := delta, done := d }
    | none => none

theorem decodeStreamChunk_encodeStreamChunk (c : StreamChunk) :
    decodeStreamChunk? (encodeStreamChunk c) = some c := by
  rcases c with ⟨delta, d⟩
  simp [encodeStreamChunk, decodeStreamChunk?, WirePack.unpackPair_packPair, decodeBoolWire_encodeBoolWire]

/-! ## Typed Plugin RPC & Streaming Descriptors -/

/-- Probe executable on-device AI readiness; unsupported/unintegrated platforms report unavailable. -/
def availabilityMethod : PluginMethod Unit Availability where
  pluginId := pluginId
  method := "availability"
  encodeReq := fun _ => ""
  decodeResp := decodeAvailability?

/-- Summarize text on-device (`maxSentences` sentences). -/
def summarizeMethod : PluginMethod SummarizeReq TextOutput where
  pluginId := pluginId
  method := "summarize"
  encodeReq := encodeSummarizeReq
  decodeResp := decodeTextOutput?

/-- Rewrite text on-device in the requested `RewriteTone`. -/
def rewriteMethod : PluginMethod RewriteReq TextOutput where
  pluginId := pluginId
  method := "rewrite"
  encodeReq := encodeRewriteReq
  decodeResp := decodeTextOutput?

/-- Stream incremental on-device prompt tokens (`pluginSubscribe` / `pluginEvent`). -/
def streamPrompt : PluginStream String StreamChunk where
  pluginId := pluginId
  event := "streamPrompt"
  encodeCfg := id
  decodeEvent := decodeStreamChunk?

/-- Capacitor-style rejection guarantee: on Linux / Windows (or any host without this plugin),
    an `.unsupportedPlatform` error response settles deterministically without crashing. -/
theorem summarize_unsupported_platform (reqId : Nat) (msg : String) :
    summarizeMethod.settle? reqId (.pluginError reqId .unsupportedPlatform msg) =
      some (.rejected ⟨.unsupportedPlatform, msg⟩) :=
  PluginMethod.settle?_unsupported summarizeMethod reqId msg

theorem summarize_ok_roundtrip (reqId : Nat) (out : TextOutput) :
    summarizeMethod.settle? reqId (.pluginResult reqId (encodeTextOutput out)) =
      some (.ok out) :=
  PluginMethod.settle?_ok (decodeTextOutput_encodeTextOutput out)

theorem availability_ok_roundtrip (reqId : Nat) (a : Availability) :
    availabilityMethod.settle? reqId (.pluginResult reqId (encodeAvailability a)) =
      some (.ok a) := by
  simp [availabilityMethod, PluginMethod.settle?, decodeAvailability_encodeAvailability]

theorem rewrite_ok_roundtrip (reqId : Nat) (out : TextOutput) :
    rewriteMethod.settle? reqId (.pluginResult reqId (encodeTextOutput out)) =
      some (.ok out) := by
  simp [rewriteMethod, PluginMethod.settle?, decodeTextOutput_encodeTextOutput]

theorem streamPrompt_event_roundtrip (subId seq : Nat) (c : StreamChunk) :
    streamPrompt.matchEvent? subId (.pluginEvent subId seq (encodeStreamChunk c)) =
      some (seq, .ok c) := by
  simp [streamPrompt, PluginStream.matchEvent?, decodeStreamChunk_encodeStreamChunk]

theorem decodeSummarizeReq_text {raw : String} {r : SummarizeReq}
    (h : decodeSummarizeReq? raw = some r) :
    ∃ nStr, WirePack.unpackPair raw = some (nStr, r.text) := by
  unfold decodeSummarizeReq? at h
  cases hup : WirePack.unpackPair raw with
  | none => simp [hup] at h
  | some p =>
    rcases p with ⟨nStr, txt⟩
    simp [hup] at h
    cases hn : String.toNat? nStr with
    | none => simp [hn] at h
    | some n =>
      simp [hn] at h
      subst h
      exact ⟨nStr, rfl⟩

/-! ## Wrapped Native View (`<OnDeviceAi.IntelligenceBadge/>`) -/

/-- Wrapped native platform badge (`UIView` on iOS, `NSView` on macOS, `android.view.View` on Android,
    custom element on Web) with automatic pure `.lp` fallback on platforms that do not register
    `dev.lakeport.on-device-ai.badge` (such as Linux and Windows). -/
def IntelligenceBadge {E F : Type}
    (label : String := "On-Device AI")
    (status : String := "unverified")
    (attrs : LakeportStyle.Attrs := {})
    (children : LakeportStyle.Slots E F := ⟨[LakeportStyle.textChild label]⟩) :
    LakeportStyle.StyledView E F :=
  LakeportStyle.nativeView badgeViewType attrs
    [("label", .string label), ("status", .string status)] children.slots

theorem intelligenceBadge_preserves_fallback {E F : Type}
    (label status : String) (attrs : LakeportStyle.Attrs) (fb : LakeportStyle.Slots E F) :
    IntelligenceBadge (E := E) (F := F) label status attrs fb =
      LakeportStyle.nativeView badgeViewType attrs
        [("label", .string label), ("status", .string status)] fb.slots :=
  rfl

end LakeportOnDeviceAi
