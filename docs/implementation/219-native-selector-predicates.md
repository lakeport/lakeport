# Native logical and relational selector predicates

Current transport boundary (2026-11-17): the schema3 implementation in214 retires
LPST and its independent style state. Selectors now read Core's derived immutable
projection from committed complete props. LPST references and associated receipts
below describe their historical subjects; they do not authorize a second style
store or transfer old host verification to the new shared-engine integration.

Implementation interface, not a conformance receipt. The full CSS goal and the
guarantees/gates in architecture, roadmap, counsel, 134 and 136 remain intact.
The existing native supplemental selector models already contain functional
branches; this extension makes the compiler IR carry them without flattening
independent ancestor paths into a single chain.

## LPCS flag32 interface

The new known-flags mask is63. Files without flag32 keep their exact previous
layout. Rule supports programs and their appended table are unchanged.

With flag32, each attribute record remains name-index:u32, operator:u8,
value-index:u32, followed by flags:u8 and namespace:u8. Operators are0 existence,
1 equality, 2 whitespace-token~=, 3 dash-prefix|=, 4 prefix^=, 5 suffix$=,
6 substring*=. Flags are0 default-sensitive, 1 ASCII-insensitive(i), 2 explicitly
sensitive(s); combinations/other bits reject. Existence requires flags0 and
value-index0. Namespace0 is a data attribute's short name; namespace1 is a full
standard attribute name. Names must be nonempty. Nonexistence operators require
a valid value string index, including an empty string when applicable.

After a compound's attributes and optional flag4 structural tests, flag32 adds:

```
predicateCount:u8
repeat predicateCount:
  kind:u8                 # 1 is, 2 where, 3 not, 4 has
  branchCount:u8
  repeat branchCount:
    leadingCombinator:u8  # 0 for is/where/not; 1..4 for has
    chainLength:u8
    compounds[chainLength] # full recursive compound records, right to left
```

Predicate count is at most32, branches at most64, chain length1..255. Empty
branch lists are permitted only for is/where and match nothing. All chains start
with combinator0; subsequent edges use the existing1 descendant,2 child,3 adjacent,
4 general-sibling meanings. HAS's leading edge uses those same1..4 codes from
the anchor to the leftmost compound. Pseudo-elements are forbidden anywhere in
argument chains. Nested has, including through another function, is forbidden.
Predicate nesting is limited to16 and total compounds across one complete rule
(including all nested branches) to4096. Readers/writers reject over-budget or
malformed metadata; they never truncate branches. String and structural-test
validation apply recursively. Unknown kinds/flags/namespaces/indices reject.

The writer sets flag32 for predicates, advanced attribute operators/flags or
standard-attribute namespaces. With flag32 every compound has the predicate
count, including zero, and every attribute has both additional bytes. Flag4
continues to control structural records independently, including nested branches.
Old files retain their existing attribute meanings and exact encodings.

## Matching, metadata and compiler behavior

IS/WHERE are branch disjunction; NOT negates that disjunction. Every compound is
an intersection of its primitives, structural tests and functions. Each absolute
argument chain starts at the same originating element, independently of the
outer chain's ancestor/sibling path. HAS evaluates relative selectors forward
from its anchor, including following siblings and their descendants; it cannot
observe raw-text/document/generated nodes as semantic element siblings.

Matching needs true/false/unknown for unavailable required query context. Missing
standard-attribute metadata and inconsistent required sibling/origin context
cannot become successful matches through NOT. AND/OR use the same three-valued
truth tables as supports; a known true alternative dominates an unknown one and
branch order cannot change the result. The public boolean matcher admits only
true. Unknown requirements are explicitly inventoried/diagnosed.

Data attributes remain sourced from existing LPST/synthetic data metadata.
Namespace1 uses a separate host query interface that can report known present,
known absent or unknown; it must not alias aria/hidden/type/etc into data-*.
Host adapters can derive disabled from actual control enabled state. Other
semantic attributes remain unknown until their real source is available. ID
selectors lower to namespace1 id equality, with their original ID specificity.
Do not infer checked/ARIA/direction state from unrelated strings or platform
defaults. Empty child lists mean known empty; providers with children must expose
the actual ordered tree. Root identity remains the existing documented surrogate;
unavailable root/relational contexts stay explicit gates.

Attribute values use ASCII-only i folding, without Unicode normalization. ~=
rejects empty or whitespace-containing needles. Empty ^=/$=/*= never match;
dash-prefix accepts equality or the needle followed by a hyphen. Default data
values are case-sensitive. Data short names must not be stripped a second time
(data-data-x's short name is data-x).
HTML attribute names use ASCII-only name folding as well; non-ASCII letters
remain distinct. Token whitespace is exactly space, tab, LF, CR and form feed,
not vertical tab or Unicode whitespace. The namespace byte selects the metadata
source category; it does not implement CSS XML namespaces. Foreign-namespace
attribute semantics remain a separate gate.

Specificity is calculated from the original selector: WHERE contributes zero,
IS/NOT/HAS use the greatest argument specificity. Preserve browser forgiving
syntax for IS/WHERE where it can be determined; valid but unimplemented native
atoms remain explicit gates, not silently discarded alternatives. NOT/HAS are
unforgiving. Unsupported tags, states, namespace semantics and filtered nth-child
remain inventoried until implemented. This extension is not a claim that ARIA,
checkbox widgets, all HTML tags or RTL layout are available.

All native readers and independent malformed-file checks precede producer
emission. Retain immutable source/artifact subjects before shared CLI replacement.
Actual Tailwind variants, independent browser selector results and native cascade
and paint checks are separate evidence. Full application integration remains open.

## C metadata admission and remaining string gate

The C standard-attribute query returns an explicit byte length with its value.
Comparisons must use that span, including embedded NUL, rather than C-string
termination. LPST's existing class, placeholder, variable and data-attribute
storage still uses C strings. Until that storage preserves spans, its decoder
explicitly rejects embedded NUL with `LPST.unsupportedNulString`; it must not
accept a value such as foo-NUL-bar and match it as foo. The C LPCS string table
also rejects NUL with `lpcss.unsupportedNulString`, and supplemental CSS input
has a corresponding admission gate. These are unsupported-content gates on C
targets, not complete CSS Syntax NUL preprocessing or universal NUL support.
The semantic reply's separate explicit-span strings are unaffected by the
style-only LPST restriction.

Linux and Windows stage LPST decoding immediately after Reply2 decoding, before
held snapshot, epoch, remount or mirror/view operations. Decode failure therefore
rejects that frame before those changes. The staged patch is released on later
failure and reused on success. This ordering addresses malformed-style admission;
it does not establish arbitrary allocation/view-operation transaction atomicity.

Browser references and actual producer fixtures live under
`packages/lakeport-cli/tests/fixtures/selectors/` and
`packages/lakeport-cli/tests/fixtures/tailwind-v4-selectors/`. Their READMEs state
the fixed comparison partitions, supplied metadata and evidence limits.

## Executed selector closure (2026-11-17)

Immutable producer `a22148125ace8f7c017b541e99380ed45d73ccfc002ff224c078564aadfc1adb`
passed18 CSS/LPCS tests and emitted the73-rule reference stylesheet. Its actual
header is61, not63: legacy hover media does not require the discrete vector.
Manual reader compositions and nested Tailwind output independently cover63.

The desktop receipt is
`/home/ubuntu/.cache/lakeport/tasks/css-selectors/desktop/native-receipt.json`
(SHA256 `cc8478d3601bdb040080caf1d3772ec3cfc3ce2d921693c1f7195e4c170054ad`).
Its pinned Linux and Windows subjects passed360 manual reader/matcher checks,
162 actual-producer checks and all46 independent controlled Tailwind browser
scenarios per target. It separately records malformed-style admission12, NUL3,
motion8, Cairo11, D2D15 and Linux layout207 checks. These counts have distinct
subjects; they are not interchangeable runtime or application claims.

The mobile receipt is
`/home/ubuntu/.cache/lakeport/tasks/css-selectors/mobile/mobile-final-receipt.json`
(SHA256 `3a577d166bebf21fe1098f1589fdb80cedfad0823611dd9829df239d1be65dda`).
Its Android subject passed1397 selector checks,428 cascade checks and API24/D8;
the Apple subject passed45 pure tests and iOS SDK compilation. The separate
`mobile/oracle-supplement/receipt.json` (SHA256
`7652e5f90d2b059e9b2062fd4652819b846e7fd90b4a780f296f013be3658066`)
records all46 controlled browser scenarios on each engine. Complete supplied
metadata remains distinct from production UI metadata. Device paint was not
established by those tests.

Producer `5363f7d42f6781e0dcde8dd87823b3e7768ecc1917ee63b9d2188b90064e6bbe`
then fixed optimized single-atom media negation and passed19 CSS/LPCS tests.
Its scoped real Tailwind outputs both retain45 rules, or46 with the independent
base controls, and each reports67 inventoried diagnostics. Earlier native
receipts bind the earlier artifact bytes; do not transfer their passes to new
bytes without another execution. Standard metadata, unsupported tags/states,
conditional native capabilities, interactive ancestry, shadow painting and full
applications remain separately tracked work under the broader
[CSS standards target](css-standards-target.md).

Primary semantics: [Selectors4 logical combinations](https://www.w3.org/TR/selectors-4/#logical-combination),
[relational selectors](https://www.w3.org/TR/selectors-4/#relational),
[attribute selectors](https://www.w3.org/TR/selectors-4/#attribute-selectors).
