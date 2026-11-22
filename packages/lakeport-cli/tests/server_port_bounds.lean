import LakeportCli.Ffi
import LakeportCli.DevServer
open LakeportCli
private def refused (action : IO α) : IO Unit := do
  let reason ← try
    let _ ← action
    pure ""
  catch e => pure e.toString
  unless (reason.splitOn "0..65535").length > 1 do
    throw <| IO.userError s!"expected port admission refusal before IO, got {reason}"
def main : IO Unit := do
  for port in #[65536,4294967295] do
    refused (Ffi.httpRequestRaw "127.0.0.1" port "GET" "/" "" "" 1)
    refused (Ffi.httpServe "/missing-test-directory" "127.0.0.1" port)
    refused (Ffi.hmrDevServe "/missing-test-directory" "127.0.0.1" port 0 1 "" (fun _ => pure ""))
    refused (Ffi.devServeExt "/missing-test-directory" "127.0.0.1" port 0 0 1 "" (fun _ => pure ()) (fun _ => pure "") (fun _ => pure ""))
    refused (DevServer.serveStatic "/missing-test-directory" "127.0.0.1" port)
    refused (DevServer.runDevServer "/missing-test-project" "127.0.0.1" port)
  IO.println "PASS 12 direct Lean/C port admission refusals before build/network IO"
