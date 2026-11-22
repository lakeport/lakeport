module
import DuplicateA
import DuplicateB
public section

namespace Lakeport.Context.ImportCanary

theorem importBoth : True := by exact duplicateProof

theorem unrelated : True := by exact True.intro

end Lakeport.Context.ImportCanary
