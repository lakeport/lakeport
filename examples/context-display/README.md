# Exact contract display producer

This offline Lean package adds a statement-type-only structural diagnostic over
an already validated context bundle. It retains exact environment, export,
record and statement identities. Display is not activation evidence.

Read `../../packages/lakeport-context-display/SPEC.md` for the frozen wire/text
format and conservative occurrence/output-byte accounting. Names are exactJSON;
text is explicitly notLeanSyntax. Every direct application argument and universe
reference remains visible. Bound-variable identities are occurrence scoped.

Build from the existing stock 4.35 toolchain and accepted final7 objects:

```sh
bash packages/lakeport-context-display/build.sh
python3 examples/context-display/check.py
python3 examples/context-display/integration.py
/dev/shm/lakeport-context-display/bin/context-display display \
  --bundle /dev/shm/lakeport-context-import/oracle/core-bundle-final7 \
  --request examples/context-display/receipts/core-request.json
```

Every Lean compiler invocation in build.sh uses the shared compile flock and
`-j1`. No upstream compilation or download occurs. The build uses task-local
output and a symlink to read-only accepted context oleans; offline native linking
reuses accepted context objects and minimal runtime startup. This is a dependency
receipt, not a fresh build of those accepted sources.

`goldens.json` was written before any renderer execution, from the preserved exact
DAG and hand-authored source shapes. The old theorem is solely an engineering
regression; the original cold answer/assessment remain failed and untouched.
`check.py` tests the producer/local correspondence checker; it is not a separate
consumer. `integration.py` reads the unchanged native Core bundle and tests exact
IDs, omission status, missing retrieval and failure gates. It never exports or
changes the bundle or sidecars.

The proof boundary is narrow: kernel-checked equality lemmas plus an executable
structural checker and existing unsafe codec validation/reinterning. There is no
whole-renderer refinement proof, independent export-fidelity proof, kernel replay,
source-currentness receipt, activation approval or agent-advantage claim.
