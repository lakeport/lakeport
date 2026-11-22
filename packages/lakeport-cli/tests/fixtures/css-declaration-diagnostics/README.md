# Declaration diagnostic reference fixture

This fixture tests the public shared-C declaration diagnostic API. It does not
add a property consumer registry or establish renderer/host capability.
The actual compiler input is cases.css. Its immutable isolated producer command:

```
/home/ubuntu/.cache/lakeport/tasks/css-variable-tokens/parser-comments/css-comment-probe-1289c01bd700 \
  compile-lpcss cases.css cases.lpcss cases.json
```

The fixture compiles to 15 rules, 24 rule declarations, 3 keyframe declarations and one
registration, with zero compiler warnings. Thus inventory must report 28 unique
encoded references, including declarations under false media/supports guards.
Inventory conditions_evaluated=false means *not evaluated*, not condition truth.
Registration source identifies one registration record, not invented source spans
for its descriptors.

`packages/lakeport-desktop/linux/tests/css_declaration_diagnostics_test.c` has two
modes:

```
css_declaration_diagnostics_test cases.lpcss
css_declaration_diagnostics_test --inventory any.lpcss
```

Build with the actual shared CSS evaluator/helpers and-I to its header directory.
The collector immediately copies every borrowed string and scalar; it retains no
borrowed diagnostic or node pointer. Its nested callback computes a different
node using a separate collector and target label. Labels do not select semantics.

The controls check:

- All rule/keyframe-stop/registration array references, unique and complete,
  before and after altering priority-only rule_index/decl_index metadata.
- Winning filter/mask NO_SHARED_CONSUMER and losing same-property filter silence.
- Width65ch VALUE_UNRESOLVED, missing variable SUBSTITUTION_UNRESOLVED and unset
  priority, four expanded margin longhands retaining their original shorthand
  reference and substituted65ch value, important and revert-layer provenance.
- Ordinary font UNSUPPORTED_LOWERING and invalid literal INVALID_LITERAL at
  ADMISSION, separate from runtime WINNER diagnostics.
- Callback target/node isolation under reentrancy, independent copied lifetime
  after stylesheet disposal, and legacy cascade API parity for a clean style.

The --inventory mode emits machine-readable JSON for every callback, including
original/current strings and numeric source references. Source kind1 is RULE,
2 KEYFRAME, 3 REGISTRATION. Unavailable positions are UINT32_MAX. RETAINED means
storage/inventory only. NO_SHARED_CONSUMER refers to this computed-style stage;
it does not deny an independent host consumer or classify all native targets.
The test deliberately does not use lpcss_supports_declaration as a consumer registry.

Task evidence is under
`/home/ubuntu/.cache/lakeport/tasks/css-declaration-diagnostics/frontend/`.
Broad inventory joins rule references to the pinned 110-rule Tailwind sidecars:
439 nested / 451 optimized rule declarations, plus 2 keyframe declarations and
71 registrations each, yielding 512 / 524 retained records. Every rule reference and
original token pair is checked against its decoded sidecar; guards are preserved
as metadata and not evaluated. Keyframe/registration source spans are unavailable
in that sidecar and are not invented. These counts do not imply declaration
consumption, matching, layout, motion or painting.

Resource-failure classification and general value admission remain partial in
the current implementation. These tests prove the specified callback/provenance
controls, not universal diagnostics completeness or frame-atomic rollback.
Exact immutable C/header/test/binary subjects and commands belong to each task
receipt; no result transfers automatically to later production C changes.
