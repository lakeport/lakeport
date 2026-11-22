# Independent contract display consumer

`bash examples/context-display-consumer/build.sh` builds a separate native Lean
executable in `/dev/shm/lakeport-display-consumer` (override via
`LAKEPORT_DISPLAY_CONSUMER_BUILD`). Each Lean invocation holds the shared lock
and uses `-j1`. The explicit link manifest is Bundle, Graph, Record, Codec, Canon,
and accepted minimal startup; no producer display module is imported.

```
context-display-consumer derive --bundle B --request Q
context-display-consumer check --bundle B --request Q --response R
```

Production loads/gates the exact accepted bundle, attempt sidecars and stored
export request. It independently derives occurrence paths, scoped binder
identities, application prefix annotations, telescope, every text byte, visits,
partial status, reservation admission and the whole response. Check requires
canonical raw response bytes and exact byte equality. Complete views erase back
to every original source row, decode/re-intern with accepted Codec, and rebuild
the original statement hash. No display identity or activation permission exists.

`fixture --source S [--occurrences N --outputBytes N]` is an explicitly synthetic
engineering mode. S is a statement object; accepted Codec validates its type.
Its internal fixture identities are placeholders and never bundle evidence.
It emits only a view. Fixture tests do not establish bundle or record integrity.

Shared trust: accepted Bundle (including Graph/Record validation), Codec exact
DAG decoding and reinterning, Canon strict parsing/serialization/hash, Lean
compiler/runtime, native libraries and OS. Rendering was independently written
from SPEC; producer View/Main rendering/checker source was not read. Parent
schema/counsel and producer-authored literal goldens create common-mode risk.
Differential agreement is not independent export fidelity, a proof of semantics,
kernel replay, current artifact/source correspondence, freshness or M7 acceptance.
All such response fields remain unknown/notPerformed.

Admission implements the specified conservative response-envelope/levels and
per-occurrence reservation, with bottom-up direct-app heights (including every
prefix annotation/path cost), actual inherited binder Name bytes, occurrence
limits and final exact response cap. It bounds display expansion only: bundle
input, JSON parsing/string decoding, and source-table scans remain outside this
bound. It does not promise a maximal complete view for a cap.

Run `python3 examples/context-display-consumer/test.py`. Tests compare real Core
canonical full response bytes; frozen producer fixture views are compared as
structural JSON because their writer used noncanonical short newline escapes.
Frozen literals are additional evidence, not independently invented goldens.
Own distinguishing fixtures cover a 100-step application chain, long escaped
Name, repeated bvar node at different scopes, zero/exact occurrence and zero/low
byte budgets. Canonical authority mutation and noncanonical response bytes reject.
`python3 examples/context-display-consumer/mutation_test.py` additionally checks
four canonical structural forgeries against the actual Core response (binder
level, application child order, dropped application step, dropped universes).

Preserved development failures: first Lean builds exposed record-layout,
Inhabited, and monadic-branch syntax errors; these were fixed before validation.
The first independently generated long-spine fixture put a nat row before the
head constant, contrary to canonical traversal order, and accepted Codec rejected
it (`noncanonical DAG`). The generator was corrected. No semantic credit is
claimed for that rejected fixture. Initial raw producer synthetic-view comparison
failed on `\\n` versus Canon `\\u000a`; its parsed structures/text matched, and
production checks continue to reject noncanonical raw bytes.
