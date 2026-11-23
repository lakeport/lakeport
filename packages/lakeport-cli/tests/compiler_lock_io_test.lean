import LakeportCli.Toolchain

open LakeportCli.Toolchain

private def check (ok : Bool) (label : String) : IO Unit := do
  unless ok do throw <| IO.userError label

private def refuses (paths : Array String) (flock timeout : System.FilePath)
    (seconds : Nat := 10) : IO Unit := do
  let entered ← IO.mkRef false
  let rejected ← try
    withCompileLocksUsing paths flock timeout (entered.set true) seconds
    pure false
  catch _ => pure true
  check (rejected && !(← entered.get)) "refusal entered callback or returned success"

def main (args : List String) : IO Unit := do
  if args.headD "" == "--ensure-refusal" then
    let rejected ← try
      let _ ← ensureDirs
      pure false
    catch _ => pure true
    check rejected "ensureDirs accepted a shared-memory child"
    IO.println "COMPILER_DIRECTORY_REFUSAL_PASSED"
    return
  let root := System.FilePath.mk (args.headD "")
  check (!root.toString.isEmpty) "requires disk-backed fixture directory"
  assertNotDevShm "test fixture" root
  IO.FS.createDirAll root
  let paths := #[(root / "first.lock").toString, (root / "second.lock").toString]
  let entered ← IO.mkRef false
  withCompileLocksUsing paths "/usr/bin/flock" "/usr/bin/timeout" (entered.set true) 10
  check (← entered.get) "free locks did not enter callback"
  let failed ← try
    withCompileLocksUsing paths "/usr/bin/flock" "/usr/bin/timeout"
      (throw <| IO.userError "callback failure" : IO Unit) 10
    pure false
  catch _ => pure true
  check failed "callback exception swallowed"
  withCompileLocksUsing paths "/usr/bin/flock" "/usr/bin/timeout" (pure ()) 10
  for held in paths do
    let holder ← IO.Process.spawn {
      cmd := "/usr/bin/flock"
      args := #["-n", held, "/bin/sh", "-c", "echo READY; read release"]
      stdin := .piped, stdout := .piped, stderr := .inherit
    }
    try
      check ((← holder.stdout.getLine).trimAscii.toString == "READY") "fixture holder failed"
      refuses paths "/usr/bin/flock" "/usr/bin/timeout"
    finally
      holder.stdin.putStrLn "release"
      holder.stdin.flush
      let _ ← holder.wait
    withCompileLocksUsing paths "/usr/bin/flock" "/usr/bin/timeout" (pure ()) 10
  let absent := root / "must-stay-absent"
  let uncreated := #[(absent / "a").toString, (absent / "b").toString]
  refuses uncreated (root / "missing-flock") "/usr/bin/timeout"
  refuses uncreated "/usr/bin/flock" (root / "missing-timeout")
  check (!(← absent.pathExists)) "missing tools created parent directory"
  refuses #[] "/usr/bin/flock" "/usr/bin/timeout"
  refuses (paths.push "extra") "/usr/bin/flock" "/usr/bin/timeout"
  refuses #[" ", paths[1]!] "/usr/bin/flock" "/usr/bin/timeout"
  refuses paths "/usr/bin/flock" "/usr/bin/timeout" 0
  refuses paths "/usr/bin/false" "/usr/bin/timeout"
  refuses #["/dev/shm/lakeport-lock-test-must-not-exist/a", paths[1]!]
    "/usr/bin/flock" "/usr/bin/timeout"
  let link := root / "shm-link"
  let linked ← IO.Process.output { cmd := "/usr/bin/ln", args := #["-s", "/dev/shm", link.toString] }
  check (linked.exitCode == 0) "fixture symlink failed"
  refuses #[(link / "lakeport-lock-test-must-not-exist/a").toString, paths[1]!]
    "/usr/bin/flock" "/usr/bin/timeout"
  let (cmd, argv) := lockedArgv "compiler" #["arg"] 10
  check (cmd == "/usr/bin/flock" && argv ==
    #["-n", locks[0]!, "/usr/bin/flock", "-n", locks[1]!, "/usr/bin/timeout", "10", "compiler", "arg"])
    "lockedArgv changed lock identity/order or omitted nonblocking flag"
  IO.println "COMPILER_LOCK_IO_TESTS_PASSED"
