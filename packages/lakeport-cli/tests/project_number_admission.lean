import LakeportCli.Project

open LakeportCli

private def config (path : List String) (value : Lean.Json) : Lean.Json :=
  Lean.Json.mkObj [("lakeport", path.foldr (fun k v => Lean.Json.mkObj [(k, v)]) value)]

private def admit (j : Lean.Json) : Except CliError LakeportConfig :=
  Project.parseLakeportConfig "numeric-test.toml" j

private def check (path : List String) (value : Lean.Json) (valid : Bool) : IO Unit := do
  match admit (config path value) with
  | .ok _ => unless valid do throw <| IO.userError s!"accepted invalid {path}: {value}"
  | .error e =>
    if valid then throw <| IO.userError s!"rejected valid {path}: {e}"
    unless (e.toString.splitOn path.getLast!).length > 1 do
      throw <| IO.userError s!"missing field diagnostic: {e}"

/-- Runtime parsing tests: numeric boundaries, malformed provided values, and real apps. -/
def main : IO Unit := do
  let fields : Array (List String × Nat × Nat) := #[
    (["nodeCapacity"], 0, 4294967295),
    (["web", "caps", "publicCap"], 56, 2147483647),
    (["web", "caps", "heldCap"], 0, 2147483647),
    (["web", "commandAck", "messageId"], 0, 4294967295),
    (["android", "minSdk"], 1, 2147483647),
    (["android", "targetSdk"], 1, 2147483647),
    (["android", "versionCode"], 1, 2147483647),
    (["desktop", "width"], 64, 2147483647),
    (["desktop", "height"], 64, 2147483647)]
  let bad := #[Lean.toJson (-1 : Int), .str "123", .bool true, .null,
    .arr #[], Lean.Json.mkObj [], (Lean.Json.parse "1.5").toOption.get!,
    Lean.toJson (10^100 : Nat)]
  for (path, lo, hi) in fields do
    check path (Lean.toJson lo) true
    check path (Lean.toJson hi) true
    check path (Lean.toJson (hi+1)) false
    if lo > 0 then check path (Lean.toJson (lo-1)) false
    for v in bad do check path v false
  let maximal := Lean.Json.parse "{\"lakeport\":{\"hostEpoch\":[4294967295,4294967295,4294967295],\"nodeCapacity\":4294967295,\"web\":{\"caps\":{\"publicCap\":2147483647,\"heldCap\":2147483647},\"commandAck\":{\"messageId\":4294967295,\"delayMs\":2147483647}},\"desktop\":{\"width\":2147483647,\"height\":2147483647},\"android\":{\"minSdk\":2147483647,\"targetSdk\":2147483647,\"versionCode\":2147483647}}}"
  let c ← match maximal >>= fun j => (admit j).mapError toString with
    | .ok c => pure c
    | .error e => throw <| IO.userError e
  unless c.hostEpoch == #[4294967295,4294967295,4294967295] &&
      c.nodeCapacity == 4294967295 && c.web.caps.publicCap == 2147483647 &&
      c.web.caps.heldCap == 2147483647 && c.desktop.width == 2147483647 &&
      c.desktop.height == 2147483647 && c.android.minSdk == 2147483647 &&
      c.android.targetSdk == 2147483647 && c.android.versionCode == 2147483647 &&
      (c.web.commandAck.map (fun a => (a.messageId, a.delayMs))) == some (4294967295,2147483647) do
    throw <| IO.userError "accepted maximum changed during parsing"
  -- delayMs shares its table with a required messageId.
  for n in #[0, 2147483647, 2147483648, 10^100] do
    let j := config ["web", "commandAck"] (Lean.Json.mkObj [
      ("messageId", Lean.toJson (1 : Nat)), ("delayMs", Lean.toJson n)])
    unless (admit j).isOk == (n ≤ 2147483647) do
      throw <| IO.userError s!"delayMs boundary {n}"
  for v in bad do
    unless !(admit (config ["web", "commandAck"] (Lean.Json.mkObj [
      ("messageId", Lean.toJson (1 : Nat)), ("delayMs", v)]))).isOk do
      throw <| IO.userError "accepted invalid delayMs"
  for i in [:3] do
    for n in #[0, 4294967295, 4294967296, 10^100] do
      let epoch := (#[Lean.toJson (0 : Nat), Lean.toJson (0 : Nat), Lean.toJson (0 : Nat)]).set! i (Lean.toJson n)
      check ["hostEpoch"] (.arr epoch) (n ≤ 4294967295)
    for v in bad do
      check ["hostEpoch"] (.arr ((#[Lean.toJson (0 : Nat), Lean.toJson (0 : Nat), Lean.toJson (0 : Nat)]).set! i v)) false
  for v in #[Lean.Json.null, .str "1", .arr #[], .arr #[Lean.toJson (1 : Nat)]] do
    check ["hostEpoch"] v false
  unless (admit (Lean.Json.mkObj [])).isOk do throw <| IO.userError "defaults rejected"
  -- Exercise the actual TOML -> JSON -> Project path as well as direct JSON inputs.
  for app in #["lakeport-chat", "workspace-board"] do
    let path := System.FilePath.mk s!"examples/{app}/lakefile.toml"
    let raw ← IO.FS.readFile path
    let j ← match Toml.parseToml raw path.toString with
      | .ok j => pure j
      | .error e => throw <| IO.userError e
    match Project.parseLakeportConfig path j with
    | .ok _ => IO.println s!"PASS real config {app}"
    | .error e => throw <| IO.userError e.toString
  for text in #["nodeCapacity = 4294967296", "nodeCapacity = -1", "nodeCapacity = '123'", "nodeCapacity = 1.5", "nodeCapacity = 100000000000000000000000000000000000000000000000000000000"] do
    match Toml.parseToml ("[lakeport]\n" ++ text) with
    | .error _ => pure () -- lexical refusal also precedes any emission
    | .ok j => unless !(admit j).isOk do throw <| IO.userError s!"accepted TOML {text}"
  IO.println "PASS project numeric admission: exact boundaries, overflow, wrong types, negative, huge, null, defaults and real TOML apps"
