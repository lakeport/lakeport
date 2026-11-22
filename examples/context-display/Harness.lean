import Lakeport.ContextDisplay.View
open Lean Lakeport.Context Lakeport.ContextDisplay
private def liftE (x : Except String α) : IO α := match x with
  | .ok a => pure a | .error e => throw <| IO.userError e
private def readJ (p : String) : IO Json := do
  liftE <| Canon.parseBytes (← IO.FS.readBinFile p)
unsafe def main (args : List String) : IO UInt32 := do
  try
    let (mode,fp,vp) ← match args with
      | [m,f,v] => pure (m,f,v)
      | _ => throw <| IO.userError "harness render fixture limits | check fixture view"
    let fixture ← readJ fp
    let source := fixture.getObjValD "type"
    let params ← liftE <| (← liftE <| (fixture.getObjValD "universes").getArr?).mapM Codec.nameFromJson
    let _ ← liftE <| Codec.decodeExpr source #[] params.toList
    let sid ← liftE <| Canon.hashJson "statement" fixture
    let input ← readJ vp
    if mode == "render" then
      let limits ← liftE <| limitsFrom input
      let view ← liftE <| makeView fixture #[] sid limits
      IO.print (← liftE <| encoded view)
    else if mode == "check" then
      liftE <| checkView fixture #[] sid input
      IO.print "checked"
    else throw <| IO.userError "unknown harness mode"
    pure 0
  catch e => IO.eprintln e.toString; pure 1
