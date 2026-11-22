import WindowsConformanceShared

/-!
Compiled-Lean negative generation whose `lakeport_restore` always refuses (`none`).
Proves that a real compiled-Lean restore failure keeps the active generation intact
and unlocks/unloads the rejected candidate PE DLL (`FreeLibrary` + `DeleteFileW`).
-/

namespace WindowsConformanceBadRestore

open Lakeport.Web.Entry2 WindowsConformance

@[export lakeport_create]
def create (_ : Unit) : Except InitStage Ctx :=
  createFor "BAD_RESTORE" 99

@[export lakeport_step]
def step (ctx : Ctx) (req : ByteArray) (publicCap heldCap : UInt32) : Stepped Ctx :=
  stepFor ctx req publicCap heldCap

@[export lakeport_checkpoint]
def checkpoint (ctx : Ctx) : ByteArray :=
  checkpointFor ctx

@[export lakeport_restore]
def restore (_payload : ByteArray) (_reload : UInt32) : Option Ctx :=
  none

end WindowsConformanceBadRestore
