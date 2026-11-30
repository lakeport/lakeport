# Command Limits (`Session2.Profile` and Host Caps)

Each Lakeport application step (`handleEvent`, `edit`, `message`, or `drain`) emits a `List C` of outbound commands (HTTP requests, KV writes, timers, WebSockets, plugins). Before encoding a wire frame, `Session2.encodeBatch` enforces a per-step `Session2.Profile` consisting of two `BatchBounds` records:

- `profile.input : BatchBounds` (`maxCount`, `maxTotalBytes`) — applies to `handleEvent`, `edit`, and `message` steps.
- `profile.drain : BatchBounds` (`maxCount`, `maxTotalBytes`) — applies to observer `drain` steps.

## Default limits

`StyledApp`, `ReactiveStyledApp`, and `KeyedReactiveStyledApp` default to `LakeportStyle.defaultProfile`:

| Field | Default | Meaning |
| --- | --- | --- |
| `profile.input.maxCount` | `64` | Maximum commands emitted in one input step |
| `profile.input.maxTotalBytes` | `131072` (128 KiB) | Maximum total encoded command bytes in one input step |
| `profile.drain.maxCount` | `64` | Maximum commands emitted in one drain step |
| `profile.drain.maxTotalBytes` | `131072` (128 KiB) | Maximum total encoded command bytes in one drain step |

### How the defaults fit host and wire limits

- **Default host buffer caps:** Web (`[lakeport.web.caps]`), Android (`LakeportSession.DEFAULT_PUBLIC_CAP`/`DEFAULT_HELD_CAP`), Apple (`NativeRuntimeSession`), Linux, and Windows all start with `publicCap = 262144` (256 KiB) and `heldCap = 262144` (256 KiB).
- **Held snapshot frame (`Wire2.Snapshot`):** worst case is `68 + 23 * maxCount + maxTotalBytes = 132,612` bytes ≤ `262,144` bytes (~49% headroom, zero capacity retries).
- **ACK release frame (`Wire2.Reply2`):** worst case with empty ops + plain metadata is `180 + 31 * maxCount + maxTotalBytes = 133,236` bytes ≤ `262,144` bytes (~49% headroom).
- **Per-effect codec (`LakeportEffects.effectLimits`):** `1,048,576` bytes (1 MiB) per single LPDT payload (`LakeportEffects/Codec.lean`).
- **Raw wire frame (`Wire.Raw.maxBytes`):** `2,147,483,647` bytes (`2^31 - 1`).

## Refusal diagnostics

Exceeding a bound returns a non-terminal Wire2 `RejectX` refusal (state is unchanged) and logs the exact field on every host:

- `commandTooMany` (RejectX kind `4`): step emitted more commands than `StyledApp.profile.input.maxCount` (or `.drain.maxCount`).
- `commandTotalTooLarge` (RejectX kind `7`): total encoded command bytes exceeded `StyledApp.profile.input.maxTotalBytes` (or `.drain.maxTotalBytes`).

## Overriding `profile`

Set `profile` directly on your `StyledApp` (or `ReactiveStyledApp` / `KeyedReactiveStyledApp`) record:

```lean
import LakeportStyle.App

open LakeportStyle

def myApp : StyledApp Nat Unit Unit Unit Nat where
  initial := fun _ => 0
  view := fun n => el .div {} [textChild s!"Count: {n}"]
  handleEvent := fun n _ _ => some (n + 1, List.range 10)
  edit := fun _ _ _ => none
  message := fun n _ => (n, [])
  decodeNamed := fun _ _ => .ok ()
  commandImage := fun _ k => (Named.encodeNat k).mapError .codec
  appCommit := fun n => n
  descriptor := "Custom profile example"
  -- Raise input cap to 128 commands / 512 KiB; keep default drain cap:
  profile := ⟨⟨128, 524288⟩, defaultProfile.drain⟩
```

### Raising `[lakeport.web.caps]` for large batches

If you raise `maxTotalBytes` above ~256 KiB, hosts still handle larger frames automatically via RejectX `capacity` (kind `9`) grow-and-retry, or you can raise the initial web caps in `lakefile.toml` to avoid the retry round trip:

```toml
[lakeport.web.caps]
publicCap = 1048576
heldCap = 1048576
```

## Verified fixture

The Lean snippets in this page are compiled and checked in [`packages/lakeport-style/tests/CookbookSnippetsTest.lean`](../../packages/lakeport-style/tests/CookbookSnippetsTest.lean).
