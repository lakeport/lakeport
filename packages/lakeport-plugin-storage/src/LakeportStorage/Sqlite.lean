import LakeportEffects.Plugin
import LakeportJson.Codec
/-!
# `LakeportStorage.Sqlite` — Embedded SQLite Facade (Parameterized Queries, Transactions, Migrations)

Typed Lakeport plugin facade (`dev.lakeport.storage`) for embedded SQLite across all 6 targets:
- iOS / macOS: system `SQLite3` (`libsqlite3`) on a dedicated serial `DispatchQueue`
- Android: `android.database.sqlite.SQLiteDatabase` on a dedicated single-thread `ExecutorService`
- Linux: `dlopen("libsqlite3.so.0")` / `libsqlite3.so` on a dedicated worker thread
- Windows: dynamic `winsqlite3.dll` / `sqlite3.dll` on a dedicated worker thread
- Web: OPFS / Wasm SQLite bridge (reports explicit `available: false` when Wasm SQLite runtime
  is not registered, with zero silent localStorage fallback).
-/
namespace LakeportStorage.Sqlite
open LakeportEffects LakeportJson

def pluginId : String := "dev.lakeport.storage"

inductive SqlValue where
  | null
  | integer (v : Int)
  | real (v : JsonNumber)
  | text (v : String)
  | blob (base64 : String)
  deriving Repr, DecidableEq, Inhabited

def SqlValue.encodeJson : SqlValue → Json
  | .null => Json.mkObj [("t", LakeportJson.toJson "null")]
  | .integer v => Json.mkObj [("t", LakeportJson.toJson "int"), ("v", LakeportJson.toJson v)]
  | .real v => Json.mkObj [("t", LakeportJson.toJson "real"), ("v", Json.num v)]
  | .text v => Json.mkObj [("t", LakeportJson.toJson "text"), ("v", LakeportJson.toJson v)]
  | .blob b64 => Json.mkObj [("t", LakeportJson.toJson "blob"), ("v", LakeportJson.toJson b64)]

def SqlValue.decodeJson (j : Json) : SqlValue :=
  match (j.getObjValAs? String "t").toOption with
  | some "int" =>
      match (j.getObjValAs? Int "v").toOption with
      | some n => .integer n
      | none => .null
  | some "real" =>
      match (j.getObjVal? "v").toOption with
      | some (.num n) => .real n
      | _ => .null
  | some "text" =>
      match (j.getObjValAs? String "v").toOption with
      | some s => .text s
      | none => .null
  | some "blob" =>
      match (j.getObjValAs? String "v").toOption with
      | some s => .blob s
      | none => .null
  | _ => .null

def isDbNameChar (c : Char) : Bool :=
  ('a' ≤ c && c ≤ 'z') || ('A' ≤ c && c ≤ 'Z') || ('0' ≤ c && c ≤ '9') ||
  c == '.' || c == '_' || c == '-'

/-- Valid logical database name: either `":memory:"` or 1..64 safe ASCII chars with no `..` traversal. -/
def validDbName (name : String) : Bool :=
  if name == ":memory:" then true
  else
    let cs := name.toList
    !cs.isEmpty && cs.length ≤ 64 && cs.all isDbNameChar &&
    !(cs.zip (cs.drop 1)).any (fun (a, b) => a == '.' && b == '.')

theorem db_name_accepts_memory : validDbName ":memory:" = true := by decide
theorem db_name_accepts_app_db : validDbName "app_state.db" = true := by decide
theorem db_name_rejects_traversal : validDbName "../etc/passwd" = false := by decide
theorem db_name_rejects_slash : validDbName "sub/app.db" = false := by decide
theorem db_name_rejects_backslash : validDbName "sub\\app.db" = false := by decide
theorem db_name_rejects_empty : validDbName "" = false := by decide

structure Capability where
  available : Bool
  backend : String
  sqliteVersion : String := ""
  walSupported : Bool := false
  persistent : Bool := false
  asyncWorker : Bool := true
  note : String := ""
  deriving Repr, DecidableEq, Inhabited

structure OpenRequest where
  dbName : String
  readOnly : Bool := false
  walMode : Bool := true
  busyTimeoutMs : Nat := 5000
  deriving Repr, DecidableEq, Inhabited

def OpenRequest.valid (r : OpenRequest) : Bool :=
  validDbName r.dbName && r.busyTimeoutMs ≤ 60000

structure Statement where
  sql : String
  params : List SqlValue := []
  deriving Inhabited

def Statement.valid (s : Statement) : Bool :=
  !s.sql.isEmpty && s.sql.utf8ByteSize ≤ 262144 && s.params.length ≤ 256

def Statement.encodeJson (s : Statement) : Json :=
  Json.mkObj [
    ("sql", LakeportJson.toJson s.sql),
    ("params", Json.arr (s.params.map SqlValue.encodeJson).toArray)
  ]

structure Migration where
  version : Nat
  name : String
  statements : List String
  deriving Repr, DecidableEq, Inhabited

/-- Verify migrations have strictly positive, strictly increasing versions and non-empty SQL. -/
def validMigrations : List Migration → Bool
  | [] => true
  | m :: ms =>
      let rec go (prev : Nat) : List Migration → Bool
        | [] => true
        | cur :: rest =>
            cur.version > prev && !cur.name.isEmpty && !cur.statements.isEmpty &&
            cur.statements.all (fun s => !s.isEmpty) && go cur.version rest
      m.version > 0 && !m.name.isEmpty && !m.statements.isEmpty &&
      m.statements.all (fun s => !s.isEmpty) && go m.version ms

/-- Return only migrations whose version is strictly greater than `currentVersion`. -/
def pendingMigrations (currentVersion : Nat) (migrations : List Migration) : List Migration :=
  migrations.filter (fun m => m.version > currentVersion)

theorem valid_migrations_ordered :
    validMigrations [
      { version := 1, name := "init", statements := ["CREATE TABLE kv (k TEXT PRIMARY KEY, v TEXT)"] },
      { version := 2, name := "idx", statements := ["CREATE INDEX idx_kv ON kv(k)"] }
    ] = true := by decide

theorem valid_migrations_rejects_duplicate :
    validMigrations [
      { version := 1, name := "a", statements := ["SELECT 1"] },
      { version := 1, name := "b", statements := ["SELECT 2"] }
    ] = false := by decide

theorem valid_migrations_rejects_zero :
    validMigrations [{ version := 0, name := "zero", statements := ["SELECT 1"] }] = false := by decide

theorem pending_skips_applied (cur : Nat) (ms : List Migration) :
    (pendingMigrations cur ms).all (fun m => m.version > cur) = true := by
  induction ms with
  | nil => rfl
  | cons m rest ih =>
      simp only [pendingMigrations, List.filter] at ih ⊢
      cases h : decide (cur < m.version) <;> simp [h, ih]

structure DbHandle where
  handleId : String
  dbName : String
  deriving Repr, DecidableEq, Inhabited

structure QueryRequest where
  handleId : String
  statement : Statement
  deriving Inhabited

structure TransactionRequest where
  handleId : String
  statements : List Statement
  deriving Inhabited

structure MigrateRequest where
  handleId : String
  migrations : List Migration
  deriving Repr, DecidableEq, Inhabited

structure QueryResult where
  columns : List String
  rows : List (List SqlValue)
  deriving Inhabited

structure ExecResult where
  changes : Nat
  lastInsertRowId : Int
  deriving Repr, DecidableEq, Inhabited

structure MigrateResult where
  previousVersion : Nat
  currentVersion : Nat
  appliedVersions : List Nat
  deriving Repr, DecidableEq, Inhabited

def encodeOpenRequest (req : OpenRequest) : String :=
  (Json.mkObj [
    ("schema", LakeportJson.toJson "lakeport.storage.sqlite.open/1"),
    ("dbName", LakeportJson.toJson req.dbName),
    ("readOnly", LakeportJson.toJson req.readOnly),
    ("walMode", LakeportJson.toJson req.walMode),
    ("busyTimeoutMs", LakeportJson.toJson req.busyTimeoutMs)
  ]).compress

def openChecked (cap : Capability) (req : OpenRequest) : Except PluginError String :=
  if !cap.available then
    .error ⟨.unavailable, "SQLite backend unavailable on host"⟩
  else if !req.valid then
    .error ⟨.invalidArgs, "invalid SQLite dbName or busyTimeoutMs"⟩
  else
    .ok (encodeOpenRequest req)

theorem unnegotiated_open_rejects (req : OpenRequest) :
    openChecked { available := false, backend := "none" } req =
      .error ⟨.unavailable, "SQLite backend unavailable on host"⟩ := rfl

theorem invalid_db_name_rejects (cap : Capability) (h : cap.available = true) :
    openChecked cap { dbName := "../escape.db" } =
      .error ⟨.invalidArgs, "invalid SQLite dbName or busyTimeoutMs"⟩ := by
  have hv : validDbName "../escape.db" = false := by decide
  simp [openChecked, h, OpenRequest.valid, hv]

def decodeCapability (raw : String) : Option Capability := do
  let j ← (Json.parse raw).toOption
  let avail ← (j.getObjValAs? Bool "available").toOption
  let backend := (j.getObjValAs? String "backend").toOption.getD "unknown"
  let ver := (j.getObjValAs? String "sqliteVersion").toOption.getD ""
  let wal := (j.getObjValAs? Bool "walSupported").toOption.getD false
  let pers := (j.getObjValAs? Bool "persistent").toOption.getD false
  let asyncW := (j.getObjValAs? Bool "asyncWorker").toOption.getD true
  let note := (j.getObjValAs? String "note").toOption.getD ""
  some { available := avail, backend, sqliteVersion := ver, walSupported := wal, persistent := pers, asyncWorker := asyncW, note }

def decodeQueryResult (raw : String) : Option QueryResult := do
  let j ← (Json.parse raw).toOption
  let cols := (j.getObjValAs? (List String) "columns").toOption.getD []
  let rawRows := (j.getObjValAs? (List (List Json)) "rows").toOption.getD []
  let rows := rawRows.map (fun r => r.map SqlValue.decodeJson)
  some { columns := cols, rows }

def decodeExecResult (raw : String) : Option ExecResult := do
  let j ← (Json.parse raw).toOption
  let ch := (j.getObjValAs? Nat "changes").toOption.getD 0
  let rid := (j.getObjValAs? Int "lastInsertRowId").toOption.getD 0
  some { changes := ch, lastInsertRowId := rid }

def decodeMigrateResult (raw : String) : Option MigrateResult := do
  let j ← (Json.parse raw).toOption
  let prev := (j.getObjValAs? Nat "previousVersion").toOption.getD 0
  let cur := (j.getObjValAs? Nat "currentVersion").toOption.getD 0
  let applied := (j.getObjValAs? (List Nat) "appliedVersions").toOption.getD []
  some { previousVersion := prev, currentVersion := cur, appliedVersions := applied }

def capabilitiesMethod : PluginMethod Unit Capability :=
  ⟨pluginId, "sqlite.capabilities.v1", fun _ => "", decodeCapability⟩

def openMethod : PluginMethod OpenRequest String :=
  ⟨pluginId, "sqlite.open.v1", encodeOpenRequest,
   fun raw => do
     let j ← (Json.parse raw).toOption
     (j.getObjValAs? String "handleId").toOption⟩

def queryMethod : PluginMethod QueryRequest QueryResult :=
  ⟨pluginId, "sqlite.query.v1",
   fun r => (Json.mkObj [
     ("schema", LakeportJson.toJson "lakeport.storage.sqlite.query/1"),
     ("handleId", LakeportJson.toJson r.handleId),
     ("sql", LakeportJson.toJson r.statement.sql),
     ("params", Json.arr (r.statement.params.map SqlValue.encodeJson).toArray)
   ]).compress,
   decodeQueryResult⟩

def execMethod : PluginMethod QueryRequest ExecResult :=
  ⟨pluginId, "sqlite.exec.v1",
   fun r => (Json.mkObj [
     ("schema", LakeportJson.toJson "lakeport.storage.sqlite.exec/1"),
     ("handleId", LakeportJson.toJson r.handleId),
     ("sql", LakeportJson.toJson r.statement.sql),
     ("params", Json.arr (r.statement.params.map SqlValue.encodeJson).toArray)
   ]).compress,
   decodeExecResult⟩

def transactionMethod : PluginMethod TransactionRequest (List ExecResult) :=
  ⟨pluginId, "sqlite.transaction.v1",
   fun r => (Json.mkObj [
     ("schema", LakeportJson.toJson "lakeport.storage.sqlite.transaction/1"),
     ("handleId", LakeportJson.toJson r.handleId),
     ("statements", Json.arr (r.statements.map Statement.encodeJson).toArray)
   ]).compress,
   fun raw => do
     let j ← (Json.parse raw).toOption
     let arr ← (j.getObjValAs? (List Json) "results").toOption
     some (arr.map fun rj =>
       { changes := (rj.getObjValAs? Nat "changes").toOption.getD 0,
         lastInsertRowId := (rj.getObjValAs? Int "lastInsertRowId").toOption.getD 0 })⟩

def migrateMethod : PluginMethod MigrateRequest MigrateResult :=
  ⟨pluginId, "sqlite.migrate.v1",
   fun r =>
     let migJson := r.migrations.map fun m =>
       Json.mkObj [
         ("version", LakeportJson.toJson m.version),
         ("name", LakeportJson.toJson m.name),
         ("statements", LakeportJson.toJson m.statements)
       ]
     (Json.mkObj [
       ("schema", LakeportJson.toJson "lakeport.storage.sqlite.migrate/1"),
       ("handleId", LakeportJson.toJson r.handleId),
       ("migrations", Json.arr migJson.toArray)
     ]).compress,
   decodeMigrateResult⟩

def closeMethod : PluginMethod String Bool :=
  ⟨pluginId, "sqlite.close.v1",
   fun hid => (Json.mkObj [
     ("schema", LakeportJson.toJson "lakeport.storage.sqlite.close/1"),
     ("handleId", LakeportJson.toJson hid)
   ]).compress,
   fun s => if s == "1" || s == "true" then some true else some false⟩

end LakeportStorage.Sqlite
