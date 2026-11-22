import Lake
open Lake DSL

package lakeportAppMemo where
  buildDir := (run_io do
    let path ← match (get_config? buildDir) with
      | some path => pure (System.FilePath.mk path)
      | none => match ← IO.getEnv "LAKEPORT_TASK_DIR" with
        | some task => pure (System.FilePath.mk task / "lakeport-app-memo")
        | none =>
          let cache ← match ← IO.getEnv "XDG_CACHE_HOME" with
            | some path => pure path
            | none => match ← IO.getEnv "HOME" with
              | some home => pure (home ++ "/.cache")
              | none => throw (IO.userError "Set LAKEPORT_TASK_DIR, XDG_CACHE_HOME or HOME")
          pure (System.FilePath.mk cache / "lakeport/tasks/lake-build/lakeport-app-memo")
    let normalized := path.normalize.toString
    if normalized == "/dev/shm" || normalized.startsWith "/dev/shm/" then
      throw (IO.userError "Lake build outputs require disk-backed task storage")
    pure path)

require lakeportApp from "../lakeport-app"
require lakeportMemo from "../lakeport-memo"

@[default_target]
lean_lib LakeportAppMemo
