# LakeportEffects API Reference

> Generated directly from Lean 4.35 `Lean.Environment` declarations by `tools/api-docs/generate.sh`.
> Do not edit by hand; update docstrings in the Lean sources and run `bash tools/api-docs/generate.sh`.

**Modules:** `LakeportEffects.Types`, `LakeportEffects.Codec`, `LakeportEffects.Outbox`, `LakeportEffects.Plugin`, `LakeportEffects.Laws`
**Public declarations:** 111 API declarations, 92 theorems/proofs

## Namespaces

- `Lakeport.Signals.DataCode` (1 API, 0 proofs)
- `LakeportEffects` (34 API, 7 proofs)
- `LakeportEffects.DeliveryStatus` (3 API, 0 proofs)
- `LakeportEffects.EffectError` (1 API, 1 proofs)
- `LakeportEffects.EffectIdGen` (21 API, 27 proofs)
- `LakeportEffects.EffectReq` (7 API, 6 proofs)
- `LakeportEffects.EffectResp` (4 API, 3 proofs)
- `LakeportEffects.HapticStyle` (4 API, 5 proofs)
- `LakeportEffects.HttpMethod` (4 API, 5 proofs)
- `LakeportEffects.Outbox` (8 API, 15 proofs)
- `LakeportEffects.PluginErrorCode` (4 API, 4 proofs)
- `LakeportEffects.PluginMethod` (2 API, 3 proofs)
- `LakeportEffects.PluginOutcome` (3 API, 0 proofs)
- `LakeportEffects.PluginStream` (2 API, 0 proofs)
- `LakeportEffects.WirePack` (13 API, 16 proofs)

## Namespace `Lakeport.Signals.DataCode`

### `Lakeport.Signals.DataCode.utf8` (abbrev)

- **Module:** `LakeportEffects.Codec`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Codec.lean:16`

```lean
abbrev Lakeport.Signals.DataCode.utf8 : Lakeport.Signals.DataCode
```

UTF-8 string `DataCode` alias (LPDT wire tag 4, `.string`).

## Namespace `LakeportEffects`

### `LakeportEffects.OutboxEntry` (structure)

- **Module:** `LakeportEffects.Outbox`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:45`

```lean
structure LakeportEffects.OutboxEntry : Type → Type
```

One tracked idempotent outbound write in an application outbox.

**Fields:**

- `clientMsgId` : `{Payload : Type} → LakeportEffects.OutboxEntry Payload → String` (`packages/lakeport-effects/src/LakeportEffects/Outbox.lean:47`)
- `channelId` : `{Payload : Type} → LakeportEffects.OutboxEntry Payload → String` (`packages/lakeport-effects/src/LakeportEffects/Outbox.lean:48`)
- `payload` : `{Payload : Type} → LakeportEffects.OutboxEntry Payload → Payload` (`packages/lakeport-effects/src/LakeportEffects/Outbox.lean:49`)
- `status` : `{Payload : Type} → LakeportEffects.OutboxEntry Payload → LakeportEffects.DeliveryStatus` (`packages/lakeport-effects/src/LakeportEffects/Outbox.lean:50`)
- `reqId` : `{Payload : Type} → LakeportEffects.OutboxEntry Payload → Nat` (`packages/lakeport-effects/src/LakeportEffects/Outbox.lean:51`)
- `connId` : `{Payload : Type} → LakeportEffects.OutboxEntry Payload → Nat` (`packages/lakeport-effects/src/LakeportEffects/Outbox.lean:52`)

### `LakeportEffects.PluginError` (structure)

- **Module:** `LakeportEffects.Plugin`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Plugin.lean:20`

```lean
structure LakeportEffects.PluginError : Type
```

Structured native plugin failure surfaced to application state machines.

**Fields:**

- `code` : `LakeportEffects.PluginError → LakeportEffects.PluginErrorCode` (`packages/lakeport-effects/src/LakeportEffects/Plugin.lean:22`)
- `message` : `LakeportEffects.PluginError → String` (`packages/lakeport-effects/src/LakeportEffects/Plugin.lean:23`)

### `LakeportEffects.PluginMethod` (structure)

- **Module:** `LakeportEffects.Plugin`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Plugin.lean:53`

```lean
structure LakeportEffects.PluginMethod : Type → Type → Type
```

Lawful typed RPC method descriptor for a Lakeport native plugin (`pluginId`, `method`).

**Fields:**

- `pluginId` : `{Req Resp : Type} → LakeportEffects.PluginMethod Req Resp → String` (`packages/lakeport-effects/src/LakeportEffects/Plugin.lean:55`)
- `method` : `{Req Resp : Type} → LakeportEffects.PluginMethod Req Resp → String` (`packages/lakeport-effects/src/LakeportEffects/Plugin.lean:56`)
- `encodeReq` : `{Req Resp : Type} → LakeportEffects.PluginMethod Req Resp → Req → String` (`packages/lakeport-effects/src/LakeportEffects/Plugin.lean:57`)
- `decodeResp` : `{Req Resp : Type} → LakeportEffects.PluginMethod Req Resp → String → Option Resp` (`packages/lakeport-effects/src/LakeportEffects/Plugin.lean:58`)

### `LakeportEffects.PluginStream` (structure)

- **Module:** `LakeportEffects.Plugin`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Plugin.lean:97`

```lean
structure LakeportEffects.PluginStream : Type → Type → Type
```

Lawful typed streaming event descriptor for a Lakeport native plugin (`pluginId`, `event`).

**Fields:**

- `pluginId` : `{Cfg Ev : Type} → LakeportEffects.PluginStream Cfg Ev → String` (`packages/lakeport-effects/src/LakeportEffects/Plugin.lean:99`)
- `event` : `{Cfg Ev : Type} → LakeportEffects.PluginStream Cfg Ev → String` (`packages/lakeport-effects/src/LakeportEffects/Plugin.lean:100`)
- `encodeCfg` : `{Cfg Ev : Type} → LakeportEffects.PluginStream Cfg Ev → Cfg → String` (`packages/lakeport-effects/src/LakeportEffects/Plugin.lean:101`)
- `decodeEvent` : `{Cfg Ev : Type} → LakeportEffects.PluginStream Cfg Ev → String → Option Ev` (`packages/lakeport-effects/src/LakeportEffects/Plugin.lean:102`)

### `LakeportEffects.EffectIdGen` (structure)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1036`

```lean
structure LakeportEffects.EffectIdGen : Type
```

Pure monotonic request ID generator for correlating `EffectReq` and `EffectResp`.

**Fields:**

- `nextId` : `LakeportEffects.EffectIdGen → Nat` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:1038`)

### `LakeportEffects.DeliveryStatus` (inductive)

- **Module:** `LakeportEffects.Outbox`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:18`

```lean
inductive LakeportEffects.DeliveryStatus : Type
```

Explicit client-observed delivery state for an outbound write with service idempotency.

**Constructors:**

- `sending` : `LakeportEffects.DeliveryStatus` (`packages/lakeport-effects/src/LakeportEffects/Outbox.lean:20`)
- `delivered` : `Nat → LakeportEffects.DeliveryStatus` (`packages/lakeport-effects/src/LakeportEffects/Outbox.lean:21`)
- `unknownOutcome` : `Nat → String → LakeportEffects.DeliveryStatus` (`packages/lakeport-effects/src/LakeportEffects/Outbox.lean:22`)

### `LakeportEffects.PluginOutcome` (inductive)

- **Module:** `LakeportEffects.Plugin`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Plugin.lean:26`

```lean
inductive LakeportEffects.PluginOutcome : Type → Type
```

Typed outcome of a native plugin invocation (`pluginInvoke`).

**Constructors:**

- `ok` : `{α : Type} → α → LakeportEffects.PluginOutcome α` (`packages/lakeport-effects/src/LakeportEffects/Plugin.lean:28`)
- `rejected` : `{α : Type} → LakeportEffects.PluginError → LakeportEffects.PluginOutcome α` (`packages/lakeport-effects/src/LakeportEffects/Plugin.lean:29`)

### `LakeportEffects.HapticStyle` (inductive)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:24`

```lean
inductive LakeportEffects.HapticStyle : Type
```

Platform-neutral haptic feedback intensity / notification style.

**Constructors:**

- `light` : `LakeportEffects.HapticStyle` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:26`)
- `medium` : `LakeportEffects.HapticStyle` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:27`)
- `heavy` : `LakeportEffects.HapticStyle` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:28`)
- `success` : `LakeportEffects.HapticStyle` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:29`)
- `warning` : `LakeportEffects.HapticStyle` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:30`)
- `error` : `LakeportEffects.HapticStyle` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:31`)

### `LakeportEffects.HttpMethod` (inductive)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:99`

```lean
inductive LakeportEffects.HttpMethod : Type
```

Full HTTP request verbs supported by `EffectReq.httpRequest` and `EffectReq.httpStream`.

**Constructors:**

- `get` : `LakeportEffects.HttpMethod` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:101`)
- `post` : `LakeportEffects.HttpMethod` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:102`)
- `put` : `LakeportEffects.HttpMethod` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:103`)
- `patch` : `LakeportEffects.HttpMethod` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:104`)
- `delete` : `LakeportEffects.HttpMethod` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:105`)
- `head` : `LakeportEffects.HttpMethod` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:106`)
- `options` : `LakeportEffects.HttpMethod` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:107`)

### `LakeportEffects.PluginErrorCode` (inductive)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:180`

```lean
inductive LakeportEffects.PluginErrorCode : Type
```

Canonical rejection code when a native module (`EffectReq.pluginInvoke` / `pluginSubscribe`)
fails or is unimplemented on the current host platform.

**Constructors:**

- `unsupportedPlatform` : `LakeportEffects.PluginErrorCode` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:183`)
- `notImplemented` : `LakeportEffects.PluginErrorCode` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:184`)
- `permissionDenied` : `LakeportEffects.PluginErrorCode` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:185`)
- `invalidArgs` : `LakeportEffects.PluginErrorCode` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:186`)
- `unavailable` : `LakeportEffects.PluginErrorCode` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:187`)
- `cancelled` : `LakeportEffects.PluginErrorCode` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:188`)
- `runtimeError` : `LakeportEffects.PluginErrorCode` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:189`)

### `LakeportEffects.EffectReq` (inductive)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:685`

```lean
inductive LakeportEffects.EffectReq : Type
```

Typed outbound host effect request emitted by a Lakeport application.
Encoded under `effectLimits` (1 MiB max LPDT payload, depth 32, nat bytes 16) and bounded per
step by `StyledApp.profile` (`Session2.Profile` `BatchBounds`).

**Constructors:**

- `httpGet` : `Nat → String → LakeportEffects.EffectReq` — HTTP GET request to `url`; host replies with `EffectResp.httpResult reqId status body`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:689`)
- `httpPost` : `Nat → String → String → LakeportEffects.EffectReq` — HTTP POST request to `url` with UTF-8 text `body`; host replies with `EffectResp.httpResult reqId status body`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:691`)
- `kvGet` : `Nat → String → LakeportEffects.EffectReq` — Read a value by `key` from persistent host key-value storage; host replies with `EffectResp.kvValue`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:693`)
- `kvSet` : `Nat → String → String → LakeportEffects.EffectReq` — Store UTF-8 `value` under `key` in persistent host key-value storage; host replies with `EffectResp.kvAck`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:695`)
- `kvDelete` : `Nat → String → LakeportEffects.EffectReq` — Delete `key` from persistent host key-value storage; host replies with `EffectResp.kvAck`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:697`)
- `sleepMs` : `Nat → Nat → LakeportEffects.EffectReq` — One-shot host timer delaying `ms` milliseconds; host replies with `EffectResp.timerFired reqId`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:699`)
- `clipboardWrite` : `Nat → String → LakeportEffects.EffectReq` — Request writing UTF-8 `text` to the host clipboard; host replies with `EffectResp.clipboardAck`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:701`)
- `haptic` : `Nat → LakeportEffects.HapticStyle → LakeportEffects.EffectReq` — Request haptic feedback with `style`; host replies with `EffectResp.hapticAck`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:703`)
- `wsConnect` : `Nat → String → String → LakeportEffects.EffectReq` — Open a WebSocket to `url` with optional subprotocol `protocol` (`connId = reqId`); host replies with `wsOpened` or `wsClosed`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:705`)
- `wsSend` : `Nat → Nat → String → LakeportEffects.EffectReq` — Send a UTF-8 text WebSocket frame on `connId`; host replies with `EffectResp.wsSent reqId connId`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:707`)
- `wsClose` : `Nat → Nat → String → LakeportEffects.EffectReq` — Close WebSocket `connId` with close `reason`; host replies with `EffectResp.wsClosed`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:709`)
- `httpRequest` : `Nat → LakeportEffects.HttpMethod → String → List (String × String) → String → LakeportEffects.EffectReq` — HTTP request with a supported verb, headers, and a text body. A base64 string is sent literally; this constructor does not decode binary bodies. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:711`)
- `httpStream` : `Nat → LakeportEffects.HttpMethod → String → List (String × String) → String → LakeportEffects.EffectReq` — Streaming HTTP / Server-Sent Events (`SSE` / chunked `ReadableStream`) request. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:714`)
- `httpCancel` : `Nat → Nat → LakeportEffects.EffectReq` — Abort an in-flight `httpGet`, `httpPost`, `httpRequest`, or `httpStream` (`AbortController`). (`packages/lakeport-effects/src/LakeportEffects/Types.lean:716`)
- `wsSendBytes` : `Nat → Nat → String → LakeportEffects.EffectReq` — Binary WebSocket frame (`base64`-encoded payload, RFC 6455 opcode `0x2`). (`packages/lakeport-effects/src/LakeportEffects/Types.lean:718`)
- `pluginInvoke` : `Nat → String → String → String → LakeportEffects.EffectReq` — Invoke a wrapped native module method (Capacitor / Expo Modules / TurboModule RPC). (`packages/lakeport-effects/src/LakeportEffects/Types.lean:720`)
- `pluginSubscribe` : `Nat → String → String → String → LakeportEffects.EffectReq` — Subscribe to streaming native module / native view events (`subId = reqId`). (`packages/lakeport-effects/src/LakeportEffects/Types.lean:722`)
- `pluginUnsubscribe` : `Nat → Nat → LakeportEffects.EffectReq` — Cancel an active `pluginSubscribe` listener (`subId`). (`packages/lakeport-effects/src/LakeportEffects/Types.lean:724`)

### `LakeportEffects.EffectError` (inductive)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:855`

```lean
inductive LakeportEffects.EffectError : Type
```

Platform API refusal. Success receipts attest API acceptance only, not physical effects.

**Constructors:**

- `unavailable` : `LakeportEffects.EffectError` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:857`)
- `denied` : `LakeportEffects.EffectError` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:857`)
- `resource` : `LakeportEffects.EffectError` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:857`)
- `failed` : `LakeportEffects.EffectError` (`packages/lakeport-effects/src/LakeportEffects/Types.lean:857`)

### `LakeportEffects.EffectResp` (inductive)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:875`

```lean
inductive LakeportEffects.EffectResp : Type
```

Typed inbound host effect response delivered via `named` message `EFFECT_RESPONSE_ID` (`5`).

**Constructors:**

- `httpResult` : `Nat → Nat → String → LakeportEffects.EffectResp` — Response to `EffectReq.httpGet` or `httpPost` with HTTP `status` (`0` on transport failure) and response `body`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:877`)
- `kvValue` : `Nat → Except LakeportEffects.EffectError (Option String) → LakeportEffects.EffectResp` — Response to `EffectReq.kvGet`: `.ok (some val)` if found, `.ok none` if absent, or `.error err`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:879`)
- `kvAck` : `Nat → String → Except LakeportEffects.EffectError Unit → LakeportEffects.EffectResp` — Response to `EffectReq.kvSet` or `kvDelete` for `key`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:881`)
- `timerFired` : `Nat → LakeportEffects.EffectResp` — Delivery notification that `EffectReq.sleepMs reqId ms` elapsed. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:883`)
- `clipboardAck` : `Nat → Except LakeportEffects.EffectError Unit → LakeportEffects.EffectResp` — Response to `EffectReq.clipboardWrite`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:885`)
- `hapticAck` : `Nat → Except LakeportEffects.EffectError Unit → LakeportEffects.EffectResp` — Response to `EffectReq.haptic`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:887`)
- `wsOpened` : `Nat → String → LakeportEffects.EffectResp` — WebSocket connection `connId` opened with negotiated `protocol`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:889`)
- `wsMessage` : `Nat → Nat → String → LakeportEffects.EffectResp` — Inbound UTF-8 text WebSocket frame on `connId` with monotonic `seq`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:891`)
- `wsSent` : `Nat → Nat → LakeportEffects.EffectResp` — Host accepted `EffectReq.wsSend` / `wsSendBytes` `reqId` for transmission on `connId`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:893`)
- `wsClosed` : `Nat → Nat → String → LakeportEffects.EffectResp` — WebSocket `connId` closed with RFC 6455 close `code` and `reason`. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:895`)
- `httpResponse` : `Nat → Nat → List (String × String) → String → LakeportEffects.EffectResp` — Full HTTP response carrying status code, response headers, and body. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:897`)
- `httpStreamChunk` : `Nat → Nat → String → LakeportEffects.EffectResp` — Incremental chunk or SSE event frame from an `httpStream` request. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:899`)
- `httpStreamEnd` : `Nat → Nat → String → LakeportEffects.EffectResp` — Terminal completion of an `httpStream` (`error = ""` on clean EOF). (`packages/lakeport-effects/src/LakeportEffects/Types.lean:901`)
- `httpCancelled` : `Nat → Nat → LakeportEffects.EffectResp` — Acknowledgement that `targetReqId` was cancelled (`httpCancel`). (`packages/lakeport-effects/src/LakeportEffects/Types.lean:903`)
- `wsBinary` : `Nat → Nat → String → LakeportEffects.EffectResp` — Inbound binary WebSocket frame (`base64`-encoded bytes, monotonic `seq`). (`packages/lakeport-effects/src/LakeportEffects/Types.lean:905`)
- `pluginResult` : `Nat → String → LakeportEffects.EffectResp` — Successful resolution of a `pluginInvoke` call (`payload` JSON/wire string). (`packages/lakeport-effects/src/LakeportEffects/Types.lean:907`)
- `pluginError` : `Nat → LakeportEffects.PluginErrorCode → String → LakeportEffects.EffectResp` — Structured rejection of a `pluginInvoke` or `pluginSubscribe` call (e.g. `.unsupportedPlatform`). (`packages/lakeport-effects/src/LakeportEffects/Types.lean:909`)
- `pluginEvent` : `Nat → Nat → String → LakeportEffects.EffectResp` — Streaming event emitted by an active `pluginSubscribe` listener or wrapped native view. (`packages/lakeport-effects/src/LakeportEffects/Types.lean:911`)

### `LakeportEffects.utf8` (abbrev)

- **Module:** `LakeportEffects.Codec`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Codec.lean:23`

```lean
abbrev LakeportEffects.utf8 : Lakeport.Signals.DataCode
```

UTF-8 string `DataCode` alias in `LakeportEffects` scope.

### `LakeportEffects.effectResponseId` (abbrev)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:19`

```lean
abbrev LakeportEffects.effectResponseId : Nat
```

Lowercase alias for `EFFECT_RESPONSE_ID` (`named` 5).

### `LakeportEffects.effectLimits` (def)

- **Module:** `LakeportEffects.Codec`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Codec.lean:26`

```lean
def LakeportEffects.effectLimits : Lakeport.DataCodec.Limits
```

Explicit LPDT `DataCodec.Limits` for effect requests and responses:
`maxBytes = 1048576` (1 MiB), `maxDepth = 32`, `maxNatBytes = 16` (matching `EFFECT_LIMITS`
in `web-runtime/messages.mjs`). Exceeding this limit returns an encoding error rather than
truncating. Outbound commands are also subject to `StyledApp.profile` (`Session2.Profile`)
per-step `BatchBounds` (`maxCount` and `maxTotalBytes`).

### `LakeportEffects.effectReqCode` (def)

- **Module:** `LakeportEffects.Codec`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Codec.lean:33`

```lean
def LakeportEffects.effectReqCode : Lakeport.Signals.DataCode
```

Outbound wire `DataCode`: `(opTag : Nat) × (reqId : Nat) × (arg1 : String) × (arg2 : String)`.

### `LakeportEffects.effectRespCode` (def)

- **Module:** `LakeportEffects.Codec`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Codec.lean:41`

```lean
def LakeportEffects.effectRespCode : Lakeport.Signals.DataCode
```

Inbound wire `DataCode`: `(kindTag : Nat) × (reqId : Nat) × (statusOrFound : Nat) × (payload : String)`.

### `LakeportEffects.effectTermTypeId` (def)

- **Module:** `LakeportEffects.Codec`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Codec.lean:47`

```lean
def LakeportEffects.effectTermTypeId : Nat
```

Distinct `Term.ctor` type identifier (`"LPEF"`, `0x4C504546`) for effect request commands.

### `LakeportEffects.effectReqWireTerm` (def)

- **Module:** `LakeportEffects.Codec`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Codec.lean:161`

```lean
def LakeportEffects.effectReqWireTerm : LakeportEffects.EffectReq → Lakeport.Signals.Term
```

Wire tuple encoded as a nested `Signals.Term` pair matching `effectReqCode`.

### `LakeportEffects.effectReqPayload` (def)

- **Module:** `LakeportEffects.Codec`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Codec.lean:166`

```lean
def LakeportEffects.effectReqPayload : LakeportEffects.EffectReq → Lakeport.DataCodec.Payload
```

LPDT `DataCodec.Payload` for an outbound `EffectReq` (`moduleEpoch = 1`).

### `LakeportEffects.encodeEffectReqBytes` (def)

- **Module:** `LakeportEffects.Codec`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Codec.lean:170`

```lean
def LakeportEffects.encodeEffectReqBytes : LakeportEffects.EffectReq → Except Lakeport.DataCodec.Error Lakeport.DataCodec.Bytes
```

Encode an outbound `EffectReq` into LPDT wire bytes (`moduleEpoch = 1`, `effectLimits`).

### `LakeportEffects.decodeEffectReqBytes` (def)

- **Module:** `LakeportEffects.Codec`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Codec.lean:175`

```lean
def LakeportEffects.decodeEffectReqBytes : Lakeport.DataCodec.Bytes → Except LakeportStyle.InboundError LakeportEffects.EffectReq
```

Decode an outbound `EffectReq` from LPDT wire bytes (`moduleEpoch = 1`, `effectLimits`).

### `LakeportEffects.effectCommandImage` (def)

- **Module:** `LakeportEffects.Codec`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Codec.lean:192`

```lean
def LakeportEffects.effectCommandImage : Lakeport.Signals.Term → Except LakeportStyle.CommandError Lakeport.DataCodec.Bytes
```

`StyledApp.commandImage` encoder exclusively for `EffectReq` command terms.

### `LakeportEffects.effectRespWireTerm` (def)

- **Module:** `LakeportEffects.Codec`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Codec.lean:211`

```lean
def LakeportEffects.effectRespWireTerm : LakeportEffects.EffectResp → Lakeport.Signals.Term
```

Inbound response tuple encoded as a nested `Signals.Term` pair matching `effectRespCode`.

### `LakeportEffects.effectRespPayload` (def)

- **Module:** `LakeportEffects.Codec`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Codec.lean:216`

```lean
def LakeportEffects.effectRespPayload : LakeportEffects.EffectResp → Lakeport.DataCodec.Payload
```

LPDT `DataCodec.Payload` for an inbound `EffectResp` (`moduleEpoch = 1`).

### `LakeportEffects.encodeEffectRespBytes` (def)

- **Module:** `LakeportEffects.Codec`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Codec.lean:220`

```lean
def LakeportEffects.encodeEffectRespBytes : LakeportEffects.EffectResp → Except Lakeport.DataCodec.Error Lakeport.DataCodec.Bytes
```

Encode an inbound `EffectResp` into LPDT wire bytes (`moduleEpoch = 1`, `effectLimits`).

### `LakeportEffects.decodeEffectRespBytes` (def)

- **Module:** `LakeportEffects.Codec`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Codec.lean:225`

```lean
def LakeportEffects.decodeEffectRespBytes : Lakeport.DataCodec.Bytes → Except LakeportStyle.InboundError LakeportEffects.EffectResp
```

Decode an inbound `EffectResp` from LPDT wire bytes (`moduleEpoch = 1`, `effectLimits`).

### `LakeportEffects.decodeEffectNamed?` (def)

- **Module:** `LakeportEffects.Codec`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Codec.lean:242`

```lean
def LakeportEffects.decodeEffectNamed? : Nat →
  Lakeport.DataCodec.Bytes → Option (Except LakeportStyle.InboundError LakeportEffects.EffectResp)
```

Decode inbound `named` message `EFFECT_RESPONSE_ID` (`5`); returns `none` for all other IDs.

### `LakeportEffects.moduleEpoch` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:13`

```lean
def LakeportEffects.moduleEpoch : Nat
```

LPDT DataCodec payload module epoch for Lakeport host effects.

### `LakeportEffects.EFFECT_RESPONSE_ID` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:16`

```lean
def LakeportEffects.EFFECT_RESPONSE_ID : Nat
```

Wire2 inbound `named` message ID for host effect responses.

### `LakeportEffects.parseAsciiDigit?` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:606`

```lean
def LakeportEffects.parseAsciiDigit? : Char → Option Nat
```

Parse a single ASCII decimal digit character `'0' .. '9'`.

### `LakeportEffects.parseDecimalDigitsAcc` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:626`

```lean
def LakeportEffects.parseDecimalDigitsAcc : List Char → Nat → Option Nat
```

Accumulate strict ASCII decimal digits in base 10.

### `LakeportEffects.parseDecimalNat?` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:634`

```lean
def LakeportEffects.parseDecimalNat? : String → Option Nat
```

Strict pure-`Init` decimal `Nat` parser (rejects empty strings and any non-digit).

<details>
<summary>Proofs / Theorems in `LakeportEffects` (7)</summary>

- **`LakeportEffects.effectReqCode_eq_utf8`** (proof, `packages/lakeport-effects/src/LakeportEffects/Codec.lean:37`)
  ```lean
  theorem LakeportEffects.effectReqCode_eq_utf8 : LakeportEffects.effectReqCode = Lakeport.Signals.DataCode.nat.prod (Lakeport.Signals.DataCode.nat.prod (Lakeport.Signals.DataCode.utf8.prod Lakeport.Signals.DataCode.utf8))
  ```
- **`LakeportEffects.decodeEffectNamed?_hit`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:328`)
  ```lean
  theorem LakeportEffects.decodeEffectNamed?_hit : ∀ (bytes : Lakeport.DataCodec.Bytes), LakeportEffects.decodeEffectNamed? LakeportEffects.EFFECT_RESPONSE_ID bytes = some (LakeportEffects.decodeEffectRespBytes bytes)
  ```
- **`LakeportEffects.decodeEffectNamed?_miss`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:332`)
  ```lean
  theorem LakeportEffects.decodeEffectNamed?_miss : ∀ {id : Nat}, id ≠ LakeportEffects.EFFECT_RESPONSE_ID → ∀ (bytes : Lakeport.DataCodec.Bytes), LakeportEffects.decodeEffectNamed? id bytes = none
  ```
- **`LakeportEffects.parseAsciiDigit?_digitChar`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:611`)
  ```lean
  theorem LakeportEffects.parseAsciiDigit?_digitChar : ∀ {d : Nat}, d < 10 → LakeportEffects.parseAsciiDigit? d.digitChar = some d
  ```
- **`LakeportEffects.toDigitsCore_ten_ne_nil`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:640`)
  ```lean
  theorem LakeportEffects.toDigitsCore_ten_ne_nil : ∀ (fuel n : Nat) (ds : List Char), fuel > 0 ∨ ds ≠ [] → Nat.toDigitsCore 10 fuel n ds ≠ []
  ```
- **`LakeportEffects.parseDecimalDigitsAcc_toDigitsCore`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:653`)
  ```lean
  theorem LakeportEffects.parseDecimalDigitsAcc_toDigitsCore : ∀ (fuel n : Nat) (ds : List Char), n < fuel → LakeportEffects.parseDecimalDigitsAcc (Nat.toDigitsCore 10 fuel n ds) 0 = LakeportEffects.parseDecimalDigitsAcc ds n
  ```
- **`LakeportEffects.parseDecimalNat?_repr`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:670`)
  ```lean
  theorem LakeportEffects.parseDecimalNat?_repr : ∀ (n : Nat), LakeportEffects.parseDecimalNat? n.repr = some n
  ```

</details>

## Namespace `LakeportEffects.DeliveryStatus`

### `LakeportEffects.DeliveryStatus.isDelivered` (def)

- **Module:** `LakeportEffects.Outbox`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:27`

```lean
def LakeportEffects.DeliveryStatus.isDelivered : LakeportEffects.DeliveryStatus → Bool
```

True iff the entry has been acknowledged by the service (`.delivered _`).

### `LakeportEffects.DeliveryStatus.isUnknown` (def)

- **Module:** `LakeportEffects.Outbox`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:32`

```lean
def LakeportEffects.DeliveryStatus.isUnknown : LakeportEffects.DeliveryStatus → Bool
```

True iff the entry outcome is uncertain (`.unknownOutcome _ _`) and eligible for idempotent retry.

### `LakeportEffects.DeliveryStatus.isPending` (def)

- **Module:** `LakeportEffects.Outbox`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:37`

```lean
def LakeportEffects.DeliveryStatus.isPending : LakeportEffects.DeliveryStatus → Bool
```

True iff the entry is not yet confirmed delivered (`.sending` or `.unknownOutcome`).

## Namespace `LakeportEffects.EffectError`

### `LakeportEffects.EffectError.toTag` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:861`

```lean
def LakeportEffects.EffectError.toTag : LakeportEffects.EffectError → Nat
```

Wire numeric error code (`1 = unavailable`, `2 = denied`, `3 = resource`, `4 = failed`).

<details>
<summary>Proofs / Theorems in `LakeportEffects.EffectError` (1)</summary>

- **`LakeportEffects.EffectError.ofNat_ctorIdx`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:1`)
  ```lean
  theorem LakeportEffects.EffectError.ofNat_ctorIdx : ∀ (x : LakeportEffects.EffectError), LakeportEffects.EffectError.ofNat x.ctorIdx = x
  ```

</details>

## Namespace `LakeportEffects.EffectIdGen`

### `LakeportEffects.EffectIdGen.allocN` (def)

- **Module:** `LakeportEffects.Laws`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Laws.lean:359`

```lean
def LakeportEffects.EffectIdGen.allocN : LakeportEffects.EffectIdGen → Nat → List Nat × LakeportEffects.EffectIdGen
```

Allocate `n` sequential request IDs from `g`.

### `LakeportEffects.EffectIdGen.init` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1043`

```lean
def LakeportEffects.EffectIdGen.init : LakeportEffects.EffectIdGen
```

Fresh generator starting at `nextId = 1`.

### `LakeportEffects.EffectIdGen.alloc` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1046`

```lean
def LakeportEffects.EffectIdGen.alloc : LakeportEffects.EffectIdGen → Nat × LakeportEffects.EffectIdGen
```

Allocate a fresh request ID and advance `nextId` by `1`.

### `LakeportEffects.EffectIdGen.httpGet` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1050`

```lean
def LakeportEffects.EffectIdGen.httpGet : LakeportEffects.EffectIdGen → String → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Allocate `EffectReq.httpGet` with a fresh request ID.

### `LakeportEffects.EffectIdGen.httpPost` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1055`

```lean
def LakeportEffects.EffectIdGen.httpPost : LakeportEffects.EffectIdGen →
  String → String → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Allocate `EffectReq.httpPost` with a fresh request ID.

### `LakeportEffects.EffectIdGen.kvGet` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1060`

```lean
def LakeportEffects.EffectIdGen.kvGet : LakeportEffects.EffectIdGen → String → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Allocate `EffectReq.kvGet` with a fresh request ID.

### `LakeportEffects.EffectIdGen.kvSet` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1065`

```lean
def LakeportEffects.EffectIdGen.kvSet : LakeportEffects.EffectIdGen →
  String → String → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Allocate `EffectReq.kvSet` with a fresh request ID.

### `LakeportEffects.EffectIdGen.kvDelete` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1070`

```lean
def LakeportEffects.EffectIdGen.kvDelete : LakeportEffects.EffectIdGen → String → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Allocate `EffectReq.kvDelete` with a fresh request ID.

### `LakeportEffects.EffectIdGen.sleepMs` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1075`

```lean
def LakeportEffects.EffectIdGen.sleepMs : LakeportEffects.EffectIdGen → Nat → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Allocate `EffectReq.sleepMs` with a fresh request ID.

### `LakeportEffects.EffectIdGen.clipboardWrite` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1080`

```lean
def LakeportEffects.EffectIdGen.clipboardWrite : LakeportEffects.EffectIdGen → String → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Allocate `EffectReq.clipboardWrite` with a fresh request ID.

### `LakeportEffects.EffectIdGen.haptic` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1085`

```lean
def LakeportEffects.EffectIdGen.haptic : LakeportEffects.EffectIdGen →
  LakeportEffects.HapticStyle → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Allocate `EffectReq.haptic` with a fresh request ID.

### `LakeportEffects.EffectIdGen.wsConnect` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1090`

```lean
def LakeportEffects.EffectIdGen.wsConnect : LakeportEffects.EffectIdGen →
  String → optParam String "" → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Allocate `EffectReq.wsConnect` with a fresh request/connection ID (`connId = reqId`).

### `LakeportEffects.EffectIdGen.wsSend` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1095`

```lean
def LakeportEffects.EffectIdGen.wsSend : LakeportEffects.EffectIdGen → Nat → String → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Allocate `EffectReq.wsSend` on `connId` with a fresh correlation request ID.

### `LakeportEffects.EffectIdGen.wsClose` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1100`

```lean
def LakeportEffects.EffectIdGen.wsClose : LakeportEffects.EffectIdGen →
  Nat → optParam String "" → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Allocate `EffectReq.wsClose` on `connId` with a fresh correlation request ID.

### `LakeportEffects.EffectIdGen.httpRequest` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1105`

```lean
def LakeportEffects.EffectIdGen.httpRequest : LakeportEffects.EffectIdGen →
  LakeportEffects.HttpMethod →
    String →
      optParam (List (String × String)) [] →
        optParam String "" → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Allocate `EffectReq.httpRequest` with a fresh request ID.

### `LakeportEffects.EffectIdGen.httpStream` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1111`

```lean
def LakeportEffects.EffectIdGen.httpStream : LakeportEffects.EffectIdGen →
  LakeportEffects.HttpMethod →
    String →
      optParam (List (String × String)) [] →
        optParam String "" → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Allocate `EffectReq.httpStream` (SSE / chunked streaming HTTP) with a fresh request ID.

### `LakeportEffects.EffectIdGen.httpCancel` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1117`

```lean
def LakeportEffects.EffectIdGen.httpCancel : LakeportEffects.EffectIdGen → Nat → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Allocate `EffectReq.httpCancel` targeting `targetReqId` with a fresh request ID.

### `LakeportEffects.EffectIdGen.wsSendBytes` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1122`

```lean
def LakeportEffects.EffectIdGen.wsSendBytes : LakeportEffects.EffectIdGen → Nat → String → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Allocate `EffectReq.wsSendBytes` on `connId` with a fresh correlation request ID.

### `LakeportEffects.EffectIdGen.pluginInvoke` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1127`

```lean
def LakeportEffects.EffectIdGen.pluginInvoke : LakeportEffects.EffectIdGen →
  String → String → optParam String "{}" → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Allocate `EffectReq.pluginInvoke` for a native module call with a fresh correlation request ID.

### `LakeportEffects.EffectIdGen.pluginSubscribe` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1133`

```lean
def LakeportEffects.EffectIdGen.pluginSubscribe : LakeportEffects.EffectIdGen →
  String → String → optParam String "{}" → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Allocate `EffectReq.pluginSubscribe` (`subId = reqId`) with a fresh subscription ID.

### `LakeportEffects.EffectIdGen.pluginUnsubscribe` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:1139`

```lean
def LakeportEffects.EffectIdGen.pluginUnsubscribe : LakeportEffects.EffectIdGen → Nat → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Allocate `EffectReq.pluginUnsubscribe` for `subId` with a fresh correlation request ID.

<details>
<summary>Proofs / Theorems in `LakeportEffects.EffectIdGen` (27)</summary>

- **`LakeportEffects.EffectIdGen.next_gt`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:341`)
  ```lean
  theorem LakeportEffects.EffectIdGen.next_gt : ∀ (g : LakeportEffects.EffectIdGen), g.nextId < g.alloc.snd.nextId
  ```
- **`LakeportEffects.EffectIdGen.alloc_fst_lt_next`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:344`)
  ```lean
  theorem LakeportEffects.EffectIdGen.alloc_fst_lt_next : ∀ (g : LakeportEffects.EffectIdGen), g.alloc.fst < g.alloc.snd.nextId
  ```
- **`LakeportEffects.EffectIdGen.alloc_unique_succ`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:347`)
  ```lean
  theorem LakeportEffects.EffectIdGen.alloc_unique_succ : ∀ (g : LakeportEffects.EffectIdGen), g.alloc.fst ≠ g.alloc.snd.alloc.fst
  ```
- **`LakeportEffects.EffectIdGen.alloc_lt_of_le`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:350`)
  ```lean
  theorem LakeportEffects.EffectIdGen.alloc_lt_of_le : ∀ {g₁ g₂ : LakeportEffects.EffectIdGen}, g₁.alloc.snd.nextId ≤ g₂.nextId → g₁.alloc.fst < g₂.alloc.fst
  ```
- **`LakeportEffects.EffectIdGen.alloc_ne_of_le`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:355`)
  ```lean
  theorem LakeportEffects.EffectIdGen.alloc_ne_of_le : ∀ {g₁ g₂ : LakeportEffects.EffectIdGen}, g₁.alloc.snd.nextId ≤ g₂.nextId → g₁.alloc.fst ≠ g₂.alloc.fst
  ```
- **`LakeportEffects.EffectIdGen.allocN_nextId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:367`)
  ```lean
  theorem LakeportEffects.EffectIdGen.allocN_nextId : ∀ (g : LakeportEffects.EffectIdGen) (n : Nat), (g.allocN n).snd.nextId = g.nextId + n
  ```
- **`LakeportEffects.EffectIdGen.allocN_mem_bounds`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:375`)
  ```lean
  theorem LakeportEffects.EffectIdGen.allocN_mem_bounds : ∀ {g : LakeportEffects.EffectIdGen} {n x : Nat}, x ∈ (g.allocN n).fst → g.nextId ≤ x ∧ x < g.nextId + n
  ```
- **`LakeportEffects.EffectIdGen.allocN_pairwise_lt`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:390`)
  ```lean
  theorem LakeportEffects.EffectIdGen.allocN_pairwise_lt : ∀ (g : LakeportEffects.EffectIdGen) (n : Nat), List.Pairwise (fun x1 x2 ↦ x1 < x2) (g.allocN n).fst
  ```
- **`LakeportEffects.EffectIdGen.allocN_pairwise_ne`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:403`)
  ```lean
  theorem LakeportEffects.EffectIdGen.allocN_pairwise_ne : ∀ (g : LakeportEffects.EffectIdGen) (n : Nat), List.Pairwise (fun x1 x2 ↦ x1 ≠ x2) (g.allocN n).fst
  ```
- **`LakeportEffects.EffectIdGen.httpGet_reqId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:416`)
  ```lean
  theorem LakeportEffects.EffectIdGen.httpGet_reqId : ∀ (g : LakeportEffects.EffectIdGen) (url : String), (g.httpGet url).fst.reqId = g.nextId ∧ (g.httpGet url).snd.nextId = g.nextId + 1
  ```
- **`LakeportEffects.EffectIdGen.httpPost_reqId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:420`)
  ```lean
  theorem LakeportEffects.EffectIdGen.httpPost_reqId : ∀ (g : LakeportEffects.EffectIdGen) (url body : String), (g.httpPost url body).fst.reqId = g.nextId ∧ (g.httpPost url body).snd.nextId = g.nextId + 1
  ```
- **`LakeportEffects.EffectIdGen.kvGet_reqId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:424`)
  ```lean
  theorem LakeportEffects.EffectIdGen.kvGet_reqId : ∀ (g : LakeportEffects.EffectIdGen) (key : String), (g.kvGet key).fst.reqId = g.nextId ∧ (g.kvGet key).snd.nextId = g.nextId + 1
  ```
- **`LakeportEffects.EffectIdGen.kvSet_reqId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:428`)
  ```lean
  theorem LakeportEffects.EffectIdGen.kvSet_reqId : ∀ (g : LakeportEffects.EffectIdGen) (key value : String), (g.kvSet key value).fst.reqId = g.nextId ∧ (g.kvSet key value).snd.nextId = g.nextId + 1
  ```
- **`LakeportEffects.EffectIdGen.kvDelete_reqId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:432`)
  ```lean
  theorem LakeportEffects.EffectIdGen.kvDelete_reqId : ∀ (g : LakeportEffects.EffectIdGen) (key : String), (g.kvDelete key).fst.reqId = g.nextId ∧ (g.kvDelete key).snd.nextId = g.nextId + 1
  ```
- **`LakeportEffects.EffectIdGen.sleepMs_reqId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:436`)
  ```lean
  theorem LakeportEffects.EffectIdGen.sleepMs_reqId : ∀ (g : LakeportEffects.EffectIdGen) (ms : Nat), (g.sleepMs ms).fst.reqId = g.nextId ∧ (g.sleepMs ms).snd.nextId = g.nextId + 1
  ```
- **`LakeportEffects.EffectIdGen.clipboardWrite_reqId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:440`)
  ```lean
  theorem LakeportEffects.EffectIdGen.clipboardWrite_reqId : ∀ (g : LakeportEffects.EffectIdGen) (text : String), (g.clipboardWrite text).fst.reqId = g.nextId ∧ (g.clipboardWrite text).snd.nextId = g.nextId + 1
  ```
- **`LakeportEffects.EffectIdGen.haptic_reqId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:444`)
  ```lean
  theorem LakeportEffects.EffectIdGen.haptic_reqId : ∀ (g : LakeportEffects.EffectIdGen) (style : LakeportEffects.HapticStyle), (g.haptic style).fst.reqId = g.nextId ∧ (g.haptic style).snd.nextId = g.nextId + 1
  ```
- **`LakeportEffects.EffectIdGen.wsConnect_reqId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:448`)
  ```lean
  theorem LakeportEffects.EffectIdGen.wsConnect_reqId : ∀ (g : LakeportEffects.EffectIdGen) (url protocol : String), (g.wsConnect url protocol).fst.reqId = g.nextId ∧ (g.wsConnect url protocol).snd.nextId = g.nextId + 1
  ```
- **`LakeportEffects.EffectIdGen.wsSend_reqId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:452`)
  ```lean
  theorem LakeportEffects.EffectIdGen.wsSend_reqId : ∀ (g : LakeportEffects.EffectIdGen) (connId : Nat) (payload : String), (g.wsSend connId payload).fst.reqId = g.nextId ∧ (g.wsSend connId payload).snd.nextId = g.nextId + 1
  ```
- **`LakeportEffects.EffectIdGen.wsClose_reqId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:456`)
  ```lean
  theorem LakeportEffects.EffectIdGen.wsClose_reqId : ∀ (g : LakeportEffects.EffectIdGen) (connId : Nat) (reason : String), (g.wsClose connId reason).fst.reqId = g.nextId ∧ (g.wsClose connId reason).snd.nextId = g.nextId + 1
  ```
- **`LakeportEffects.EffectIdGen.httpRequest_reqId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:460`)
  ```lean
  theorem LakeportEffects.EffectIdGen.httpRequest_reqId : ∀ (g : LakeportEffects.EffectIdGen) (m : LakeportEffects.HttpMethod) (url : String) (hs : List (String × String)) (body : String), (g.httpRequest m url hs body).fst.reqId = g.nextId ∧ (g.httpRequest m url hs body).snd.nextId = g.nextId + 1
  ```
- **`LakeportEffects.EffectIdGen.httpStream_reqId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:465`)
  ```lean
  theorem LakeportEffects.EffectIdGen.httpStream_reqId : ∀ (g : LakeportEffects.EffectIdGen) (m : LakeportEffects.HttpMethod) (url : String) (hs : List (String × String)) (body : String), (g.httpStream m url hs body).fst.reqId = g.nextId ∧ (g.httpStream m url hs body).snd.nextId = g.nextId + 1
  ```
- **`LakeportEffects.EffectIdGen.httpCancel_reqId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:470`)
  ```lean
  theorem LakeportEffects.EffectIdGen.httpCancel_reqId : ∀ (g : LakeportEffects.EffectIdGen) (targetReqId : Nat), (g.httpCancel targetReqId).fst.reqId = g.nextId ∧ (g.httpCancel targetReqId).snd.nextId = g.nextId + 1
  ```
- **`LakeportEffects.EffectIdGen.wsSendBytes_reqId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:474`)
  ```lean
  theorem LakeportEffects.EffectIdGen.wsSendBytes_reqId : ∀ (g : LakeportEffects.EffectIdGen) (connId : Nat) (base64 : String), (g.wsSendBytes connId base64).fst.reqId = g.nextId ∧ (g.wsSendBytes connId base64).snd.nextId = g.nextId + 1
  ```
- **`LakeportEffects.EffectIdGen.pluginInvoke_reqId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:478`)
  ```lean
  theorem LakeportEffects.EffectIdGen.pluginInvoke_reqId : ∀ (g : LakeportEffects.EffectIdGen) (pluginId method payload : String), (g.pluginInvoke pluginId method payload).fst.reqId = g.nextId ∧ (g.pluginInvoke pluginId method payload).snd.nextId = g.nextId + 1
  ```
- **`LakeportEffects.EffectIdGen.pluginSubscribe_reqId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:483`)
  ```lean
  theorem LakeportEffects.EffectIdGen.pluginSubscribe_reqId : ∀ (g : LakeportEffects.EffectIdGen) (pluginId event payload : String), (g.pluginSubscribe pluginId event payload).fst.reqId = g.nextId ∧ (g.pluginSubscribe pluginId event payload).snd.nextId = g.nextId + 1
  ```
- **`LakeportEffects.EffectIdGen.pluginUnsubscribe_reqId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:488`)
  ```lean
  theorem LakeportEffects.EffectIdGen.pluginUnsubscribe_reqId : ∀ (g : LakeportEffects.EffectIdGen) (subId : Nat), (g.pluginUnsubscribe subId).fst.reqId = g.nextId ∧ (g.pluginUnsubscribe subId).snd.nextId = g.nextId + 1
  ```

</details>

## Namespace `LakeportEffects.EffectReq`

### `LakeportEffects.EffectReq.toTerm` (def)

- **Module:** `LakeportEffects.Codec`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Codec.lean:52`

```lean
def LakeportEffects.EffectReq.toTerm : LakeportEffects.EffectReq → Lakeport.Signals.Term
```

Embed a typed `EffectReq` into `Lakeport.Signals.Term` (`Term.ctor effectTermTypeId opTag payload`).

### `LakeportEffects.EffectReq.ofTerm?` (def)

- **Module:** `LakeportEffects.Codec`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Codec.lean:97`

```lean
def LakeportEffects.EffectReq.ofTerm? : Lakeport.Signals.Term → Option LakeportEffects.EffectReq
```

Extract an `EffectReq` from a `Lakeport.Signals.Term` if it carries `effectTermTypeId`.

### `LakeportEffects.EffectReq.withFallbackCommandImage` (def)

- **Module:** `LakeportEffects.Codec`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Codec.lean:199`

```lean
def LakeportEffects.EffectReq.withFallbackCommandImage : optParam (Lakeport.Signals.Term → Except LakeportStyle.CommandError Lakeport.DataCodec.Bytes)
    LakeportStyle.Named.natCommandImage →
  Lakeport.Signals.Term → Except LakeportStyle.CommandError Lakeport.DataCodec.Bytes
```

Compose `effectCommandImage` ahead of an application fallback command encoder.

### `LakeportEffects.EffectReq.reqId` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:730`

```lean
def LakeportEffects.EffectReq.reqId : LakeportEffects.EffectReq → Nat
```

Correlation request ID carried by an `EffectReq`.

### `LakeportEffects.EffectReq.opTag` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:751`

```lean
def LakeportEffects.EffectReq.opTag : LakeportEffects.EffectReq → Nat
```

Wire operation tag (`1 .. 18`) of an `EffectReq`.

### `LakeportEffects.EffectReq.toWireTuple` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:772`

```lean
def LakeportEffects.EffectReq.toWireTuple : LakeportEffects.EffectReq → Nat × Nat × String × String
```

Convert an `EffectReq` to its outbound wire tuple `(opTag, reqId, arg1, arg2)`.

### `LakeportEffects.EffectReq.ofWireTuple?` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:797`

```lean
def LakeportEffects.EffectReq.ofWireTuple? : Nat × Nat × String × String → Option LakeportEffects.EffectReq
```

Parse a wire tuple `(opTag, reqId, arg1, arg2)` into a typed `EffectReq`.

<details>
<summary>Proofs / Theorems in `LakeportEffects.EffectReq` (6)</summary>

- **`LakeportEffects.EffectReq.ofTerm_toTerm`** (proof, `packages/lakeport-effects/src/LakeportEffects/Codec.lean:147`)
  ```lean
  theorem LakeportEffects.EffectReq.ofTerm_toTerm : ∀ (r : LakeportEffects.EffectReq), LakeportEffects.EffectReq.ofTerm? r.toTerm = some r
  ```
  Exact `Term` round-trip for every `EffectReq`.
- **`LakeportEffects.EffectReq.toTerm_ofTerm`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:17`)
  ```lean
  theorem LakeportEffects.EffectReq.toTerm_ofTerm : ∀ {t : Lakeport.Signals.Term} {r : LakeportEffects.EffectReq}, LakeportEffects.EffectReq.ofTerm? t = some r → r.toTerm = t
  ```
- **`LakeportEffects.EffectReq.withFallbackCommandImage_toTerm`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:127`)
  ```lean
  theorem LakeportEffects.EffectReq.withFallbackCommandImage_toTerm : ∀ (fallback : Lakeport.Signals.Term → Except LakeportStyle.CommandError Lakeport.DataCodec.Bytes) (r : LakeportEffects.EffectReq), LakeportEffects.EffectReq.withFallbackCommandImage fallback r.toTerm = LakeportEffects.effectCommandImage r.toTerm
  ```
- **`LakeportEffects.EffectReq.withFallbackCommandImage_fallback`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:133`)
  ```lean
  theorem LakeportEffects.EffectReq.withFallbackCommandImage_fallback : ∀ (fallback : Lakeport.Signals.Term → Except LakeportStyle.CommandError Lakeport.DataCodec.Bytes) (t : Lakeport.Signals.Term), LakeportEffects.EffectReq.ofTerm? t = none → LakeportEffects.EffectReq.withFallbackCommandImage fallback t = fallback t
  ```
- **`LakeportEffects.EffectReq.ofWireTuple_toWireTuple`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:141`)
  ```lean
  theorem LakeportEffects.EffectReq.ofWireTuple_toWireTuple : ∀ (r : LakeportEffects.EffectReq), LakeportEffects.EffectReq.ofWireTuple? r.toWireTuple = some r
  ```
- **`LakeportEffects.EffectReq.decode_encode_roundtrip`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:170`)
  ```lean
  theorem LakeportEffects.EffectReq.decode_encode_roundtrip : ∀ (r : LakeportEffects.EffectReq) (bytes : Lakeport.DataCodec.Bytes), LakeportEffects.encodeEffectReqBytes r = Except.ok bytes → LakeportEffects.decodeEffectReqBytes bytes = Except.ok r
  ```

</details>

## Namespace `LakeportEffects.EffectResp`

### `LakeportEffects.EffectResp.reqId` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:917`

```lean
def LakeportEffects.EffectResp.reqId : LakeportEffects.EffectResp → Nat
```

Correlation request / connection / subscription ID matched by an `EffectResp`.

### `LakeportEffects.EffectResp.opTag` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:938`

```lean
def LakeportEffects.EffectResp.opTag : LakeportEffects.EffectResp → Nat
```

Wire response kind tag (`1 .. 18`) of an `EffectResp`.

### `LakeportEffects.EffectResp.toTuple` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:959`

```lean
def LakeportEffects.EffectResp.toTuple : LakeportEffects.EffectResp → Nat × Nat × Nat × String
```

Encode an `EffectResp` into its inbound wire tuple `(kindTag, reqId, statusOrFound, payload)`.

### `LakeportEffects.EffectResp.ofTuple?` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:986`

```lean
def LakeportEffects.EffectResp.ofTuple? : Nat × Nat × Nat × String → Option LakeportEffects.EffectResp
```

Decode an inbound wire tuple `(kindTag, reqId, statusOrFound, payload)` into `EffectResp`.

<details>
<summary>Proofs / Theorems in `LakeportEffects.EffectResp` (3)</summary>

- **`LakeportEffects.EffectResp.ofTuple_toTuple`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:183`)
  ```lean
  theorem LakeportEffects.EffectResp.ofTuple_toTuple : ∀ (resp : LakeportEffects.EffectResp), LakeportEffects.EffectResp.ofTuple? resp.toTuple = some resp
  ```
- **`LakeportEffects.EffectResp.toTuple_ofTuple`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:201`)
  ```lean
  theorem LakeportEffects.EffectResp.toTuple_ofTuple : ∀ {t : Nat × Nat × Nat × String} {resp : LakeportEffects.EffectResp}, LakeportEffects.EffectResp.ofTuple? t = some resp → resp.toTuple = t
  ```
- **`LakeportEffects.EffectResp.decode_encode_roundtrip`** (proof, `packages/lakeport-effects/src/LakeportEffects/Laws.lean:317`)
  ```lean
  theorem LakeportEffects.EffectResp.decode_encode_roundtrip : ∀ (resp : LakeportEffects.EffectResp) (bytes : Lakeport.DataCodec.Bytes), LakeportEffects.encodeEffectRespBytes resp = Except.ok bytes → LakeportEffects.decodeEffectRespBytes bytes = Except.ok resp
  ```

</details>

## Namespace `LakeportEffects.HapticStyle`

### `LakeportEffects.HapticStyle.asString` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:36`

```lean
def LakeportEffects.HapticStyle.asString : LakeportEffects.HapticStyle → String
```

Canonical wire string representation of a `HapticStyle`.

### `LakeportEffects.HapticStyle.ofString?` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:45`

```lean
def LakeportEffects.HapticStyle.ofString? : String → Option LakeportEffects.HapticStyle
```

Parse a canonical wire string into a `HapticStyle`.

### `LakeportEffects.HapticStyle.toTag` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:55`

```lean
def LakeportEffects.HapticStyle.toTag : LakeportEffects.HapticStyle → Nat
```

Compact numeric tag (`0 .. 5`) for `HapticStyle`.

### `LakeportEffects.HapticStyle.ofTag?` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:64`

```lean
def LakeportEffects.HapticStyle.ofTag? : Nat → Option LakeportEffects.HapticStyle
```

Decode a compact numeric tag (`0 .. 5`) into a `HapticStyle`.

<details>
<summary>Proofs / Theorems in `LakeportEffects.HapticStyle` (5)</summary>

- **`LakeportEffects.HapticStyle.ofNat_ctorIdx`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:1`)
  ```lean
  theorem LakeportEffects.HapticStyle.ofNat_ctorIdx : ∀ (x : LakeportEffects.HapticStyle), LakeportEffects.HapticStyle.ofNat x.ctorIdx = x
  ```
- **`LakeportEffects.HapticStyle.ofString_asString`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:74`)
  ```lean
  theorem LakeportEffects.HapticStyle.ofString_asString : ∀ (s : LakeportEffects.HapticStyle), LakeportEffects.HapticStyle.ofString? s.asString = some s
  ```
- **`LakeportEffects.HapticStyle.asString_ofString`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:77`)
  ```lean
  theorem LakeportEffects.HapticStyle.asString_ofString : ∀ {raw : String} {s : LakeportEffects.HapticStyle}, LakeportEffects.HapticStyle.ofString? raw = some s → s.asString = raw
  ```
- **`LakeportEffects.HapticStyle.ofTag_toTag`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:82`)
  ```lean
  theorem LakeportEffects.HapticStyle.ofTag_toTag : ∀ (s : LakeportEffects.HapticStyle), LakeportEffects.HapticStyle.ofTag? s.toTag = some s
  ```
- **`LakeportEffects.HapticStyle.toTag_ofTag`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:85`)
  ```lean
  theorem LakeportEffects.HapticStyle.toTag_ofTag : ∀ {n : Nat} {s : LakeportEffects.HapticStyle}, LakeportEffects.HapticStyle.ofTag? n = some s → s.toTag = n
  ```

</details>

## Namespace `LakeportEffects.HttpMethod`

### `LakeportEffects.HttpMethod.asString` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:112`

```lean
def LakeportEffects.HttpMethod.asString : LakeportEffects.HttpMethod → String
```

Canonical uppercase HTTP verb string (`"GET"`, `"POST"`, `"PUT"`, `"PATCH"`, `"DELETE"`, `"HEAD"`, `"OPTIONS"`).

### `LakeportEffects.HttpMethod.ofString?` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:122`

```lean
def LakeportEffects.HttpMethod.ofString? : String → Option LakeportEffects.HttpMethod
```

Parse an uppercase HTTP verb string into an `HttpMethod`.

### `LakeportEffects.HttpMethod.toTag` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:133`

```lean
def LakeportEffects.HttpMethod.toTag : LakeportEffects.HttpMethod → Nat
```

Compact numeric tag (`0 .. 6`) for `HttpMethod`.

### `LakeportEffects.HttpMethod.ofTag?` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:143`

```lean
def LakeportEffects.HttpMethod.ofTag? : Nat → Option LakeportEffects.HttpMethod
```

Decode a compact numeric tag (`0 .. 6`) into an `HttpMethod`.

<details>
<summary>Proofs / Theorems in `LakeportEffects.HttpMethod` (5)</summary>

- **`LakeportEffects.HttpMethod.ofNat_ctorIdx`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:1`)
  ```lean
  theorem LakeportEffects.HttpMethod.ofNat_ctorIdx : ∀ (x : LakeportEffects.HttpMethod), LakeportEffects.HttpMethod.ofNat x.ctorIdx = x
  ```
- **`LakeportEffects.HttpMethod.ofString_asString`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:154`)
  ```lean
  theorem LakeportEffects.HttpMethod.ofString_asString : ∀ (m : LakeportEffects.HttpMethod), LakeportEffects.HttpMethod.ofString? m.asString = some m
  ```
- **`LakeportEffects.HttpMethod.asString_ofString`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:157`)
  ```lean
  theorem LakeportEffects.HttpMethod.asString_ofString : ∀ {raw : String} {m : LakeportEffects.HttpMethod}, LakeportEffects.HttpMethod.ofString? raw = some m → m.asString = raw
  ```
- **`LakeportEffects.HttpMethod.ofTag_toTag`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:162`)
  ```lean
  theorem LakeportEffects.HttpMethod.ofTag_toTag : ∀ (m : LakeportEffects.HttpMethod), LakeportEffects.HttpMethod.ofTag? m.toTag = some m
  ```
- **`LakeportEffects.HttpMethod.toTag_ofTag`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:165`)
  ```lean
  theorem LakeportEffects.HttpMethod.toTag_ofTag : ∀ {n : Nat} {m : LakeportEffects.HttpMethod}, LakeportEffects.HttpMethod.ofTag? n = some m → m.toTag = n
  ```

</details>

## Namespace `LakeportEffects.Outbox`

### `LakeportEffects.Outbox.keyOf` (def)

- **Module:** `LakeportEffects.Outbox`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:57`

```lean
def LakeportEffects.Outbox.keyOf : {Payload : Type} → LakeportEffects.OutboxEntry Payload → String × String
```

Composite idempotency key `(channelId, clientMsgId)`.

### `LakeportEffects.Outbox.containsKey` (def)

- **Module:** `LakeportEffects.Outbox`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:61`

```lean
def LakeportEffects.Outbox.containsKey : {Payload : Type} → List (LakeportEffects.OutboxEntry Payload) → String → String → Bool
```

Whether `(channelId, clientMsgId)` is already tracked in `box`.

### `LakeportEffects.Outbox.enqueue` (def)

- **Module:** `LakeportEffects.Outbox`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:65`

```lean
def LakeportEffects.Outbox.enqueue : {Payload : Type} →
  List (LakeportEffects.OutboxEntry Payload) →
    LakeportEffects.OutboxEntry Payload → List (LakeportEffects.OutboxEntry Payload)
```

Enqueue a fresh outbound entry if its `(channelId, clientMsgId)` key is not already present.
Re-enqueuing an existing key is a no-op (preserving idempotency).

### `LakeportEffects.Outbox.ackDelivered` (def)

- **Module:** `LakeportEffects.Outbox`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:74`

```lean
def LakeportEffects.Outbox.ackDelivered : {Payload : Type} →
  List (LakeportEffects.OutboxEntry Payload) →
    String → String → Nat → List (LakeportEffects.OutboxEntry Payload)
```

Confirm service acknowledgement for `(channelId, clientMsgId)` at `serverSeq`.

### `LakeportEffects.Outbox.markReqUnknown` (def)

- **Module:** `LakeportEffects.Outbox`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:83`

```lean
def LakeportEffects.Outbox.markReqUnknown : {Payload : Type} →
  List (LakeportEffects.OutboxEntry Payload) →
    Nat → String → List (LakeportEffects.OutboxEntry Payload)
```

Mark a specific `reqId` write as `unknownOutcome` (e.g. HTTP 5xx/timeout before ack).

### `LakeportEffects.Outbox.markSocketUnknown` (def)

- **Module:** `LakeportEffects.Outbox`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:95`

```lean
def LakeportEffects.Outbox.markSocketUnknown : {Payload : Type} →
  List (LakeportEffects.OutboxEntry Payload) →
    Nat → String → List (LakeportEffects.OutboxEntry Payload)
```

When WebSocket `connId` drops (`wsClosed` with abnormal code), every `.sending` entry bound
to `connId` transitions to `.unknownOutcome` (never dropped, never overwrites `.delivered`).

### `LakeportEffects.Outbox.pendingRetries` (def)

- **Module:** `LakeportEffects.Outbox`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:108`

```lean
def LakeportEffects.Outbox.pendingRetries : {Payload : Type} →
  List (LakeportEffects.OutboxEntry Payload) → List (LakeportEffects.OutboxEntry Payload)
```

Entries currently in `.unknownOutcome` that can be retried idempotently with their original `clientMsgId`.

### `LakeportEffects.Outbox.rearmRetry` (def)

- **Module:** `LakeportEffects.Outbox`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:112`

```lean
def LakeportEffects.Outbox.rearmRetry : {Payload : Type} →
  List (LakeportEffects.OutboxEntry Payload) →
    String → String → Nat → Nat → List (LakeportEffects.OutboxEntry Payload)
```

Re-arm an `.unknownOutcome` entry for retry under a new transport `reqId` and `connId`,
strictly preserving `(channelId, clientMsgId, payload)`.

<details>
<summary>Proofs / Theorems in `LakeportEffects.Outbox` (15)</summary>

- **`LakeportEffects.Outbox.containsKey_iff`** (proof, `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:126`)
  ```lean
  theorem LakeportEffects.Outbox.containsKey_iff : ∀ {Payload : Type} (box : List (LakeportEffects.OutboxEntry Payload)) (ch cid : String), LakeportEffects.Outbox.containsKey box ch cid = true ↔ (ch, cid) ∈ List.map LakeportEffects.Outbox.keyOf box
  ```
- **`LakeportEffects.Outbox.enqueue_existing_idempotent`** (proof, `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:131`)
  ```lean
  theorem LakeportEffects.Outbox.enqueue_existing_idempotent : ∀ {Payload : Type} (box : List (LakeportEffects.OutboxEntry Payload)) (entry : LakeportEffects.OutboxEntry Payload), LakeportEffects.Outbox.containsKey box entry.channelId entry.clientMsgId = true → LakeportEffects.Outbox.enqueue box entry = box
  ```
- **`LakeportEffects.Outbox.enqueue_preserves_nodup`** (proof, `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:136`)
  ```lean
  theorem LakeportEffects.Outbox.enqueue_preserves_nodup : ∀ {Payload : Type} (box : List (LakeportEffects.OutboxEntry Payload)) (entry : LakeportEffects.OutboxEntry Payload), (List.map LakeportEffects.Outbox.keyOf box).Nodup → (List.map LakeportEffects.Outbox.keyOf (LakeportEffects.Outbox.enqueue box entry)).Nodup
  ```
- **`LakeportEffects.Outbox.ackDelivered_keys`** (proof, `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:156`)
  ```lean
  theorem LakeportEffects.Outbox.ackDelivered_keys : ∀ {Payload : Type} (box : List (LakeportEffects.OutboxEntry Payload)) (ch cid : String) (seq : Nat), List.map LakeportEffects.Outbox.keyOf (LakeportEffects.Outbox.ackDelivered box ch cid seq) = List.map LakeportEffects.Outbox.keyOf box
  ```
- **`LakeportEffects.Outbox.ackDelivered_length`** (proof, `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:166`)
  ```lean
  theorem LakeportEffects.Outbox.ackDelivered_length : ∀ {Payload : Type} (box : List (LakeportEffects.OutboxEntry Payload)) (ch cid : String) (seq : Nat), (LakeportEffects.Outbox.ackDelivered box ch cid seq).length = box.length
  ```
- **`LakeportEffects.Outbox.ackDelivered_sets_delivered`** (proof, `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:171`)
  ```lean
  theorem LakeportEffects.Outbox.ackDelivered_sets_delivered : ∀ {Payload : Type} (box : List (LakeportEffects.OutboxEntry Payload)) (ch cid : String) (seq : Nat) (e : LakeportEffects.OutboxEntry Payload), e ∈ LakeportEffects.Outbox.ackDelivered box ch cid seq → e.channelId = ch ∧ e.clientMsgId = cid → e.status = LakeportEffects.DeliveryStatus.delivered seq
  ```
- **`LakeportEffects.Outbox.markSocketUnknown_keys`** (proof, `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:190`)
  ```lean
  theorem LakeportEffects.Outbox.markSocketUnknown_keys : ∀ {Payload : Type} (box : List (LakeportEffects.OutboxEntry Payload)) (connId : Nat) (reason : String), List.map LakeportEffects.Outbox.keyOf (LakeportEffects.Outbox.markSocketUnknown box connId reason) = List.map LakeportEffects.Outbox.keyOf box
  ```
- **`LakeportEffects.Outbox.markSocketUnknown_preserves_delivered`** (proof, `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:202`)
  ```lean
  theorem LakeportEffects.Outbox.markSocketUnknown_preserves_delivered : ∀ {Payload : Type} (box : List (LakeportEffects.OutboxEntry Payload)) (connId : Nat) (reason : String) (e : LakeportEffects.OutboxEntry Payload), e ∈ box → ∀ (seq : Nat), e.status = LakeportEffects.DeliveryStatus.delivered seq → ∃ e', e' ∈ LakeportEffects.Outbox.markSocketUnknown box connId reason ∧ LakeportEffects.Outbox.keyOf e' = LakeportEffects.Outbox.keyOf e ∧ e'.status = LakeportEffects.DeliveryStatus.delivered seq
  ```
- **`LakeportEffects.Outbox.pendingRetries_all_unknown`** (proof, `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:218`)
  ```lean
  theorem LakeportEffects.Outbox.pendingRetries_all_unknown : ∀ {Payload : Type} (box : List (LakeportEffects.OutboxEntry Payload)) (e : LakeportEffects.OutboxEntry Payload), e ∈ LakeportEffects.Outbox.pendingRetries box → e.status.isUnknown = true ∧ e ∈ box
  ```
- **`LakeportEffects.Outbox.rearmRetry_preserves_keys`** (proof, `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:225`)
  ```lean
  theorem LakeportEffects.Outbox.rearmRetry_preserves_keys : ∀ {Payload : Type} (box : List (LakeportEffects.OutboxEntry Payload)) (ch cid : String) (newReqId newConnId : Nat), List.map LakeportEffects.Outbox.keyOf (LakeportEffects.Outbox.rearmRetry box ch cid newReqId newConnId) = List.map LakeportEffects.Outbox.keyOf box
  ```
- **`LakeportEffects.Outbox.markReqUnknown_keys`** (proof, `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:237`)
  ```lean
  theorem LakeportEffects.Outbox.markReqUnknown_keys : ∀ {Payload : Type} (box : List (LakeportEffects.OutboxEntry Payload)) (reqId : Nat) (reason : String), List.map LakeportEffects.Outbox.keyOf (LakeportEffects.Outbox.markReqUnknown box reqId reason) = List.map LakeportEffects.Outbox.keyOf box
  ```
- **`LakeportEffects.Outbox.enqueue_nodup_clientMsgId`** (proof, `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:249`)
  ```lean
  theorem LakeportEffects.Outbox.enqueue_nodup_clientMsgId : ∀ {Payload : Type} (box : List (LakeportEffects.OutboxEntry Payload)) (entry : LakeportEffects.OutboxEntry Payload), (List.map LakeportEffects.Outbox.keyOf box).Nodup → (List.map LakeportEffects.Outbox.keyOf (LakeportEffects.Outbox.enqueue box entry)).Nodup
  ```
- **`LakeportEffects.Outbox.ackDelivered_transitions`** (proof, `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:254`)
  ```lean
  theorem LakeportEffects.Outbox.ackDelivered_transitions : ∀ {Payload : Type} (box : List (LakeportEffects.OutboxEntry Payload)) (ch cid : String) (seq : Nat), List.map LakeportEffects.Outbox.keyOf (LakeportEffects.Outbox.ackDelivered box ch cid seq) = List.map LakeportEffects.Outbox.keyOf box ∧ ∀ (e : LakeportEffects.OutboxEntry Payload), e ∈ LakeportEffects.Outbox.ackDelivered box ch cid seq → e.channelId = ch ∧ e.clientMsgId = cid → e.status = LakeportEffects.DeliveryStatus.delivered seq
  ```
- **`LakeportEffects.Outbox.markUnknown_preserves_entries`** (proof, `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:260`)
  ```lean
  theorem LakeportEffects.Outbox.markUnknown_preserves_entries : ∀ {Payload : Type} (box : List (LakeportEffects.OutboxEntry Payload)) (connId : Nat) (reason : String), List.map LakeportEffects.Outbox.keyOf (LakeportEffects.Outbox.markSocketUnknown box connId reason) = List.map LakeportEffects.Outbox.keyOf box
  ```
- **`LakeportEffects.Outbox.pendingRetries_sound`** (proof, `packages/lakeport-effects/src/LakeportEffects/Outbox.lean:265`)
  ```lean
  theorem LakeportEffects.Outbox.pendingRetries_sound : ∀ {Payload : Type} (box : List (LakeportEffects.OutboxEntry Payload)) (e : LakeportEffects.OutboxEntry Payload), e ∈ LakeportEffects.Outbox.pendingRetries box → e.status.isUnknown = true ∧ e ∈ box
  ```

</details>

## Namespace `LakeportEffects.PluginErrorCode`

### `LakeportEffects.PluginErrorCode.asString` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:194`

```lean
def LakeportEffects.PluginErrorCode.asString : LakeportEffects.PluginErrorCode → String
```

Canonical uppercase wire code string for a `PluginErrorCode`.

### `LakeportEffects.PluginErrorCode.ofString?` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:204`

```lean
def LakeportEffects.PluginErrorCode.ofString? : String → Option LakeportEffects.PluginErrorCode
```

Parse a canonical wire code string into a `PluginErrorCode`.

### `LakeportEffects.PluginErrorCode.toTag` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:215`

```lean
def LakeportEffects.PluginErrorCode.toTag : LakeportEffects.PluginErrorCode → Nat
```

Compact numeric tag (`0 .. 6`) for `PluginErrorCode`.

### `LakeportEffects.PluginErrorCode.ofTag?` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:225`

```lean
def LakeportEffects.PluginErrorCode.ofTag? : Nat → Option LakeportEffects.PluginErrorCode
```

Decode a compact numeric tag (`0 .. 6`) into a `PluginErrorCode`.

<details>
<summary>Proofs / Theorems in `LakeportEffects.PluginErrorCode` (4)</summary>

- **`LakeportEffects.PluginErrorCode.ofNat_ctorIdx`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:1`)
  ```lean
  theorem LakeportEffects.PluginErrorCode.ofNat_ctorIdx : ∀ (x : LakeportEffects.PluginErrorCode), LakeportEffects.PluginErrorCode.ofNat x.ctorIdx = x
  ```
- **`LakeportEffects.PluginErrorCode.ofString_asString`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:236`)
  ```lean
  theorem LakeportEffects.PluginErrorCode.ofString_asString : ∀ (c : LakeportEffects.PluginErrorCode), LakeportEffects.PluginErrorCode.ofString? c.asString = some c
  ```
- **`LakeportEffects.PluginErrorCode.ofTag_toTag`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:239`)
  ```lean
  theorem LakeportEffects.PluginErrorCode.ofTag_toTag : ∀ (c : LakeportEffects.PluginErrorCode), LakeportEffects.PluginErrorCode.ofTag? c.toTag = some c
  ```
- **`LakeportEffects.PluginErrorCode.toTag_ofTag`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:242`)
  ```lean
  theorem LakeportEffects.PluginErrorCode.toTag_ofTag : ∀ {n : Nat} {c : LakeportEffects.PluginErrorCode}, LakeportEffects.PluginErrorCode.ofTag? n = some c → c.toTag = n
  ```

</details>

## Namespace `LakeportEffects.PluginMethod`

### `LakeportEffects.PluginMethod.invoke` (def)

- **Module:** `LakeportEffects.Plugin`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Plugin.lean:62`

```lean
def LakeportEffects.PluginMethod.invoke : {Req Resp : Type} →
  LakeportEffects.PluginMethod Req Resp →
    LakeportEffects.EffectIdGen → Req → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Build a typed `EffectReq.pluginInvoke` and advance `EffectIdGen`.

### `LakeportEffects.PluginMethod.settle?` (def)

- **Module:** `LakeportEffects.Plugin`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Plugin.lean:66`

```lean
def LakeportEffects.PluginMethod.settle? : {Req Resp : Type} →
  LakeportEffects.PluginMethod Req Resp →
    Nat → LakeportEffects.EffectResp → Option (LakeportEffects.PluginOutcome Resp)
```

Match an inbound `EffectResp` for `expectedReqId` into a typed `PluginOutcome Resp`.

<details>
<summary>Proofs / Theorems in `LakeportEffects.PluginMethod` (3)</summary>

- **`LakeportEffects.PluginMethod.settle?_unsupported`** (proof, `packages/lakeport-effects/src/LakeportEffects/Plugin.lean:80`)
  ```lean
  theorem LakeportEffects.PluginMethod.settle?_unsupported : ∀ {Req Resp : Type} (m : LakeportEffects.PluginMethod Req Resp) (id : Nat) (msg : String), m.settle? id (LakeportEffects.EffectResp.pluginError id LakeportEffects.PluginErrorCode.unsupportedPlatform msg) = some (LakeportEffects.PluginOutcome.rejected { code := LakeportEffects.PluginErrorCode.unsupportedPlatform, message := msg })
  ```
- **`LakeportEffects.PluginMethod.settle?_ok`** (proof, `packages/lakeport-effects/src/LakeportEffects/Plugin.lean:85`)
  ```lean
  theorem LakeportEffects.PluginMethod.settle?_ok : ∀ {Req Resp : Type} {m : LakeportEffects.PluginMethod Req Resp} {id : Nat} {raw : String} {v : Resp}, m.decodeResp raw = some v → m.settle? id (LakeportEffects.EffectResp.pluginResult id raw) = some (LakeportEffects.PluginOutcome.ok v)
  ```
- **`LakeportEffects.PluginMethod.settle?_other_id`** (proof, `packages/lakeport-effects/src/LakeportEffects/Plugin.lean:90`)
  ```lean
  theorem LakeportEffects.PluginMethod.settle?_other_id : ∀ {Req Resp : Type} (m : LakeportEffects.PluginMethod Req Resp) {expected actual : Nat}, actual ≠ expected → ∀ (code : LakeportEffects.PluginErrorCode) (msg : String), m.settle? expected (LakeportEffects.EffectResp.pluginError actual code msg) = none
  ```

</details>

## Namespace `LakeportEffects.PluginOutcome`

### `LakeportEffects.PluginOutcome.isOk` (def)

- **Module:** `LakeportEffects.Plugin`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Plugin.lean:36`

```lean
def LakeportEffects.PluginOutcome.isOk : {α : Type} → LakeportEffects.PluginOutcome α → Bool
```

True iff the plugin call resolved with `.ok _`.

### `LakeportEffects.PluginOutcome.isUnsupportedPlatform` (def)

- **Module:** `LakeportEffects.Plugin`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Plugin.lean:41`

```lean
def LakeportEffects.PluginOutcome.isUnsupportedPlatform : {α : Type} → LakeportEffects.PluginOutcome α → Bool
```

True iff the plugin call was rejected with `PluginErrorCode.unsupportedPlatform`.

### `LakeportEffects.PluginOutcome.map` (def)

- **Module:** `LakeportEffects.Plugin`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Plugin.lean:46`

```lean
def LakeportEffects.PluginOutcome.map : {α β : Type} → (α → β) → LakeportEffects.PluginOutcome α → LakeportEffects.PluginOutcome β
```

Map a function over a successful `.ok` plugin result, leaving `.rejected` unchanged.

## Namespace `LakeportEffects.PluginStream`

### `LakeportEffects.PluginStream.subscribe` (def)

- **Module:** `LakeportEffects.Plugin`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Plugin.lean:106`

```lean
def LakeportEffects.PluginStream.subscribe : {Cfg Ev : Type} →
  LakeportEffects.PluginStream Cfg Ev →
    LakeportEffects.EffectIdGen → Cfg → LakeportEffects.EffectReq × LakeportEffects.EffectIdGen
```

Allocate a `pluginSubscribe` request (`subId = req.reqId`).

### `LakeportEffects.PluginStream.matchEvent?` (def)

- **Module:** `LakeportEffects.Plugin`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Plugin.lean:110`

```lean
def LakeportEffects.PluginStream.matchEvent? : {Cfg Ev : Type} →
  LakeportEffects.PluginStream Cfg Ev →
    Nat → LakeportEffects.EffectResp → Option (Nat × LakeportEffects.PluginOutcome Ev)
```

Decode an inbound `EffectResp` matching `subId` (either a streaming `pluginEvent` or a subscription `pluginError`).

## Namespace `LakeportEffects.WirePack`

### `LakeportEffects.WirePack.escSeg` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:259`

```lean
def LakeportEffects.WirePack.escSeg : List Char → List Char
```

Escape a character list into a `|`-terminated segment:
`\` → `\\`, `|` → `\p`, any other `c` → `c`, followed by unescaped `|`.
Because `\` (`0x5C`), `|` (`0x7C`), and `p` (`0x70`) are 7-bit ASCII, the exact same
state machine operates identically on UTF-8 bytes, UTF-16 units, and Unicode scalars.

### `LakeportEffects.WirePack.unescSegFuel` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:270`

```lean
def LakeportEffects.WirePack.unescSegFuel : Nat → List Char → Option (List Char × List Char)
```

Fuel-bounded structural inverse of `escSeg`.

### `LakeportEffects.WirePack.escSegRev` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:295`

```lean
def LakeportEffects.WirePack.escSegRev : List Char → List Char → List Char
```

Bounded-stack implementation of segment escaping.

### `LakeportEffects.WirePack.escSegTR` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:314`

```lean
def LakeportEffects.WirePack.escSegTR : List Char → List Char
```

Tail-recursive runtime implementation of `escSeg` (proved equal via `escSeg_eq_TR`).

### `LakeportEffects.WirePack.unescSegRev` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:320`

```lean
def LakeportEffects.WirePack.unescSegRev : Nat → List Char → List Char → Option (List Char × List Char)
```

Accumulator implementation preserving the inverse's exact fuel semantics.

### `LakeportEffects.WirePack.unescSegFuelTR` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:360`

```lean
def LakeportEffects.WirePack.unescSegFuelTR : Nat → List Char → Option (List Char × List Char)
```

Tail-recursive runtime implementation of `unescSegFuel` (proved equal via `unescSegFuel_eq_TR`).

### `LakeportEffects.WirePack.unescSeg` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:366`

```lean
def LakeportEffects.WirePack.unescSeg : List Char → Option (List Char × List Char)
```

Split off one `|`-terminated escaped segment and return `(decoded, rest)`.

### `LakeportEffects.WirePack.packPair` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:478`

```lean
def LakeportEffects.WirePack.packPair : String → String → String
```

Pack two arbitrary strings `(a, b)` into one canonical wire string (`escSeg a ++ b`).

### `LakeportEffects.WirePack.unpackPair` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:482`

```lean
def LakeportEffects.WirePack.unpackPair : String → Option (String × String)
```

Unpack a `packPair`-encoded string into `(a, b)`.

### `LakeportEffects.WirePack.encodeHeadersChars` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:503`

```lean
def LakeportEffects.WirePack.encodeHeadersChars : List (String × String) → List Char
```

Canonical escaped character stream for HTTP headers `[(k, v), ...]`.

### `LakeportEffects.WirePack.decodeHeadersFuel` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:508`

```lean
def LakeportEffects.WirePack.decodeHeadersFuel : Nat → List Char → Option (List (String × String))
```

Fuel-bounded decoder for `encodeHeadersChars`.

### `LakeportEffects.WirePack.encodeHeaders` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:523`

```lean
def LakeportEffects.WirePack.encodeHeaders : List (String × String) → String
```

Encode HTTP headers `List (String × String)` into a canonical wire string.

### `LakeportEffects.WirePack.decodeHeaders` (def)

- **Module:** `LakeportEffects.Types`
- **Source:** `packages/lakeport-effects/src/LakeportEffects/Types.lean:527`

```lean
def LakeportEffects.WirePack.decodeHeaders : String → Option (List (String × String))
```

Decode HTTP headers `List (String × String)` from a canonical wire string.

<details>
<summary>Proofs / Theorems in `LakeportEffects.WirePack` (16)</summary>

- **`LakeportEffects.WirePack.escSegRev_eq`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:303`)
  ```lean
  theorem LakeportEffects.WirePack.escSegRev_eq : ∀ (cs acc : List Char), LakeportEffects.WirePack.escSegRev cs acc = acc.reverse ++ LakeportEffects.WirePack.escSeg cs
  ```
- **`LakeportEffects.WirePack.escSeg_eq_TR`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:316`)
  ```lean
  theorem LakeportEffects.WirePack.escSeg_eq_TR : LakeportEffects.WirePack.escSeg = LakeportEffects.WirePack.escSegTR
  ```
- **`LakeportEffects.WirePack.unescSegRev_eq`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:335`)
  ```lean
  theorem LakeportEffects.WirePack.unescSegRev_eq : ∀ (fuel : Nat) (cs acc : List Char), LakeportEffects.WirePack.unescSegRev fuel cs acc = Option.map (fun p ↦ (acc.reverse ++ p.fst, p.snd)) (LakeportEffects.WirePack.unescSegFuel fuel cs)
  ```
- **`LakeportEffects.WirePack.unescSegFuel_eq_TR`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:362`)
  ```lean
  theorem LakeportEffects.WirePack.unescSegFuel_eq_TR : LakeportEffects.WirePack.unescSegFuel = LakeportEffects.WirePack.unescSegFuelTR
  ```
- **`LakeportEffects.WirePack.escSeg_pos`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:370`)
  ```lean
  theorem LakeportEffects.WirePack.escSeg_pos : ∀ (cs : List Char), 0 < (LakeportEffects.WirePack.escSeg cs).length
  ```
- **`LakeportEffects.WirePack.unescSegFuel_escSeg`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:382`)
  ```lean
  theorem LakeportEffects.WirePack.unescSegFuel_escSeg : ∀ (cs rest : List Char) (fuel : Nat), (LakeportEffects.WirePack.escSeg cs ++ rest).length ≤ fuel → LakeportEffects.WirePack.unescSegFuel fuel (LakeportEffects.WirePack.escSeg cs ++ rest) = some (cs, rest)
  ```
- **`LakeportEffects.WirePack.unescSeg_escSeg`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:414`)
  ```lean
  theorem LakeportEffects.WirePack.unescSeg_escSeg : ∀ (cs rest : List Char), LakeportEffects.WirePack.unescSeg (LakeportEffects.WirePack.escSeg cs ++ rest) = some (cs, rest)
  ```
- **`LakeportEffects.WirePack.unescSegFuel_spec`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:418`)
  ```lean
  theorem LakeportEffects.WirePack.unescSegFuel_spec : ∀ (fuel : Nat) (cs acc r : List Char), LakeportEffects.WirePack.unescSegFuel fuel cs = some (acc, r) → LakeportEffects.WirePack.escSeg acc ++ r = cs ∧ r.length < cs.length
  ```
- **`LakeportEffects.WirePack.escSeg_unescSeg`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:470`)
  ```lean
  theorem LakeportEffects.WirePack.escSeg_unescSeg : ∀ {cs acc r : List Char}, LakeportEffects.WirePack.unescSeg cs = some (acc, r) → LakeportEffects.WirePack.escSeg acc ++ r = cs
  ```
- **`LakeportEffects.WirePack.unescSeg_lt`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:474`)
  ```lean
  theorem LakeportEffects.WirePack.unescSeg_lt : ∀ {cs acc r : List Char}, LakeportEffects.WirePack.unescSeg cs = some (acc, r) → r.length < cs.length
  ```
- **`LakeportEffects.WirePack.unpackPair_packPair`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:488`)
  ```lean
  theorem LakeportEffects.WirePack.unpackPair_packPair : ∀ (a b : String), LakeportEffects.WirePack.unpackPair (LakeportEffects.WirePack.packPair a b) = some (a, b)
  ```
- **`LakeportEffects.WirePack.packPair_unpackPair`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:492`)
  ```lean
  theorem LakeportEffects.WirePack.packPair_unpackPair : ∀ {s a b : String}, LakeportEffects.WirePack.unpackPair s = some (a, b) → LakeportEffects.WirePack.packPair a b = s
  ```
- **`LakeportEffects.WirePack.decodeHeadersFuel_ge`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:531`)
  ```lean
  theorem LakeportEffects.WirePack.decodeHeadersFuel_ge : ∀ (hs : List (String × String)) (fuel : Nat), (LakeportEffects.WirePack.encodeHeadersChars hs).length ≤ fuel → LakeportEffects.WirePack.decodeHeadersFuel fuel (LakeportEffects.WirePack.encodeHeadersChars hs) = some hs
  ```
- **`LakeportEffects.WirePack.decodeHeaders_encodeHeaders`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:559`)
  ```lean
  theorem LakeportEffects.WirePack.decodeHeaders_encodeHeaders : ∀ (hs : List (String × String)), LakeportEffects.WirePack.decodeHeaders (LakeportEffects.WirePack.encodeHeaders hs) = some hs
  ```
- **`LakeportEffects.WirePack.encodeHeadersFuel_decode`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:565`)
  ```lean
  theorem LakeportEffects.WirePack.encodeHeadersFuel_decode : ∀ (fuel : Nat) (cs : List Char) (hs : List (String × String)), LakeportEffects.WirePack.decodeHeadersFuel fuel cs = some hs → LakeportEffects.WirePack.encodeHeadersChars hs = cs
  ```
- **`LakeportEffects.WirePack.encodeHeaders_decodeHeaders`** (proof, `packages/lakeport-effects/src/LakeportEffects/Types.lean:594`)
  ```lean
  theorem LakeportEffects.WirePack.encodeHeaders_decodeHeaders : ∀ {s : String} {hs : List (String × String)}, LakeportEffects.WirePack.decodeHeaders s = some hs → LakeportEffects.WirePack.encodeHeaders hs = s
  ```

</details>

