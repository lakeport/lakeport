import Lake
open Lake DSL

-- Component/editor configuration. Use build.sh for the complete CLI set,
-- including the offline executable's checked minimal startup/link recipe.
package lakeportContext where
  version := v!"0.1.0"
  buildDir := (run_io do
    let path ← match (get_config? buildDir) with
      | some path => pure (System.FilePath.mk path)
      | none => match ← IO.getEnv "LAKEPORT_TASK_DIR" with
        | some task => pure (System.FilePath.mk task / "lakeport-context")
        | none =>
          let cache ← match ← IO.getEnv "XDG_CACHE_HOME" with
            | some path => pure path
            | none => match ← IO.getEnv "HOME" with
              | some home => pure (home ++ "/.cache")
              | none => throw (IO.userError "Set LAKEPORT_TASK_DIR, XDG_CACHE_HOME or HOME")
          pure (System.FilePath.mk cache / "lakeport/tasks/lake-build/lakeport-context")
    let normalized := path.normalize.toString
    if normalized == "/dev/shm" || normalized.startsWith "/dev/shm/" then
      throw (IO.userError "Lake build outputs require disk-backed task storage")
    pure path)

lean_lib LakeportContext where
  roots := #[`Lakeport.Context.Canon, `Lakeport.Context.Codec,
    `Lakeport.Context.Record, `Lakeport.Context.Graph,
    `Lakeport.Context.Bundle, `Lakeport.Context.Import, `Lakeport.Context.Export]

@[default_target]
lean_exe «lakeport-context» where
  root := `Lakeport.Context.Cli

@[default_target]
lean_exe «lakeport-context-export» where
  root := `Lakeport.Context.ExportMain
  moreLinkArgs := (run_io do
    let lib ← Lean.getLibDir (← Lean.getBuildDir)
    pure #["-rdynamic", "-Wl,--no-as-needed", "-lleanshared",
      "-Wl,-rpath," ++ lib.toString])

@[default_target]
lean_exe «lakeport-context-import» where
  root := `Lakeport.Context.ImportMain
  moreLinkArgs := (run_io do
    let lib ← Lean.getLibDir (← Lean.getBuildDir)
    pure #["-rdynamic", "-Wl,--no-as-needed", "-lleanshared",
      "-Wl,-rpath," ++ lib.toString])

-- The offline binary is built by build.sh using scripts/link-offline.sh.
-- Stock leanc's startup pulls broad Lean modules even with targeted imports;
-- do not expose a second same-named binary with a different trust boundary.
