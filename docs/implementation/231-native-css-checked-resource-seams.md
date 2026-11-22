# Checked native CSS cascade and animation resources

Status: 2026-11-17. Checked shared-C resource seams verified on the source below. Scope
is the shared C cascade and animation evaluation transaction. Layout, owning
frames, stylesheet decoding, standalone pixel preparation and platform painters
have separate resource/lifetime gates.

The actual cascade and sampler now use an explicit per-call evaluation context.
Allocation failures, failed shared-buffer writes and bounded evaluator exhaustion
latch a resource failure. No allocator or current-query context is stored in
thread-local/global state or retained in computed styles. Precision gradient
ownership remains independent of the evaluation context.

`lpcss_cascade_compute_checked` builds a private zeroed candidate. Resource failure
frees that candidate and preserves the caller's destination and borrowed parent
graph. Success frees the prior API-owned destination and moves the complete new
style into it. The destination must be zero-initialized or API-owned.

`lpcss_animation_sample_checked` uses the same actual timing/interpolation code,
with a private sample and resolved flag. Failure preserves both outputs. Missing
stylesheet/name/keyframes returns OK, sets `resolved=false`, and preserves the
sample. Resolved means timing/keyframes were found; it is independent of
`sample.applies`. Finite negative elapsed time is accepted. Neither seam changes
the timing or interpolation formulas.

The signatures and owning-frame integration contract are in230 and the public
`lpcss_native.h`. Unsupported CSS remains an admission/diagnostic policy question;
resource exhaustion cannot be downgraded to a usable candidate. The legacy void
and boolean APIs retain their old result shapes during consumer migration and
do not establish a checked publication guarantee.

## Explicit bounds and diagnostics

The resource context covers existing variable byte/work/depth limits, token-list
capacities, grid areas, keyframe points and precision-value limits. It also checks
numeric lexemes above 16 KiB, expression recursion 64, length RPN 16, min/max 8
arguments, colour recursion 32, grid repeat 32/expanded tracks 64, transform/shadow
list capacities, individual-transform composition capacity, and selector
recursion/ancestor walks 4096. Exceeding these native limits refuses the checked
candidate. This does not claim an overall selector-complexity/work bound.

The generic fixed-capacity splitter conservatively reports RESOURCE when a list
overflows before complete grammar classification, including malformed fixed-arity
CSS. That is an explicit parser-bound refusal, not a full CSS syntax classifier.
Ordinary unsupported multiword font shorthand returns an admission diagnostic
without a resource failure. A complete CSS grammar and consumer registry remains
open.

Resource callbacks identify the first actual failing operation. Later operations
blocked by the same failure do not invent new causes. Map operations use the
original source declaration; unavailable sources remain UNKNOWN. All callback
strings borrow only for the synchronous callback.

## Source and verification boundary

Immutable production source:
`/home/ubuntu/.cache/lakeport/tasks/css-checked-allocation-implementation/public-v3`.

| File | SHA-256 |
|---|---|
| `lpcss_native.c` | `c6d9b73ad4d198e1492f8d29f081d02e3876b9ea121e3ee3d7e4d5bef7da3036` |
| `lpcss_native.h` | `dd7f8e5e953cf2018cb74da0176f863ac2847921de48ff96abeacd4d956d70a0` |
| `lp_color_gradient_impl.h` | `f067d001e194a02121603fb6c450a7a743a1f161e8d4e697481a3f848368bca7` |

Strict C11 compilation and 19 ordinary CSS suites pass on this source under
ASan/UBSan with leak and stack-return checking. The source-bound receipt is
`css-checked-allocation-implementation/regressions-public-v3/receipt.json`.
These are numeric/selector/diagnostic/precision regression tests, not an entire
framework or rendering pass. The structural suite uses the previously corrected
staged fixture; its historical failure remains recorded.

The independent production-source matrix runs without a test-only candidate
switch, under ASan/UBSan, leak and stack-return checking:

| Suite | Checks | Injected allocation failure positions |
|---|---:|---:|
| Checked cascade | 1265 | 1206 |
| Checked animation | 219 | 138 |
| Existing declaration resource regression | 8 | Separate regression |
| Cascade budget controls | 14 | Capacity/depth cases |
| Animation budget controls | 9 | Capacity/depth cases |

All five suites pass. Outputs and their owned graphs remain unchanged on refused
operations, temporary allocations are cleaned up, diagnostic strings are consumed
within callbacks, and nested evaluation uses independent contexts. Animation
tests also cover missing/invalid inputs, delay/fill/negative-time behavior and
exact names beyond the old host's 96-byte truncation. Budget controls include an
ordinary unsupported font control that must remain OK with an admission warning.
These are bounded executed tests alongside an allocation-closure source review;
they do not prove all possible programs.

Evidence is under
`/home/ubuntu/.cache/lakeport/tasks/css-checked-animation-tests/public-v3-final`.
Its sealed `receipt.json` SHA-256 is
`004e2f9d216bfd840086b5a2f48d5ea911be0650b2b01bdda43336b29ae667af`.
Root rehashed all 58 files in that immutable source manifest, checked all five
no-switch results and the 19 ordinary-suite results, and compared the live three
owned CSS files with the release hashes. The root verification receipt is
`css-checked-allocation-implementation/public-v3-root-verification.json`, SHA-256
`a841a5d195606706133bb5b022920d0e2dd0804f0a3341e9bd8b1716c567b8f7`.
The original allocation/sampling tests remain frozen; added budget modes are
compiled separately and inventoried. Earlier candidate and failed regression
receipts remain unchanged. No layout, frame, platform or rendering pass follows
from these results.

The allocation-closure review excludes stylesheet binary/supplement decoding,
standalone pixel preparation, text transformation, layout and paint. Existing
supplemental selector-parser depth state is outside the checked evaluator.
Remaining broader gates include complete diagnostics/admission, recorded browser
paint differences, current native frame/adapter adoption, and full Tailwind/CSS
conformance. Apple remains deferred under the coordinator's current scope.
