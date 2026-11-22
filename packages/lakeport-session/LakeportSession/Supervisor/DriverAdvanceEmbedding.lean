import LakeportSession.Supervisor.DriverAdvanceSoundness
import LakeportSession.Supervisor.DriverPublicSlots
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! Trace embedding (all states): every `Step` is an actual `eventStep` or an
unchanged stop, and `drive` is literally `trace` on the induced event list, so
every checked-boot `trace` invariant transfers to `drive` without new proof. -/

/-- The event actually executed by one `advance` (none for a stop). -/
def advanceEvents (s : State) : List Event :=
  match nextInternal s with
  | .run intent => [.internal intent]
  | .wait _ => []
  | .park _ => []

def stepEvents (s : State) : Step → List Event
  | .receive message => [.external message]
  | .advance => advanceEvents s

def driveEvents (s : State) : List Step → List Event
  | [] => []
  | step :: rest => stepEvents s step ++ driveEvents (stepResult s step).state rest

theorem advance_run (s : State) (intent : Internal) (h : nextInternal s = .run intent) :
    advance s = eventStep s (.internal intent) := advance_selected s intent h

theorem advance_state_trace (s : State) : (advance s).state = trace s (advanceEvents s) := by
  cases h : nextInternal s with
  | run intent => simp only [advanceEvents,h,advance_selected s intent h]; rfl
  | wait reason => simp only [advanceEvents,h,advance_wait s reason h]; rfl
  | park reason => simp only [advanceEvents,h,advance_park s reason h]; rfl

theorem step_embeds (s : State) (step : Step) :
    (∃ event, stepResult s step = eventStep s event) ∨
    (∃ progress, progress ≠ .continue ∧ stepResult s step = ⟨s,none,[],[],progress⟩) := by
  cases step with
  | receive message => exact Or.inl ⟨.external message,rfl⟩
  | advance =>
    cases h : nextInternal s with
    | run intent => exact Or.inl ⟨.internal intent,advance_run s intent h⟩
    | wait reason => exact Or.inr ⟨.wait reason,⟨(by intro e; cases e),advance_wait s reason h⟩⟩
    | park reason => exact Or.inr ⟨.park reason,⟨(by intro e; cases e),advance_park s reason h⟩⟩

theorem step_state_trace (s : State) (step : Step) : (stepResult s step).state = trace s (stepEvents s step) := by
  cases step with
  | receive message => rfl
  | advance => exact advance_state_trace s

theorem drive_eq_trace (s : State) (steps : List Step) : drive s steps = trace s (driveEvents s steps) := by
  induction steps generalizing s with
  | nil => rfl
  | cons step rest ih =>
    simp only [drive,driveEvents]
    rw [trace_append_driver,←step_state_trace s step]
    exact ih _

/-- Any property of every trace from `initial` holds for every drive from `initial`. -/
theorem drive_invariant (P : State → Prop) (initial : State) (steps : List Step)
    (h : ∀ events, P (trace initial events)) : P (drive initial steps) := by
  rw [drive_eq_trace]
  exact h _

/-- Checked-boot form: every public `CheckedBoot` trace theorem transfers to `drive`. -/
theorem checked_drive_invariant (P : State → Prop) (initial : State) (steps : List Step)
    (h : CheckedBoot initial → ∀ events, P (trace initial events)) (checked : CheckedBoot initial) :
    P (drive initial steps) := drive_invariant P initial steps (h checked)

/-- Instance: logical non-barred pending targets hold along every checked-boot drive. -/
theorem drive_targets_live (initial : State) (steps : List Step) (checked : CheckedBoot initial) :
    (∀ flight, (drive initial steps).core.flight = some flight →
      barredInstance (drive initial steps).core flight.token.binding.instanceId = false) ∧
    (∀ copy, (drive initial steps).core.copying = some copy →
      barredInstance (drive initial steps).core copy.token.binding.instanceId = false) :=
  checked_drive_invariant (fun s => (∀ flight, s.core.flight = some flight → barredInstance s.core flight.token.binding.instanceId = false) ∧
      (∀ copy, s.core.copying = some copy → barredInstance s.core copy.token.binding.instanceId = false))
    initial steps (fun c events => public_targets_live initial events c) checked

end LakeportSession.Supervisor.Driver
