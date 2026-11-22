import Init.System.IO

/-- Dispatch only. Query/verify never start the artifact importer. -/
def main (args : List String) : IO UInt32 := do
  let selected := match args with
    | "export" :: rest => some ("lakeport-context-export", rest)
    | "query" :: _ | "verify" :: _ => some ("lakeport-context-offline", args)
    | _ => none
  let some (exe, forwarded) := selected |
    IO.eprintln "usage: lakeport-context export --request R --out B | query --bundle B --request Q | verify --bundle B --expect E"
    return 2
  let cwd ← IO.currentDir
  let absolute (p : String) :=
    let path := System.FilePath.mk p
    if path.isAbsolute then p else (cwd / path).toString
  let forwarded := match forwarded with
    | ["--request", request, "--out", output] =>
      ["--request", absolute request, "--out", absolute output]
    | _ => forwarded
  let child ← IO.Process.spawn {
    cmd := ((← IO.appDir) / exe).toString
    args := forwarded.toArray
    inheritEnv := false
    env := #[("PATH", some "/usr/bin:/bin")]
  }
  child.wait
