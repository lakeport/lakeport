# Official SQLite-Wasm driver capability context

A controlled C-API reproduction on audit `78fdbabc` set the bundled driver's
`persistent`, `persistenceVerified`, WAL and worker option flags. `probe()` then
advertised persistence, WAL and worker execution, while `open("named-db")`
actually passed `:memory:` and default VFS `0` to `sqlite3_open_v2` on Node's main
thread. This used a C-API double, not a real SQLite engine or browser. The raw
control is retained at
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/storage-driver-capability-before.json`.

The adapter now requires a path resolver before configured persistence and WAL
can be declared. A persistent named database refuses memory/temporary filenames,
including recognized SQLite memory URI forms, before entering the C API.
Non-string and NUL-containing resolver results are refused. An explicitly
requested `:memory:` database remains available; a driver's persistence
capability does not require every database request to be persistent.

Worker option flags also require that the adapter actually runs in a browser
`WorkerGlobalScope`; unavailable or throwing realm checks downgrade the claim.
This does not add a worker transport or move calls off the main thread.
Downgrade reasons are included in the probe note.

The existing trust boundary remains explicit: configured nonvolatile filenames,
the default VFS, persistence and WAL verification are still caller-declared.
A nonempty path resolver does not prove OPFS use, and this adapter does not
select a new VFS or certify disk durability. Real browser OPFS must still verify
the actual VFS and persistence across fresh instances; worker execution must be
tested in an actual browser worker. Neither is claimed by the controlled tests.
No Lean contract, integer codec, native adapter or public wire schema changed.

SQLite's primary documentation distinguishes `:memory:`, memory URI filenames
and automatically deleted temporary databases opened with an empty filename.
[SQLite in-memory database documentation](https://www.sqlite.org/inmemorydb.html).

Five new controlled Node test groups pass, covering contradictory option flags,
volatile aliases, invalid paths, declared file configuration and worker-context
doubles. The existing web contract run passes 11 tests and explicitly skips the
real provider test (`wasmRealExecuted=false`, no emitted Lean fixture inputs).
Those results are not real SQLite/OPFS/worker acceptance. The guarded local
runner now includes the new tests; hosted real-provider and Lean cross-decode
re-execution remain required for promotion.
