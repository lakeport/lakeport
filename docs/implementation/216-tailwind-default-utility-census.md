# Real Tailwind default utility suggestion census

This extends the deliberately small broad specimen in
[213](213-tailwind-v4-native-coverage.md). It preserves the distinction between
CSS parsing, native declaration consumption in
[215](215-native-css-consumption-audit.md), and executed target rendering. A
compiler registry entry, emitted class selector, or native rule reference is not
native utility support.

## Enumerated scope and trust

The installed official `tailwindcss`, `@tailwindcss/node`, `@tailwindcss/cli` and
`@tailwindcss/oxide` packages identify themselves as **4.3.5**. The extractor loads
`@tailwindcss/node.__unstable__loadDesignSystem` with
`@import "tailwindcss" source(none);`, using the unmodified installed default
theme. It calls `DesignSystem.getClassList()`, `parseCandidate()`, and
`getVariants()`. The installed `tailwindcss/dist/lib.d.mts` declares these APIs;
the `__unstable__` name is an explicit compatibility warning, not a stable public
contract. The selected package implementation, default CSS theme, CLI,
platform/WASI Oxide binaries, dependency files and package lock are hash-bound in
the inventory. The selected Node version is recorded. No plugin, custom theme or
network-fetched replacement participates in enumeration.

This yielded **23,286 distinct finite base suggestions**, **312,799 modifier
metadata pairs** and **88 variant definitions**. The census executes the finite
base suggestions. Modifier pairs are retained as metadata for separate expansion;
variant names/values are inventoried without a combinatorial product. Neither
scope is silently counted as executed. Arbitrary values and unrestricted numeric
families are infinite: even all `getClassList()` suggestions are not all valid
Tailwind candidates. The existing broad arbitrary-value and variant specimen
remains complementary evidence.

| Fixture family | Finite base suggestions |
|---|---:|
| Effects | 466 |
| Gradient | 961 |
| Interaction | 1,816 |
| Layout | 572 |
| Mask | 6,320 |
| Motion | 36 |
| Other | 1,344 |
| Paint | 5,844 |
| Sizing and spacing | 4,115 |
| Transform | 680 |
| Typography | 1,132 |

Families are deterministic scheduling labels derived from compiler candidate
roots. They do not imply semantic completeness. The 128-candidate partition has
188 shards. A round-robin schedule visits every family early in a bounded run.

## Repeatable bounded execution

```sh
python3 packages/lakeport-cli/tests/tailwind_default_census.py \
  --tailwind /home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/.bin/tailwindcss \
  --max-shards 188
python3 packages/lakeport-cli/tests/tailwind_default_census_test.py
```

The default task directory is
`/home/ubuntu/.cache/lakeport/tasks/css-tailwind-census`. The runner checks disk
space, uses a task-backed `TMPDIR`, caps each shard at 256 candidates, caps CSS
output at 2 MiB, limits each command to at most 60 seconds, and defaults to a
1 GiB artifact budget. The shipped fixture contains:

```css
@import "tailwindcss" source(none);
@source "./candidates.txt";
```

Each shard has a separate explicit source file, so unrelated workspace classes
cannot enter via automatic discovery. The official CLI generates both nested and
optimized CSS; Lakeport consumes those exact outputs. An empty-candidate control
runs in both modes to expose preflight diagnostics separately. Original warnings
and logs are retained; summary comparison removes only file/line prefixes and
never discards the original diagnostic.

`--max-shards 0` prepares fixtures and runs/validates the two baseline controls.
`--families mask,transform` limits newly executed work without redefining the
census universe. Repeating an invocation resumes only exact matching subjects:
compiler binary, method/locator/extractor sources, all dependency inventory,
fixture template, candidate contents, output mode and caps. It validates saved
output hashes before reusing a receipt. A compiler change creates a separate run;
it cannot reuse an earlier compiler's successful result. Complete failure
receipts remain failures; no failed compilation becomes an empty successful
stylesheet. The pinned executable snapshot is checked against its hash, and the
live compiler and installed dependency hashes are compared again after the run.
Earlier receipts remain under their original content-addressed run directories.

`latest-run.json` points to the selected `runs/<subject-hash>/report.json`.
`plans/<plan-hash>/` holds every bounded fixture. Each shard/mode receipt preserves
commands, exit or timeout status, elapsed time, fixture/output hashes, class
results, rule references and original diagnostics. `--strict` fails for unrun
work, compile failures, missing references or diagnostics. A strict parser pass,
if achieved, would still leave native consumption and rendering unverified.

## Interpretation

Class discovery scans selector contexts with CSS escapes, strings and attributes
handled separately. It does not mistake a class-looking declaration value for an
emitted selector. Native references are counted from class fields in retained
selector chains; a reference is explicitly labelled `native_rule_class_reference`.
It does not prove a successful selector match, cascade victory, value parsing,
layout, motion or paint. `no_native_rule_class_reference` remains a candidate gap,
with original compiler diagnostics available for investigation. Tailwind's own
non-emission is kept separate from Lakeport failure or dropping a class rule.

Four falsification checks cover escaped selector extraction, keeping declaration
strings out of class counts, partition coverage/family fairness, and rejection
of changed compiler subjects or corrupted output artifacts. They do not mirror
Tailwind's own generator and are not a substitute for its executed CLI receipts.

Execution results are recorded below after the bounded census completes. Native
sources are being implemented independently; the census executable hash and
source inventory identify its subject without transferring receipts to later
implementations.

## Executed finite base census (2026-11-16)

The complete **188 shards × 2 modes = 376 shard-modes** executed successfully,
plus the two empty-source controls. Every **23,286** finite suggestion emitted
official CSS. There were no Tailwind/Lakeport process failures or timeouts.
The maximum CSS output was **139,580 bytes**. Summed command time was about
98 seconds; generated outputs stayed below the configured artifact budget.
Compiler/dependency bytes were unchanged across the invocation.

There were **45,990 candidate-mode native references** and **582 missing native
references**, comprising **291 distinct `placeholder-*` utilities missing in both
modes**. Original unsupported pseudo-element diagnostics are preserved. These
are genuine incomplete native coverage, not successful native placeholder
styling. Every shard still had diagnostics; the empty-source controls each had
66 preflight diagnostics. Shard receipts retain all warnings and the report
separately lists additional diagnostic kinds. All 376 coverage gates therefore
remain incomplete. Native property/value consumption, layout/motion execution,
and rendered parity are unverified by this census.

The selected compiler executable SHA-256 is
`39834580995b9f1038b25905ef36db5c5a091e1338bd9cce698dd7987fe3249d`.
The full report is
`/home/ubuntu/.cache/lakeport/tasks/css-tailwind-census/runs/795e701f8ef088007f61a1a04adde438a4aafa83dd65e7d48e69a459ec705b6b/report.json`.
Its plan/source/dependency/output hashes identify the exact subject; do not
transfer it to a later CLI build. The durable fixture
`tests/fixtures/tailwind-default-census/default-base-4.3.5.txt` preserves the exact
finite base list, with hash and scope in its accompanying manifest.

Remaining scopes are explicit: 312,799 finite modifier metadata combinations,
88 variant definitions and their useful bounded combinations, infinite arbitrary
and numeric values, and actual per-target declaration consumption/rendering.
No finite census can exhaust the infinite scopes. Follow-up coverage should
choose representative grammars and boundary cases rather than label them fully
enumerated.

## Placeholder follow-up

[217](217-placeholder-utility-verification.md) records a separate newer CLI run
against the exact same finite universe and shard plan. It closes all 291 missing
placeholder class references, while retaining diagnostics and unverified native
consumption/rendering gates. The original executed census above remains the
receipt for its original executable subject.
