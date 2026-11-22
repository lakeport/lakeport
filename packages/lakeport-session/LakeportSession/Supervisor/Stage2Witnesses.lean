import LakeportSession.Supervisor.Stage2Fixtures
namespace LakeportSession.Supervisor.Stage2Witnesses
set_option autoImplicit false
open Stage2Fixtures

/-- Exact-fit admission actually emits the stored pending call token. -/
theorem exact_fit_call :
    (step tight (.input binding ⟨#[20]⟩ grant)).directives =
      [.call ⟨binding,0,.input⟩] ∧
    (called tight).flight.map Flight.token = some ⟨binding,0,.input⟩ := by decide

/-- One record below the required loan rejects the whole coordinator step. -/
theorem record_short_exact_old :
    (step recordShort (.input binding ⟨#[20]⟩ grant)).state = recordShort ∧
    (step recordShort (.input binding ⟨#[20]⟩ grant)).directives = [] := by decide

/-- Completion allowance belongs to the pre-call byte loan too. -/
theorem completion_byte_short_exact_old :
    (step byteShort (.input binding ⟨#[20]⟩ grant)).state = byteShort ∧
    (step byteShort (.input binding ⟨#[20]⟩ grant)).directives = [] := by decide
end LakeportSession.Supervisor.Stage2Witnesses
