import Lake.Build.Trace
/-- Receipt tooling only; not imported by Lakeport.App. -/
def main (args : List String) : IO Unit := do
  for path in args do
    let text := path.endsWith ".lean"
    let hash ← Lake.computeFileHash path text
    IO.println s!"{path}\t{hash}"
