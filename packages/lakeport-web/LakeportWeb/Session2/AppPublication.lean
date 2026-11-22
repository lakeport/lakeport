import LakeportWeb.Session2.AppReport
namespace Lakeport.Web.Session2.App
open Lakeport.App Producer Signals DataCodec Host Host.Protocol Host.Renderer
variable {s : Schema} {plan : RuntimePlan s}

/-- Failed delivery is an outer unpublished result, not an installed App Report.
    In particular a consumed rejection must not inherit applyHost-false consumption. -/
theorem failed_prepared_delivery (spec : AppSpec s plan) (old : Ready spec) (request : Request)
    (candidate : Prepared spec) (prepared : prepare spec (.ready old) request = .prepared candidate)
    (verdict : EncodeVerdict) (blocked : verdict ≠ .ok) :
    let delivery := step spec (.ready old) request verdict
    delivery.state = .ready old ∧ delivery.commands = [] ∧ delivery.inputConsumed = false := by
  cases verdict <;> simp_all [step,deliver,prepared,Delivery.state,Delivery.commands,Delivery.inputConsumed]

theorem attempted_notDelivered (old : Aggregate plan) (outcome : Producer.Outcome s plan old)
    (installed : ∀ reason, outcome ≠ .notConsumed reason) :
    ProducerNeutral.publish old false (AppAdapter.adapt old outcome) = .notDelivered old := by
  cases outcome with
  | accepted proposal => rfl
  | consumedReject diagnostic => rfl
  | notConsumed reason => exact False.elim (installed reason rfl)

theorem consumedReject_false_counterexample (old : Aggregate plan) (diagnostic : ExternalAbort) :
    (applyHost old false (.rejected diagnostic)).inputConsumed = true ∧
    (ProducerNeutral.publish old false (AppAdapter.adapt old (.consumedReject diagnostic))).inputConsumed = false :=
  ⟨rfl,rfl⟩

/-- The attempted full Report is a transient proof witness, not retained state.
    Actual public preparation supplies the candidate; arbitrary delivery failure
    conserves old state while the hypothetical installed image pins every field. -/
theorem named_failed_publication (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode))
    (request : Request) (verdict : EncodeVerdict) (id : Nat) (bytes : Bytes) (message : AppAdapter.Message)
    (payload : request.payload = .named id bytes)
    (ready : (specification s plan companion mounted descriptor profile fuel mode).producer.readiness old.machine.domain = .acceptExternal)
    (decoded : (specification s plan companion mounted descriptor profile fuel mode).decodeNamed id bytes = .ok message)
    (candidate : Prepared (specification s plan companion mounted descriptor profile fuel mode))
    (prepared : prepare (specification s plan companion mounted descriptor profile fuel mode)
      (.ready old) request = .prepared candidate) (blocked : verdict ≠ .ok) :
    installedReport _ candidate = outcomeReport old.machine.domain
      (Producer.prepare s plan companion old.machine.domain (AppAdapter.inputRequest (.message message)) fuel) ∧
    (step (specification s plan companion mounted descriptor profile fuel mode) (.ready old) request verdict).state = .ready old ∧
    (step (specification s plan companion mounted descriptor profile fuel mode) (.ready old) request verdict).commands = [] ∧
    (step (specification s plan companion mounted descriptor profile fuel mode) (.ready old) request verdict).inputConsumed = false := by
  constructor
  · exact named_step_full_report s plan companion mounted descriptor profile fuel mode old request .ok id bytes message
      payload ready decoded candidate (by simp [step,deliver,prepared])
  · exact failed_prepared_delivery _ old request candidate prepared verdict blocked

theorem refused_delivery_reason (spec : AppSpec s plan) (old : Ready spec) (request : Request)
    (reason : Refusal) (prepared : prepare spec (.ready old) request = .rejected (.refused reason))
    (verdict : EncodeVerdict) (notPreflight : verdict ≠ .preflight) :
    step spec (.ready old) request verdict = .rejected (.ready old) (.refused reason) := by
  cases verdict <;> simp_all [step,deliver,prepared]
end Lakeport.Web.Session2.App
