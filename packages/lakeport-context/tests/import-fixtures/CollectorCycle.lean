module
import Init
public section

namespace Lakeport.Context.ImportCanary

axiom cycleAxiom : Prop

mutual
  inductive CycleLeft : Type where
    | step : cycleAxiom → CycleRight → CycleLeft

  inductive CycleRight : Type where
    | step : CycleLeft → CycleRight
end

end Lakeport.Context.ImportCanary
