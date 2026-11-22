# Variable token boundaries and declaration comments

Status: 2026-11-17. This extends the bounded winner correction in226. The native
substituter now preserves lexical token boundaries across `var()` replacements
instead of concatenating raw strings into new dimensions, colours, percentages,
identifiers or function tokens. A private C helper applies the CSS Syntax3
serialization separation table using `/**/` barriers. It does not insert
whitespace tokens where the source had none.

Variable scanning and argument matching use that lexical classification, so
quotes, URLs and comment punctuation do not become variable references or close
an argument. Empty replacements also preserve the boundary between their former
neighbors. Existing depth, byte and expansion-call bounds still apply, including
inserted barriers. This is a private value helper, not another public DTO, wire
format or complete CSS tokenizer.

Binary math `+` and `-` require actual whitespace on both sides; comments do not
supply it. The shared number/length evaluator accepts comments between complete
tokens. Thus `calc(10px/**/ + /**/2px)` is12px, while `calc(10px/**/+ 2px)` is
invalid. The main Lean declaration cleaner and the direct-C supplemental path
retain comment barriers in values. Structural names and scalar registration
metadata keep their separate existing normalization. `@property` initial values
and keyframe values retain their value comments. Lean cleanup also preserves
escape terminators and distinguishes them from subsequent actual whitespace.

## Independent expectations and executed checks

Chrome156 captured43 new cases before production changes. Together with a parent
control these produce44 C assertions: the original evaluator failed23, comprising
20 token joins and three math-whitespace cases. All44 now pass. An additional
independent eight-case browser capture covers math/comment whitespace. Fresh
comment-preserving compiler output passes all eight native assertions. Native
AUTO and percentage representations are compared at their proper stage; browser
used widths are not called native layout proofs.

The isolated Lean parser/encoder producer runs20 CSS/LPCS test bodies and17
independent escape/trivia probes successfully; all51 browser fixture inputs retain
the expected raw values through actual encoding and decoding. The old cleaner
corrupted14/17 additional trivia controls. The producer is an isolated harness
against copied production modules, not a full CLI integration build. The shared
CLI binary was not replaced. Existing real Tailwind4.3.5 broad nested and
optimized inputs both compile:104 rules each,433/445 declarations,69 inventoried
warnings each. Their LPCS bytes match the immutable pre-change compiler5363f7d
on those same inputs. An older stored broad artifact had different bytes; its
pathname alone is not used as a matched baseline.

The final shared-C subject passes44 token,23 edge,53 winner,15 winner-edge,
55 colour/sample,65 number/math,360 selector,328 supports,61 media and143
structural assertions on Linux and Windows. The final edge set includes the
eight browser comment cases plus scanner, lexical and structural-regression
controls. Prior resource15, missing-component20, gradient84, polar57 and
supports30 assertions pass; owning clone checks pass21 Linux fault-injection
and8 portable Windows assertions. Prior layout/placeholder closures pass135
Linux placeholder assertions and116 Windows no-argument placeholder assertions.
These are separately pinned old DTO/layout subjects, not current host acceptance.

Broader testing exposed a stale structural test expecting rejection at17
branches. It fails on both old and new kernels. The documented recursive selector
limit is64; the corrected test verifies64 admitted and65 rejected. The old failed
attempt remains recorded. An initial comment-preserving C attempt also withheld
a selector after a leading comment. That failure is retained; the final source
separates structural normalization from value barriers and tests the regression.
The initial Windows launch produced no captured runtime checks and is not a pass.

C, Cairo and D2D retain the prior strict browser failures:34/204 missing-component,
30/306 polar and18/544 rectangular probes. All six large analytical probes pass
per backend. Same-backend Cairo decoding is identical for62 standard images plus
two large images:10,332,418 pixels, zero changed images. The62 standard D2D images
are also unchanged:12,697,600 pixels. These comparisons do not clear browser
failures. Production D2D compilation passes with the previously inventoried
narrow warning allowances.

A separate current schema3 closure compiles/links and passes44+8 query assertions
against the freshly compiled fixtures. Five additional assertions exercise actual
Core props decode, mirror commit, its derived read-only projection and cascade.
The placeholder's embedded NUL survives as a length-bearing span; the test never
passes it to a C-string painter. This does not prove host NUL preflight, retained
frame lifetimes, whole-frame rollback, full application rendering or removal of
all stale legacy tests. No semantic decoder, canonical DTO or LPST migration code
was edited by this tranche.

## Remaining gates and evidence

Escaped function/custom-property names, complete property grammar, generic
comment-aware consumers such as font-family, custom-property dependency graphs
and complete shorthand expansion remain open. Structural selector/media cleanup
and entire `@supports` conditions still have legacy comment-as-space behavior;
comment-sensitive values within those conditions are a known gap. Admission,
computed-field storage and actual layout/paint consumption remain distinct.
Structured declaration provenance, consumer inventory and target diagnostics from
audit225 are still required. No new Android or Apple runtime pass, current full
host pass or full `lakeport test` pass is claimed here.

Evidence is retained under
`/home/ubuntu/.cache/lakeport/tasks/css-variable-tokens/`: independent captures in
`frontend/`, isolated producer and parser receipts in `parser-comments/`, and
versioned native source closures, failed attempts, commands, pixels and aggregate
receipt in `parent/`. Windows CSS subjects remain independent of the concurrent
live Windows ABI/host/runtime migration. The shared-engine destination and
ownership contract are recorded in [228](228-shared-native-css-engine-ownership.md).

The lexical separation rule follows [CSS Syntax3 serialization](https://www.w3.org/TR/css-syntax-3/#serialization);
variable evaluation follows [CSS Variables1](https://www.w3.org/TR/css-variables-1/#using-variables).
No LPCS flag or public ABI changes in this tranche.
