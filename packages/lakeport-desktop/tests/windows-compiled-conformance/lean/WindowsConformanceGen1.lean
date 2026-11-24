import WindowsConformanceShared

/-!
Compiled-Lean Windows Conformance Generation 1 (`GEN1`, step delta `+1`).
Exports the standard ABI5 `lakeport_create`, `lakeport_step`, `lakeport_checkpoint`, `lakeport_restore`.
-/

namespace WindowsConformanceGen1

open Lakeport.Web.Entry2 WindowsConformance

@[export lakeport_create]
def create (_ : Unit) : Except InitStage Ctx :=
  createFor "GEN1" 1

@[export lakeport_step]
def step (ctx : Ctx) (req : ByteArray) (publicCap heldCap : UInt32) : Stepped Ctx :=
  stepFor ctx req publicCap heldCap

@[export lakeport_checkpoint]
def checkpoint (ctx : Ctx) : ByteArray :=
  checkpointFor ctx

@[export lakeport_restore]
def restore (payload : ByteArray) (reload : UInt32) : Option Ctx :=
  restoreFor "GEN1" 1 payload reload

end WindowsConformanceGen1
