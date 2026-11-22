import Lakeport.ContextDisplay.View

namespace Lakeport.ContextDisplay
open Lean Lakeport.Context

def liftE (x : Except String α) : IO α := match x with
  | .ok a => pure a | .error e => throw <| IO.userError e

def readInput (path : System.FilePath) : IO (Json × Nat) := do
  let md ← path.symlinkMetadata
  if md.type != .file then throw <| IO.userError "display input must be a regular file"
  let bytes ← IO.FS.readBinFile path
  pure (← liftE (Canon.parseBytes bytes), bytes.size)

/-- Same public stored-export gates as Bundle.query, without artifact imports. -/
unsafe def loadVerified (base : System.FilePath) : IO Bundle.Loaded := do
  let b ← Bundle.load base
  Bundle.checkAttempt base b
  let (request,_) ← readInput ⟨base.toString ++ ".request.json"⟩
  let rid ← liftE <| Canon.hashJson "request" request
  liftE <| do require (rid == b.requestId) "stored export request mismatch"
  let limits ← liftE <| Bundle.validateRequest request
  liftE <| Bundle.checkClosures b request limits
  pure b

def requestFrom (q : Json) : Except String (Name × Limits) := do
  exact q ["schema", "expectedEnv", "requestId", "name", "recordId", "statementId", "field", "limits"]
  require ((← field q "schema") == js "lakeport.context.display-request.v1") "unknown display request"
  require ((← field q "field") == js "statement.type") "unsupported display field"
  pure (← Codec.nameFromJson (← field q "name"), ← limitsFrom (← field q "limits"))

def response (b : Bundle.Loaded) (q : Json) (name : Name) (recordId statementId : Json)
    (retrieval : String) (view : Json) : Json :=
  obj [("schema",js "lakeport.context.display.v1"), ("envID",js b.envID),
    ("requestId",js b.requestId), ("name",Codec.nameToJson name), ("recordId",recordId),
    ("statementId",statementId), ("field",js "statement.type"), ("limits",q.getObjValD "limits"),
    ("retrieval",js retrieval), ("status",if view == .null then js "retrievalMissing" else view.getObjValD "status"),
    ("authority",js "displayOnly"), ("claim",js "unknown"), ("sourceBinding",js "unknown"),
    ("freshness",js "unknown"), ("kernelReplay",js "notPerformed"), ("view",view)]

unsafe def display (base request : System.FilePath) : IO Json := do
  let b ← loadVerified base
  let (q,size) ← readInput request
  let (name,limits) ← liftE <| requestFrom q
  liftE <| do require (size <= limits.inputBytes) "display input byte budget exceeded"
  liftE <| do require ((← field q "expectedEnv") == js b.envID) "stale expected environment"
  liftE <| do require ((← field q "requestId") == js b.requestId) "export request ID mismatch"
  let found := b.records.find? fun pair => (Codec.nameFromJson (pair.1.getObjValD "name")).toOption == some name
  let mut view := Json.null
  let mut recordId := Json.null
  let mut statementId := Json.null
  let mut retrieval := "retrievalMissing"
  if let some (r,rid) := found then
    retrieval := "found"
    recordId := js rid
    statementId ← liftE <| field r "statementId"
    liftE <| do require ((← field q "recordId") == recordId && (← field q "statementId") == statementId) "exact record/statement ID mismatch"
    let sid ← liftE statementId.getStr?
    let metadataBytes := (← liftE <| encoded (response b q name recordId statementId retrieval .null)).utf8ByteSize + 16
    liftE <| require (metadataBytes <= limits.outputBytes) "boundedFailure: response metadata exceeds output byte budget"
    let displayLimits := {limits with outputBytes := limits.outputBytes - metadataBytes}
    view ← liftE <| makeView (← liftE (field r "statement")) b.strings sid displayLimits
  else
    liftE <| do require ((← field q "recordId") == .null && (← field q "statementId") == .null) "missing retrieval requires null record and statement IDs"
  let out := response b q name recordId statementId retrieval view
  let bytes ← liftE <| encoded out
  liftE <| do require (bytes.utf8ByteSize <= limits.outputBytes) s!"boundedFailure: display response metadata/output requires {bytes.utf8ByteSize} bytes"
  pure out

end Lakeport.ContextDisplay

unsafe def main (args : List String) : IO UInt32 := do
  try
    match args with
    | ["display", "--bundle", base, "--request", request] =>
      let out ← Lakeport.ContextDisplay.display base request
      IO.print (← Lakeport.ContextDisplay.liftE <| Lakeport.Context.Canon.encode out)
      pure 0
    | _ => throw <| IO.userError "usage: context-display display --bundle B --request Q"
  catch e =>
    IO.eprintln e.toString
    pure 1
