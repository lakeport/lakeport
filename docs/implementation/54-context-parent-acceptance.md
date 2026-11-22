# Parent context-tooling acceptance and consumer correction

2026-11-10. Accept the bounded trusted-artifact export, exact-record/query and offline graph-rule-v1 integrity interface described in report31, with the corrected independent consumer below. This is parent integration acceptance after Fable's final5 review, owner final7 repairs and targeted parent checks. It is not a new independent review, kernel replay, activation-policy approval or successful AI authoring gate. The original cold premise-interpretation criterion remains failed.

## Preserved subjects and checks

Parent rehashed 147 final7 source, receipt, bundle-manifest and executable bindings with no mismatch. The exact final5 Fable review and final7 per-finding disposition were read against current Export/Bundle/Graph and consumer definitions. The consumer accepted the unchanged native Core bundle (1,866 files) and full fixture (433 files), and the existing fully resealed adversarial suite passed. Those observations remain historical final7 evidence.

Before editing, parent copied and hash-verified the complete 141-file source/receipt handoff under `experiments/context-parent-acceptance/historical/final7/`. Original producer executables, consumer binary, bundle bytes, receipts and cold input/answer were not overwritten. Current working-tree hashes are intentionally different for exactly three previously bound files: `examples/context-consumer/Main.lean`, `build.sh`, and `clarified_adversarial.py`.

## Two additional consumer defects

A new fully resealed record with a pinned unknown axiom classification was accepted by the package verifier and rejected by the consumer. The package stops expansion at the applied boundary. The consumer still added an `axiom_classification_unknown` frontier. The correction suppresses classification traversal at a boundary, matching the specified stop rule.

The existing synthetic unknown/stub positives also exposed a validation gap: they retained a complete axiom body while marking classification unknown/stub. The package rejects that combination; the consumer accepted it. The consumer now requires a complete axiom iff classification is genuine, and a missing body to have stub/unknown classification. The test harness constructs a valid unpinned bodyless fixture for unknown/stub positives and rejects the historical inconsistent complete-axiom fixture. No producer record or graph algorithm changed.

These findings do not invalidate pin-free native Core/full evidence. They do invalidate the old claim that those particular synthetic unknown/stub positives established agreement between the two validators. Historical test receipts are preserved, not silently rewritten.

## Corrected bytes and validation

The corrected production consumer source SHA-256 is `616e124c59b6fd2bcd5adf8cfbc88aa46708223fc5787b208801949afda3e59a`. Fresh production-source build, under the shared pure compile lock with Lean `-j1`:

```sh
flock /dev/shm/lakeport-pure-compile.lock env \
  LAKEPORT_CONTEXT_CONSUMER_BUILD=/dev/shm/lakeport-context-consumer-parent-final8 \
  bash examples/context-consumer/build.sh
```

Consumer SHA-256: `7274ae6306622d0e43b448e6dba75df45cbacad11e9665d508afabd63c44c94e`. Generated Main C SHA-256: `29cc1e1b2f5643c68739b716947553c602f4eba8abc791ef7b516266ba53d940`. The build output override preserves the old final7 executable. Tests can select a consumer with `LAKEPORT_CONTEXT_CONSUMER`.

On these exact production bytes:

- Both unchanged final7 native bundles pass, with exact environment identities checked.
- The repaired existing adversarial suite passes, including twelve resealed semantic forgeries, the additional inconsistent complete-axiom rejection, and valid bodyless unknown/stub positives.
- The new pinned unknown case passes and the historical complete-axiom unknown case rejects.
- Eight classification cases agree between package and consumer: pinned non-axiom records classified unknown/stub/not_axiom pass, genuine rejects; bodyless unknown/stub pass, genuine/not_axiom reject. This is sixteen validator executions, not sixteen independent properties.

`experiments/context-parent-acceptance/acceptance.json` binds production sources, generated C, executable, compiler, fixtures, commands and results. `production-results.json`, `production-adversarial.log` and `production-matrix/results.json` contain the final observations. The earlier isolated candidate tests are separate; its binary is not substituted for the production build. One runner setup failure passed a null request expectedEnv as a subprocess argument; it failed before that probe launched, was corrected to use manifest envID, and receives no semantic credit.

## Scope and next increment

The consumer remains a separately implemented parser/hash/graph verifier, but these parent corrections were informed by reading both implementations. Their agreement is differential evidence with common-mode risk, not independent export fidelity or a proof of the specification. Existing shared Lean JSON string decoding and compiler/runtime/OS trust remain. No fresh producer build, full observed loader inventory, sandbox, authenticated receipt or executed-call closure is claimed here.

Meaning completeness means graph rule v1, not kernel normalization/replay. Source correspondence and freshness remain unknown absent external evidence. Mutual-axiom disagreement fails without a bundle. Time/output budgets do not bound all ingestion work. External activation policy must still refuse missing prerequisites. Original final5/final7 failures and the failed cold premise interpretation remain unchanged.

The next usability increment is an exact-ID-bound diagnostic display of binders/applications/projections. It must retain the raw DAG and make omissions explicit. Any new cold exercise is a separately frozen task, never a rescue rerun of the failed criterion. This acceptance does not establish framework readiness, host/runtime conformance, HMR, target support or agent advantage.
