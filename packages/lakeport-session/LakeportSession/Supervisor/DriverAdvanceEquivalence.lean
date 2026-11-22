import LakeportSession.Supervisor.DriverAdvanceAckBound
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! Checked-boot equivalence theorems for defense-in-depth guards that cannot be
discriminated on boot traces (campaign v2 `proved_equivalent_defense_in_depth`).
Each is paired in the campaign with a raw-state unit kill and a Phase B
proof-kill; none is counted as a behavioral kill. -/

/-- M35: on every checked-boot trace a retained profile snapshot matches the
live reload, so the selector's `snapshotMatches` conjuncts never decide. -/
theorem boot_trace_snapshot_matches (initial : State) (events : List Event) (checked : CheckedBoot initial)
    (snapshot : ProfileSnapshot) (present : (trace initial events).profileSnapshot = some snapshot) :
    snapshotMatches (trace initial events) snapshot = true := by
  obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
  have healthy := boot_trace_profile b a g bu c p ge q h po j pr initial events booted
  obtain ⟨reload,stored,candidate,old,cut,_⟩ := healthy.snapshot snapshot present
  simp only [snapshotMatches,stored,Option.any_some,candidate,old,cut,beq_self_eq_true,Bool.and_self]

/-- M05 (emission-time certificate): every control call a checked-boot step emits
is pending with exactly `controlGrant`, hence zero commands. -/
theorem boot_trace_control_call_zero (initial : State) (events : List Event) (checked : CheckedBoot initial)
    (event : Event) (token : Token) (emitted : .call token ∈ (eventStep (trace initial events) event).directives) :
    ∀ flight, (eventStep (trace initial events) event).state.core.flight = some flight → flight.token = token →
      authorityFor flight = .effectsDenied → flight.grant = controlGrant ∧ flight.grant.maxCommands = 0 := by
  obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
  obtain ⟨request,found,_⟩ := boot_trace_call_request b a g bu c p ge q h po j pr initial events booted event token emitted
  intro flight pending same control
  unfold peekRequest at found
  rw [pending] at found
  simp only [same,bne_self_eq_false,Bool.false_or,control] at found
  split at found
  · cases found
  · rename_i admitted
    split at found
    · cases found
    · rename_i granted
      simp only [Bool.not_eq_true,Bool.not_eq_false',beq_iff_eq] at granted
      exact ⟨granted,by rw [granted]; rfl⟩

end LakeportSession.Supervisor.Driver
