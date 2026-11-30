# Effect payload limits and wire codec (`effect-limits`)

Wire effects pass through two distinct limit layers: the LPDT `DataCodec` payload limits (`LakeportEffects.effectLimits`) and the per-step `StyledApp.profile` command batch limits (`Lakeport.Web.Session2.Profile`). Exceeding either layer returns an explicit error and never silently truncates data.

## API

- `LakeportEffects.effectLimits : Lakeport.DataCodec.Limits` (`⟨1048576, 32, 16, by decide⟩`)
- `LakeportEffects.EFFECT_RESPONSE_ID : Nat` (`5`)
- `LakeportEffects.moduleEpoch : Nat` (`1`)
- `LakeportEffects.effectTermTypeId : Nat` (`0x4C504546`)
- `LakeportEffects.encodeEffectReqBytes`, `decodeEffectReqBytes`, `encodeEffectRespBytes`, `decodeEffectRespBytes`
- `LakeportEffects.effectCommandImage`, `LakeportEffects.EffectReq.withFallbackCommandImage`, `LakeportEffects.decodeEffectNamed?`
- `LakeportStyle.StyledApp.profile : Lakeport.Web.Session2.Profile` (default `LakeportStyle.defaultProfile = ⟨⟨64, 131072⟩, ⟨64, 131072⟩⟩`: 64 commands / 128 KiB per step; see `lakeport docs command-limits`)
- `Lakeport.Producer.CommandBytes.BatchBounds` (`maxCount : Nat`, `maxTotalBytes : Nat`)
- `LakeportStyle.Named.limits : Lakeport.DataCodec.Limits` (`⟨512, 32, 16, by decide⟩`)
- `LakeportRouter.routerLimits : Lakeport.DataCodec.Limits` (`⟨2048, 32, 16, by decide⟩`)

## Minimal example

Checked by: `docs/cookbook/fixtures/src/EffectLimits.lean`

```lean
import LakeportEffects
import LakeportStyle.App
/-! Cookbook fixture for `docs/cookbook/effect-limits.md`. -/
namespace Cookbook.EffectLimits
open LakeportEffects LakeportStyle

-- Wire LPDT limits used by `encodeEffectReqBytes` / `decodeEffectRespBytes`:
-- `maxBytes = 1048576` (1 MiB), `maxDepth = 32`, `maxNatBytes = 16`.
#guard effectLimits.maxBytes == 1048576
#guard effectLimits.maxDepth == 32
#guard effectLimits.maxNatBytes == 16

/-- Override `StyledApp.profile` when a single step emits more than 4 commands
    or exceeds the default 512-byte total batch limit. -/
def expandedProfile : Lakeport.Web.Session2.Profile :=
  { input := { maxCount := 16, maxTotalBytes := 262144 }
    drain := { maxCount := 16, maxTotalBytes := 262144 } }

/-- Standard `StyledApp` command encoder for `Lakeport.Signals.Term` commands. -/
def encodeAppCommand (_id : Lakeport.Host.Protocol.CommandId) (cmd : Lakeport.Signals.Term) :
    Except LakeportStyle.CommandError Lakeport.DataCodec.Bytes :=
  EffectReq.withFallbackCommandImage LakeportStyle.Named.natCommandImage cmd

/-- Standard `StyledApp` inbound named-message decoder for `EFFECT_RESPONSE_ID` (5). -/
def decodeAppNamed (id : Nat) (bytes : Lakeport.DataCodec.Bytes) :
    Except LakeportStyle.InboundError EffectResp :=
  match decodeEffectNamed? id bytes with
  | some res => res
  | none => .error (.codec .badTag)

end Cookbook.EffectLimits
```

## Units, limits, and edge cases

All limits below were verified directly in source:

| Layer | Limit | Value | Source |
| --- | --- | --- | --- |
| Effect LPDT codec | `effectLimits.maxBytes` | `1048576` (1 MiB) | `packages/lakeport-effects/src/LakeportEffects/Codec.lean` (`messages.mjs`, `Wire2.java` match) |
| Effect LPDT codec | `effectLimits.maxDepth` / `maxNatBytes` | `32` / `16` bytes | `packages/lakeport-effects/src/LakeportEffects/Codec.lean` |
| `StyledApp.profile` default | `input` & `drain` `BatchBounds` | `maxCount = 4`, `maxTotalBytes = 512` B | `packages/lakeport-style/LakeportStyle/App.lean` |
| `StyledApp.nodeCapacity` default | Max semantic tree nodes | `65536` | `packages/lakeport-style/LakeportStyle/App.lean` |
| Web/Android runtime default dispatch caps | `publicCap` / `heldCap` | `262144` B (256 KiB); auto-grows up to `2^31 - 1` | `packages/lakeport-cli/web-runtime/boot.mjs`, `LakeportSession.java` |
| Web/Android initial ABI reservation | `PROVISIONAL.input` / `public` / `held` | `65536` (64 KiB) / `1048576` / `1048576`; auto-grows via `lp_reserve` | `packages/lakeport-cli/web-runtime/runtime-abi.mjs`, `lp2_jni.c` |
| Drag-drop / Nat named messages | `LakeportStyle.Named.limits` | `512` B, depth `32`, nat `16` B | `packages/lakeport-style/LakeportStyle/App.lean` |
| Router named messages | `LakeportRouter.routerLimits` | `2048` B (Lean), `4096` B (`ROUTE_LIMITS` in `messages.mjs`) | `packages/lakeport-router/src/LakeportRouter/Protocol.lean` |
| WebSocket frames (`legacy-websockets.mjs`) | Text / binary / send buffer | `1048576` B / `786432` B / `262144` B | `packages/lakeport-cli/web-runtime/legacy-websockets.mjs` |

- Note on the 64 KiB (`65536`) figure: older docs gave `effectLimits` as `65536`; the compiled `LakeportEffects.effectLimits`, web `EFFECT_LIMITS` and Android `EFFECT_LIMIT_MAX_BYTES` are all `1048576` (1 MiB). The `65536` values that do apply are `StyledApp.nodeCapacity` and the initial (auto-growing) ABI `input` reservation.
- If a single step emits more than 4 commands or more than 512 bytes total under the default `StyledApp.profile`, `Session2.encodeBatch` fails with `.tooMany` / `.totalTooLarge`. Set `profile := expandedProfile` on your `StyledApp` record (and configure `[lakeport.web] caps = { publicCap = ..., heldCap = ... }` in `lakefile.toml` if your rendered frames or held command batches exceed 256 KiB).

## See also

- `lakeport docs command-limits`
- `lakeport docs http-json`
- `lakeport docs kv-storage`
- `lakeport docs outbox`
