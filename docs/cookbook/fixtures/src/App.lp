import LakeportStyle.App
import LeanString
import JsonCodec
import HttpJson
import KvStorage
import Timers
import Outbox
import EffectLimits
import Elements
import EventsAndUnits
import KeyboardFocus
import VirtualLists
import TestIdsA11y
import RoutingStartup
import ProofsOptIn
import TacticRecipes
/-! Root `StyledApp` importing every cookbook fixture module so `lakeport check` compiles all of them. -/
namespace App
open LakeportStyle LakeportEffects

structure State where
  kv : Cookbook.KvStorage.CounterState := {}
  commit : Nat := 0
  deriving DecidableEq, Repr, Inhabited

inductive Event where
  | load
  | inc
  | clear
  deriving DecidableEq

inductive Msg where
  | effect (resp : EffectResp)

def view (s : State) : StyledView Event Unit :=
  <main class="cb-page" data-testid="cookbook-root">
    <h1>Cookbook Fixtures</h1>
    <p data-testid="count-value">{toString s.kv.count}</p>
    <div class="cb-row">
      <button class="cb-btn" onClick={.load}>Load</button>
      <button class="cb-btn" onClick={.inc}>Increment</button>
      <button class="cb-btn" onClick={.clear}>Clear</button>
    </div>
  </main>

def app : StyledApp State Msg Event Unit Lakeport.Signals.Term where
  initial := fun _ => {}
  view := view
  handleEvent := fun s ev event =>
    match event with
    | ⟨.click, _⟩ =>
      match ev with
      | .load =>
        let (kv', cmds) := Cookbook.KvStorage.loadCounter s.kv
        some ({ s with kv := kv', commit := s.commit + 1 }, cmds)
      | .inc =>
        let (kv', cmds) := Cookbook.KvStorage.incrementAndSave s.kv
        some ({ s with kv := kv', commit := s.commit + 1 }, cmds)
      | .clear =>
        let (kv', cmds) := Cookbook.KvStorage.clearCounter s.kv
        some ({ s with kv := kv', commit := s.commit + 1 }, cmds)
    | _ => none
  edit := fun _ _ _ => none
  message := fun s msg =>
    match msg with
    | .effect resp =>
      ({ s with kv := Cookbook.KvStorage.handleKvEffect s.kv resp, commit := s.commit + 1 }, [])
  decodeNamed := fun id bytes =>
    match Cookbook.EffectLimits.decodeAppNamed id bytes with
    | .ok resp => .ok (.effect resp)
    | .error err => .error err
  commandImage := Cookbook.EffectLimits.encodeAppCommand
  appCommit := fun s => s.commit
  descriptor := "cookbook-fixtures/1"
  profile := Cookbook.EffectLimits.expandedProfile

end App
