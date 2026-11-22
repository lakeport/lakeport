# Neutral data codec primitive checkpoint: parent acceptance

2026-11-10. Accepted only for the concrete pure primitives and signature/data types in report70. This does not freeze or implement the full proposed grammar, CommandBytes, Session2, or any target runtime.

The owner receipt is `87a6b68e3fae3227f655b5957f0e2ea387047b00c209528eb4a00acce0694a98`. Parent independently verified 10,964 source, dependency, tool, artifact and log bindings before and after an isolated rebuild. Frozen Basic was rebuilt from source; accepted Signals dependencies were copied from explicitly bound artifacts. Stock artifacts remain a trusted pinned boundary, not fresh kernel replay of the toolchain.

The parent rebuilt Basic, Prim and Signatures and reproduced all 33 exact required axiom closures and all 60 frozen byte/error checks. Six additional equalities reduced by `rfl`: maximal-u32 prefix with retained suffix, empty canonical zero, longer noncanonical magnitude, leading FEFF followed by NUL, zero-width zero success, and zero-width nonzero rejection. There was no production change or added axiom.

The first parent attempt passed the rebuild, 33 audits and 60 checks, but its additional tests used `decide` on Except equality without a Decidable instance. That setup failure is preserved under `experiments/data-codec-parent/historical/except-decidable-harness`; the identical six propositions then passed with direct kernel reduction. It receives no semantic-failure credit.

Parent inspected the implementation proofs, dependency preparation, and tightened checker. Required audit subjects and closures are literal, duplicates reject, and each executable mutant has an unchanged derivative with exactly the same proof omissions. Parent verified those exact source relationships and retained logs: all unchanged derivatives pass60; endian/noncanonical/UTF8 mutants fail4/4/7 frozen expectations. Their artifacts and logs were rebound, not independently re-executed. Full-source named proof failures remain distinct from executable mutant observations.

Evidence is in `experiments/data-codec-parent/check.py`, `result.json`, `verified-inputs.json` and `acceptance.json`. The isolated fresh build and logs are archived as `parent-build.tar.gz`, SHA256 `b949d37f1d0918f3b998aea59f37aede88a930a916d703c43bee01eb710f5c19`.

## Boundary and next work

Both u32 prefix directions use actual frozen Basic primitives. The magnitude converse is proved for canonical bytes using actual natLE; strict UTF8 laws use pinned String/ByteArray representations. Cursor tracks exact consumption. No inverse is supplied as an assumed law field.

Raw magnitude and UTF8 parsers are uncapped. The magnitude guard computes a power before constructing output; neither bounded guard work nor stack/heap safety follows. Next implementation must add actual length-prefixed parsing and encoder admission before full buffer construction, then Code/Term/Payload grammar and exact EOF/cap/error behavior under handoff69. Freeze literal tag/field-order vectors before evaluating the full codec. Existing accepted Prim bytes and this checkpoint must be preserved before refinements.

The prior checker success is source-bound, not a permanent latest-status promise. Future failed runs must keep old receipts explicitly historical. Compiled C/Wasm/native conformance, deployment depth measurements, command-schema validation, held/Presented bytes and dual-buffer publication all remain open.
