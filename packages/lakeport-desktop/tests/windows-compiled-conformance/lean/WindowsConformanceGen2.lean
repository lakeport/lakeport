import WindowsConformanceShared

/-!
Compiled-Lean Windows Conformance Generation 2 (`GEN2`, step delta `+2`).
Shares canonical `LWC1` checkpoint format with Gen1 so live HMR preserves domain state
while switching compiled Lean code from `+1` to `+2`.
-/

namespace WindowsConformanceGen2

open Lakeport.Web.Entry2 WindowsConformance

@[export lakeport_create]
def create (_ : Unit) : Except InitStage Ctx :=
  createFor "GEN2" 2

@[export lakeport_step]
def step (ctx : Ctx) (req : ByteArray) (publicCap heldCap : UInt32) : Stepped Ctx :=
  stepFor ctx req publicCap heldCap

@[export lakeport_checkpoint]
def checkpoint (ctx : Ctx) : ByteArray :=
  checkpointFor ctx

@[export lakeport_restore]
def restore (payload : ByteArray) (reload : UInt32) : Option Ctx :=
  restoreFor "GEN2" 2 payload reload

end WindowsConformanceGen2
