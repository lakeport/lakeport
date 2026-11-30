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
