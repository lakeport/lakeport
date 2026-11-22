# 136 — `.lpcss` v1 Binary Stylesheet IR & `LPST` Styled Wire Envelope Contract

**Date:** 2026-11-12  
**Predecessors:** [134-cross-platform-css-cascade-and-native-styling-design.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/134-cross-platform-css-cascade-and-native-styling-design.md), [135-unified-project-layout-lp-tsx-and-package-model.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/135-unified-project-layout-lp-tsx-and-package-model.md)

Current pre-release interface authority is [214](214-pre-release-unfreeze-plan.md).
Wire2 and host runtime edits are allowed; receipt subjects and theorem guarantees
must be re-established after changes. **The LPST trailer sections below are
historical.** The schema3 complete-element implementation recorded in214 removes
the live native/web style trailer and independent style shadow. Presentation
travels in canonical complete props; native CSS reads a derived immutable query
projection. Do not implement a new consumer against the retired LPST contract.
The LPCSS binary sections and their dated extensions remain stylesheet contracts;
host integration and execution receipts retain their own exact source scope.

This specification defines the exact byte-level contracts shared between:
1. **`packages/lakeport-style/` + `packages/lakeport-cli/`** (Lean `StyledView` / `StyledRoot`, `.lp` TSX compiler, `.css` → `bundle.css` + `bundle.lpcss` compiler, Web generic runtime), and
2. **`packages/lakeport-android/`** (Generic Lynx-style Android Native CSS Cascade, Flexbox/Grid Layout & `android.widget.*` Renderer).

---

## 1. `LPST` v1 Public Reply Trailer Envelope

When `StyledRoot.step` produces an installed `Reply2` public frame (`LPRT` magic `0x5452504C` at offset 0), it appends an `LPST` style-patch payload and a 16-byte little-endian footer:

```text
+-----------------------------------+ 0
| Reply2 (Raw frame version 2)   |  replyLen bytes
+-----------------------------------+ styleOffset = replyLen
| LPST Patch Body                   |  styleLen bytes
+-----------------------------------+ styleOffset + styleLen
| styleOffset : u32 LE              |  (= replyLen)
| styleLen    : u32 LE              |
| lpstVersion : u32 LE (= 1)        |
| lpstMagic   : u32 LE (= 0x5453504C, "LPST") |
+-----------------------------------+ totalLen = replyLen + styleLen + 16
```

- **Capacity / Preflight Preservation:**
  - If `Classified.enter` returned `.preflight` or a 56-byte `RejectX` (`0x2500`), `StyledRoot.step` returns that frame unmodified (or, if `.preflight` / capacity failed, adds upper-bound `styleNeed` to `needPublic`).
  - If `Classified.enter` returned an installed `LPRT` frame of `replyLen` bytes, `StyledRoot` encodes the `LPST` patch (`styleLen` bytes). If `replyLen + styleLen + 16 > publicCap`, `StyledRoot` **does not advance `StyleShadow`** (and rolls back to `prior` while emitting a standard 56-byte `RejectX` capacity record with `needPublic = replyLen + styleLen + 16` and `needHeld = held.size`), so `runtime-abi.mjs` and `Lp2Session.java` grow-and-retry works using per-instance runtime reservations.
- **Host Decoding:**
  - If `pub.length >= 32`, first `u32 LE == 0x5452504C` (`"LPRT"`), and last `u32 LE == 0x5453504C` (`"LPST"`):
    - Read `styleOffset`, `styleLen`, `lpstVersion == 1` from `pub[pub.length - 16 .. pub.length]`.
    - Validate `styleOffset + styleLen + 16 == pub.length`.
    - Pass `pub.subarray(0, styleOffset)` to the `decodeReply2` decoder.
    - Pass `pub.subarray(styleOffset, styleOffset + styleLen)` to `decodeLpstPatch` and apply style updates to `ViewMirror` nodes **in the same atomic UI commit** as `Reply2.ops`.

### 1.1 `LPST` Patch Body Binary Grammar (Little-Endian)

Strings use `u16 LE byteLen` followed by UTF-8 bytes.

```text
patchCount : u32 LE
repeat patchCount times:
  op : u8
  if op == 1 (UPSERT_NODE_STYLE):
    nodeId        : u32 LE
    tagKind       : u8     // 0=div, 1=span, 2=header, 3=section, 4=main, 5=aside,
                           // 6=footer, 7=nav, 8=h1, 9=h2, 10=h3, 11=p,
                           // 12=button, 13=input, 14=textarea
    flags         : u8     // bit0(1)=draggable, bit1(2)=dropTarget, bit2(4)=multilineInput
    reserved      : u16 LE // 0
    dragPayloadId : u32 LE // 0 if not draggable
    dropZoneId    : u32 LE // 0 if not dropTarget
    className     : str16  // space-separated compiled class tokens (e.g. "TaskCard_card_3f91a0 flex gap-2")
    placeholder   : str16  // input/textarea placeholder ("" if none)
    varCount      : u16 LE
    repeat varCount times:
      varName     : str16  // includes leading "--", e.g. "--badge-bg"
      varValue    : str16  // raw CSS token value, e.g. "#ef4444"
    attrCount     : u16 LE
    repeat attrCount times:
      attrName    : str16  // without "data-" prefix, e.g. "priority" for data-priority="high"
      attrValue   : str16  // e.g. "high"
  else if op == 2 (REMOVE_NODE_STYLE):
    nodeId        : u32 LE
```

### 1.2 Standard Drag-and-Drop Inbound Message (`named` ID `2`)

When a user drags a node with `flags & 1` (`dragPayloadId`) and drops it onto an ancestor/target with `flags & 2` (`dropZoneId`):
- Both Web (`HTML5 dragstart/dragover/drop` + pointer fallback) and Android (`View.startDragAndDrop` / `OnDragListener` on long-press or drag handle) encode a standard `Request2.named` message with:
  - `messageId = 2`
  - `bytes = DataCodec.encodePayload` under `moduleEpoch = 0`, `code = .pair .nat .nat`, `term = .pair (.nat dragPayloadId) (.nat dropZoneId)`.

---

## 2. `.lpcss` v1 Binary Stylesheet Format (Little-Endian)

Produced at build time by `lakeport-cli` from global `app.css` (+ optional Tailwind v4 output) and component-local `*.css` modules (already rewritten to deterministic `<Module>_<localName>_<sha256_6>` flat class names).

To keep native runtime evaluation fast, deterministic, and dependency-free, `.lpcss` v1 uses a **string-table + pre-parsed rule table** binary layout:

```text
Header (24 bytes):
  magic       : 4 bytes = "LPCS" (0x5343504C LE)
  version     : u16 LE = 1
  flags       : u16 LE = 0
  stringCount : u32 LE
  ruleCount   : u32 LE
  keyframesCount : u32 LE (= 0 in v1)
  reserved    : u32 LE (= 0)

String Table (stringCount entries):
  repeat stringCount times:
    byteLen   : u16 LE
    utf8Bytes : byteLen bytes

Rule Table (ruleCount entries, already sorted in source order; cascade sorts by (important, layerOrder, specificity, sourceOrder)):
  repeat ruleCount times:
    layerOrder   : u16 LE       // 0 = unlayered (Note: per CSS Cascade L5, unlayered NORMAL beats layered NORMAL! Set layerOrder = 0xFFFF for unlayered normal, 0..N-1 for declared @layer order)
    sourceOrder  : u32 LE       // 0..ruleCount-1
    specificity  : u32 LE       // (idCount << 16) | (classAttrPseudoCount << 8) | tagCount
    mediaFlags   : u8           // bit0=hasMinWidth, bit1=hasMaxWidth, bit2=requireDark, bit3=requireLight
    minWidthPx   : f32 LE       // dp / CSS px
    maxWidthPx   : f32 LE       // dp / CSS px
    chainLen     : u8           // >= 1 compound selectors, ordered RIGHT-TO-LEFT (chain[0] matches target node; chain[1..] match ancestors/direct-parent)
    repeat chainLen times:
      combinatorToRight : u8    // 0 = target (for i==0), 1 = descendant (' '), 2 = child ('>')
      tagMatch          : u8    // 0xFF = any ('*'), else tagKind 0..14 ( plus 0xFE = :root )
      pseudoFlags       : u8    // bit0=:hover, bit1=:focus, bit2=:active, bit3=:disabled
      classCount        : u8
      repeat classCount times:
        classStrIdx     : u32 LE // index into String Table (without leading '.')
      attrCount         : u8
      repeat attrCount times:
        attrNameIdx     : u32 LE // e.g. "priority" for [data-priority="high"]
        attrOp          : u8     // 0 = exists, 1 = equals
        attrValIdx      : u32 LE // 0 if op==0
    declCount    : u16 LE
    repeat declCount times:
      propNameIdx : u32 LE      // canonical lowercase CSS property name or "--custom-prop"
      rawValIdx   : u32 LE      // normalized CSS value string (supports `var(--x, fallback)`, px, rem, %, fr, hex/rgb/rgba/hsl/transparent, keywords)
      important   : u8          // 0 or 1
```

### 2.1 Supported CSS Properties on Native (Lynx-Style Subset v1)

1. **Custom Properties & Cascade:** `--*` definitions on `:root` or any element; `var(--name)` and `var(--name, fallback)` resolved after cascade & inheritance per element.
2. **Layout (Flexbox & Grid):**
   - `display`: `flex` | `grid` | `none` | `block`
   - `flex-direction`: `row` | `column`
   - `flex-wrap`: `nowrap` | `wrap`
   - `justify-content`: `flex-start` | `center` | `flex-end` | `space-between` | `space-around`
   - `align-items` / `align-self`: `stretch` | `flex-start` | `center` | `flex-end`
   - `flex-grow`, `flex-shrink`, `flex-basis`, shorthand `flex`
   - `grid-template-columns`: e.g. `1fr`, `repeat(3, minmax(0, 1fr))`, `1fr 1fr 1fr`, `minmax(0, 1fr)`
   - `gap`, `row-gap`, `column-gap`
   - `width`, `min-width`, `max-width`, `height`, `min-height`, `max-height` (`px`, `rem` at `1rem = 16dp`, `%`, `100vw`/`100vh`, `auto`)
   - `padding`, `padding-top/right/bottom/left`, `padding-inline`, `padding-block`
   - `margin`, `margin-top/right/bottom/left`, `margin-inline`, `margin-block`
   - `overflow`, `overflow-y`, `overflow-x` (`visible` | `hidden` | `auto` | `scroll`)
   - `position`: `relative` | `fixed` | `absolute` (`top`, `right`, `bottom`, `left`, `inset`, `z-index` — enabling overlays, drawers, modals, and sticky bars!)
3. **Visual / Box Decoration:**
   - `background` / `background-color` (solid colors + `linear-gradient(...)`)
   - `border`, `border-width`, `border-top/right/bottom/left-width`, `border-color`, `border-style`
   - `border-radius`, `border-top-left-radius`, etc. (`9999px` pill clamping supported)
   - `box-shadow` (mapped cleanly to elevation / shadow drawable)
   - `opacity`
4. **Typography (Inheritable Across Ancestors per CSS Spec!):**
   - `color` (inherited!)
   - `font-size` (inherited!)
   - `font-weight` (`400`..`800`, `normal`, `medium`, `semibold`, `bold` — inherited!)
   - `line-height` (inherited!)
   - `letter-spacing` (inherited!)
   - `text-align` (`left` | `center` | `right` — inherited!)
   - `text-transform` (`uppercase` | `lowercase` | `none` — inherited!)
   - `text-decoration` (`line-through` | `underline` | `none`)
   - `white-space` (`nowrap` | `normal`) / `text-overflow: ellipsis`

## 3. Registered properties and hover media extension (2026-11-16)

The original grammar above remains the baseline for files with no extension flag.
New writers set LPCS header `flags & 1` when a registration table exists and store
its count in the formerly reserved final header word. After the keyframes table,
append that many records:

```
nameStrIdx : u32 LE
syntaxStrIdx : u32 LE
inherits : u8                 // 0 or 1
initialValueStrIdx : u32 LE   // 0xffffffff = absent
```

Registration is stylesheet metadata, not a root declaration. Native resolution
must distinguish registered initial values and non-inheritance from ordinary
inherited custom properties. Unknown header flags, invalid indices and invalid
inheritance bytes are rejected. Producers forward metadata through both
`compile-lpcss` and the application bundle pipeline. Files without registrations
retain the previous header and table layout. This changes required reader
capabilities; release clients before serving extended files to them.

Rule media flag `0x10` requires a hover-capable primary input. Desktop uses its
pointer capability; touch targets default to false and expose an explicit viewport
capability. Do not infer media capability from the current node's hover state.
Other unrepresented media conditions produce compiler diagnostics.

See [real Tailwind coverage](213-tailwind-v4-native-coverage.md) for fixtures,
verification boundaries and remaining unsupported native features. This extension
does not establish complete CSS or Tailwind rendering parity.

## 4. Discrete media-environment requirement vector (2026-11-16)

Header flag bit 1 (`flags & 2`) enables a vector appended after keyframes and
registered properties. There is exactly one `u32 LE` mask per encoded rule, in
rule-table order. No extra count is needed: `ruleCount` determines its length.
Bits combine by conjunction. A rule retains its legacy width/scheme/hover fields
and must also satisfy every vector requirement. Unknown bits, truncated vectors
and trailing bytes are rejected. Files without requirements omit this flag and
vector, retaining their earlier layout. Native packagers validate the full shared
decoder contract. Readers must be deployed before serving these files.

| Bit | Environment requirement |
| --- | --- |
| 0 | screen output |
| 1 | print output |
| 2 | reduced motion requested |
| 3 | no reduced-motion preference |
| 4 | primary pointer can hover |
| 5 | primary pointer cannot hover |
| 6 | no primary pointing device |
| 7 | coarse primary pointer |
| 8 | fine primary pointer |
| 9 | some pointing device can hover |
| 10 | no pointing device can hover |
| 11 | no pointing devices available |
| 12 | some coarse pointing device available |
| 13 | some fine pointing device available |

The known mask is `0x3fff`. Primary-pointer requirements are distinct from the
union of available devices: a hybrid environment can satisfy both bits 12 and
13. `any-pointer: none` is exclusive of them. Screen and print output contexts
are distinct. Reduced-motion settings are independent of animation duration or
current node state. Missing platform evidence must not be substituted with a
claim of hardware detection. Explicit environment overrides support deterministic
headless and cross-target cascade tests.

The semantic references are [Media Queries Level 4](https://www.w3.org/TR/mediaqueries-4/#any-input)
and [Level 5 reduced motion](https://www.w3.org/TR/mediaqueries-5/#prefers-reduced-motion).
The current Lean parser represents conjunctive discrete features, comma-separated
alternatives, and negation of binary discrete atoms. Negated three-state pointer
features and compound negations remain diagnostics until represented faithfully.
The optimized `not all and (hover: hover)` form and corresponding single binary
feature forms lower to the same complements as `not (hover: hover)`, preserving
the enclosing condition. This does not generalize to negating compound queries.
CSS keyword token boundaries and comments matter: `not(...)` is not unary NOT.

## 5. Structural selector tests and sibling relationships (2026-11-16)

Header flag bit 2 (`flags & 4`) enables extended selector compounds. For every
compound in every rule, append after its existing attribute entries:

```
testCount : u8
repeat testCount:
  kind : u8
  negated : u8       // exactly 0 or 1
  a : i32 LE
  b : i32 LE
```

The header known-flags mask is now 7. With this flag absent there is no testCount
byte and the original compound layout remains unchanged. The writer sets flag 4
when any compound has structural tests or any chain uses a sibling relationship.
Unknown kinds, invalid negation bytes, truncated records and nonzero coefficients
for an only-child/type test are rejected. Negative coefficients use two's
complement signed 32-bit encoding and round-trip independently of source text.

| Kind | Test |
| --- | --- |
| 1 | nth-child(An+B) |
| 2 | nth-last-child(An+B) |
| 3 | only-child; coefficients must both be zero |
| 4 | nth-of-type(An+B) |
| 5 | nth-last-of-type(An+B) |
| 6 | only-of-type; coefficients must both be zero |

The sibling index is 1-based and must equal `a*n+b` for some integer `n >= 0`.
Use sufficiently wide arithmetic for signed coefficients, including `INT32_MIN`.
First/last and odd/even aliases lower to these tests. Tests in a compound combine
by conjunction. A negated test inverts its result once. The compiler can represent
negated lists of atomic structural tests, but must diagnose a negated conjunction
that would require disjunction rather than incorrectly toggling every operand.

Sibling counting uses semantic element order. Raw text, document wrappers and
generated pseudo-elements are excluded; display:none/contents elements still
count. A genuinely parentless element is a singleton sibling group under
[Selectors Level 4](https://www.w3.org/TR/selectors-4/#child-index). A node whose
nonnull parent does not list it is inconsistent context, not a valid singleton;
negation must not convert that missing context into a successful match.

With flag 4, `combinatorToRight` additionally accepts 3 = adjacent sibling (`+`)
and 4 = general sibling (`~`). Without flag 4, those codes remain rejected.
The right-to-left chain still identifies the subject at index zero; sibling
relationships search preceding semantic element siblings, never following ones.
See [CSS Syntax An+B](https://www.w3.org/TR/css-syntax-3/#anb-microsyntax) for
coefficient token boundaries. This extension does not yet represent arbitrary
nested selector predicates, filtered nth-child `of S`, or checked-state metadata.

A pseudo-element's selector subject is its originating element. Structural tests
and ancestor/sibling axes therefore resolve the origin, while pseudo-element bits
still match the generated wrapper. Inheritance uses the originating element as
the style parent. These are distinct relationships: treating the inheritance
parent as a selector ancestor can falsely match descendants and break child or
adjacent-sibling selectors. Native query objects carry an explicit origin;
implementations must not infer it from shared style-record pointers.

Native `:root` currently represents a surrogate document style node. Combining
that selector with new structural tests is explicitly diagnosed until actual root
element identity is represented. This limitation does not change singleton rules
for ordinary parentless elements or the order of semantic children under the
native document wrapper.

## 6. Placeholder pseudo-element capability (2026-11-16)

Header flag bit 3 (`flags & 8`) advertises `::placeholder` support. It adds no
bytes to compound records. This extension initially raises the known-flags mask
to 15 (superseded by §7); flag 4 still
independently controls structural-test records. Legacy files retain their earlier
layout. The writer sets flag 8 when any selector uses placeholder bit `0x40`.

The pseudo-element mask becomes `0x70`. Valid pseudo-element portions are exactly
zero, `0x10` (before), `0x20` (after), or `0x40` (placeholder). Low four bits remain
interaction-state requirements. Bit `0x80`, multiple pseudo-elements in one
compound, pseudo-elements on ancestor compounds, and placeholder without header
flag 8 are rejected. Older readers reject the new capability instead of accepting
styles they cannot apply. Deploy reader support before supplying these artifacts.

Placeholder selectors use the input as their explicit originating element for
structural, ancestor and sibling tests. Placeholder paint is not an additional
semantic/layout sibling. Its computed style remains distinct from the input's
entered-text style and owner opacity. CSS property support and native widget
mapping need their own evidence; retaining a placeholder rule is not proof that
every declaration affects pixels.

The semantic reference is [CSS Pseudo-Elements Level 4](https://www.w3.org/TR/css-pseudo-4/#placeholder-pseudo).
It permits first-line property families with inline-layout exceptions, including
font, colour, opacity, background and typesetting/decoration properties. Native
implementations must inventory unsupported members rather than claim full
pseudo-element conformance from a foreground-colour test. Interactive display
policy and static-print placement also remain separate verification subjects.

## 7. Supports condition programs (2026-11-16)

Header flag bit 4 (`flags & 16`) appends one condition program per rule, in
rule-table order, after registrations and the optional media-requirements vector.
The known-flags mask is now 31. Existing rule/compound records and the header
registration count are unchanged; files without flag16 have no appended programs.

Each program starts with `instructionCount:u16 LE`, then postfix instructions:

| Opcode | Following payload | Operation |
|---|---|---|
| 1 | property string index u32 LE, value string index u32 LE | Declaration feature query |
| 2 | none | NOT |
| 3 | none | Binary AND |
| 4 | none | Binary OR |
| 5 | raw query string index u32 LE | Recognized query with unresolved native evaluation |
| 6 | raw query string index u32 LE | General-enclosed, defined false by CSS |

The existing string table owns all payload strings. Programs are limited to 256
instructions and 64 stack results. An empty program means true. A nonempty
program must finish with exactly one result. Unknown opcodes, invalid indices,
empty property/query strings, stack underflow/overflow, excess counts and
truncation are rejected. Declaration values may be empty, including `--empty:`
(true for supported custom properties) and `color:` (false).

Native evaluation uses true, false and unknown. NOT preserves unknown. AND is
false if either operand is false; OR is true if either is true; otherwise unknown
propagates unless both operands determine a boolean result. Only a true complete
program admits its rule; media and selector requirements must also match.
Unresolved native capabilities remain explicit diagnostics/inventory gates.
Unknown cannot become true merely through negation. Support queries evaluate
property/value capabilities independently of the current cascade or variable
environment. A dispatch entry alone does not prove a feature works.

Nested `@supports` groups combine with AND. The compiler retains guard programs
and source origins in JSON. Homogeneous AND/OR chains require CSS grouping;
`!important` on a query declaration does not change support. Conditional
registrations/keyframes and new layer establishment remain explicit gates rather
than being hoisted unconditionally. Reader implementations and independent
malformed-file checks preceded the development producer rebuild. Installed-client
release compatibility and whole-application integration remain separate gates;
older readers continue to reject flag16. See [218](218-native-supports-conditions.md)
for the implementation scope, capability evidence and remaining conditions.

## 8. Recursive selector predicates and attribute matching (2026-11-17)

Header flag bit 5 (`flags & 32`) enables the recursive compound grammar in
[219](219-native-selector-predicates.md). The known-flags mask becomes63. With
this flag every attribute's existing name-index:u32, operator:u8, value-index:u32
record is followed by flags:u8 and namespace:u8. Operators0..6 are existence,
equality, whitespace token, dash prefix, prefix, suffix and substring. Flags0,1,2
mean default-sensitive, ASCII-insensitive and explicitly sensitive. Namespace0
uses the existing short data-attribute name; namespace1 uses a full standard
attribute name from a distinct host query interface. It is not an XML namespace.

After attributes and optional flag4 structural records, every compound has
predicateCount:u8 followed by recursive predicate records. Each record contains
kind:u8 (1 is,2 where,3 not,4 has), branchCount:u8, then branches containing
leadingCombinator:u8, chainLength:u8 and full right-to-left compound records.
Leading combinator is0 for absolute logical arguments,1..4 for HAS relative
descendant/child/adjacent/general-sibling arguments. Flag4 still independently
controls structural records and sibling edges inside compound chains.

Readers reject invalid operators, flags, namespaces, indices, pseudo-elements in
arguments, nested HAS, malformed chains and excess budgets. Limits are32
predicates per compound,64 branches per predicate,255 compounds per chain,
16 predicate levels and4096 total compounds per rule. Only IS/WHERE may have
zero branches, which match nothing. Full validation details are normative in219.
Files without flag32 retain their earlier exact encoding.

Logical matching preserves independent argument paths and uses three-valued
results when necessary metadata is unavailable. NOT cannot turn unknown into
true. WHERE has zero specificity; IS/NOT/HAS use maximum argument specificity.
Standard attributes require actual known-present/known-absent/unknown metadata;
they must not be aliased into data attributes. Advanced matching must preserve
ASCII-only folding, CSS token whitespace and the already-short data name.
Reader, computed-value and whole-application evidence remain separate gates.

## Reader-first extensions 128/256, source adopted 2026-11-18

The CLI decoder source now recognizes the candidate known-flags mask 511.
Production native reader/painter adoption and producer activation remain gated;
this reader change does not authorize deploying either extension to old clients.
The shared CLI binary selection is unchanged by this work.

Flag128 appends one ordered descriptor vector per registration after the earlier
optional tables. Each begins with a u16 count; FFFF means no descriptor vector.
Other counts, including zero, are followed by that many name-index:u32,
value-index:u32, important:u8 records. Indices use the existing string table;
important is 0 or 1. Flag128 requires flag1 and a nonempty registration table.
Duplicate registrations and incomplete descriptor sets are retained for native
admission, rather than prematurely deduplicated or treated as admitted defaults.
Legacy tables retain their earlier duplicate/missing-initial validation.

Flag256 distinguishes CSS HTML(FD), BODY(FC) and :root(FE). FC/FD refuse decoding
without flag256. These are CSS identities, not new Core element transport tags.
Decoded rules retain `requiresDistinctRootContext`; registrations retain ordered
descriptors and `requiresDescriptorAdmission`. The current legacy encoder refuses
these requirements explicitly. The CSS parser and existing emitted bytes remain
unchanged until matching native contexts/readers/painters are ready.

The isolated current CLI rebuild passes all 21 existing CSS/LPCSS tests and 818
reader/metadata/malformed-input checks. A fresh promoted-source runner repeats 818;
the rebuilt reader CLI passes the full 40/40 suite with the default private SSG
fixture and no override. Real Tailwind nested/optimized legacy output remains
byte-identical. Evidence: `css-registration-grammar/reader-adoption-v1/receipt.json`
SHA-256 `f90e6c92bc508ebfa9b8a70e7c8cb0ca2d3bc468b0dc808885e4f647362a0be3`;
full-suite-v5 SHA-256
`bc73a5c91da6ef5b46149171aaa23ab00bab1ae865d05bb373369f70d28a692a`.
These tests do not prove native consumption or rendering of the new extensions.

## 9. Container size queries, flag 512 (2026-11-18)

Header flag 512 adds one container-query record per rule after every earlier
optional table. Its layout, validation, semantics and evidence are in
[257](257-container-size-queries.md). The native C reader's known-flags mask is
now `127 | 512`. Packagers check that mask through the single constant
`LpCss.nativeReaderFlags`. Stylesheets without container rules do not set the flag
and are byte-identical to earlier output.
