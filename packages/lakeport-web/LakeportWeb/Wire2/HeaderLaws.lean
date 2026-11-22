import LakeportWeb.Wire2.ValueLaws
namespace Lakeport.Web.Wire2.Reply2.Structural
open Wire.Raw

theorem header_exact (record : Record) (header : Header) (done : parseHeader record = .ok header) :
    headerRecord header = record := by
  rcases record with ⟨tag,numbers,texts,payload⟩
  unfold parseHeader at done
  split at done
  · rename_i o reason owner lifetime reload gen cid seq p released hp hc hn up uc un cons ready tagEq nsEq tsEq payloadEq
    split at done
    · rename_i outcome outcomeDone
      split at done
      · rename_i phase phaseDone
        split at done
        · rename_i held heldDone
          split at done
          · rename_i undispatched undispatchedDone
            split at done
            · rename_i consumed consumedDone
              split at done
              · rename_i readiness readinessDone
                cases done
                have outcomeEq := outcome_from o reason outcome outcomeDone
                have phaseEq := phase_from p phase phaseDone
                have heldEq := summary_from hp hc hn held heldDone
                have undispatchedEq := summary_from up uc un undispatched undispatchedDone
                have consumedEq := bool_from cons consumed consumedDone
                have readinessEq := readiness_from ready readiness readinessDone
                simp_all [headerRecord]
              · contradiction
            · contradiction
          · contradiction
        · contradiction
      · contradiction
    · contradiction
  · contradiction

theorem op_tag (value : Op) : isOp (opRecord value) = true := by
  cases value <;> rfl

theorem op_tag_not_presented (value : Op) : (opRecord value).tag ≠ 0x2620 := by
  cases value <;> simp [opRecord]
end Lakeport.Web.Wire2.Reply2.Structural
