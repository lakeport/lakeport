import LakeportSession.Supervisor.DriverWholeIntegration
import LakeportSession.Supervisor.DriverAdvance
import LakeportSession.Supervisor.DriverAdvanceKernel
import LakeportSession.Supervisor.DriverAdvanceExec
import LakeportSession.Supervisor.DriverAdvanceRuns
import LakeportSession.Supervisor.DriverAdvanceReloadRuns
import LakeportSession.Supervisor.DriverAdvanceSelection
import LakeportSession.Supervisor.DriverAdvanceSoundness
import LakeportSession.Supervisor.DriverAdvanceProgress
import LakeportSession.Supervisor.DriverAdvanceSeam
import LakeportSession.Supervisor.DriverAdvanceEmbedding
import LakeportSession.Supervisor.DriverAdvanceNecessity
import LakeportSession.Supervisor.DriverAdvanceMaximal
import LakeportSession.Supervisor.DriverAdvanceAckBound
import LakeportSession.Supervisor.DriverAdvanceWitness
import LakeportSession.Supervisor.DriverAdvanceEquivalence
import LakeportSession.Supervisor.DriverAdvanceControlZero
import LakeportSession.Supervisor.DriverAdvanceKeyFrameCore
import LakeportSession.Supervisor.DriverAdvanceKeyFrameKernel
import LakeportSession.Supervisor.DriverAdvanceKeyFrameCores
import LakeportSession.Supervisor.DriverAdvanceKeyLiveCore
import LakeportSession.Supervisor.DriverAdvanceKeyLivePublish
import LakeportSession.Supervisor.DriverAdvanceKeyLiveWrappers
import LakeportSession.Supervisor.DriverAdvanceKeyLiveIssue
import LakeportSession.Supervisor.DriverAdvanceKeyLiveReplies
import LakeportSession.Supervisor.DriverAdvanceKeyLive
import LakeportSession.Supervisor.DriverAdvanceKeyLiveTheorem
import LakeportSession.Supervisor.DriverAdvanceAcceptDelivery
import LakeportSession.Supervisor.DriverAdvanceAcceptEquivalence
namespace LakeportSession.Supervisor.Driver.WholeAdvanceIntegration
set_option autoImplicit false
open WholeWitness AdvanceWitness

/-! Single root of the whole Driver proof DAG including the internal selector
(`nextInternal`/`advance`/`drive`). Focused integration only: model proofs and
concrete checked-boot drive witnesses, not runtime conformance or acceptance. -/

/-- The selector surface is sound, finitely settling and non-vacuous on actual
checked-boot drives: every selection is admitted, at most two internal steps
continue (tight), both seams fire automatically, and drive is trace. -/
theorem whole_advance_productive :
    CheckedBoot wInitial ∧
    (∀ s intent, nextInternal s = .run intent → (executeInternal s intent).error = none) ∧
    (∀ s, (advance (advance (advance s).state).state).progress ≠ .continue) ∧
    (¬ ∀ s, (advance s).progress = .continue → (advance (advance s).state).progress ≠ .continue) ∧
    ActivationSeam (drive wInitial seamPrefixValidated) 17 66 ∧
    CutSeam (drive wInitial seamPrefixLoaded) 17 ∧
    (∀ steps, drive wInitial steps = trace wInitial (driveEvents wInitial steps)) ∧
    driveEvents wInitial goSteps = wEvents :=
  ⟨w_checked,selection_sound,internal_run_bounded,internal_settles_false,seam_witness_activation,seam_witness_cut,
    drive_eq_trace wInitial,go_drive_events⟩

end LakeportSession.Supervisor.Driver.WholeAdvanceIntegration
