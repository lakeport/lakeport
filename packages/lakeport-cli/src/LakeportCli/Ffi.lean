import Lean.Data.Json

namespace LakeportCli.Ffi

/-- Self-contained FIPS 180-4 SHA-256 of a `ByteArray` (64 lowercase hex chars). -/
@[extern "lp_sha256_bytes"]
opaque sha256Bytes (b : @& ByteArray) : String

/-- Self-contained FIPS 180-4 SHA-256 of a file on disk (64 lowercase hex chars),
    accelerated by a thread-safe stat-validated in-process cache (`dev`, `ino`, `size`,
    `nlink`, `mode`, `uid`, `gid`, `mtime_ns`, `ctime_ns` + racy-clean settle guard). -/
@[extern "lp_sha256_file"]
opaque sha256File (path : @& String) : IO String

/-- Canonical regular-file stat signature string (`dev:ino:size:nlink:mode:uid:gid:mtime_sec:mtime_nsec:ctime_sec:ctime_nsec`),
    or `""` if `path` does not exist or is not a regular file. -/
@[extern "lp_file_stat_sig_str"]
opaque fileStatSig (path : @& String) : IO String

/-- Number of stat-validated `sha256File` in-process cache hits. -/
@[extern "lp_sha256_cache_hits"]
opaque sha256CacheHits : IO UInt64

/-- Number of `sha256File` cache misses (full file SHA-256 computations). -/
@[extern "lp_sha256_cache_misses"]
opaque sha256CacheMisses : IO UInt64

/-- Clear the in-process stat-validated `sha256File` cache and reset hit/miss counters. -/
@[extern "lp_sha256_cache_clear"]
opaque sha256CacheClear : IO Unit

/-- Convenience SHA-256 of UTF-8 string bytes. -/
def sha256Str (s : String) : String :=
  sha256Bytes s.toUTF8

/-- Exact IEEE-754 single-precision `f32` round-trip (`double -> float -> double`),
    matching Python `struct.unpack('<f', struct.pack('<f', x))[0]`. -/
@[extern "lp_f32_round"]
opaque f32Round (x : Float) : Float

/-- Exact IEEE-754 little-endian 32-bit pattern of `(float)x`. -/
@[extern "lp_f32_to_bits"]
opaque f32ToBits (x : Float) : UInt32

/-- Decode IEEE-754 little-endian 32-bit pattern to `Float`. -/
@[extern "lp_bits_to_f32"]
opaque bitsToF32 (bits : UInt32) : Float

/-- Modification time in nanoseconds (`st_mtim`), or `0` if file does not exist. -/
@[extern "lp_file_mtime_ns"]
opaque fileMtimeNs (path : @& String) : IO UInt64

/-- `true` iff `lstat(path)` is a symbolic link (`S_ISLNK`). -/
@[extern "lp_is_symlink"]
opaque isSymlink (path : @& String) : IO Bool

/-- Target string of symbolic link `readlink(path)`. -/
@[extern "lp_readlink"]
opaque readLink (path : @& String) : IO String

/-- Free disk bytes (`f_bavail * f_frsize`) for filesystem containing `path`. -/
@[extern "lp_disk_free_bytes"]
opaque diskFreeBytes (path : @& String) : IO UInt64

/-- Current UTC timestamp in ISO-8601 format (`YYYY-MM-DDTHH:MM:SS.ffffff+00:00`). -/
@[extern "lp_utc_iso8601"]
opaque utcIso8601 : IO String

/-- Monotonic clock milliseconds (`CLOCK_MONOTONIC`). -/
@[extern "lp_now_ms"]
opaque nowMs : IO UInt64

/-- Inspect a ZIP/APK central directory + local headers; returns JSON array of
    `{name, compressType, compSize, uncompSize, crc32, headerOffset, dataOffset}`. -/
@[extern "lp_zip_read_entries"]
opaque zipReadEntriesJson (apkPath : @& String) : IO String

/-- Extract and CRC32-verify a single entry from a ZIP/APK (`STORED` or `DEFLATED`). -/
@[extern "lp_zip_extract_entry"]
opaque zipExtractEntry (apkPath : @& String) (entryName : @& String) : IO ByteArray

/-- Build an APK/ZIP by copying `baseApkPath` entries and adding/overriding `extraSpec`
    (newline-separated `"<STORE|DEFLATE>\t<entryName>\t<diskPath>"`). -/
@[extern "lp_zip_build_apk"]
opaque zipBuildApkRaw (baseApkPath : @& String) (outApkPath : @& String) (extraSpec : @& String) : IO Unit

structure ZipEntryInfo where
  name : String
  compressType : Nat   -- 0 = ZIP_STORED, 8 = ZIP_DEFLATED
  compSize : Nat
  uncompSize : Nat
  crc32 : Nat
  headerOffset : Nat
  dataOffset : Nat
  deriving Repr, Inhabited, BEq

/-- Build an APK from `baseApk` plus `(entryName, diskFilePath, deflate?)` additions. -/
def zipBuildApk (baseApk : System.FilePath) (outApk : System.FilePath)
    (extras : Array (String × System.FilePath × Bool)) : IO Unit := do
  let lines := extras.map fun (ename, fpath, deflate) =>
    let mode := if deflate then "DEFLATE" else "STORE"
    s!"{mode}\t{ename}\t{fpath}"
  let spec := "\n".intercalate lines.toList
  zipBuildApkRaw baseApk.toString outApk.toString spec

/-- Parse `zipReadEntriesJson` into structured `ZipEntryInfo` records. -/
def zipReadEntries (apkPath : System.FilePath) : IO (Array ZipEntryInfo) := do
  let raw ← zipReadEntriesJson apkPath.toString
  match Lean.Json.parse raw with
  | .error e => throw <| IO.userError s!"zipReadEntries JSON parse error: {e}"
  | .ok (.arr items) =>
    let mut out := #[]
    for j in items do
      let getNat (k : String) : IO Nat :=
        match j.getObjValAs? Nat k with
        | .ok n => pure n
        | .error e => throw <| IO.userError s!"zipReadEntries field {k}: {e}"
      let getStr (k : String) : IO String :=
        match j.getObjValAs? String k with
        | .ok s => pure s
        | .error e => throw <| IO.userError s!"zipReadEntries field {k}: {e}"
      out := out.push {
        name := (← getStr "name")
        compressType := (← getNat "compressType")
        compSize := (← getNat "compSize")
        uncompSize := (← getNat "uncompSize")
        crc32 := (← getNat "crc32")
        headerOffset := (← getNat "headerOffset")
        dataOffset := (← getNat "dataOffset")
      }
    pure out
  | .ok _ => throw <| IO.userError "zipReadEntries expected JSON array"

/-- POSIX TCP IPv4 HTTP/1.1 static + SPA server with optional `/__lakeport_hmr` SSE endpoint.
    Calls `onPoll ()` every `pollMs` milliseconds; if `onPoll` returns `"__STOP__"`, exits cleanly;
    if `onPoll` returns non-empty newline-delimited JSON strings, broadcasts each as `data: <line>\n\n`. -/
@[extern "lp_hmr_dev_serve"]
opaque hmrDevServe (rootDir : @& String) (bindHost : @& String) (port : UInt32)
    (enableHmr : UInt8) (pollMs : UInt32) (readyPortFile : @& String)
    (onPoll : Unit → IO String) : IO Unit

/-- Extended POSIX TCP IPv4 HTTP/1.1 dev server with `/__lakeport_hmr` SSE, bound-port callback,
    active SSE client count passed to `onPoll`, and `/_lakeport/*` HTTP handler callback (`onHttp`). -/
@[extern "lp_dev_serve_ext"]
opaque devServeExt (rootDir : @& String) (bindHost : @& String) (port : UInt32)
    (enableHmr : UInt8) (enableMcp : UInt8) (pollMs : UInt32) (readyPortFile : @& String)
    (onBound : String → IO Unit)
    (onPoll : String → IO String)
    (onHttp : String → IO String) : IO Unit

/-- `true` iff POSIX process `pid` currently exists (`kill(pid, 0) == 0 || errno == EPERM`). -/
@[extern "lp_pid_alive"]
opaque pidAlive (pid : UInt32) : IO Bool

/-- Current process ID. -/
@[extern "lp_getpid"]
opaque getPid : IO UInt32

/-- Process existence probe: `0` = verified dead (`ESRCH`), `1` = alive, `2` = unknown / `EPERM`. -/
@[extern "lp_pid_status"]
opaque pidStatus (pid : UInt32) : IO UInt8

/-- Process start-time token (`"OK:<start_time>"`, `"DEAD"`, or `"UNKNOWN"`). -/
@[extern "lp_proc_start_time"]
opaque procStartTime (pid : UInt32) : IO String

/-- Best-effort process command line (single line), or `""` if unreadable. -/
@[extern "lp_proc_cmdline"]
opaque procCmdline (pid : UInt32) : IO String

/-- Best-effort `flock` holder description (`"<pid> <cmdline>"`) from `/proc/locks`, or `""`. -/
@[extern "lp_flock_holder_info"]
opaque flockHolderInfo (path : @& String) : IO String

/-- `true` if the dev server signal handler (`SIGINT`/`SIGTERM`) has requested shutdown. -/
@[extern "lp_dev_stop_requested"]
opaque devStopRequested : IO Bool

/-- Set process-wide C-level compile cancellation flag. -/
@[extern "lp_compile_cancel_request"]
opaque compileCancelRequest : IO Unit

/-- Clear process-wide C-level compile cancellation flag (and stale dev stop flag). -/
@[extern "lp_compile_cancel_clear"]
opaque compileCancelClear : IO Unit

/-- `true` if C-level compile cancellation or dev-server stop has been requested. -/
@[extern "lp_compile_cancel_requested"]
opaque compileCancelRequested : IO Bool

/-- Allocate a per-call C-level cancel token for isolated cancellable process-group tests. -/
@[extern "lp_cancel_token_new"]
opaque cancelTokenNew : IO UInt64

/-- Mark a per-call C-level cancel token cancelled. -/
@[extern "lp_cancel_token_cancel"]
opaque cancelTokenCancel (token : UInt64) : IO Unit

/-- Check whether `token` or global compile/dev cancellation is active. -/
@[extern "lp_cancel_token_is_cancelled"]
opaque cancelTokenIsCancelled (token : UInt64) : IO Bool

/-- Release a per-call C-level cancel token slot. -/
@[extern "lp_cancel_token_free"]
opaque cancelTokenFree (token : UInt64) : IO Unit

/-- Run a command in an owned, cancellable POSIX process group (`setpgid(0, 0)`).
    Returns `#[exitCode, stdout, stderr, cancelledFlag, timedOutFlag]`. -/
@[extern "lp_run_cancellable_pgroup"]
opaque runCancellablePgroup (cmd : @& String) (args : @& Array String)
    (cwd : @& String) (envKv : @& Array String)
    (inheritEnv : UInt8) (timeoutMs : UInt32) (graceMs : UInt32) (cancelToken : UInt64) :
    IO (Array String)

/-- Process-group liveness probe: `0` = verified empty (`ESRCH`), `1` = live member, `2` = unknown (`EPERM`). -/
@[extern "lp_pgid_status"]
opaque pgidStatus (pgid : UInt32) : IO UInt8

/-- Open an ordered pair of compile lock files in-process (`FD_CLOEXEC` in parent, cleared in compiler children). -/
@[extern "lp_flock_open_pair"]
opaque flockOpenPair (lock0 : @& String) (lock1 : @& String) : IO UInt64

/-- Non-blocking `flock(fd, LOCK_EX | LOCK_NB)` on `which` (`0` or `1`): `1` = acquired, `0` = busy, `2` = error. -/
@[extern "lp_flock_try_lock"]
opaque flockTryLock (handle : UInt64) (which : UInt8) : IO UInt8

/-- Close parent's lock FDs without `LOCK_UN` so inherited child FDs keep locks held until descendants exit. -/
@[extern "lp_flock_close_pair"]
opaque flockClosePair (handle : UInt64) : IO Unit

/-- Register active held lockdirs so spawned compiler PGIDs are durably published in their `owner` files. -/
@[extern "lp_lockdir_hold_register"]
opaque lockdirHoldRegister (ld0 : @& String) (ld1 : @& String) (pid : UInt32)
    (startTime : @& String) (tok0 : @& String) (tok1 : @& String) (cmd : @& String) : IO UInt64

/-- Unregister an active held lockdir pair before release. -/
@[extern "lp_lockdir_hold_unregister"]
opaque lockdirHoldUnregister (handle : UInt64) : IO Unit

/-- `true` iff an undrained process group poisoned this flock hold (FDs must stay leaked). -/
@[extern "lp_flock_hold_is_retained"]
opaque flockHoldIsRetained (handle : UInt64) : IO Bool

/-- `true` iff an undrained process group poisoned this lockdir hold (must NOT unregister/remove). -/
@[extern "lp_lockdir_hold_is_retained"]
opaque lockdirHoldIsRetained (handle : UInt64) : IO Bool

/-- Test-only deterministic fault injection for lockdir owner publication and group-drain probes. -/
@[extern "lp_test_set_lock_faults"]
opaque testSetLockFaults (failOwnerPublish : UInt8) (failGroupDrain : UInt8) : IO Unit

/-- Spawn a process-group-isolated single-deadline `flock` holder for `(lock0, lock1)`. -/
@[extern "lp_lock_holder_spawn"]
opaque lockHolderSpawn (flockBin : @& String) (timeoutBin : @& String)
    (lock0 : @& String) (lock1 : @& String) (waitSec : UInt32) (holdSec : UInt32) : IO UInt64

/-- PID / process-group ID of an active flock holder handle, or `0` if inactive. -/
@[extern "lp_lock_holder_pid"]
opaque lockHolderPid (handle : UInt64) : IO UInt32

/-- Non-blocking poll (up to `pollMs`): `0` = waiting, `1` = held, `2` = timeout (exit 75), `3` = helper error. -/
@[extern "lp_lock_holder_poll"]
opaque lockHolderPoll (handle : UInt64) (pollMs : UInt32) : IO UInt8

/-- Gracefully release and reap a flock holder and its process group. -/
@[extern "lp_lock_holder_release"]
opaque lockHolderRelease (handle : UInt64) : IO Unit

/-- Immediately kill and reap a flock holder and its entire process group (zero orphans). -/
@[extern "lp_lock_holder_kill"]
opaque lockHolderKill (handle : UInt64) : IO Unit

/-- Low-level non-blocking IPv4 HTTP/1.1 client returning JSON `{status, headers, body}`. -/
@[extern "lp_http_request_raw"]
opaque httpRequestRaw (host : @& String) (port : UInt32) (method : @& String)
    (path : @& String) (extraHeaders : @& String) (body : @& String) (timeoutMs : UInt32) : IO String

structure HttpResponse where
  status : Nat
  headers : String
  body : String
  deriving Repr, Inhabited

/-- Perform an HTTP/1.1 request to a local IPv4 server with `timeoutMs` deadline. -/
def httpRequest (host : String) (port : UInt32) (method : String) (path : String)
    (extraHeaders : String := "") (body : String := "") (timeoutMs : UInt32 := 5000) : IO HttpResponse := do
  let raw ← httpRequestRaw host port method path extraHeaders body timeoutMs
  match Lean.Json.parse raw with
  | .error e => throw <| IO.userError s!"httpRequest JSON decode failed: {e}"
  | .ok j =>
    let st ← match j.getObjValAs? Nat "status" with
      | .ok n => pure n
      | .error e => throw <| IO.userError s!"httpRequest status decode failed: {e}"
    let hdrs := (j.getObjValAs? String "headers").toOption.getD ""
    let bdy := (j.getObjValAs? String "body").toOption.getD ""
    pure { status := st, headers := hdrs, body := bdy }

/-- POSIX TCP IPv4 HTTP/1.1 static + SPA server without HMR. -/
@[extern "lp_http_serve"]
opaque httpServe (rootDir : @& String) (bindHost : @& String) (port : UInt32) : IO Unit

/-- Deterministic level-9 gzip compression (`mtime=0`, no filename) via linked zlib. -/
@[extern "lp_gzip_file"]
opaque gzipFile (srcPath : @& String) (dstPath : @& String) : IO Unit

end LakeportCli.Ffi
