# Native CSS supports conditions

Bounded style-rule condition programs are implemented. D13 and the gates in
134/136 remain unchanged; unresolved capabilities and full application parity are
still incomplete. The receipts below bind executed subsets to their sources.

## Condition program and LPCS capability

Add optional rule `supports` metadata as a bounded postfix program. An empty
program means unconditional. Nested supports groups concatenate their programs
and append AND; media predicates remain independent and must also match.

LPCS v1 flag `0x0010` appends a supports table after registrations and the
optional media-requirements vector. There is exactly one program per rule in
rule-table order. Each starts with a little-endian u16 instruction count.

| Opcode | Payload | Meaning |
|---|---|---|
| 1 | property string index u32, value string index u32 | Declaration support query |
| 2 | none | NOT |
| 3 | none | Binary AND |
| 4 | none | Binary OR |
| 5 | raw query string index u32 | Recognized query form not yet evaluated natively |
| 6 | raw query string index u32 | CSS general-enclosed form, defined false |

All strings use the existing string table. Programs have at most 256 instructions
and stack depth at most 64. Empty programs are valid; every nonempty program must
end with exactly one result. Readers reject unknown opcodes, invalid string
indices, missing operands, excess stack/program sizes and truncation. New known
header flags are 31; flagless/older extension files retain their exact layout.
Declaration property names and opaque/general-enclosed raw query strings must
be nonempty. Declaration values may be empty (notably `--empty:`).

Evaluation has true/false/unknown states. NOT preserves unknown. AND is false if
either operand is false, true if both are true, otherwise unknown. OR is true if
either operand is true, false if both are false, otherwise unknown. A rule applies
only when its complete condition is true. Unknown evaluation is diagnosed and
retained as an incomplete gate, never treated as a definitive unsupported feature
whose negation would enable a rule. General-enclosed false is a CSS-defined result,
not an unknown capability.

Declaration queries require property-and-value capability evidence. A registry or
dispatch name alone cannot establish support. Unknown properties and properties
explicitly without effect evaluate false; incomplete value/paint capability
evaluates unknown with diagnostics. Reuse actual validators where their scope is
adequate, and inventory approximations. No browser capability is inferred from a
native result. Web keeps the original CSS and browser evaluation.

## Compiler and integration gates

Parse CSS Conditional Rules 3 boolean grammar, including nested parentheses,
declaration values containing functions/strings, NOT and homogeneous AND/OR
chains. Mixed AND/OR without grouping is invalid. Recognized unimplemented query
functions such as selector() retain opaque instructions and an explicit compiler
gate; valid future general-enclosed functions retain defined-false instructions.
Do not turn unsupported syntax into unconditional style rules.

This first interface guards style rules. Conditional registrations, keyframes,
font faces and condition-dependent layer establishment require their own metadata
and must remain explicit gates rather than being hoisted unconditionally.
All native readers and independent malformed-file tests must be implemented
before rebuilding/publishing a producer that emits flag16. Older readers must
continue to reject unknown capabilities. No release or installed-client
compatibility pass follows from development-source changes.

Primary grammar/semantics:
[CSS Conditional Rules 3](https://www.w3.org/TR/css-conditional-3/#supports-syntax),
[CSS Conditional Rules 4](https://www.w3.org/TR/css-conditional-4/#at-supports-ext).
Native capability evaluation, consumer rebuilds and actual cascade/paint evidence
remain separate obligations.

## Executed verification and remaining scope

The compiler rebuild completed after all native readers passed their independent
byte-contract checks. All 33 CLI source/build inputs remained unchanged across
the build. Executable SHA256 is
`a2449e8356a4faa74fdecbc306dc709db9fd863522551397cd0d3ee4df396767`.
The 18-rule all-flags31 fixture has SHA256
`669c6864e1dbc3e3fff54d1241112c94d2e148416b1e40579afbbad3d19ca3ae`.
These identify different artifacts, not conflicting hashes for one file.
After verification, ApkPackager.lean changed concurrently. Its current header
admission still recognizes flags31, but the tested CLI executable is bound to the
earlier packager hash. Its results are not transferred to that newer complete
consumer source closure; current packaging integration remains unverified.
The shared executable was also replaced concurrently. The tested executable is
retained at `css-supports/parent/lakeport-tested`: relinking the unchanged owned
cached objects reproduces its original SHA256 exactly, as recorded separately in
`producer-retention.json`. Its CSS suite still passes 16/16 from that location,
and it reproduces the tested stylesheet byte for byte with explicit LAKEPORT_REPO.
No shared binary or newer packager change was overwritten to preserve evidence.

The Lean CSS suite passes 16/16. Real Tailwind 4.3.5 nested and optimized output
both emit 108 rules and two keyframes, including seven guarded rules, with 69
explicit parser/selector diagnostics. Neither output has an unmodeled supports
at-rule warning. Opaque selector-query fixtures deliberately keep explicit gates.
The native probes evaluate the seven actual Tailwind guards as three true, three
false and one unknown (Lab gradient interpolation) in both modes.

Linux and Windows each pass 364 reader/algebra/actual-cascade checks, including
independent malformed bytes, unknown under negation, media conjunction and the
actual emitted fixture's custom-property markers, width85 and Lab background.
Independent flag31 composition also preserves all 135 earlier placeholder
checks. Cairo passes 19 glyph checks and Direct2D 33, including actual mirror
hover/no-hover placeholder state and unchanged entered-text style. These do not
exercise a Lean application's physical event dispatch. Linux strict owned-C
compilation and 204 layout checks pass. Reader and painter snapshots retain
different concurrent `element_event.h` dependencies; their common CSS code
matches, while complete-closure results remain attached to each tested snapshot.
The Windows complete host still fails on its retired `lp2.h` include.

Android passes 353 supports checks and 428 cascade regressions, production D8 and
API24 compatibility with 1,010 framework references. A fresh Apple closure of
28 production Swift CSS/Layout/SharedContracts files passes 40 tests and iOS16
simulator SDK compilation without the retired C shim. Its omitted Wire/Session/UI
dependencies are inventoried; this is not clean full-package or renderer evidence.
Both mobile engines consume the actual fixtures, including registered placeholder
defaults, print conditions, grammar edges and actual ring spread1/2 with teal
RGBA[0,150,137,51] at the fixed one-unit tolerance. Desktop actual ring colour and
Tailwind preflight placeholder alpha also match these controls.

Lab/LCH colour mixing now runs through production native colour consumers.
Twelve independent Chrome156 sRGB/unorm8 reference cases cover weights, alpha,
currentColor and LCH hue methods at a fixed one-unit-per-channel tolerance.
Existing eight-bit endpoint quantization, final sRGB clipping and missing
wide-gamut/full-precision evidence remain colour gates. The browser reference
uses an attached canvas with owner colour #123456; it is not glyph sampling.

The unchanged finite default suggestion universe was rerun: 23,286 candidates,
188 shards, 376 compiler modes and 46,572 candidate-mode native references, with
zero missing references/non-emissions or corrected-run process failures. All
strict shard gates remain incomplete from diagnostics. A first run failed
repository discovery from an external cwd; that subject is preserved. The
runner now sets LAKEPORT_REPO and binds repositoryRoot into the run identity;
five tooling tests pass and strict resume correctly exits1 without new work.
Reference presence does not establish selector, declaration or pixel support.

The full `lakeport test` run is 29/32: MCP unit/reachability, external-package and
MCP end-to-end checks fail. A direct workspace-board check identifies two retired
`data-hotkey` semantic tunnels in LakeportRouter/UI.lp, separate from CSS
condition implementation. The current Tailwind parity application check also
fails at those two lowering errors. It cannot reach the previously observed
74-error StyledView stage, so that downstream stage is currently unverified,
not newly passing or freshly confirmed failing.

Receipts live under `/home/ubuntu/.cache/lakeport/tasks/css-supports/`:
`parent/cli-build-receipt.json`, `desktop/native-receipt.json`,
`mobile/mobile-final-receipt.json`, and `frontend-census/receipt.json`.
Opaque selector/font queries, incomplete property/value capabilities, Lab
gradients, relative/system-colour semantics, conditional non-style metadata and
full application/OS-event/raster parity remain explicit gates. The C runtime's
supplemental raw-CSS parser diagnoses and skips supports blocks; compiled LPCS
is the implemented C route. Android/Apple supplemental compilers preserve the
supported style-rule guards while gating their remaining grammar/metadata cases.
