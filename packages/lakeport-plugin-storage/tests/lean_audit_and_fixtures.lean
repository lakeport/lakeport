/-
  Lakeport Storage Plugin — Lean Axiom Audit, Wire Fixture Emitter & Cross-Host Real-SQLite Decoder

  1. Prints axioms for every theorem in `LakeportStorage.Sqlite` (checked by `run_all.sh` to allow
     ONLY `propext`, `Classical.choice`, `Quot.sound` — zero `sorryAx`, `Lean.ofReduceBool`, etc.).
  2. Emits canonical Lean-encoded JSON wire fixtures (`FIXTURE_QV1_SAFE53`, `FIXTURE_QV1_NATIVE_INT64`,
     `FIXTURE_QV2`, `FIXTURE_TXV2`) consumed by Web/Linux/Apple/Windows test harnesses.
  3. Optionally reads a fixture output file (`HOST_OUTPUTS_PATH`) produced by real SQLite adapters
     (Linux `libsqlite3.so.0`, Web `@sqlite.org/sqlite-wasm`, Apple `libsqlite3`, Windows `winsqlite3.dll`)
     and decodes every raw JSON output through `LakeportStorage.Sqlite`'s actual checked decoders,
     asserting exact lossless values.
-/
import LakeportStorage
import LakeportJson

open LakeportStorage.Sqlite
open LakeportJson

-- 1. Exhaustive `#print axioms` audit for every theorem in `LakeportStorage.Sqlite`
#print axioms jsSafeInt_implies_sqliteInt64
#print axioms WireVersion.supportsInt_implies_int64
#print axioms V1IntDomain.supportsInt_implies_int64
#print axioms parseCanonicalInt64_in_bounds
#print axioms formatCanonicalInt64_in_bounds
#print axioms parseCanonicalInt64_formatCanonicalInt64
#print axioms SqlValue.encodeJsonChecked_requires_valid
#print axioms SqlValue.encodeJsonCheckedV1Domain_requires_valid
#print axioms SqlValue.decodeJsonChecked_in_bounds
#print axioms SqlValue.decodeJsonCheckedV1Domain_in_bounds
#print axioms SqlValue.decodeJsonChecked_encodeJsonChecked
#print axioms SqlValue.decodeJsonCheckedV1Domain_encodeJsonCheckedV1Domain
#print axioms db_name_accepts_memory
#print axioms db_name_accepts_app_db
#print axioms db_name_rejects_traversal
#print axioms db_name_rejects_slash
#print axioms db_name_rejects_backslash
#print axioms db_name_rejects_empty
#print axioms db_name_rejects_dot
#print axioms valid_migrations_ordered
#print axioms valid_migrations_rejects_duplicate
#print axioms valid_migrations_rejects_zero
#print axioms valid_migrations_rejects_overflow_version
#print axioms pending_skips_applied
#print axioms unnegotiated_open_rejects
#print axioms invalid_db_name_rejects
#print axioms encodeSqlValueListChecked_requires_all_valid
#print axioms queryChecked_requires_admitted_cap_and_statement
#print axioms execChecked_requires_admitted_cap_and_statement
#print axioms encodeStatementListChecked_requires_all_valid
#print axioms transactionChecked_requires_admitted_statements
#print axioms unnegotiated_v2_query_rejects
#print axioms witness_v1_accepts_safe_max_and_min
#print axioms witness_v2_accepts_2p53_plus_1_and_int64_bounds
#print axioms witness_v2_query_and_exec_admitted
#print axioms decodeCapabilityObj_unavailable_sanitizes
#print axioms decodeCapabilityObj_wal_requires_persistent
#print axioms decodeCapabilityObj_v1IntDomain_requires_exactInt64
#print axioms migrateChecked_requires_admitted_cap_and_valid_migrations
#print axioms invokeOpenChecked_requires_admitted
#print axioms invokeQueryChecked_requires_admitted
#print axioms invokeExecChecked_requires_admitted
#print axioms invokeTransactionChecked_requires_admitted
#print axioms invokeMigrateChecked_requires_admitted
#print axioms witness_v2_decode_exact_int64_query_and_exec
#print axioms witness_v1_decode_safe_query_and_exec
#print axioms witness_v1_native_int64_domain_roundtrips_and_rejects_overflow
#print axioms negative_v1_rejects_2p53_and_2p53_plus_1
#print axioms negative_v2_rejects_int64_overflow
#print axioms negative_encodeJsonV2_never_truncates_large_overflow
#print axioms negative_malformed_canonical_decimals_rejected
#print axioms negative_tag_and_wire_mismatch_rejected
#print axioms negative_base64_canonical_padding_and_duplicate_keys_rejected
#print axioms negative_unavailable_capability_forces_false_flags
#print axioms negative_transaction_rejects_any_bad_statement

namespace AuditRunner

private def real3_5 : LakeportJson.JsonNumber :=
  { mantissa := 35, exponent := 1 }

private def nativeCap : Capability := {
  available := true
  backend := "audit"
  sqliteVersion := "3.45.1"
  walSupported := true
  persistent := true
  asyncWorker := true
  exactInt64 := true
  v1IntDomain := .int64
  supportedWireVersions := [1, 2]
  capabilityProvenance := "native_verified"
}

private def webCap : Capability := {
  available := true
  backend := "web"
  sqliteVersion := "3.54.1"
  walSupported := false
  persistent := false
  asyncWorker := false
  exactInt64 := true
  v1IntDomain := .safe53
  supportedWireVersions := [1, 2]
  capabilityProvenance := "driver_declared"
}

private def emitFixtures : IO Unit := do
  let qv1Safe : QueryRequest := {
    handleId := "H1"
    statement := {
      sql := "SELECT ?, ?, ?, ?"
      params := [.integer jsSafeIntMax, .integer jsSafeIntMin, .text "safe53", .null]
    }
  }
  let qv1Native : QueryRequest := {
    handleId := "H1"
    statement := {
      sql := "SELECT ?, ?, ?, ?, ?"
      params := [.integer jsSafeIntMax, .integer (jsSafeIntMax + 1), .integer (jsSafeIntMax + 2),
                 .integer sqliteInt64Min, .integer sqliteInt64Max]
    }
  }
  let qv2 : QueryRequest := {
    handleId := "H1"
    statement := {
      sql := "SELECT ?, ?, ?, ?, ?, ?, ?, ?, ?"
      params := [
        .integer jsSafeIntMax,
        .integer (jsSafeIntMax + 1),
        .integer (jsSafeIntMax + 2),
        .integer sqliteInt64Min,
        .integer sqliteInt64Max,
        .text "hello",
        .blob "AQID",
        .real real3_5,
        .null
      ]
    }
  }
  let txv2 : TransactionRequest := {
    handleId := "H1"
    statements := [
      { sql := "CREATE TABLE IF NOT EXISTS t_lean(id INTEGER PRIMARY KEY, val INTEGER)", params := [] },
      { sql := "INSERT INTO t_lean(id, val) VALUES (?, ?)",
        params := [.integer sqliteInt64Max, .integer (jsSafeIntMax + 2)] }
    ]
  }
  match queryChecked .v1 webCap qv1Safe with
  | .ok payload => IO.println s!"FIXTURE_QV1_SAFE53={payload}"
  | .error e => throw <| IO.userError s!"FIXTURE_QV1_SAFE53 failed: {repr e}"
  match queryCheckedV1ForCap nativeCap qv1Native with
  | .ok payload => IO.println s!"FIXTURE_QV1_NATIVE_INT64={payload}"
  | .error e => throw <| IO.userError s!"FIXTURE_QV1_NATIVE_INT64 failed: {repr e}"
  match queryChecked .v2 webCap qv2 with
  | .ok payload => IO.println s!"FIXTURE_QV2={payload}"
  | .error e => throw <| IO.userError s!"FIXTURE_QV2 failed: {repr e}"
  match transactionChecked .v2 webCap txv2 with
  | .ok payload => IO.println s!"FIXTURE_TXV2={payload}"
  | .error e => throw <| IO.userError s!"FIXTURE_TXV2 failed: {repr e}"

private def expectEq [BEq α] [Repr α] (label : String) (actual expected : α) : IO Unit := do
  if actual != expected then
    throw <| IO.userError s!"{label} mismatch: actual={repr actual} expected={repr expected}"

private def verifyHostOutputs (path : System.FilePath) : IO Unit := do
  let content ← IO.FS.readFile path
  let mut checkedCount : Nat := 0
  let mut capOpt : Option Capability := none
  for rawLine in content.splitOn "\n" do
    let line := rawLine.trimAscii.toString
    if line.isEmpty then continue
    if let some rest := line.dropPrefix? "CAP_V2=" then
      let jsonStr := rest.toString
      match decodeCapabilityV2 jsonStr with
      | none => throw <| IO.userError s!"CAP_V2 decode failed: {jsonStr}"
      | some cap =>
        if !cap.available || !cap.exactInt64 then
          throw <| IO.userError s!"CAP_V2 not available/exactInt64: {repr cap}"
        capOpt := some cap
        checkedCount := checkedCount + 1
        IO.println s!"LEAN_DECODED_CAP_OK backend={cap.backend} ver={cap.sqliteVersion} v1Domain={repr cap.v1IntDomain}"
    else if let some rest := line.dropPrefix? "REAL_SQLITE_QV2=" then
      let jsonStr := rest.toString
      match decodeQueryResultFor .v2 jsonStr with
      | none => throw <| IO.userError s!"REAL_SQLITE_QV2 decode failed: {jsonStr}"
      | some qr =>
        let expectedRow : List SqlValue := [
          .integer jsSafeIntMax,
          .integer (jsSafeIntMax + 1),
          .integer (jsSafeIntMax + 2),
          .integer sqliteInt64Min,
          .integer sqliteInt64Max,
          .text "hello",
          .blob "AQID",
          .real real3_5,
          .null
        ]
        expectEq "REAL_SQLITE_QV2.rows" qr.rows [expectedRow]
        checkedCount := checkedCount + 1
        IO.println "LEAN_DECODED_REAL_SQLITE_QV2_EXACT_MATCH"
    else if let some rest := line.dropPrefix? "REAL_SQLITE_QV1_NATIVE=" then
      let jsonStr := rest.toString
      let cap := capOpt.getD nativeCap
      match decodeQueryResultForCap .v1 cap jsonStr with
      | none => throw <| IO.userError s!"REAL_SQLITE_QV1_NATIVE decode failed: {jsonStr}"
      | some qr =>
        let expectedRow : List SqlValue := [
          .integer jsSafeIntMax,
          .integer (jsSafeIntMax + 1),
          .integer (jsSafeIntMax + 2),
          .integer sqliteInt64Min,
          .integer sqliteInt64Max
        ]
        expectEq "REAL_SQLITE_QV1_NATIVE.rows" qr.rows [expectedRow]
        checkedCount := checkedCount + 1
        IO.println "LEAN_DECODED_REAL_SQLITE_QV1_NATIVE_EXACT_MATCH"
    else if let some rest := line.dropPrefix? "REAL_SQLITE_TXV2=" then
      let jsonStr := rest.toString
      match decodeTransactionResultFor .v2 jsonStr with
      | none => throw <| IO.userError s!"REAL_SQLITE_TXV2 decode failed: {jsonStr}"
      | some results =>
        let expected : List ExecResult := [
          { changes := 0, lastInsertRowId := 0 },
          { changes := 1, lastInsertRowId := sqliteInt64Max }
        ]
        expectEq "REAL_SQLITE_TXV2.results" results expected
        checkedCount := checkedCount + 1
        IO.println "LEAN_DECODED_REAL_SQLITE_TXV2_EXACT_MATCH"
    else if let some rest := line.dropPrefix? "REAL_SQLITE_MIGV2=" then
      let jsonStr := rest.toString
      match decodeMigrateResult jsonStr with
      | none => throw <| IO.userError s!"REAL_SQLITE_MIGV2 decode failed: {jsonStr}"
      | some mr =>
        expectEq "REAL_SQLITE_MIGV2.previousVersion" mr.previousVersion 0
        expectEq "REAL_SQLITE_MIGV2.currentVersion" mr.currentVersion 2
        expectEq "REAL_SQLITE_MIGV2.appliedVersions" mr.appliedVersions [1, 2]
        checkedCount := checkedCount + 1
        IO.println "LEAN_DECODED_REAL_SQLITE_MIGV2_EXACT_MATCH"
  if checkedCount == 0 then
    throw <| IO.userError s!"No recognized host output lines found in {path}"
  IO.println s!"LEAN_HOST_DECODE_SUMMARY count={checkedCount} file={path}"

end AuditRunner

def main (args : List String) : IO Unit := do
  match args with
  | ["--emit-fixtures"] => AuditRunner.emitFixtures
  | ["--verify-outputs", path] => AuditRunner.verifyHostOutputs path
  | _ =>
    AuditRunner.emitFixtures
    IO.println "LEAN_AUDIT_FIXTURES_OK"
