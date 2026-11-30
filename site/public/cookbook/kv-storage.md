# Key-value storage (`kv-storage`)

Persist small string values across reloads with `LakeportEffects` KV commands (`kvGet`, `kvSet`, `kvDelete`). Results return asynchronously as `EffectResp.kvValue` and `EffectResp.kvAck` with explicit `Except LakeportEffects.EffectError` outcomes.

## API

- `LakeportEffects.EffectIdGen.kvGet` `(g : EffectIdGen) (key : String) : EffectReq × EffectIdGen`
- `LakeportEffects.EffectIdGen.kvSet` `(g : EffectIdGen) (key value : String) : EffectReq × EffectIdGen`
- `LakeportEffects.EffectIdGen.kvDelete` `(g : EffectIdGen) (key : String) : EffectReq × EffectIdGen`
- `LakeportEffects.EffectResp.kvValue` `(reqId : Nat) (result : Except EffectError (Option String))`
- `LakeportEffects.EffectResp.kvAck` `(reqId : Nat) (key : String) (result : Except EffectError Unit)`
- `LakeportEffects.EffectError` (`.unavailable`, `.denied`, `.resource`, `.failed`)

## Minimal example

Checked by: `docs/cookbook/fixtures/src/KvStorage.lean`

```lean
import LakeportEffects
/-! Cookbook fixture for `docs/cookbook/kv-storage.md`. -/
namespace Cookbook.KvStorage
open LakeportEffects

def counterKey : String := "cookbook.counter"

structure CounterState where
  count : Nat := 0
  loaded : Bool := false
  storageError : Option String := none
  idGen : EffectIdGen := EffectIdGen.init
  loadReqId : Option Nat := none
  deriving DecidableEq, Repr, Inhabited

def loadCounter (s : CounterState) : CounterState × List Lakeport.Signals.Term :=
  let (req, idGen') := s.idGen.kvGet counterKey
  ({ s with idGen := idGen', loadReqId := some req.reqId }, [req.toTerm])

def incrementAndSave (s : CounterState) : CounterState × List Lakeport.Signals.Term :=
  let nextCount := s.count + 1
  let (req, idGen') := s.idGen.kvSet counterKey (Nat.repr nextCount)
  ({ s with count := nextCount, idGen := idGen' }, [req.toTerm])

def clearCounter (s : CounterState) : CounterState × List Lakeport.Signals.Term :=
  let (req, idGen') := s.idGen.kvDelete counterKey
  ({ s with count := 0, idGen := idGen' }, [req.toTerm])

def describeEffectError : EffectError → String
  | .unavailable => "storage unavailable"
  | .denied => "storage permission denied"
  | .resource => "storage quota exceeded"
  | .failed => "storage operation failed"

def handleKvEffect (s : CounterState) (resp : EffectResp) : CounterState :=
  match resp with
  | .kvValue reqId result =>
    if s.loadReqId != some reqId then s
    else
      match result with
      | .ok (some raw) =>
        { s with count := raw.trimAscii.toNat?.getD s.count, loaded := true, loadReqId := none, storageError := none }
      | .ok none =>
        { s with loaded := true, loadReqId := none, storageError := none }
      | .error err =>
        { s with loaded := true, loadReqId := none, storageError := some (describeEffectError err) }
  | .kvAck _reqId _key (.ok ()) =>
    { s with storageError := none }
  | .kvAck _reqId _key (.error err) =>
    { s with storageError := some (describeEffectError err) }
  | _ => s

end Cookbook.KvStorage
```

## Units, limits, and edge cases

- On web (`packages/lakeport-cli/web-runtime/boot.mjs`), KV uses `config.kvStore` if configured, otherwise `globalThis.localStorage`. There is no silent in-memory fallback: if neither exists, the host returns `.error .unavailable`.
- `kvValue` distinguishes missing (`.ok none`, wire status `0`) from present empty string (`.ok (some "")`, wire status `1`) and host refusals (`.error e`, wire statuses `2..5`).
- `kvAck (.ok ())` attests API acceptance, not durability across every OS/browser fault or quota eviction.
- Every `kvSet` value is subject to `LakeportEffects.effectLimits.maxBytes = 1048576` (1 MiB) and the step's `StyledApp.profile` `maxTotalBytes` cap (default `512` bytes — raise `StyledApp.profile` before storing JSON blobs).

## See also

- `lakeport docs json-codec` (serialize structs to strings for `kvSet`)
- `lakeport docs effect-limits` (`StyledApp.profile` batch byte cap)
- `lakeport docs routing-startup` (triggering initial `kvGet` on startup)
