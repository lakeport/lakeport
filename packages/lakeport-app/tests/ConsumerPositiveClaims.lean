import AppLifetime
import ConsumerWitnesses
namespace ConsumerPositiveClaims
open ReactiveApp Lakeport Lakeport.App Lakeport.Signals

def stale : AppSlice.Event := ⟨⟨7,0,1⟩,.request⟩
def current : AppSlice.Event := ⟨AppSlice.initial.epoch,.request⟩
theorem current_route : decodeEvent viewPlan (canonical AppSlice.initial) Routes.eventCode
    (Routes.eventTerm current) = .ok current := by rfl
theorem stale_route : decodeEvent viewPlan (canonical AppSlice.initial) Routes.eventCode
    (Routes.eventTerm stale) = .error .stale := by rfl
theorem malformed_route : decodeEvent viewPlan (canonical AppSlice.initial) Routes.eventCode .unit =
    .error .noncanonical := by rfl
theorem typed_render : render (intendedInput AppSlice.initial) = .ok (AppSlice.view AppSlice.initial) := render_intended _
theorem counter_progress : (AppSlice.send AppSlice.initial (.counter .increment)).state.counter.count = 1 := by rfl
theorem counter_cap : (AppSlice.send AppSlice.cap (.counter .increment)).rejected = some (.counter .cap) := by rfl
theorem reachable_success : ∃ depth budget, ∃ result : PreparedView viewPlan (canonical AppSlice.initial) budget,
    prepareView viewPlan (canonical AppSlice.initial) depth budget 0 = .ok result :=
  reachable_view_productive _ .initial
end ConsumerPositiveClaims
