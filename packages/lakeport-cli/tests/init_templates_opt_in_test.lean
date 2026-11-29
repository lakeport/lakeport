import LakeportCli.Init

open LakeportCli.Init

private def hasFile (files : Array (String × String)) (path : String) : Bool :=
  files.any (fun p => p.1 == path)

private def fileBody (files : Array (String × String)) (path : String) : String :=
  (files.find? (fun p => p.1 == path)).map (·.2) |>.getD ""

private def checkTemplateOptIn (tmpl lawsPath modName : String) : IO Unit := do
  let opts : InitOptions := { dir := s!"/tmp/test-{tmpl}", template := tmpl }
  let files := generateFiles opts
  if !hasFile files lawsPath then
    throw <| IO.userError s!"{tmpl}: expected optional laws file {lawsPath}"
  if hasFile files s!"src/{modName}.lean" then
    throw <| IO.userError s!"{tmpl}: laws file must not be inside src/ by default (src/{modName}.lean)"
  let lakefile := fileBody files "lakefile.toml"
  if lakefile.contains modName then
    throw <| IO.userError s!"{tmpl}: lakefile.toml should not list {modName} in roots by default"
  let appLp := fileBody files "src/App.lp"
  if appLp.contains s!"import {modName}" then
    throw <| IO.userError s!"{tmpl}: src/App.lp should not import {modName} by default"
  let agents := fileBody files "AGENTS.md"
  if !agents.contains lawsPath || !agents.contains "proofs-opt-in" then
    throw <| IO.userError s!"{tmpl}: AGENTS.md should reference {lawsPath} and proofs-opt-in"

def main : IO Unit := do
  checkTemplateOptIn "default" "laws/AppLaws.lean" "AppLaws"
  checkTemplateOptIn "tailwind" "laws/ThemeLaws.lean" "ThemeLaws"
  checkTemplateOptIn "shadcn" "laws/ThemeLaws.lean" "ThemeLaws"
  checkTemplateOptIn "mobile" "laws/RouteLaws.lean" "RouteLaws"
  -- Blank starter retains src/CounterLaws.lean for proof-gated HMR tests
  let blank := generateFiles { dir := "/tmp/test-blank", template := "blank", tailwind := false }
  if !hasFile blank "src/CounterLaws.lean" then
    throw <| IO.userError "blank: expected src/CounterLaws.lean for HMR proof-gate test compatibility"
  IO.println "PASS: init_templates_opt_in_test"
