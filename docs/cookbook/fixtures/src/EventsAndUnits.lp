import LakeportStyle.App
/-! Cookbook fixture for `docs/cookbook/events-and-units.md`. -/
namespace Cookbook.EventsAndUnits
open LakeportStyle ViewApi

inductive Event where
  | listScroll
  | canvasPointer
  | shortcutKey
  | selectStatus
  | pressAction
  deriving DecidableEq

structure State where
  scrollTopPx : Nat := 0
  pointerX : Int := 0
  pointerY : Int := 0
  lastKey : String := ""
  status : String := "open"
  clicks : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- Convert signed milli-pixels (`1 px = 1000`) to non-negative logical pixels. -/
def milliPxToNatPx (milliPx : Int) : Nat :=
  if milliPx <= 0 then 0 else (milliPx / 1000).toNat

/-- Pattern-match dependent `ViewApi.ElementEvent` payloads in `StyledApp.handleEvent`. -/
def handleEvent (s : State) (ev : Event) (event : ViewApi.ElementEvent) : Option (State × List Empty) :=
  match ev, event with
  | .listScroll, ⟨.scroll, scrollData⟩ =>
    some ({ s with scrollTopPx := milliPxToNatPx scrollData.y }, [])
  | .canvasPointer, ⟨.pointerDown, ptr⟩ =>
    some ({ s with pointerX := ptr.x / 1000, pointerY := ptr.y / 1000 }, [])
  | .shortcutKey, ⟨.keyDown, kd⟩ =>
    some ({ s with lastKey := kd.key }, [])
  | .selectStatus, ⟨.change, value⟩ =>
    some ({ s with status := value }, [])
  | .pressAction, ⟨.click, _⟩ =>
    some ({ s with clicks := s.clicks + 1 }, [])
  | _, _ => none

def eventsView (s : State) : StyledView Event Unit :=
  <section class="cb-card" onKeyDown={.shortcutKey}>
    <div class="cb-scroll" onScroll={.listScroll} onPointerDown={.canvasPointer}>
      <p>{s!"scrollTopPx={s.scrollTopPx}, ptr=({s.pointerX},{s.pointerY}), key={s.lastKey}"}</p>
    </div>
    <select value={s.status} onChange={.selectStatus}>
      <option value="open">Open</option>
      <option value="closed">Closed</option>
    </select>
    <button class="cb-btn" onClick={.pressAction}>{s!"Clicks: {s.clicks}"}</button>
  </section>

#guard milliPxToNatPx 250000 == 250
#guard milliPxToNatPx (-5000) == 0

end Cookbook.EventsAndUnits
