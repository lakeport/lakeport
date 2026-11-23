# Initializer pure component acceptance

**Pure component PASS; production initializer/CLI admission remains blocked.**
The three total Lean modules and the durable
[pure test](../../packages/lakeport-cli/tests/init_semantic_pure_test.lean) now
typecheck under pinned Lean 4.35.0 with `-j1 -DwarningAsError=true`.
They are not registered in `build.sh` or wired into the running CLI by this change.

## Repair and preserved statements

The [preceding wave](initializer-pure-final-repair-wave.md) repaired Spec but
timed out in Parser. The parent separates helper-depth recursion from line-list
recursion through a private callback, retaining the classification branches and
error strings. A private core parses the translation unit; the public executed
boundary stamps parser identity directly. The existing rejection and version
theorem statements remain unchanged.

Planner fixes address constructor-case proofs, explicit `find?` predicates,
product/let reduction and unused simplifier arguments. Four erased equality-law
instances establish the laws of the existing Boolean comparisons. The planner's
decision-function bodies are unchanged. Spec retains the repaired proof bodies
from the preceding wave. All 63 original theorem types remain preserved; one
private duplicate alias was previously renamed from
`evalInitSeqFuel_trace_mono` to `evalInitSeqFuel_trace_mono_aux`, with the same type.
Public theorem headers are unchanged. No prohibited proof shortcut is present.

Source comments now distinguish reported recipe consistency from observed
compilation and distinguish parser/emitter properties from C semantic correctness.
Those boundaries are part of the component's documented scope.

## Executed checks

| Final source | Source theorems (public/private) | Strict compile wall | Peak RSS |
| --- | --- | --- | --- |
| `InitSemanticSpec` | 48 (16/32) | 8.805 s | 632.1 MiB |
| `InitCParser` | 2 (2/0) | 7.609 s | 555.0 MiB |
| `InitSemanticPlanner` | 13 (5/8) | 12.185 s | 562.9 MiB |

The canonical repository test imports those exact compiled module sources and
queries Lean's built-in axiom collector for every named source theorem, including
private names constructed with numeric name components. It requires each subject
to exist as a theorem and rejects axioms outside `propext`, `Quot.sound` and
`Classical.choice`. All 63 subjects pass. This uses Lean's imported module axiom
metadata; it is not independent six-kernel export replay.

Three additional ground kernel proofs check unknown-target behavior, fuel-zero
divergence and idempotent modeled runtime bootstrap. Sixteen executed Lean controls
cover guarded/local-constant parser positives, unknown helper/global-read and
directive/splice refusals, planner fallback and positive model admission,
missing/mismatched receipt fields, unguarded emitter refusal, direct call/bootstrap
order and negative controls for reversal or a missing error check.
The positive admission fixture uses explicitly synthetic model records, not
observed C compilation receipts. No C fixture was compiled or linked.

The final canonical test run took 2.298 s and peaked at 1548.3 MiB under the enforced
3072 MiB cap. These are individual observations, not performance admission.

## Provenance and resource custody

Evidence lives under
`/home/ubuntu/.cache/lakeport/tasks/init-parser-structural-repair-20261123/`.
`pure-component-summary.json`, `final-compile-summary.json` and
`statement-preservation.json` identify exact source, imports, command snapshots,
logs and scope. The final canonical audit receipt is
`snapshots/20261123T130724-1795439244248342536/receipt.json`.

| Artifact | SHA-256 |
| --- | --- |
| `InitSemanticSpec.lean` | `e8215f98b12d3ab142e0829fe0e1c35c59c90451c28f081d40fdaace1dcd7398` |
| `InitCParser.lean` | `38cb9f81db6efe32ed99876e215026a133a665eabd9ab7a0cc3379aeeca9d352` |
| `InitSemanticPlanner.lean` | `f4856e38cbba4fd0e75d211a4d495354356b1d2bfdb5b1bc734540e0fca101e7` |
| `init_semantic_pure_test.lean` | `78ab93509c27cf23f6795017abadff391b4feb06997cc1260ca75f2869bcb274` |
| `pure-companion-against-original-v2.patch` | `a103ea2fac516039b066055cc987ae657a326a26ab61a3f6cb04e2d40539c412` |

Every compiler launch used canonical nonblocking locks, disk TMPDIR, one-thread
settings, a 3072 MiB watchdog and continuous checks against the original host,
raw ancestor cgroup, disk and OOM baseline. The task reservation increased from
32 to 48 MiB before preserving intermediate compiled outputs for the final
comment-bound rebuilds; the new projection was admitted before copying. The
10 GiB disk and 16 GiB memory floors were unchanged. Earlier output bytes remain
preserved with a separate relocation map. The original child task and patches
were not modified.

Earlier local diagnostic-wrapper calls retained Lean's failure status in their
receipts but did not propagate it as the wrapper exit code. This was corrected
before final acceptance; a deliberately invalid private test confirms exit 1,
and the canonical final test exits 0. Early diagnostic attempts also lacked
independent launcher-file snapshots; final launches retain both launcher and
maintained-runner source copies. No missing historical evidence is reconstructed.
Canonical locks were reacquired nonblocking and released after completion;
resource floors held and maximum ancestor OOM remained 11.

## Remaining production gates

`ProgramMatchesVerifiedObjs` remains an explicit model/TCB premise. Validating
recipe JSON does not prove that parsed C produced an archive object. Actual
producer observations or equivalent C-to-object verification, section/header/tool
binding, compiled emitted-C differential traces, the real archive corpus, clean
environment/cache behavior and cross-target integration remain unaccepted.
Independent kernel replay and a fresh observed CLI build are also unrun here.

The prepared seven-file remaining IO tranche is
`io-after-pure/initializer-io-after-pure-modules.patch` (SHA-256
`72c05c351470288948632de7fb271047c3c79cccfc4d23bca53f7230a0635a6c`).
It excludes the now-compiled pure modules and composes the Apple reference fallback
with the native target-probe source companion. Applicability passes, but this
tranche is unapplied and uncompiled and still has the C/object provenance blocker.
It must not be promoted as a production optimizer on the strength of these pure
checks. No rejected binary, release, deployment, host or browser gate is admitted.
