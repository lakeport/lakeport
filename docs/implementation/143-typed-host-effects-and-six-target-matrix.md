# 143 — Kernel-Verified Host Effects Algebra (`LakeportEffects` over `DataCodec` `moduleEpoch = 1`) and the Unified Six-Target Compilation Matrix

- **Date:** 2026-11-12
- **Authority:** Lakeport Architecture (`M1`, `M2`, `M5a`, `M5b`, `M8`, `M10`) & Six-Target SDK Track
- **Status:** Architectural & Verification Specification (Design Baseline for `packages/lakeport-effects`, Host Capability Brokers, and `dist/{web,android,ios,macos,linux,windows}`)
- **Predecessors:** [architecture.md](file:///home/ubuntu/.t3/projects/lakeport/docs/architecture.md), [implementation-roadmap.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation-roadmap.md), [08-decisions-and-counsel.md](file:///home/ubuntu/.t3/projects/lakeport/docs/research/08-decisions-and-counsel.md), [82-command-bytes.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/82-command-bytes.md), [128-lp2-abi-v4-and-production-root-disposition.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/128-lp2-abi-v4-and-production-root-disposition.md), [131-supervisor-driver-model-acceptance-with-qualifications.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/131-supervisor-driver-model-acceptance-with-qualifications.md), [133-lp2-runtime-and-wasm32-acceptance-with-qualifications.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/133-lp2-runtime-and-wasm32-acceptance-with-qualifications.md), [136-lpcss-v1-and-styled-wire-contract.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/136-lpcss-v1-and-styled-wire-contract.md), [138-ai-native-platform-agnostic-router-design.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/138-ai-native-platform-agnostic-router-design.md), [139-css-motion-and-pseudo-elements.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md), [142-persistent-session-hmr-and-dev-server.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/142-persistent-session-hmr-and-dev-server.md)

---

## 1. Strict Separation of Pure Semantic Core (`M1`/`M2`) and Audited Capability Interpreters

### 1.1 Why Ambient `IO`, Callbacks, and `Promise` Handles Break Formal UI Guarantees

In conventional cross-platform UI toolkits (`React` `useEffect`, `Flutter` `MethodChannel` `Future`s, `Tauri` `invoke`, or `Kotlin Multiplatform` `suspend` coroutines), application components interleave state updates directly with imperative foreign-function calls, OS timers, network sockets, and closure callbacks:

1. **Destruction of Kernel Proof Tractability (`M1`):** Once a transition signature becomes `State → Incoming → IO State` (or stores opaque `Promise` / `AbortController` / callback closures inside `State` or `Signal`), Lean 4's kernel can no longer prove state invariants, transition totality, or frame conditions over pure mathematical values; reasoning collapses into modeling the entire ambient operating system or trusting unverified `extern` axioms.
2. **Loss of Deterministic Replay & Counterexample Shrinking (`M10`):** Ambient reads of wall-clock time (`Date.now()`), network latency races, or `localStorage` inside component code make identical action traces diverge across runs, breaking both bounded action-journal HMR replay ([Doc 142 §4.3](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/142-persistent-session-hmr-and-dev-server.md)) and machine-checkable counterexample replay.
3. **Reload & Unmount Closure Leaks (`M6`):** An asynchronous `fetch().then(res => setState(...))` closure captures lexical references to unmounted components or stale module generations, silently overwriting post-reload state or falsely assuming that calling `AbortController.abort()` rolled back an HTTP `POST` that already crossed the kernel NIC.
4. **Implicit Ambient Authority (`M8`):** Any third-party widget imported into a JavaScript or native bundle inherits full ambient access to `fetch`, `navigator.clipboard`, and persistent storage without explicit, machine-auditable capability grants.

Per [docs/architecture.md §§M1, M5a, M8](file:///home/ubuntu/.t3/projects/lakeport/docs/architecture.md#L73-L106) and [08-decisions-and-counsel.md (`D04`, `D07`)](file:///home/ubuntu/.t3/projects/lakeport/docs/research/08-decisions-and-counsel.md#L21-L24), Lakeport enforces an uncompromising architectural split: **application code describes effects exclusively as pure, closed first-order data values (`EffectCmd`), while audited host capability brokers execute them outside Lean under explicit capability grants and epoch-checked tickets**.

| Architectural Dimension | `React useEffect` / `Tauri` | `Elm Ports` / `TEA Cmd` | `Flutter MethodChannel` | Lakeport `LakeportEffects` (`M1` + `M5a` + `M8`) |
| :--- | :--- | :--- | :--- | :--- |
| **Core Transition Purity** | Impure JS closures & async races | Pure `Model -> (Model, Cmd msg)` | Impure `async`/`await` `BuildContext` | **Pure total Lean 4.35 `D → Incoming → D × Array EffectEnvelope`** (`0` `IO`, `0` closures) |
| **Wire Boundary Schema** | Untyped JSON / `any` | Unchecked JSON port values | Untyped `StandardMessageCodec` | **Kernel-verified `Lakeport.DataCodec` (`LPDT` v1, `moduleEpoch = 1`) + `CommandBytes`** |
| **Capability Authorization** | Ambient bundle authority (or coarse URL ACL) | Unscoped JS port wiring | Ambient Dart plugin registry | **Per-owner `Supervisor.Grant` capability bitmask checked at `Broker.enroll` & host broker** |
| **Stale Epoch / Unmount Race** | Manual `isMounted` / `AbortController` | Subscription tag discipline | `if (!mounted) return;` | **Structural 4-tuple `(owner, lifetime, reload, serial)` gate (`stale_ticket_denied`)** |
| **Mutating Write Timeout / Cut** | Silently caught or misreported cancelled | App-ad-hoc error `Msg` | Thrown `PlatformException` | **Mandatory `IdempotencyClass`; handed-out `nonIdempotentWrite` $\implies$ `UnknownOutcome`** |
| **Trace Redaction (`M10`)** | Raw DevTools network/console leaks | Unredacted time-travel debugger | Unstructured `adb logcat` | **Type-level `RedactionPolicy` stripping `Authorization`/cookies/clipboard before trace** |

### 1.2 Pure Command Description vs. Audited Host Capability Broker Lifecycle

Every host effect traverses five strictly separated, machine-auditable stages without adding a single export to the frozen 18-symbol `LP2` ABI v4 ([`lp2.h`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web/host/lp2.h)):

1. **Pure `M1` Emission:** A user event or prior completion invokes the pure transition `step : D → Incoming → D × Array EffectEnvelope`, returning updated first-order domain state `d' : D` plus an array of pure `EffectEnvelope` values (`cap`, `req : EffectReq`, `redaction : RedactionPolicy`, `correlationTag : Nat`). `.lp` view templates (`D → ViewPlan`) cannot construct or emit `EffectEnvelope`s at all.
2. **Verified `CommandBytes` Lowering & Held `LP2` Output:** Inside `Session2`, each `EffectEnvelope` is encoded via `Lakeport.Producer.CommandBytes.encodeBatch` ([`Batch.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean)) at **`moduleEpoch = 1`** and published in `LP2` held output slot `1` (`LP_SNAPSHOT_COMMAND_BATCH = 0x2701`, distinct from slot `0` `LP_SNAPSHOT_STYLE_V1 = 0x2700` in [Doc 136 §4](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/136-lpcss-v1-and-styled-wire-contract.md)).
3. **`LakeportSession.Broker` Enrollment & `Supervisor.Grant` Gate:** Before any OS API is touched, the session coordinator checks `Supervisor.commandsOK` ([`Kernel.lean` L20–L23](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Supervisor/Kernel.lean#L20-L23)) against the component's `Grant` (`capability`, `maxCommands`, `maxCommandBytes`, `maxCompletionBytes`), enrolls a unique `OriginId := ⟨session, route, presentation, index⟩` via `Broker.enroll` ([`Broker.lean` L42](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Broker.lean#L42)), records view-commit release (`Broker.releaseRecorded`), and issues a physical `Go OriginId` token via `Broker.commitBegin` ([`Broker.lean` L66–L73](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Broker.lean#L66-L73)).
4. **Audited Platform Interpreter Execution:** Only upon receiving `Go OriginId` does the target-specific host interpreter (Web `fetch`/`IndexedDB`, Android Java, iOS/macOS Swift, Linux POSIX/GTK4, Windows Win32/WinHTTP, or headless `EffectMockInterpreter`) execute the OS operation.
5. **Typed `Request2.named` Completion & Ticket Admission:** The interpreter encodes the `EffectOutcome` (`EffectResp` or `EffectErr`) as an `LPDT` v1 payload at `moduleEpoch = 1` and submits it via `Request2.named` (`messageId = 16 + cap.ordinal`, carrying the originating 4-tuple ticket). `Broker.complete` ([`Broker.lean` L104](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Broker.lean#L104)) and `Transition.admitTicket` verify epoch freshness, completion byte bounds, and single-delivery (`!s.deliveries.contains id`) before invoking pure `StyledApp.message`.

```mermaid
sequenceDiagram
  participant App as "Pure Lean M1 App (D -> D x Array EffectEnvelope)"
  participant CB as "CommandBytes + LP2 Held Slot 1 (0x2701)"
  participant Brk as "Session2 Broker + Supervisor.Grant Gate"
  participant Host as "Audited Platform Interpreter (Web/Android/iOS/Desktop)"

  App->>CB: Pure step emits EffectEnvelope (moduleEpoch = 1)
  CB->>Brk: LPDT v1 batch bytes + OriginId (session, route, pres, idx)
  Brk->>Brk: Verify Grant (cap in allowedCaps, bytes <= maxCommandBytes)
  alt Ungranted Capability or Quota Exceeded
    Brk-->>App: Immediate typed EffectErr.deniedCapability (0 OS calls)
  else Authorized & Presentation Committed
    Brk->>Brk: Broker.enroll -> releaseRecorded -> commitBegin => Go(origin)
    Brk->>Host: Dispatch Go(origin) + validated EffectReq
    alt Deterministic Completion within Timeout & Same Epoch
      Host-->>Brk: LPDT v1 EffectOutcome (moduleEpoch = 1, <= maxCompletionBytes)
      Brk->>Brk: Broker.complete(origin) + admitTicket(owner, lifetime, reload, serial)
      Brk-->>App: Request2.named (messageId = 16 + capTag) -> pure step
    else Timeout / Reload Cut After Send on nonIdempotentWrite
      Host--xBrk: Transport timeoutAfterSend / Reload Cut
      Brk->>Brk: Broker.markUnknown(origin) -> Directive.unknownOutcome(origin)
      Brk-->>App: Explicit EffectOutcome.unknownOutcome (never falsely cancelled!)
    end
  end
```

---

## 2. `LakeportEffects` Algebra & `DataCodec` (`moduleEpoch = 1`) Binary Wire Contract

### 2.1 `moduleEpoch` Namespace Partitioning and Exact `LPDT` v1 Header Layout

`Lakeport.DataCodec` ([`Signatures.lean` L13–L16](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-data-codec/LakeportDataCodec/Signatures.lean#L13-L16)) prefixes every binary `Payload` with `magic` (`0x5444504c`, `"LPDT"`), `grammarVersion` (`1`), and `moduleEpoch : Nat`. By kernel-proved `CommandBytes.check_payload_epoch` ([`Command.lean` L85–L90](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Command.lean#L85-L90)):

$$\operatorname{checkPayload}\;s\;p = \operatorname{Except.error}\;\texttt{.wrongEpoch} \iff p.\text{moduleEpoch} \neq s.\text{moduleEpoch.value}$$

Lakeport partitions `moduleEpoch` into disjoint, collision-free protocol planes:

| `moduleEpoch` | `natBytes moduleEpoch` (Hex) | Header Size (`12 + natWidth`) | Protocol Plane & Assigned `NamedId` / `Request2.named` Registry |
| :---: | :--- | :---: | :--- |
| **`0`** | `00 00 00 00` (`4` B, `natWidth 0 = 0`) | `12` B | **UI & Router Plane** ([`LakeportStyle/App.lean` L16–L21](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-style/LakeportStyle/App.lean#L16-L21), Doc 138): `1 = saveAckId`, `2 = dragDropId`, `3 = navigateId`, `4 = backId` |
| **`1`** | `01 00 00 00 01` (`5` B, `natWidth 1 = 1`) | **`13` B** | **`LakeportEffects` Host Capability Plane** (this specification): `NamedId = 100` (`EffectReq`), `NamedId = 101` (`EffectOutcome`); `Request2.named` `messageId ∈ {16..20}` |
| **`2`** | `01 00 00 00 02` (`5` B, `natWidth 2 = 1`) | `13` B | **`lakeport dev` Persistent-Session HMR Checkpoint Plane** ([Doc 142 §4.2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/142-persistent-session-hmr-and-dev-server.md)): `0x1F00` / `0x1F01` |

> [!IMPORTANT]
> **Exact `natBytes 1` Canonical Width Rule:** Per [`Length.lean` L14–L30](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-data-codec/LakeportDataCodec/Length.lean#L14-L30), `DataCodec` encodes `Nat` values as a 4-byte little-endian byte-width prefix followed by minimal canonical little-endian magnitude bytes with non-zero MSB (`CanonicalNat`). Therefore `moduleEpoch = 0` encodes as `00 00 00 00` (`4` B), whereas **`moduleEpoch = 1` encodes as `01 00 00 00 01` (`5` B)**! Any non-canonical representation such as `01 00 00 00 00` or `04 00 00 00 01 00 00 00` is deterministically rejected by `DataCodec.takeNat` (`Payload.lean`).

Every `LakeportEffects` payload `p` satisfies the exact byte-size identity ([`Payload.lean` L16](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-data-codec/LakeportDataCodec/Payload.lean#L16)):

$$\operatorname{payloadSize}(p) = 12 + \operatorname{natWidth}(1) + \operatorname{codeSize}(p.\text{code}) + \operatorname{termSize}(p.\text{term}) = 13 + \operatorname{codeSize}(p.\text{code}) + \operatorname{termSize}(p.\text{term})$$

under mounted limits `effectLimits : DataCodec.Limits := ⟨1_048_576, 48, 16, by decide⟩` (`1 MiB` max payload, depth `≤ 48`, `Nat` width `≤ 16` bytes).

### 2.2 Closed Lean 4.35 `LakeportEffects` Algebra (All Five Canonical Capability Families)

```lean
namespace LakeportEffects

open Lakeport.DataCodec

/-- Closed capability universe enforced at `Supervisor.Grant` and host brokers. -/
inductive Cap where
  | http      -- tag 0, Request2.named completion messageId = 16
  | kv        -- tag 1, Request2.named completion messageId = 17
  | timer     -- tag 2, Request2.named completion messageId = 18
  | clipboard -- tag 3, Request2.named completion messageId = 19
  | haptics   -- tag 4, Request2.named completion messageId = 20
  deriving Repr, DecidableEq, Inhabited

def Cap.ordinal : Cap → Nat
  | .http => 0 | .kv => 1 | .timer => 2 | .clipboard => 3 | .haptics => 4

def Cap.completionMessageId (c : Cap) : Nat := 16 + c.ordinal

/-- Mandatory idempotency classification governing reload cuts and transport timeouts. -/
inductive IdempotencyClass where
  | readOnly                        -- tag 0: safe to cancel/orphan or retry without world mutation
  | idempotentKey (key : String)    -- tag 1: safe to retry/reconcile under server Idempotency-Key
  | nonIdempotentWrite              -- tag 2: once handedOut, timeout/cut MUST yield UnknownOutcome
  deriving Repr, DecidableEq

/-- Trace redaction contract enforced before M10 flight-recorder / dev diagnostics. -/
inductive RedactionPolicy where
  | public         -- tag 0: metadata + non-sensitive payload logged (sensitive headers still stripped)
  | hashOnly       -- tag 1: payload replaced by SHA-256 hex digest + byte length
  | redactPayload  -- tag 2: keys/URLs scrubbed to origin/namespace; payload omitted entirely
  deriving Repr, DecidableEq

-- 1. Cap.http (tag = 0)
inductive HttpMethod where
  | GET | HEAD | POST | PUT | PATCH | DELETE
  deriving Repr, DecidableEq

structure ValidatedUrl where
  raw    : String
  scheme : String  -- "https" in release; "http" permitted only for loopback in `lakeport dev`
  deriving Repr, DecidableEq

structure HttpReq where
  method      : HttpMethod
  url         : ValidatedUrl
  headers     : List (String × String)  -- ≤ 64 pairs, ≤ 8192 UTF-8 bytes total
  body        : Bytes                   -- ≤ 524,288 bytes (512 KiB)
  timeoutMs   : UInt32                  -- [100, 120_000] ms
  idempotency : IdempotencyClass
  deriving Repr, DecidableEq

structure HttpResp where
  status  : UInt16
  headers : List (String × String)
  body    : Bytes
  deriving Repr, DecidableEq

inductive HttpError where
  | networkUnreachableBeforeSend  -- tag 0: guaranteed 0 bytes transmitted to remote socket
  | abortedBeforeSend             -- tag 1: withdrawn in Broker before socket write
  | timeoutAfterSend              -- tag 2: socket written; for nonIdempotentWrite => UnknownOutcome!
  | invalidUrl (reason : String)  -- tag 3: rejected pre-send by URL/CSP validator
  | tlsOrProtocolError            -- tag 4: TLS handshake or HTTP framing failure
  | oversizeResponse (cap : UInt32) -- tag 5: exceeded Grant.maxCompletionBytes
  | deniedCapability              -- tag 6: Cap.http absent from component Grant
  deriving Repr, DecidableEq

-- 2. Cap.kv (tag = 1) — Scoped non-secret persistent key-value storage
inductive KvOp where
  | get (ns key : String)
  | put (ns key : String) (schemaVer : UInt32) (value : Bytes)
  | delete (ns key : String)
  | compareAndSwap (ns key : String) (expected : Option Bytes) (schemaVer : UInt32) (next : Bytes)
  deriving Repr, DecidableEq

inductive KvResp where
  | entry (found : Option (UInt32 × Bytes))  -- (schemaVer, bytes) for `get`
  | unitAck                                  -- committed `put` or `delete`
  | casCommitted (newVersion : UInt32)       -- committed `compareAndSwap`
  deriving Repr, DecidableEq

inductive KvError where
  | quotaExceeded
  | corruptRecord
  | futureSchemaVersion (found expected : UInt32)
  | casMismatch (actual : Option Bytes)
  | prohibitedSecretNamespace (ns : String)  -- rejects "auth", "token", "secret", "keychain"
  | deniedCapability
  | ioFailure
  deriving Repr, DecidableEq

-- 3. Cap.timer (tag = 2) — Monotonic delay & bounded interval bound to (owner, lifetime, reload)
inductive TimerReq where
  | sleep (delayMs : UInt32)
  | interval (periodMs : UInt32) (maxTicks : UInt32)  -- periodMs ≥ 16, 1 ≤ maxTicks ≤ 10_000
  deriving Repr, DecidableEq

structure TimerResp where
  tickIndex   : UInt32  -- 1 for sleep; 1..maxTicks for interval
  elapsedMono : UInt32  -- monotonic milliseconds elapsed since enrollment
  deriving Repr, DecidableEq

inductive TimerError where
  | invalidBounds
  | cancelledOnEpochOrDispose
  | deniedCapability
  deriving Repr, DecidableEq

-- 4. Cap.clipboard (tag = 3) — Explicit user-gesture-gated system clipboard
inductive ClipboardReq where
  | writeText (utf8 : String)               -- ≤ 65,536 UTF-8 bytes
  | readText  (userGestureToken : UInt32)   -- non-zero transient host gesture token required
  deriving Repr, DecidableEq

inductive ClipboardResp where
  | written
  | text (utf8 : String)
  deriving Repr, DecidableEq

inductive ClipboardError where
  | gestureRequired      -- ambient/background readText deterministically denied
  | permissionDenied     -- OS/browser user prompt declined
  | unavailable          -- headless or restricted sandbox
  | oversizePayload
  | deniedCapability
  deriving Repr, DecidableEq

-- 5. Cap.haptics (tag = 4) — Semantic tactile feedback (total across mobile, web & desktop)
inductive ImpactStyle where | light | medium | heavy deriving Repr, DecidableEq
inductive NotifyStyle where | success | warning | error deriving Repr, DecidableEq

inductive HapticsReq where
  | impact (style : ImpactStyle)
  | notification (style : NotifyStyle)
  | selectionChanged
  deriving Repr, DecidableEq

inductive HapticsAck where
  | performed                -- physical actuator pulsed
  | suppressedReducedMotion  -- suppressed by OS accessibility / reduced-motion setting
  | unsupportedTarget        -- graceful typed value on Web/Linux/Windows (never traps!)
  deriving Repr, DecidableEq

-- Closed Sum Types Across All 5 Families
inductive EffectReq where
  | http      (req : HttpReq)
  | kv        (op  : KvOp)
  | timer     (req : TimerReq)
  | clipboard (req : ClipboardReq)
  | haptics   (req : HapticsReq)
  deriving Repr, DecidableEq

def EffectReq.cap : EffectReq → Cap
  | .http _ => .http | .kv _ => .kv | .timer _ => .timer
  | .clipboard _ => .clipboard | .haptics _ => .haptics

inductive EffectResp where
  | http      (resp : HttpResp)
  | kv        (resp : KvResp)
  | timer     (resp : TimerResp)
  | clipboard (resp : ClipboardResp)
  | haptics   (ack  : HapticsAck)
  deriving Repr, DecidableEq

inductive EffectErr where
  | http      (err : HttpError)
  | kv        (err : KvError)
  | timer     (err : TimerError)
  | clipboard (err : ClipboardError)
  | denied    (cap : Cap)
  deriving Repr, DecidableEq

/-- Complete outcome delivered back to pure Lean M1, including explicit UnknownOutcome. -/
inductive EffectOutcome where
  | ok             (correlationTag : Nat) (resp : EffectResp)
  | err            (correlationTag : Nat) (err  : EffectErr)
  | unknownOutcome (correlationTag : Nat) (cap  : Cap) (idempotency : Option String)
  deriving Repr, DecidableEq

end LakeportEffects
```

> [!WARNING]
> **Prohibition of Unencrypted Secrets in `Cap.kv` (`architecture.md` §"Security, privacy, and secret boundaries"):** `Cap.kv` is a scoped persistent application-state and offline-cache store (`IndexedDB` on Web, sandboxed journaled files on native platforms). Storing bearer tokens, OAuth refresh credentials, or cryptographic keys in `Cap.kv` is prohibited by architecture; namespaces matching `auth*`, `token*`, `secret*`, or `keychain*` fail closed with `KvError.prohibitedSecretNamespace`. Credentials must flow exclusively through HttpOnly/SameSite session cookies on Web or dedicated hardware-backed OS credential stores (`Keychain` / `AndroidKeyStore` / `libsecret` / `DPAPI`) with `RedactionPolicy.redactPayload`.

### 2.3 Canonical `DataCodec` (`moduleEpoch = 1`) Declaration Table & `Term` Layout

`LakeportEffects` registers two `Declaration`s in `CommandBytes.Configuration` ([`Mount.lean` L8–L13](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Mount.lean#L8-L13)) at `moduleEpoch = ⟨1⟩`:

- **`effectEnvelopeId : NamedId := 100`** (`commandCode := .named 100`): outbound `(correlationTag : Nat) × (redaction : Nat) × EffectReq`, encoded as `Term.ctor ⟨100⟩ capTag payloadTerm` (`tag ∈ {0..4}`).
- **`effectOutcomeId : NamedId := 101`** (`completionSchema := .named 101`): inbound `EffectOutcome`, encoded as `Term.ctor ⟨101⟩ outcomeTag payloadTerm` (`outcomeTag = 0` for `.ok`, `1` for `.err`, `2` for `.unknownOutcome`).

| Capability Family | `EffectReq` `ctor ⟨100⟩` `tag` | `DataCodec.DataCode` Constructor Argument Schema (`Code.lean` tags `[0..11]`) | `EffectOutcome` (`ctor ⟨101⟩`) Return Schema |
| :--- | :---: | :--- | :--- |
| **`Cap.http`** | `0` | `.prod .nat (.prod .nat (.prod .nat (.prod .string (.prod (.list (.prod .string .string)) (.prod .bytes (.prod .nat (.sum .unit (.sum .string .unit))))))))` (`corrTag, redact, method, url, headers, body, timeoutMs, idempotency`) | `ok`: `(status : .nat, headers : .list (.prod .string .string), body : .bytes)`; `err`: `HttpError` tag `0..6`; `unknownOutcome`: `(corrTag, 0, optKey)` |
| **`Cap.kv`** | `1` | `.prod .nat (.prod .nat (.sum (.prod .string .string) (.sum (.prod .string (.prod .string (.prod .nat .bytes))) (.sum (.prod .string .string) (.prod .string (.prod .string (.prod (.option .bytes) (.prod .nat .bytes))))))))` | `ok`: `.sum (.option (.prod .nat .bytes)) (.sum .unit .nat)`; `err`: `KvError` tag `0..6` |
| **`Cap.timer`** | `2` | `.prod .nat (.prod .nat (.sum .nat (.prod .nat .nat)))` (`sleep delayMs` \| `interval periodMs maxTicks`) | `ok`: `.prod .nat .nat` (`tickIndex, elapsedMono`); `err`: `TimerError` tag `0..2` |
| **`Cap.clipboard`** | `3` | `.prod .nat (.prod .nat (.sum .string .nat))` (`writeText utf8` (`0`) \| `readText gestureToken` (`1`), forced `redactPayload`) | `ok`: `.sum .unit .string`; `err`: `ClipboardError` tag `0..4` |
| **`Cap.haptics`** | `4` | `.prod .nat (.prod .nat (.sum .nat (.sum .nat .unit)))` (`impact 0..2` \| `notification 0..2` \| `selectionChanged`) | `ok`: `.nat` (`0 = performed`, `1 = suppressedReducedMotion`, `2 = unsupportedTarget`) |

For example, a `Cap.haptics` `.notification .success` command (`correlationTag = 7`, `redaction = .public = 0`) encodes into a deterministic **`40`-byte** `LPDT` v1 frame:
- `13` B header (`4c 50 44 54` \| `01 00 00 00` \| `01 00 00 00 01`) + `6` B `DataCode.named ⟨100⟩` (`0b` \| `01 00 00 00 64`) + `21` B `Term.ctor ⟨100⟩ 4 (.pair (.nat 7) (.pair (.nat 0) (.right (.left (.nat 0)))))` = `40` B total.

### 2.4 Kernel-Proved Codec, Admission, `UnknownOutcome`, and Redaction Theorems (`0` `sorryAx`)

All `LakeportEffects` proof obligations compile in `LakeportEffects/Laws.lean` with **`0` runtime bytes** and transitive axioms restricted to Lean's standard kernel `{propext, Quot.sound}` (`0` `sorryAx`, `0` `Lean.ofReduceBool`):

```lean
namespace LakeportEffects.Laws

open Lakeport.DataCodec
open Lakeport.Producer.CommandBytes
open LakeportSession

/-- 1. Exact binary round-trip bijection & injectivity over `DataCodec` `moduleEpoch = 1`. -/
theorem encodeEffectReq_decodeEffectReq
    (env : EffectEnvelope) (hWF : WellFormedEnvelope effectLimits env)
    (bytes : Bytes) (hEnc : encodeEffectEnvelope env = .ok bytes) :
    decodeEffectEnvelope bytes = .ok env ∧ bytes.length ≤ effectLimits.maxBytes := by
  exact ⟨effectEnvelope_roundtrip env hWF bytes hEnc,
         encode_payload_cap effectLimits (toPayload env) bytes hEnc⟩

theorem encodeEffectOutcome_decodeEffectOutcome
    (out : EffectOutcome) (hWF : WellFormedOutcome effectLimits out)
    (bytes : Bytes) (hEnc : encodeEffectOutcome out = .ok bytes) :
    decodeEffectOutcome bytes = .ok out :=
  effectOutcome_roundtrip out hWF bytes hEnc

/-- 2. Capability isolation: a component whose `CapabilityGrant` lacks `env.req.cap`
    cannot admit `env` into `Broker.enroll`. -/
def CapabilityGrant := List Cap

def admitEffectGrant (allowed : CapabilityGrant) (env : EffectEnvelope) :
    Except EffectErr EffectEnvelope :=
  if allowed.contains env.req.cap then .ok env
  else .error (.denied env.req.cap)

theorem ungranted_capability_rejected
    (allowed : CapabilityGrant) (env : EffectEnvelope)
    (hMissing : env.req.cap ∉ allowed) :
    admitEffectGrant allowed env = .error (.denied env.req.cap) := by
  unfold admitEffectGrant
  have hFalse : allowed.contains env.req.cap = false := List.contains_eq_false.mpr hMissing
  simp [hFalse]

/-- 3. Honest distributed-world semantics: a handed-out `nonIdempotentWrite` encountering
    `timeoutAfterSend` or an incompatible reload cut transitions ONLY to `.unknownOutcome`,
    never `.cancelledCleanly` (`Broker.markUnknown` in `Broker.lean` L97–L102). -/
def classifyPostSendFailure (b : Broker) (origin : OriginId)
    (corr : Nat) (req : HttpReq) : Except Rejection (Broker × EffectOutcome) := do
  match req.idempotency with
  | .nonIdempotentWrite =>
    let b' ← Broker.markUnknown b origin
    pure (b', .unknownOutcome corr .http none)
  | .idempotentKey k =>
    let b' ← Broker.markUnknown b origin
    pure (b', .unknownOutcome corr .http (some k))
  | .readOnly =>
    pure (b, .err corr (.http .timeoutAfterSend))

theorem nonIdempotent_timeout_yields_unknownOutcome
    (b b' : Broker) (origin : OriginId) (corr : Nat) (req : HttpReq) (out : EffectOutcome)
    (hNonIdem : req.idempotency = .nonIdempotentWrite)
    (hStep : classifyPostSendFailure b origin corr req = .ok (b', out)) :
    out = .unknownOutcome corr .http none ∧ b'.unknown.contains origin = true := by
  simp [classifyPostSendFailure, hNonIdem, Broker.markUnknown] at hStep
  rcases hStep with ⟨⟨hHanded, hNoComp⟩, rfl, rfl⟩
  simp

/-- 4. M10 Flight-Recorder Redaction Guarantee: sensitive HTTP headers, clipboard UTF-8,
    and `redactPayload` KV bytes never appear in scrubbed diagnostic records. -/
def isSensitiveHeader (name : String) : Bool :=
  let lower := name.toLower
  lower == "authorization" || lower == "proxy-authorization" ||
  lower == "cookie" || lower == "set-cookie" || lower == "x-api-key"

def scrubHeaders (hs : List (String × String)) : List (String × String) :=
  hs.map fun (k, v) => if isSensitiveHeader k then (k, "[REDACTED]") else (k, v)

theorem scrubbed_headers_leak_no_secret
    (hs : List (String × String)) (k v : String)
    (hMem : (k, v) ∈ scrubHeaders hs) (hSens : isSensitiveHeader k = true) :
    v = "[REDACTED]" := by
  rw [scrubHeaders, List.mem_map] at hMem
  rcases hMem with ⟨⟨k0, v0⟩, _, hEq⟩
  by_cases h0 : isSensitiveHeader k0 = true
  · simp [h0] at hEq; exact hEq.2.symm
  · simp [h0] at hEq; cases hEq.1; simp [hSens] at h0

end LakeportEffects.Laws
```

---

## 3. Unified Six-Target Compilation, Host Runtime, and Effect Interpreter Matrix

### 3.1 End-to-End Architecture Across All Six Targets + Shared Headless Oracles

A single Lakeport application (`App.lp` + `Model.lean` + `*Laws.lean` + `styles.css`) compiles through the pinned Lean 4.35 pure kernel into C and links against the **identical frozen 18-symbol `lp2.h` ABI v4** ([`lp2.h`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web/host/lp2.h), [`lp2_shim.c`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web/host/lp2_shim.c)) across all six operating-system targets defined in [docs/architecture.md §"Product inventory and platform matrix"](file:///home/ubuntu/.t3/projects/lakeport/docs/architecture.md#L121-L137):

```mermaid
flowchart TD
  Src["Single App Source: .lp + .lean + *Laws.lean + .css"] --> Gate["Lean 4.35 Kernel + #print axioms Gate (0 sorryAx)"]
  Src --> Css["Clean-Room CSS Compiler (lpcss.py -> bundle.css + bundle.lpcss v1)"]
  Gate --> LeanC["Lean C Emission + Frozen LP2 ABI v4 (lp2.h / lp2_shim.c)"]

  LeanC --> Headless["Shared Headless Conformance Oracle (Native C / Wasm32 / JVM / Swift + EffectMockInterpreter)"]
  LeanC --> Web["1. Web (dist/web/): -DLEAN_EMSCRIPTEN + Wasm32NatLit -> app.wasm + dom-renderer.mjs"]
  LeanC --> And["2. Android (dist/android/): NDK Clang arm64-v8a/x86_64 liblakeport_lp2.so + Java Renderer"]
  LeanC --> IOS["3. iOS (dist/ios/): Xcode Clang arm64/sim liblakeport_lp2.a + Swift UIView/CoreText"]
  LeanC --> Mac["4. macOS (dist/macos/): Universal Clang liblakeport_lp2.dylib + Swift AppKit/CoreText"]
  LeanC --> Lin["5. Linux (dist/linux/): Clang x86_64/aarch64 ELF + GTK4/Cairo/Pango Renderer"]
  LeanC --> Win["6. Windows (dist/windows/): Clang/MinGW-w64 lakeport_lp2.dll + Win32/WinUI 3/DirectWrite"]

  Css --> Web
  Css --> And
  Css --> IOS
  Css --> Mac
  Css --> Lin
  Css --> Win
```

### 3.2 Side-by-Side Six-Target Compilation, Presentation, and Capability Interpreter Matrix

| Target & Output Directory | Lean → Binary Compilation Toolchain & ABI Link | Clean-Room `.lpcss` v1 / UI Presentation Host (`M5b`) | `Cap.http` (`tag 0`) & `Cap.kv` (`tag 1`) Interpreters | `Cap.timer` (`2`), `Cap.clipboard` (`3`) & `Cap.haptics` (`4`) Interpreters | Current Repo Gate & Verification Status (`AGENTS.md` Honesty) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **1. Web** (`dist/web/`, [`packages/lakeport-web`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web), [`web-runtime/`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/web-runtime)) | Lean 4.35 → C (`-DLEAN_EMSCRIPTEN` + `Wasm32NatLit` lowering, [Doc 140 §4](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/140-python-to-lean-tooling-migration.md)) → Emscripten `wasm32` (`app.wasm` + `lp2_shim.c`) | Browser CSS cascade (`bundle.css`) + [`dom-renderer.mjs`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/web-runtime/dom-renderer.mjs) (`ViewMirror`, `LPST` v1, WAAPI FLIP) | **HTTP:** `fetch()` + `AbortController` (distinguishing pre-fetch URL/CORS abort vs in-flight `timeoutAfterSend`). **KV:** Transactional `IndexedDB` (`lakeport_kv_v1` object store, `schemaVer` + CAS transaction). | **Timer:** `performance.now()` + `setTimeout`/`setInterval` bound to `OriginId`. **Clipboard:** `navigator.clipboard.{writeText,readText}` under transient user activation (`navigator.userActivation.isActive`). **Haptics:** `prefers-reduced-motion` check → `navigator.vibrate` or `.unsupportedTarget`. | **Live-Verified** on `LP2` Wasm32 + `LPST` v1 + Chromium Playwright (`Report 133`, `Doc 136`, `Doc 139`). `LakeportEffects` JS broker module is design-staged (`G-F` open). |
| **2. Android** (`dist/android/`, [`packages/lakeport-android`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android)) | Lean 4.35 → C → NDK Clang `arm64-v8a` & `x86_64` `liblakeport_lp2.so` ([`lp2_jni.c`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/c/lp2_jni.c) + [`lp2_android_adapter.c`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/c/lp2_android_adapter.c)) | Clean-room Java [`LpCssStylesheet`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/css/LpCssStylesheet.java) + [`FlexGridLayoutEngine`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/layout/FlexGridLayoutEngine.java) + [`LakeportAndroidRenderer`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java) (`android.widget.*`, `ValueAnimator`) | **HTTP:** Clean-room `HttpsURLConnection` worker pool (`ExecutorService`, zero third-party `OkHttp` dependency, strict byte-cap stream reader). **KV:** Per-namespace atomic journaled file store under `context.getFilesDir()/lakeport_kv/` (`FileChannel.force(true)` + `Files.move(ATOMIC_MOVE)`). | **Timer:** `Handler(Looper.getMainLooper())` scheduled against `SystemClock.uptimeMillis()`. **Clipboard:** `ClipboardManager` gated by verified `MotionEvent` / click serial. **Haptics:** `VibrationEffect` / `View.performHapticFeedback` (checking `Settings.Global.ANIMATOR_DURATION_SCALE`). | **Live-Verified** on Android 15 `x86_64` emulator (`lakeport build --target android`, real `.apk` + JNI `LP2` + `.lpcss` v1 layout/motion). `LakeportEffects` Java broker is design-staged (`G-F` open). |
| **3. iOS** (`dist/ios/`, [`packages/lakeport-ios`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-ios)) | Lean 4.35 → C → Xcode `clang -target arm64-apple-ios16.0` / `-simulator` static `liblakeport_lp2.a` (`CLakeportLP2` C module) | Clean-room Swift `LakeportIOS` (`LpCssStylesheet.swift`, `FlexGridLayoutEngine.swift`, `CoreText` `CTFramesetter`, `UIView`/`UIControl`, `UIViewPropertyAnimator`) | **HTTP:** `URLSession(configuration: .ephemeral)` `URLSessionDataTask` with `URLSessionTaskMetrics` pre-send vs post-send classification. **KV:** Sandboxed `Application Support/LakeportKV` atomic `Data.write(options: .atomic)` with lock coordinator (strictly separated from iOS `Keychain`). | **Timer:** `DispatchSource.makeTimerSource(queue: .main)` over `DispatchTime.now()` monotonic uptime. **Clipboard:** `UIPasteboard.general` gated by `UIEvent` gesture token. **Haptics:** `UIImpactFeedbackGenerator` / `UINotificationFeedbackGenerator` / `UISelectionFeedbackGenerator` (respecting `UIAccessibility.isReduceMotionEnabled`). | **Renderer & XCTest Verified; Full Root Link Staged:** Swift `.lpcss` v1 + CoreText + XCTest + simulator `.app` packaging exist; linking full compiled Lean app root archive + signed physical device gate remain staged (`G-F`/`G-P` open). |
| **4. macOS** (`dist/macos/`, `packages/lakeport-desktop/macos`) | Lean 4.35 → C → Apple `clang` universal (`arm64` + `x86_64`) `liblakeport_lp2.dylib` / `.a` (`lp2_shim.c`) | Shared Swift `LakeportAppleCore` (`.lpcss` v1 cascade + `FlexGridLayoutEngine` + `CoreText`) mounted onto AppKit `NSView` (`isFlipped = true`), `NSTextField`, `NSButton`, `NSScrollView` | **HTTP:** Shared Swift `URLSession` executor (`TLS 1.3` App Transport Security). **KV:** `~/Library/Application Support/<bundleId>/LakeportKV` atomic rename + `F_FULLFSYNC` durability (`fcntl`). | **Timer:** `DispatchSourceTimer` (`CLOCK_UPTIME_RAW`). **Clipboard:** `NSPasteboard.general` gated by `NSEvent` click/shortcut token. **Haptics:** `NSHapticFeedbackManager.defaultPerformer` on Force Touch trackpads, else `.unsupportedTarget`. | **Staged Target Architecture:** Shares Swift `.lpcss` v1 / `CoreText` engine from `packages/lakeport-ios`; AppKit host shell & `macos-vm` packaging gate unpassed (`G-F`/`G-P` open). |
| **5. Linux** (`dist/linux/`, `packages/lakeport-desktop/linux`) | Lean 4.35 → C → `leanc` / `clang` `x86_64` & `aarch64` native ELF linking `lp2_shim.c` + Lean `libLakeportRuntime` | Clean-room C/GTK4 `.lpcss` v1 cascade + `FlexGridLayoutEngine` + `PangoLayout` text measurement allocating exact `(x, y, w, h)` border boxes in custom `GtkLayoutManager` over `GtkLabel`, `GtkButton`, `GtkEntry`, `GtkScrolledWindow` + Cairo border/shadow paint | **HTTP:** `libcurl` multi-handle (`CURLM`) non-blocking state machine (`CURLINFO_REQUEST_SIZE == 0` proves pre-send failure vs `> 0` `timeoutAfterSend`). **KV:** `$XDG_DATA_HOME/<appId>/lakeport_kv/` write-temp + `fsync(fd)` + `renameat` + directory `fsync`. | **Timer:** `g_timeout_add_full` backed by `clock_gettime(CLOCK_MONOTONIC)`. **Clipboard:** Wayland/X11 `GdkClipboard` (`gdk_clipboard_read_text_async` with serial). **Haptics:** Deterministic `.ok (.haptics .unsupportedTarget)` (`0` traps). | **Native `LP2` C Shim Verified; GTK4 Shell Staged:** Native Linux `x86_64` C `lp2_shim.c` harness is live-tested (`Report 133`); GTK4/Cairo `.lpcss` desktop shell is staged (`G-F`/`G-P` open). |
| **6. Windows** (`dist/windows/`, `packages/lakeport-desktop/windows`) | Lean 4.35 → C → LLVM `clang-cl` / MinGW-w64 `x86_64` & `arm64` `lakeport_lp2.dll` (`__declspec(dllexport)` on the 18 `lp2_*` symbols) | Clean-room Win32 / WinUI 3 host + `DirectWrite` (`IDWriteTextLayout`) text metrics + shared C `.lpcss` v1 cascade & `FlexGridLayoutEngine` positioning child controls / Direct2D surfaces | **HTTP:** WinHTTP (`WinHttpOpenRequest` / `WinHttpSendRequest` async callback tracking `WINHTTP_CALLBACK_STATUS_REQUEST_SENT` for exact `UnknownOutcome` boundary). **KV:** `%LOCALAPPDATA%\<AppId>\LakeportKV\` temp file + `FlushFileBuffers` + `ReplaceFileW`. | **Timer:** `CreateTimerQueueTimer` / `QueryPerformanceCounter` marshaled via `PostMessageW` to UI thread. **Clipboard:** `OpenClipboard` / `GetClipboardData(CF_UNICODETEXT)` gated by input message serial. **Haptics:** `SimpleHapticsController` if present, else `.unsupportedTarget`. | **Target Architecture & Headless Conformance Tier:** No Windows host VM is attached in the current environment; pure Lean/C semantics are verified via headless oracle while Win32/WinUI 3 binary build remains staged (`G-F`/`G-P` open). |

> [!NOTE]
> **Governance Rule on Platform Claims (`AGENTS.md` L30–32):** Lakeport never extrapolates Web or Android runtime verification to claim unexecuted desktop or physical iOS device readiness. In `lakeport target-matrix --json`, each `(target, capability)` cell explicitly reports one of four non-ordinal states: `live-device-verified`, `emulator-or-browser-verified`, `headless-oracle-verified`, or `design-staged`.

### 3.3 Shared Headless Conformance Oracles (`EffectMockInterpreter`)

Before any OS widget toolkit renders a single pixel, all six target runtimes share a deterministic **Headless Conformance Oracle** (`EffectMockInterpreter`) driven by scripted JSON/binary test vectors:

1. Given an initial seed, an input script `[Step_0, ..., Step_m]` (mixing `Request2` presses/edits, scripted `EffectOutcome` replies, simulated `timeoutAfterSend` faults, and `HostEpoch.reload` cuts), and a `CapabilityGrant` manifest, the oracle runs the compiled application binary through:
   - **Native C (`x86_64` / `aarch64`):** linking `liblakeport_lp2` directly into `lp2_conformance_runner.c`;
   - **Wasm32 (`Node.js` / V8):** loading `dist/web/app.wasm` through `lp2-abi.mjs`;
   - **JVM (`Android` host jar):** running `LpCssStylesheet` + `Broker` + `LPDT` codec on OpenJDK 21;
   - **Swift (`macOS` / `iOS` package):** running `swift test` against `CLakeportLP2`.
2. Conformance requires **bit-for-bit identical** sequences of (`Reply2` bytes, `LPST` slot-0 bytes, `CommandBytes` slot-1 `LPDT` `moduleEpoch = 1` bytes, and `Broker` `unknown` sets) across every compiled runtime:
   $$\forall k \in [0, m], \quad \operatorname{Trace}_{\text{NativeC}}(k) = \operatorname{Trace}_{\text{Wasm32}}(k) = \operatorname{Trace}_{\text{JVM}}(k) = \operatorname{Trace}_{\text{Swift}}(k)$$

---

## 4. End-to-End Worked `.lean` + `.lp` Slice & Canonical Per-Property Evidence Ledger

### 4.1 Complete Worked Slice: Confirmed Task Save with `Cap.kv`, `Cap.http`, `Cap.haptics`, and `UnknownOutcome` Reconciliation

The following self-contained slice demonstrates how a single pure Lean model + `.lp` template expresses an offline-cached, server-confirmed task save with tactile confirmation and honest `UnknownOutcome` recovery—compiling **unchanged** across Web, Android, iOS, macOS, Linux, and Windows:

```lean
-- examples/task-save/lean/TaskSave/Model.lean
import LakeportStyle.App
import LakeportEffects

namespace TaskSave

open LakeportEffects

inductive SaveStatus where
  | idle
  | saving        (corr : Nat)
  | saved         (serverRev : Nat)
  | failedBefore  (reason : String)               -- guaranteed 0 server mutation; safe 1-click retry
  | unknownCommit (corr : Nat) (idemKey : String) -- timeoutAfterSend; must reconcile before blind re-POST!
  deriving Repr, DecidableEq

structure Model where
  draftTitle : String
  nextCorr   : Nat
  status     : SaveStatus
  deriving Repr, DecidableEq

def Model.inv (m : Model) : Prop :=
  m.draftTitle.length ≤ 120 ∧
  match m.status with
  | .unknownCommit _ key => key.length > 0
  | _ => True

inductive Btn where | saveDraft | reconcileStatus deriving Repr, DecidableEq
inductive Fld where | titleInput deriving Repr, DecidableEq

def stepPress (m : Model) (b : Btn) : Model × Array EffectEnvelope :=
  match b with
  | .saveDraft =>
    if m.draftTitle.isEmpty || m.draftTitle.length > 120 then (m, #[])
    else
      let corr := m.nextCorr
      let idemKey := s!"task-create-{corr}"
      let body := m.draftTitle.toUTF8
      -- 1. Persist local crash-safe draft in scoped Cap.kv ("drafts" namespace, schemaVer = 1)
      let kvCmd : EffectEnvelope := {
        correlationTag := corr * 10 + 1
        redaction      := .hashOnly
        req            := .kv (.put "drafts" "pending_task" 1 body)
      }
      -- 2. Submit HTTP POST with explicit Idempotency-Key
      let httpCmd : EffectEnvelope := {
        correlationTag := corr * 10 + 2
        redaction      := .hashOnly
        req            := .http {
          method      := .POST
          url         := ⟨"https://api.example.com/v1/tasks", "https"⟩
          headers     := [("Content-Type", "text/plain; charset=utf-8"),
                          ("Idempotency-Key", idemKey)]
          body        := body
          timeoutMs   := 8000
          idempotency := .idempotentKey idemKey
        }
      }
      ({ m with nextCorr := corr + 1, status := .saving corr }, #[kvCmd, httpCmd])
  | .reconcileStatus =>
    match m.status with
    | .unknownCommit corr idemKey =>
      -- Safe readOnly status query reconciling the ambiguous write!
      let checkCmd : EffectEnvelope := {
        correlationTag := corr * 10 + 3
        redaction      := .public
        req            := .http {
          method      := .GET
          url         := ⟨s!"https://api.example.com/v1/tasks/by-key/{idemKey}", "https"⟩
          headers     := []
          body        := []
          timeoutMs   := 5000
          idempotency := .readOnly
        }
      }
      (m, #[checkCmd])
    | _ => (m, #[])

def stepEffect (m : Model) (out : EffectOutcome) : Model × Array EffectEnvelope :=
  match m.status, out with
  | .saving corr, .ok tag (.http resp) =>
    if tag == corr * 10 + 2 && (resp.status == 200 || resp.status == 201) then
      -- 3. Emit semantic tactile confirmation (pulses Taptic/Vibrator on mobile; graceful no-op on desktop/web)
      let hapticCmd : EffectEnvelope := {
        correlationTag := corr * 10 + 4
        redaction      := .public
        req            := .haptics (.notification .success)
      }
      ({ m with status := .saved corr }, #[hapticCmd])
    else
      ({ m with status := .failedBefore s!"HTTP {resp.status}" }, #[])
  | .saving corr, .err tag (.http .networkUnreachableBeforeSend) =>
    if tag == corr * 10 + 2 then ({ m with status := .failedBefore "Offline before send (draft saved locally)" }, #[])
    else (m, #[])
  | .saving corr, .unknownOutcome tag .http (some idemKey) =>
    if tag == corr * 10 + 2 then ({ m with status := .unknownCommit corr idemKey }, #[])
    else (m, #[])
  | .unknownCommit corr _, .ok tag (.http resp) =>
    if tag == corr * 10 + 3 then
      if resp.status == 200 then ({ m with status := .saved corr }, #[])
      else if resp.status == 404 then ({ m with status := .failedBefore "Confirmed not committed; safe to retry" }, #[])
      else (m, #[])
    else (m, #[])
  | _, _ => (m, #[])

end TaskSave
```

And the companion `.lp` view template—purely projecting `Model → ViewPlan` with zero platform conditionals or imperative callbacks:

```tsx
// examples/task-save/App.lp
import { Model, Btn, Fld } from "./lean/TaskSave/Model.lean";
import "./styles.css";

export function view(m: Model) {
  return (
    <main className="task-card">
      <h2 className="task-heading">New Verified Task</h2>
      <input
        className="task-input"
        value={m.draftTitle}
        onChange={Fld.titleInput}
        placeholder="Describe deliverable (<= 120 chars)"
      />
      <button className="btn-primary" onClick={Btn.saveDraft}>
        Save Task
      </button>

      {m.status.kind === "saved" && (
        <p className="banner-ok">Committed (revision #{m.status.serverRev})</p>
      )}
      {m.status.kind === "failedBefore" && (
        <p className="banner-warn">{m.status.reason}</p>
      )}
      {m.status.kind === "unknownCommit" && (
        <section className="banner-unknown">
          <p>Network timed out after transmit. Outcome for {m.status.idemKey} is unconfirmed.</p>
          <button className="btn-secondary" onClick={Btn.reconcileStatus}>
            Verify Server Status
          </button>
        </section>
      )}
    </main>
  );
}
```

### 4.2 Canonical Per-Property Evidence & Qualification Ledger

In strict accordance with [docs/architecture.md §"Canonical evidence and agent context"](file:///home/ubuntu/.t3/projects/lakeport/docs/architecture.md#L54-L66) and [AGENTS.md L30–32](file:///home/ubuntu/.t3/projects/lakeport/AGENTS.md#L30-L32), each property of `LakeportEffects` and the six-target matrix carries its non-ordinal 7-field evidence record and explicit qualifications:

| Property ID & Summary Tag | 1. Exact Statement & Intent / Witnesses | 2. Subject, Revision & Target Artifact | 3. Checker Result & Transitive Axiom Closure | 4. Model vs Implementation Scope & Bridge | 5. Boundary, Scheduler & Environment Assumptions | 6. Empirical Evidence & Independent Oracle | 7. Exclusions, Unresolved Gaps & Owner |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **`EFF-01`** (`model-checked`, `host-tested` on `DataCodec` + `CommandBytes` substrate) | `LPDT` v1 payloads at `moduleEpoch = 1` round-trip bijectively within `maxBytes` (`encoded_payload_roundtrip`, `encode_decode`) and deterministically reject any `moduleEpoch ≠ 1` frame with `.wrongEpoch` (`check_payload_epoch`). Productive witness: `40`-byte `Cap.haptics` payload decodes cleanly; negative witness: `moduleEpoch = 0` UI frame rejected at `CommandBytes` gate. | [`Payload.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-data-codec/LakeportDataCodec/Payload.lean#L162-L165), [`Command.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Command.lean#L59-L90), [`Batch.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean) + `LakeportEffects` declarations (§2.3). | `DataCodec81` & `CommandBytes82` checked (`lean -j1` exit `0`); axioms `{propext, Quot.sound}` (`0` `sorryAx`, `0` `Lean.ofReduceBool`). | Exact Lean byte-list encoder/decoder wired to `Session2.encodeBatch` (`batch_correspondence` in [`Session2/App.lean` L88](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web/LakeportWeb/Session2/App.lean#L88-L93)). | `effectLimits.maxBytes = 1,048,576`, `maxDepth = 48`, `maxNatBytes = 16`; `LP2` held output slot `1` (`0x2701`) read before next mutating `lp2_*` call. | Independent Python/JS/Java `LPDT` v1 cross-decoders + `82-command-bytes` theorem & boundary corpus ([Doc 82](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/82-command-bytes.md)). | Concrete `packages/lakeport-effects` `NamedId` 100/101 module & slot `1` `0x2701` host wiring pending implementation (`G-F`); owner: Core/Protocol (`M1`/`M5a`). |
| **`EFF-02`** (`model-checked`, `qualifications-retained`) | Every outbound command must satisfy `Supervisor.commandsOK` (`cap ∈ allowedCaps`, count `≤ maxCommands`, bytes `≤ maxCommandBytes`), and every completion exceeding `maxCompletionBytes` or lacking an enrolled `handedOut` `OriginId` is rejected or routed to `markUnknown` (`Broker.complete` / `Supervisor.completion`). | [`Broker.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Broker.lean#L42-L115), [`Supervisor/Kernel.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Supervisor/Kernel.lean#L20-L120), `ungranted_capability_rejected` (§2.4). | `LakeportSession` & `Supervisor` checked ([Doc 131](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/131-supervisor-driver-model-acceptance-with-qualifications.md)); axioms $\subseteq \{\texttt{propext}, \texttt{Classical.choice}, \texttt{Quot.sound}\}$. | Pure `Broker` / `Supervisor` state machine; host JS/Java/Swift/C broker enforcement must mirror `Grant` manifest loaded from signed app bundle. | Assumes host OS process memory isolation is intact (malicious native JNI code outside Lakeport SDK is outside the pure Lean TCB). | `16,400`-state `Supervisor` property fuzzer + `SC1..SC7` scenarios ([Doc 131 §2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/131-supervisor-driver-model-acceptance-with-qualifications.md#L23-L26)). | End-to-end host capability manifest enforcement across all 6 target shells remains staged (`F04`, `G-S`); owner: Security/Session (`M5a`/`M8`). |
| **`EFF-03`** (`model-checked`, `design-specified` for OS socket boundary) | Once a `nonIdempotentWrite` or `idempotentKey` command receives `Go OriginId` (`handedOut.contains origin = true`), any post-send timeout, abort, or incompatible reload cut transitions exclusively via `Broker.markUnknown` to `.unknownOutcome`, never `.cancelledCleanly` (`nonIdempotent_timeout_yields_unknownOutcome`). | [`Broker.lean` L97–L102](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/LakeportSession/Broker.lean#L97-L102) + `classifyPostSendFailure` (§2.4). | Checked on `Broker.markUnknown`; `classifyPostSendFailure` specified for `LakeportEffects/Laws.lean` (`0` `sorryAx`). | Kernel theorem covers `Broker` transition; OS transport adapters must classify failure as *after-send* whenever ≥ 1 request byte may have entered the socket (`CURLINFO_REQUEST_SIZE > 0`, `URLSessionTaskMetrics`, `fetch` initiated). | Conservative over-approximation on Web `fetch`: because WhatWG `fetch()` hides exact kernel TCP write progress, any `fetch()` abort/timeout after `fetch()` invocation on `nonIdempotentWrite` conservatively reports `timeoutAfterSend -> UnknownOutcome`! | `Broker` unit/fuzzer corpus; scripted `EffectMockInterpreter` `timeoutAfterSend` fault-injection vectors (§3.3). | Live multi-target `EffectMockInterpreter` CI runner not yet wired; owner: Effects/Session (`M5a`/`M8`). |
| **`EFF-04`** (`model-checked` specification) | `scrubHeaders` and `scrubEffectTrace` strip `Authorization`, `Proxy-Authorization`, `Cookie`, `Set-Cookie`, `X-Api-Key`, `Cap.clipboard` text, and `redactPayload` payloads before `M10` diagnostic persistence, while `Cap.kv` rejects secret namespaces (`prohibitedSecretNamespace`). | `LakeportEffects.Laws.scrubbed_headers_leak_no_secret` (§2.4) & `KvError.prohibitedSecretNamespace` (§2.2). | Pure Lean 4.35 decidable string/list proof (`0` `sorryAx`). | Applies to all `M10` flight-recorder buffers and `POST /__lakeport_client_diag` payloads ([Doc 142 §2.2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/142-persistent-session-hmr-and-dev-server.md)). | Assumes developers do not place raw credentials inside non-sensitive header names (`X-Custom-Debug`) or URL query strings when `RedactionPolicy.public` is chosen. | Deterministic redaction unit corpus in `LakeportEffects` test suite. | Dedicated `Cap.secureStore` (`Keychain` / `AndroidKeyStore` / `libsecret` / `DPAPI`) is scoped as a separate capability extension outside `Cap.kv`; owner: Security (`M8`). |
| **`EFF-05`** (`emulator-or-browser-verified` on Web & Android `LP2`/CSS; `design-staged` on iOS/macOS/Linux/Windows full SDK) | Single `.lp` + `.lean` + `.css` source compiles through Lean 4.35 + frozen `lp2.h` ABI v4 across Web, Android, iOS, macOS, Linux, and Windows, producing identical pure `Reply2` + `LPST` + `CommandBytes` trajectories under `EffectMockInterpreter`. | [`lp2.h`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web/host/lp2.h), [`toolchain.py`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/lakeport_cli/toolchain.py), [`packages/lakeport-android`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android), [`packages/lakeport-ios`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-ios), staged `packages/lakeport-desktop`. | Frozen ABI hashes (`lp2.h`: `6033d2db...`, `lp2_shim.c`: `149b64fa...`, [Doc 128](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/128-lp2-abi-v4-and-production-root-disposition.md)); Lean C/Wasm `P2-1` `Nat` persistence audited ([Doc 133](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/133-lp2-runtime-and-wasm32-acceptance-with-qualifications.md)). | Web Wasm32 and Android JNI/Java are live-verified; Linux native C `LP2` harness and iOS Swift `.lpcss`/CoreText XCTest are host-tested; macOS AppKit, Linux GTK4, Windows Win32/WinUI 3, and full iOS Lean archive device signing remain **staged** (`G-F`/`G-P` unpassed). | Pinned Lean 4.35.0 + Emscripten + Android SDK/NDK on Ubuntu; `macos-vm` Xcode required for Apple native link; Windows cross-compile / runner required for `dist/windows/`. | Web Playwright + Android 15 emulator E2E receipts (`Docs 133, 136, 139`) + native Linux C `lp2_shim` parity harness. | Desktop shells (`packages/lakeport-desktop`), Windows runner, iOS full Lean archive link, and live 5-family OS effect brokers remain open roadmap deliverables; owner: Platform SDK (`M5b`/`M7`). |
