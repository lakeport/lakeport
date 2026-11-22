# Independent Lakeport context consumer

This tiny Lean executable reads only a published bundle and its sidecars. It imports `Lean.Data.Json.Parser` and `Init.System.IO`; it does not import Lakeport context code or Lean artifact loaders. SHA-256 comes from the installed `/usr/bin/sha256sum`, which is an explicit external tool dependency.

```
context-consumer verify --bundle B --expect LOWERCASE_ENV_ID
```

The bundle record wire is `{schema,name,statement,statementId,body,bodyId,declId,visibility,edges}`. Visibility has `run`, `moduleProvider`, `moduleSystem`, `loadedParts`, `bodyAvailable`, `axiomClassification`, `structuralExtras`. Edges have sorted unique `type`, `body`, `structural` Name arrays.

A dimension file has `schema`, `dimension`, `roots`, `records`, `frontier`, `boundaries`, `axioms`, `foreign`, `status`, `closureId`, `visitedNodes`, `traversedEdges`. The axiom set is an array only for a complete `axioms` or `proofAudit` closure; otherwise it is null. Foreign inventory is null outside `execution`. Its closure payload has exactly `ruleVersion`, `dimension`, `roots`, `records`, `frontier`, `boundaries`, with rule version `lakeport.context.graph.v1`. A frontier tuple has `from`, `kind`, `to`, `reason`, `depth`; a boundary has `name`, `artifactHash`, `statementId`. Status is `complete`, `completeModuloPinnedBoundary`, `incomplete`, `retrievalMissing`, or `boundedFailure` according to roots/frontier/boundaries.

The request sidecar stores raw request bytes, so its raw hash is checked without requiring canonical request formatting. All bundle JSON and other sidecars are canonical. The latest attempt-start ID must match the receipt; an intervening started or failed attempt invalidates an older success.

The verifier compares record files with the exact union of record sets independently reached in the requested dimensions. A pin binds its statement and provider part only when the graph admits that name; a cut before admission can leave the pin without a record or boundary. Pins may use any declared loaded provider part. If every requested dimension is complete or complete modulo a pin, every requested pin must have been applied somewhere. Node limits take precedence over depth limits for an unadmitted candidate. Unknown and stub axiom classification uses the incoming edge tuple in the frontier.

This verifies bundle integrity and declared closure only. It does not establish exporter fidelity to an imported environment, source freshness, authentication, kernel replay, or execution/runtime conformance. Activation is a separate explicit policy decision.

`Activation.lean` is a separate policy executable. It calls the verified consumer, requires an explicit `allowedAxioms` list of `{name,typeHash}` pairs, and refuses activation while source binding, freshness, execution coverage, kernel replay, currentness, or independent edge fidelity is unknown. Current native bundles retain unknown source binding, so this policy refuses activation. Its policy schema is `lakeport.context.activation-policy.v1`; each `typeHash` is raw SHA-256 of the canonical JSON bytes of the statement type expression.

The adversarial test driver accepts a known-good export and reseals selected mutations to distinguish structural rejection from a simple file-hash mismatch:

```
python3 adversarial.py --consumer BIN --bundle B --env ENV_ID
```

`clarified_adversarial.py` runs the native TinyPins final7 positives and resealed pin, record-union, status, execution, run-summary, and axiom-frontier mutations. It uses fixed task-local fixture paths under `/home/ubuntu/shm-offload-20261110`.

The verifier independently walks expression tables for direct type/body and intrinsic structural edges, derives a bounded graph frontier from present records, and checks string-table references. Reverse inductive-to-recursor edges for unseen records remain exporter-attested. It uses Lean's stock JSON parser for string decoding, with an independent canonical byte writer and duplicate-key scan; parser implementation independence is therefore partial. This does not change the trust limits above.

Run `./build.sh` from any working directory. It uses the pinned stock Lean 4.35 toolchain and writes all C and executable outputs to `/home/ubuntu/shm-offload-20261110/lakeport-context-consumer`. Source imports are limited to `Lean.Data.Json.Parser` and `Init.System.IO`. The current default `leanc` binary still contains Lean frontend helper symbols, so the source module boundary is the supported isolation claim; linked artifact-loader code exclusion is unpassed.

All child processes use `inheritEnv := false`; SHA uses an absolute `/usr/bin/sha256sum` path. Pass an absolute path for `--consumer` when invoking activation. SHA input uses Lean's secure temporary-file API, and no credential-bearing ambient environment is passed to child processes.
