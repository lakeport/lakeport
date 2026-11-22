import LakeportCli.DesktopPackager
import LakeportCli.ApkPackager

open LakeportCli

/-- Actual packager refusal before dependency inspection or artifact publication. -/
def main : IO Unit := do
  let base : DesktopPackager.DesktopBuildSpec := {
    appName := "bounds", bundleId := "dev.test.bounds", title := "Bounds",
    lpcss := "/missing-test-stylesheet", generatedCDir := "/missing-test-root",
    rootSymbol := "MissingTestRoot", outPath := "/missing-test-output" }
  let cases : Array (DesktopPackager.DesktopBuildSpec × String) := #[
    ({base with hostEpoch := #[0,1,4294967296]}, "uint32"),
    ({base with nodeCapacity := 4294967296}, "uint32"),
    ({base with width := 63}, "viewport"),
    ({base with height := 2147483648}, "viewport"),
    ({base with publicCap := 55}, "capacity"),
    ({base with publicCap := 2147483648}, "capacity"),
    ({base with heldCap := 2147483648}, "capacity")]
  for pack in #[DesktopPackager.packageLinux,DesktopPackager.packageWindows] do
    for (spec, expected) in cases do
      let reason ← try
        let _ ← pack spec
        pure ""
      catch e => pure e.toString
      unless (reason.splitOn expected).length > 1 do
        throw <| IO.userError s!"expected {expected} refusal before tooling, got {reason}"
  let apk : ApkPackager.ApkBuildSpec := {
    appName := "bounds", applicationId := "dev.test.bounds", title := "Bounds",
    generatedCDir := some "/missing-test-root", lpcss := "/missing-test-stylesheet",
    outApk := "/missing-test-output.apk" }
  let android : Array (ApkPackager.ApkBuildSpec × String) := #[
    ({apk with hostEpoch := #[0,4294967296,1]}, "uint32"),
    ({apk with nodeCapacity := 4294967296}, "uint32"),
    ({apk with minSdk := 0}, "SDK/version"),
    ({apk with targetSdk := 2147483648}, "SDK/version"),
    ({apk with versionCode := 2147483648}, "SDK/version")]
  for (spec,expected) in android do
    let reason ← try
      let _ ← ApkPackager.packageApk spec
      pure ""
    catch e => pure e.toString
    unless (reason.splitOn expected).length > 1 do
      throw <| IO.userError s!"expected {expected} refusal before tooling, got {reason}"
  IO.println "PASS native package numeric representation: 19 explicit refusals before tooling/publication"
