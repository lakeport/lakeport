import LakeportWeb.Session2.AppPaths
namespace Lakeport.Web.Session2.App
open Lakeport.App Producer Signals DataCodec
variable {s : Schema} {plan : RuntimePlan s}

theorem external_prepared_kind (old : Aggregate plan) (program : TxnM s Unit) (fuel : Nat)
    (proposal : Proposal s plan old) (done : prepareExternal s plan old program fuel = .prepared proposal) :
    proposal.kind = .external := by
  unfold prepareExternal at done
  repeat' first | split at done | contradiction
  all_goals cases done
  all_goals rfl

theorem classify_accepted_decision (old : Aggregate plan) (decision : Decision s plan old)
    (proposal : Proposal s plan old) (done : Producer.classify decision = .accepted proposal) :
    decision = .prepared proposal := by
  cases decision <;> simp_all [Producer.classify]

theorem named_external_prepared_kind (registry : CheckedTxnRegistry s) (old : Aggregate plan)
    (reference : TxnRef s.declarations) (fuel : Nat) (proposal : Proposal s plan old)
    (done : prepareNamedExternal s plan registry old reference fuel = .ok (.prepared proposal)) :
    proposal.kind = .external := by
  unfold prepareNamedExternal at done
  split at done
  · cases (Except.ok.inj done)
  · split at done
    · cases (Except.ok.inj done)
    · cases activated : activateTxn registry reference with
      | error error => simp [activated,Except.map] at done
      | ok program =>
          simp only [activated,Except.map] at done
          exact external_prepared_kind old program fuel proposal (Except.ok.inj done)

theorem named_term_prepared_kind (registry : CheckedTxnRegistry s) (old : Aggregate plan)
    (id : Nat) (code : DataCode) (term : Term) (fuel : Nat) (proposal : Proposal s plan old)
    (done : prepareNamedTermExternal s plan registry old id code term fuel = .ok (.prepared proposal)) :
    proposal.kind = .external := by
  unfold prepareNamedTermExternal at done
  split at done
  · cases (Except.ok.inj done)
  · split at done
    · cases (Except.ok.inj done)
    · cases checked : checkTxnRef s id code term with
      | error error => simp [checked,Except.bind] at done
      | ok reference =>
          simp only [checked,Except.bind] at done
          exact named_external_prepared_kind registry old reference fuel proposal done

theorem input_accepted_kind (companion : Companion s plan) (old : Aggregate plan)
    (ready : old.ready = .acceptExternal) (input : ProducerNeutral.Input Term Term AppAdapter.Message)
    (fuel : Nat) (proposal : Proposal s plan old)
    (done : Producer.prepare s plan companion old (AppAdapter.inputRequest input) fuel = .accepted proposal) :
    proposal.kind = .external := by
  cases input with
  | event term payload =>
      cases decoded : decodeEvent plan.view old.staged.canonical plan.view.eventCode term with
      | error error => simp [Producer.prepare,AppAdapter.inputRequest,ready,decoded] at done
      | ok event =>
          simp only [Producer.prepare,AppAdapter.inputRequest,ready,decoded] at done
          exact external_prepared_kind old (companion.event event payload) fuel proposal
            (classify_accepted_decision old _ proposal done)
  | edit term text =>
      cases decoded : decodeField plan.view old.staged.canonical plan.view.fieldCode term with
      | error error => simp [Producer.prepare,AppAdapter.inputRequest,ready,decoded] at done
      | ok field =>
          simp only [Producer.prepare,AppAdapter.inputRequest,ready,decoded] at done
          exact external_prepared_kind old (companion.field field text) fuel proposal
            (classify_accepted_decision old _ proposal done)
  | message message =>
      cases message with
      | named id code term =>
          cases named : prepareNamedTermExternal s plan companion.registry old id code term fuel with
          | error error => simp [Producer.prepare,AppAdapter.inputRequest,ready,named] at done
          | ok decision =>
              simp only [Producer.prepare,AppAdapter.inputRequest,ready,named] at done
              have decisionExact := classify_accepted_decision old decision proposal done
              rw [decisionExact] at named
              exact named_term_prepared_kind companion.registry old id code term fuel proposal named
end Lakeport.Web.Session2.App
