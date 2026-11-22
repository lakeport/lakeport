import LakeportCli.ApkPackager

/-- Compiler-only check: uses exactly the framework compiler called by packageApk.
Arguments are target clang, target include dir, shared include dir, output dir. -/
def main (args : List String) : IO Unit := do
  if let ["--resource", path] := args then
    LakeportCli.Toolchain.validateResource (System.FilePath.mk path)
    return
  let #[cc, targetInclude, sharedInclude, output] := args.toArray
    | throw <| IO.userError "expected clang targetInclude sharedInclude output"
  let out := System.FilePath.mk output
  let tmp := out / "tmp"
  IO.FS.createDirAll tmp
  let log ← IO.mkRef (#[] : Array Lean.Json)
  let (objects, info) ← LakeportCli.ApkPackager.compileFramework cc
    #["-O2", "-fPIC", "-DNDEBUG", "-ffunction-sections", "-fdata-sections",
      "-I", targetInclude, "-I", sharedInclude] (out / "obj") tmp log
  LakeportCli.Toolchain.saveJson (out / "framework.json") info
  IO.println s!"compiled {objects.size} current framework objects"
