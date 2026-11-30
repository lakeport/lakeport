# `lakeport-effects` — Kernel-Proved Typed Host Effects SDK

`LakeportEffects` provides pure, kernel-verified host effect types, LPDT wire codecs, and `StyledApp` integration for Lakeport applications across Web, Desktop, Android, and iOS.

## Modules

- `LakeportEffects.Types`: `HapticStyle`, `EffectReq`, `EffectResp`, `EffectIdGen`, pure-`Init` strict decimal `Nat` parsing, and canonical wire tuples.
- `LakeportEffects.Codec`: `Signals.Term` command embedding (`effectTermTypeId = 0x4C504546`), LPDT `DataCodec` payload encoders/decoders (`moduleEpoch = 1`, `effectLimits`), `effectCommandImage`, `EffectReq.withFallbackCommandImage`, and `decodeEffectNamed?` (`EFFECT_RESPONSE_ID = 5`).
- `LakeportEffects.Laws`: Zero-`sorry` kernel proofs of `Signals.Term` round-trips, fallback command routing, response tuple bijections, LPDT byte round-trips, and correlation ID monotonicity/uniqueness.
- `LakeportEffects.Plugin`: typed `PluginMethod` and `PluginStream` descriptors, response decoding and structured rejection. Native implementations remain trusted code.

## LPDT Wire Contract (`moduleEpoch = 1`)

All outbound effect commands and inbound host responses use canonical LPDT (`0x5444504c`, grammar version `1`) with `moduleEpoch = 1` and `effectLimits = ⟨1048576, 32, 16⟩` (`maxBytes` = 1 MiB per encoded payload, `maxDepth` = 32, `maxNatBytes` = 16; see `LakeportEffects.Codec.effectLimits` and `lakeport docs effect-limits`).

### Outbound `EffectReq` (`effectReqCode = .prod .nat (.prod .nat (.prod .string .string))`)

| `opTag` | Constructor | Wire Tuple `(opTag, reqId, arg1, arg2)` |
| --- | --- | --- |
| `1` | `EffectReq.httpGet reqId url` | `(1, reqId, url, "")` |
| `2` | `EffectReq.httpPost reqId url body` | `(2, reqId, url, body)` |
| `3` | `EffectReq.kvGet reqId key` | `(3, reqId, key, "")` |
| `4` | `EffectReq.kvSet reqId key value` | `(4, reqId, key, value)` |
| `5` | `EffectReq.kvDelete reqId key` | `(5, reqId, key, "")` |
| `6` | `EffectReq.sleepMs reqId ms` | `(6, reqId, Nat.repr ms, "")` |
| `7` | `EffectReq.clipboardWrite reqId text` | `(7, reqId, text, "")` |
| `8` | `EffectReq.haptic reqId style` | `(8, reqId, style.asString, "")` |
| `9` | `wsConnect` | `(9, reqId, url, protocol)` |
| `10` | `wsSend` | `(10, reqId, decimalConnId, text)` |
| `11` | `wsClose` | `(11, reqId, decimalConnId, reason)` |
| `12` | `httpRequest` | `(12, reqId, packPair(method, url), packPair(encodeHeaders(headers), textBody))` |
| `13` | `httpStream` | Same packing as `httpRequest`, with tag `13` |
| `14` | `httpCancel` | `(14, reqId, decimalTargetReqId, "")` |
| `15` | `wsSendBytes` | `(15, reqId, decimalConnId, base64Bytes)` |
| `16` | `pluginInvoke` | `(16, reqId, packPair(pluginId, method), payload)` |
| `17` | `pluginSubscribe` | `(17, reqId, packPair(pluginId, event), payload)` |
| `18` | `pluginUnsubscribe` | `(18, reqId, decimalSubId, "")` |

### Inbound `EffectResp` (`EFFECT_RESPONSE_ID = 5`, `effectRespCode = .prod .nat (.prod .nat (.prod .nat .string))`)

| `kindTag` | Constructor | Wire Tuple `(kindTag, reqId, statusOrFound, payload)` |
| --- | --- | --- |
| `1` | `EffectResp.httpResult reqId status body` | `(1, reqId, status, body)` |
| `2` | `EffectResp.kvValue reqId result` | `(2, reqId, valueStatus, valueBody)` |
| `3` | `EffectResp.kvAck reqId key result` | `(3, reqId, unitStatus, key)` |
| `4` | `EffectResp.timerFired reqId` | `(4, reqId, 0, "")` |
| `5` | `EffectResp.clipboardAck reqId result` | `(5, reqId, unitStatus, "")` |
| `6` | `EffectResp.hapticAck reqId result` | `(6, reqId, unitStatus, "")` |
| `7` | `wsOpened` | `(7, connId, 101, protocol)` |
| `8` | `wsMessage` | `(8, connId, seq, text)` |
| `9` | `wsSent` | `(9, reqId, connId, "")` |
| `10` | `wsClosed` | `(10, connId, closeCode, reason)` |
| `11` | `httpResponse` | `(11, reqId, status, packPair(encodeHeaders(headers), textBody))` |
| `12` | `httpStreamChunk` | `(12, reqId, seq, textChunkOrSseBlock)` |
| `13` | `httpStreamEnd` | `(13, reqId, status, error)`; empty error means clean EOF |
| `14` | `httpCancelled` | `(14, reqId, targetReqId, "")` |
| `15` | `wsBinary` | `(15, connId, seq, base64Bytes)` |
| `16` | `pluginResult` | `(16, reqId, 0, payload)` |
| `17` | `pluginError` | `(17, reqId, errorCode.toTag, message)` |
| `18` | `pluginEvent` | `(18, subId, seq, payload)` |

`WirePack` escapes backslashes and pipes; use its helpers rather than string
concatenation. HTTP methods are GET, POST, PUT, PATCH, DELETE, HEAD and OPTIONS.
HTTP bodies are text: passing base64 sends that text literally. Binary HTTP,
multipart helpers, upload progress and a portable timeout field are not supplied
by these constructors. Binary WebSocket payloads use explicit base64 transport.

Streaming returns text chunks, or raw SSE blocks for an SSE content type. It is
not a complete EventSource implementation: automatic reconnect, `retry`, event
dispatch and `Last-Event-ID` state belong to an additional client layer.
`httpCancelled` acknowledges local cancellation; it does not prove the server
did not perform a write. Applications must reconcile uncertain write outcomes.

## Native plugins

An ordinary Lake dependency can expose a Lean API plus a `[lakeport.plugin]`
manifest declaring native source files and registration hooks. See the
[CLI package documentation](../lakeport-cli/README.md) and the
[on-device AI example](../lakeport-plugin-on-device-ai/README.md).
The `.lp` element `<native-view view="dev.example.widget" props={json}>`
hosts a registered platform view; its children supply an explicit fallback.
Native methods and event streams use `PluginMethod` / `PluginStream` separately.

The error tags are `0` unsupported platform, `1` not implemented, `2` permission
denied, `3` invalid arguments, `4` unavailable, `5` cancelled, `6` runtime error.
`PluginMethod.settle?` matches the expected request ID and rejects malformed
responses. This does not establish OS permission enforcement, native memory
safety, delivery progress, or correctness of a device's AI output. Each adapter
needs its own conformance and lifecycle evidence. See the
[coverage and verification ledger](../../docs/implementation/150-native-plugins-and-transport-coverage.md).

## Kernel-Proved Theorems

- `HapticStyle.ofString_asString` & `HapticStyle.ofTag_toTag`
- `EffectReq.ofTerm_toTerm` & `EffectReq.toTerm_ofTerm`
- `EffectReq.withFallbackCommandImage_toTerm` & `EffectReq.withFallbackCommandImage_fallback`
- `EffectReq.ofWireTuple_toWireTuple` & `EffectReq.decode_encode_roundtrip`
- `EffectResp.ofTuple_toTuple` & `EffectResp.toTuple_ofTuple`
- `EffectResp.decode_encode_roundtrip`
- `EffectIdGen.next_gt`, `EffectIdGen.alloc_ne_of_le`, & `EffectIdGen.allocN_pairwise_ne`

## `StyledApp` Integration

```lean
import LakeportStyle.App
import LakeportEffects

-- Emit an effect command from `press` / `edit` / `message`:
let (req, idGen') := state.idGen.httpGet "https://example.com/api"
({ state with idGen := idGen' }, [req.toTerm])

-- Configure `StyledApp`:
commandImage := LakeportEffects.EffectReq.withFallbackCommandImage
decodeNamed := fun id bytes =>
  match LakeportEffects.decodeEffectNamed? id bytes with
  | some res => res.map AppMsg.effect
  | none => throw (.codec .badTag)
```

Platform outcomes use `Except EffectError`: unavailable, denied, resource, failed
(tags 1–4). Unit status 0 means API acceptance; 1–4 report refusal. KV value
status 0 means missing with empty body; 1 means present (including empty); 2–5
report those errors with empty body. Noncanonical statuses/bodies refuse.
Success attests API acceptance, not physical vibration, another process observing
clipboard contents, or storage surviving every future fault. Web storage requires
localStorage or explicitly configured kvStore; there is no automatic memory fallback.
