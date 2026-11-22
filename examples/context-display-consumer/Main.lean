import Lakeport.Context.Bundle
open Lean Lakeport.Context
namespace IndependentDisplay
abbrev E := Except String
def obj := Json.mkObj
def s := Json.str
def n (v : Nat) := s (toString v)
def f (j : Json) (k : String) : E Json := j.getObjVal? k
def num (j : Json) : E Nat := do Canon.natString (← j.getStr?)
def enc := Canon.encode
def need (b : Bool) (msg : String) : E Unit := if b then pure () else throw msg
def exact (j : Json) (keys : List String) : E Unit := do
 let o ← j.getObj?
 need (o.size == keys.length && keys.all o.contains) "unexpected fields"
def slots : String → Array Nat
 | "app" => #[1,2] | "lam" | "forall" => #[2,3] | "let" => #[2,3,4]
 | "mdata" => #[2] | "proj" => #[3] | _ => #[]
structure Result where
 tree : Json
 text : String
 head : Json
 headText : String
 steps : Array Json := #[]
 args : Array String := #[]
 visits : Nat := 0
 partialView : Bool := false
 deriving Inhabited
structure Budget where
 visits : Nat := 0
 bytes : Nat := 0
abbrev M := StateT Budget E
partial def walk (rows : Array Json) (heights : Array Nat) (limit cap index : Nat)
 (path : Array Json) (binders : Array (Json × Array Json)) : M Result := do
 let depth := binders.size
 let anchor := "[node=" ++ (← enc (n index)) ++ " path=" ++ (← enc (.arr path)) ++ " depth=" ++ (← enc (n depth)) ++ "]"
 let headRef := obj [("node",n index),("path",.arr path)]
 let row := rows[index]!
 let a ← row.getArr?
 let tag ← a[0]!.getStr?
 let mut binding := Json.null
 if tag == "bvar" then
  let ix ← num a[1]!
  need (ix < depth) "unbound variable"
  let (name,bp) := binders[depth-1-ix]!
  binding := obj [("index",n ix),("level",n (depth-1-ix)),("name",name),("binderPath",.arr bp)]
 let st ← get
 let h := heights[index]!
 let cost ← if st.visits >= limit then pure 0 else do pure (4096 + 16*((← enc row).utf8ByteSize + (← enc binding).utf8ByteSize) + 32*(← enc (.arr path)).utf8ByteSize +
  (if h == 0 then 0 else 8*(h+1)*(1024+16*(path.size+h+1)+16*(toString rows.size).length)))
 let reason := if st.visits >= limit then "occurrence_limit" else if st.bytes+cost > cap then "byte_limit" else ""
 if reason != "" then
  let omitted := obj [("node",n index),("path",.arr path),("depth",n depth),("tag",s "omitted"),("reason",s reason)]
  let txt := "[omitted " ++ anchor ++ " reason=" ++ (← enc (s reason)) ++ "]"
  return { tree := omitted, text := txt, head := headRef, headText := txt, partialView := true }
 set ({visits := st.visits+1, bytes := st.bytes+cost} : Budget)
 let mut children := #[]
 let mut results : Array Result := #[]
 let mut partialView := false
 let mut visits := 1
 for slot in slots tag do
  let child ← num a[slot]!
  let bs := if ((tag == "lam" || tag == "forall") && slot == 3) || (tag == "let" && slot == 4) then binders.push (a[1]!,path) else binders
  let r ← walk rows heights limit cap child (path.push (n slot)) bs
  children := children.push r.tree
  results := results.push r
  visits := visits+r.visits
  partialView := partialView || r.partialView
 let mut application := Json.null
 let mut steps := #[]
 let mut args := #[]
 let mut flatHead := headRef
 let mut text := ""
 if tag == "app" then
  let fr := results[0]!
  flatHead := fr.head
  steps := fr.steps.push (obj [("node",n index),("path",.arr path),("function",a[1]!),("argument",a[2]!),("argumentPath",.arr (path.push (n 2)))])
  args := fr.args.push results[1]!.text
  application := obj [("head",flatHead),("steps",.arr steps)]
  text := "[app " ++ anchor ++ " applicationExactJSON=" ++ (← enc application) ++ " head=" ++ fr.headText ++ " arguments=[" ++ String.intercalate " " args.toList ++ "]]"
  -- A flattened function's text is its head text, retained separately below.
 else
  let bindingText ← if binding == Json.null then pure "" else do pure (" binding=" ++ (← enc binding))
  text := "[" ++ tag ++ " " ++ anchor ++ " exactJSON=" ++ (← enc row) ++
   bindingText ++
   String.join (results.toList.map (fun r => " " ++ r.text)) ++ "]"
 let tree := obj [("node",n index),("path",.arr path),("depth",n depth),("tag",s tag),("exact",row),("children",.arr children),("binding",binding),("application",application)]
 return {tree,text,head := flatHead,headText := if tag == "app" then results[0]!.headText else text,steps,args,visits,partialView}
partial def telescope (tree : Json) : E (Array Json) := do
 if (← f tree "tag") != s "forall" then return #[]
 let a ← (← f tree "exact").getArr?
 let p ← (← f tree "path").getArr?
 let cs ← (← f tree "children").getArr?
 return #[obj [("node",← f tree "node"),("path",.arr p),("depth",← f tree "depth"),("name",a[1]!), ("binderInfo",a[4]!), ("typePath",.arr (p.push (n 2))),("bodyPath",.arr (p.push (n 3)))]] ++ (← telescope cs[1]!)
def envelope (q : Json) (recordId statementId : Json) (status : String) (view : Json) : E Json := do
 return obj [("schema",s "lakeport.context.display.v1"),("envID",← f q "expectedEnv"),("requestId",← f q "requestId"),("name",← f q "name"),("recordId",recordId),("statementId",statementId),("field",s "statement.type"),("limits",← f q "limits"),("retrieval",s (if status == "retrievalMissing" then status else "found")),("status",s status),("authority",s "displayOnly"),("claim",s "unknown"),("sourceBinding",s "unknown"),("freshness",s "unknown"),("kernelReplay",s "notPerformed"),("view",view)]
partial def erase (tree : Json) (table : Array (Option Json)) : E (Array (Option Json)) := do
 let ix ← num (← f tree "node")
 let row ← f tree "exact"
 if let some previous := table[ix]! then need (previous == row) "inconsistent occurrence erasure"
 let mut result := table.set! ix (some row)
 for child in (← (← f tree "children").getArr?) do result ← erase child result
 return result
unsafe def derive (b : Bundle.Loaded) (q : Json) (inputSize : Nat) : E Json := do
 exact q ["schema","expectedEnv","requestId","name","recordId","statementId","field","limits"]
 need ((← f q "schema") == s "lakeport.context.display-request.v1" && (← f q "field") == s "statement.type") "schema/field"
 need ((← f q "expectedEnv") == s b.envID && (← f q "requestId") == s b.requestId) "identity mismatch"
 let name ← Codec.nameFromJson (← f q "name")
 let lim ← f q "limits"
 exact lim ["occurrences","outputBytes","inputBytes"]
 let count ← num (← f lim "occurrences")
 let cap ← num (← f lim "outputBytes")
 need (inputSize <= (← num (← f lim "inputBytes"))) "input budget"
 let selected := b.records.find? (fun x => (Codec.nameFromJson (x.1.getObjValD "name")).toOption == some name)
 let mut out := Json.null
 match selected with
 | none =>
  need ((← f q "recordId") == Json.null && (← f q "statementId") == Json.null) "missing IDs"
  out ← envelope q Json.null Json.null "retrievalMissing" Json.null
 | some (record,rid) =>
  let sid ← f record "statementId"
  need ((← f q "recordId") == s rid && (← f q "statementId") == sid) "record IDs"
  let statement ← f record "statement"
  let source ← f statement "type"
  let rows ← (← f source "nodes").getArr?
  let levels ← f source "levels"
  let mut heights : Array Nat := #[]
  for row in rows do
   let a ← row.getArr?
   let height ← if a[0]! == s "app" then do
    let ix ← num a[1]!
    pure (heights[ix]!+1)
   else pure 0
   heights := heights.push height
  let reserve := (← enc (← envelope q (s rid) sid "complete" Json.null)).utf8ByteSize+16+4096+16*(← enc levels).utf8ByteSize
  need (reserve <= cap) "boundedFailure: metadata"
  let (r,_) ← (walk rows heights count cap (← num (← f source "root")) #[] #[]).run {bytes := reserve}
  let status := if r.partialView then "partial" else "complete"
  if !r.partialView then
   let erased ← erase r.tree (Array.replicate rows.size none)
   let rebuilt ← erased.mapM (fun x => match x with | some j => pure j | none => throw "missing erased row")
   need (rebuilt == rows) "erased source table mismatch"
   let rebuiltType := obj [("levels",levels),("nodes",.arr rebuilt),("root",← f source "root")]
   let params ← (← (← f statement "universes").getArr?).mapM Codec.nameFromJson
   let _ ← Codec.decodeExprFromBundle rebuiltType b.strings params.toList
   let rebuiltStatement := obj [("name",← f statement "name"),("universes",← f statement "universes"),("type",rebuiltType)]
   need ((← Canon.hashJson "statement" rebuiltStatement) == (← sid.getStr?)) "erased statement identity"
  let view := obj [("status",s status),("tree",r.tree),("telescope",.arr (← telescope r.tree)),("levels",levels),("text",s ("[notLeanSyntax levelsExactJSON=" ++ (← enc levels) ++ " " ++ r.text ++ "]")),("textFormat",s "notLeanSyntax"),("visits",n r.visits)]
  out ← envelope q (s rid) sid status view
 need ((← enc out).utf8ByteSize <= cap) "boundedFailure: exact output"
 return out
end IndependentDisplay
open IndependentDisplay
unsafe def main (args : List String) : IO UInt32 := do
 try
  if args.head? == some "fixture" then
   let (sourcePath,occurrences,outputBytes) ← match args with
    | ["fixture","--source",p] => pure (p,100000,1000000000)
    | ["fixture","--source",p,"--occurrences",o,"--outputBytes",c] => do
     let .ok occurrences := Canon.natString o | throw (IO.userError "occurrences")
     let .ok outputBytes := Canon.natString c | throw (IO.userError "outputBytes")
     pure (p,occurrences,outputBytes)
    | _ => throw (IO.userError "fixture arguments")
   let liftFixture {α} (x : E α) : IO α := match x with | .ok a => pure a | .error e => throw (IO.userError e)
   let statement ← liftFixture (Canon.parseBytes (← IO.FS.readBinFile sourcePath))
   let sid ← liftFixture (Canon.hashJson "statement" statement)
   let source ← liftFixture (f statement "type")
   let params ← liftFixture ((← liftFixture ((← liftFixture (f statement "universes")).getArr?)).mapM Codec.nameFromJson)
   let _ ← liftFixture (Codec.decodeExprFromBundle source #[] params.toList)
   let name ← liftFixture (f statement "name")
   let record := obj [("statement",statement),("statementId",s sid),("name",name)]
   let b : Bundle.Loaded := ⟨Json.null,"",0,#[(record,"fixture")],#[],#[],Json.null,"fixture","fixture",#[],#[]⟩
   let q := obj [("schema",s "lakeport.context.display-request.v1"),("expectedEnv",s "fixture"),("requestId",s "fixture"),("name",name),("recordId",s "fixture"),("statementId",s sid),("field",s "statement.type"),("limits",obj [("occurrences",n occurrences),("outputBytes",n outputBytes),("inputBytes",n 1000000)])]
   let response ← liftFixture (derive b q 0)
   (← IO.getStdout).putStr (← liftFixture (enc (← liftFixture (f response "view"))))
   return 0
  let (mode,base,request,response) ← match args with
   | ["derive","--bundle",b,"--request",q] => pure ("derive",b,q,"")
   | ["check","--bundle",b,"--request",q,"--response",r] => pure ("check",b,q,r)
   | _ => throw (IO.userError "usage: derive|check --bundle B --request Q [--response R]")
  let liftE {α} (x : E α) : IO α := match x with | .ok a => pure a | .error e => throw (IO.userError e)
  let b ← Bundle.load base
  Bundle.checkAttempt base b
  let raw ← IO.FS.readBinFile (base ++ ".request.json")
  let stored ← liftE (Canon.parseBytes raw)
  let rid ← liftE (Canon.hashJson "request" stored)
  if rid != b.requestId then throw (IO.userError "stored request mismatch")
  let limits ← liftE (Bundle.validateRequest stored)
  liftE (Bundle.checkClosures b stored limits)
  let qb ← IO.FS.readBinFile request
  let q ← liftE (Canon.parseBytes qb)
  let expected ← liftE (derive b q qb.size)
  let bytes ← liftE (enc expected)
  if mode == "check" then
   let actual ← IO.FS.readBinFile response
   let _ ← liftE (Canon.parseCanonicalBytes actual)
   if actual != bytes.toUTF8 then throw (IO.userError "independent canonical response mismatch")
   IO.println "verified independent canonical equality"
  else (← IO.getStdout).putStr bytes
  return 0
 catch e =>
  IO.eprintln e.toString
  return 1
