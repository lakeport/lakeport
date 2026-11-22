import LakeportSession.Supervisor.DriverAckPendingCalls
import LakeportSession.Supervisor.DriverRetainedAckEvents
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def AckPendingMint (s : State) (event : Event) (flight : Flight) : Prop :=
  (∃ previous, s.core.flight = some previous ∧ flight.token = previous.token) ∨
    (AckCallEvent event ∧ .call flight.token ∈ (eventStep s event).directives)

theorem remounted_ack_pending_mint (s : State) (token : Token) (flight : Flight)
    (pending : (receive s (.remounted token)).state.core.flight = some flight)
    (purpose : flight.token.purpose = .presentationAck) : AckPendingMint s (.external (.remounted token)) flight := by
  by_cases denied : (!firstLeg s token) = true
  · simp only [receive,ite_eq_left denied] at pending
    exact Or.inl ⟨flight,pending,rfl⟩
  · cases awaited : s.core.awaiting with
    | none => simp only [receive,ite_eq_right denied,awaited] at pending; exact Or.inl ⟨flight,pending,rfl⟩
    | some pub =>
      simp only [receive,ite_eq_right denied,awaited] at pending
      rcases start_ack_pending_call s pub (some token) flight pending purpose with inherited | called
      · exact Or.inl inherited
      · apply Or.inr
        refine ⟨True.intro,?_⟩
        simpa only [eventStep,receive,ite_eq_right denied,awaited] using called

theorem receive_ack_pending_mint (s : State) (message : External) (flight : Flight)
    (pending : (receive s message).state.core.flight = some flight)
    (purpose : flight.token.purpose = .presentationAck) : AckPendingMint s (.external message) flight := by
  cases message
  case hostAck pub =>
    rcases start_ack_pending_call s pub none flight pending purpose with inherited | called
    · exact Or.inl inherited
    · exact Or.inr ⟨True.intro,called⟩
  case remounted token => exact remounted_ack_pending_mint s token flight pending purpose
  all_goals
    apply Or.inl
    refine receive_retained_ack s _ ?_ ?_ flight pending purpose
    all_goals intros; simp

theorem event_ack_pending_mint (s : State) (event : Event) (flight : Flight)
    (pending : (eventStep s event).state.core.flight = some flight)
    (purpose : flight.token.purpose = .presentationAck) : AckPendingMint s event flight := by
  cases event with
  | external message => exact receive_ack_pending_mint s message flight pending purpose
  | internal intent =>
    cases intent
    case ack =>
      rcases retry_ack_pending_call s flight pending purpose with inherited | called
      · exact Or.inl inherited
      · exact Or.inr ⟨True.intro,called⟩
    all_goals
      apply Or.inl
      refine internal_retained_ack s _ ?_ flight pending purpose
      simp
end LakeportSession.Supervisor.Driver
