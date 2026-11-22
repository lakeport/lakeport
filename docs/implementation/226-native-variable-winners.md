# Native variable winners and conservative literal admission

Status: 2026-11-17. This implements a bounded part of the
[declaration-admission audit](225-native-declaration-admission-audit.md). Full
Tailwind and CSS support remains active work.

A winning declaration whose `var()` substitution fails now takes unset semantics
at its original cascade priority, including the components of supported
shorthands. It no longer revives a lower declaration. Inherited properties retain
the parent's computed value. The same rule applies during root font resolution.
Function names are case insensitive; quoted text, escapes and comments are not
mistaken for variable references. Empty fallbacks and trailing comments on
unescaped custom-property names are handled.

The admission check discards provably invalid simple literals before they enter
the cascade. It covers selected length domains, opacity, font weight and colour;
keyword admission depends on the property. Invalid substituted values instead
keep the winner and take unset semantics. This is deliberately a conservative
CSS validity check: valid but unimplemented `ch` lengths and `anchor-size()` remain
winners. Their current native value fallback is an unresolved capability gate,
not evidence of support. Ordinary `font` shorthand expansion remains unsupported
and now emits an explicit native warning.

Variable expansion has call-local bounds:24 recursive levels,65,536 expansion
calls and1MiB per value/output. Checked buffer appends report allocation or limit
failures and do not publish a partial value. Cycle handling still uses the depth
bound; there is no complete custom-property dependency graph. A refusal does not
establish full frame allocation atomicity or a frame-time budget.

## Verification scope

An independent Chrome156 CSSOM capture preceded the production changes. Its52
cases plus a parent control produce53 passing C assertions, compared with25
failures before the correction. An additional15 assertions cover malformed
arguments, conservative literal admission, inherited unset and resource refusal.
The fixture lives in `packages/lakeport-cli/tests/fixtures/css-variable-winners`;
its stylesheet, rather than the JSON inline seeds, is authoritative for the two
named-layer cases. Actual compiler output is55 rules,4,461 bytes and zero warnings.

Linux ASan/UBSan checks also pass the prior colour55, missing-component20,
gradient84, polar57, clone/fault21, supports30 and resource15 assertions. The frozen
prior layout seam passes207 assertions. The latter is not schema3 runtime proof.
Strict C11 syntax compilation of the CSS source against the current headers also
passes; no semantic decoder, LPST or canonical DTO implementation was changed.

The prior C and Cairo paint matrices retain their strict browser failures:
34/204 missing-component,30/306 polar and18/544 rectangular probes. Six large
analytical probes pass exactly. All62 Cairo images are byte-identical after
RGBA decoding to the preceding work-budget checkpoint:4,064,514 pixels with no
changes. These are same-backend regression checks, not browser parity passes.
Windows executes the same53 winner and15 edge assertions successfully, along
with the prior resource15, missing20, gradient84, polar57, portable clone8,
supports30 and real Tailwind polar5+5 controls. All62 D2D images also remain
identical after RGBA decoding:12,697,600 pixels. The production D2D translation
unit compiles with strict warnings and the existing narrow allowances.

The first Windows colour/sample run passed53/55 because it used an older broad
stylesheet without the plain `shadow-lg` and `ring-2` rules requested by the
current test. Linux reproduces that mismatch. The unchanged Windows executable
passes55/55 with the correct application bundle, matching Linux. Both the failed
attempt and the data-only correction receipt remain preserved; earlier logs
without an input hash do not establish identical input bytes.

No Android, Apple or current complete-element application runtime pass is
inferred from these C tests.

## Remaining gates

Substitution still serializes strings rather than preserving a complete CSS token
stream. Adjacent substitutions can synthesize tokens; escaped identifiers and
comment handling inside nested arguments are incomplete. Full function grammar,
all shorthand reset components, custom-property registration validation and
winner-first dependency evaluation remain open. Resource errors and invalid at
computed value are not yet separate structured diagnostic statuses.

Declaration provenance, a per-target consumer inventory and deduplicated runtime
callbacks proposed by audit225 remain unimplemented. In particular an admitted
property, retained class reference or passing computed-field test is not a
layout/paint support badge. No LPCS flag or public C ABI changed in this tranche.
The committed Core props remain authoritative; CSS uses their read-only query
projection and owns derived computed values. Borrowed projection spans must
remain pinned through query, layout, paint and motion; NUL-bearing spans must
retain their lengths or be explicitly refused before C-string narrowing.

Source closures, browser capture, before/after logs, commands, failed attempts,
paint comparisons and bindings are retained under
`/home/ubuntu/.cache/lakeport/tasks/css-variable-winners/`. The parent receipt
records the exact subjects and platform results rather than transferring them to
concurrent schema3 changes.
