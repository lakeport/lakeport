# Selector references

`cases.json` defines a closed element tree, raw-text nodes, data attributes and
complete standard-attribute maps (including each node's id). `capture.js` was
executed in the managed Chrome156 browser against that fixture; its raw results
are `expected-chromium156.json`. The owned tab was closed. This is independent
DOM matching/computed-style evidence, not native glyph or application parity.

Compare every one of the 61 queries for which Element.matches returned a result.
Four queries have invalid NOT/HAS syntax, including forbidden nested HAS; these
must stay explicit compiler/parser gates. The fifth SyntaxError is the standard
explicit-sensitive s attribute flag, which this Chrome does not implement. Native
s flag behavior is a separate spec control, not a browser-match pass. Do not hide
other mismatches by changing this fixed partition or discarding queries.

CSS.supports(selector(...)) is deliberately recorded separately. It can return
false for forgiving/empty functions even though Element.matches accepts the
selector and produces a result. The matching oracle is Element.matches.

`reference.css` gives each query its own --case-N marker. These markers are
registered with inherits:false and no universal-syntax initial value, so a
marker cannot leak to descendants. The remaining stylesheet is the browser's
specificity/pseudo-origin control, followed by an unmatched rule that exercises
registration, legacy hover media, structural tests, placeholder and supports.
The actual producer artifact has header flags61: its hover condition uses the
legacy media field and does not require the discrete-media vector's flag2.
Flag63 composition is covered separately by manual reader cases and the actual
nested Tailwind fixture; do not infer that header from this source alone.
Invalid source selectors remain present to verify explicit diagnostics.

Complete standard attributes in the native comparison tree are explicit query
inputs. They do not prove production hosts can supply all of those attributes.
Current hosts may derive disabled from actual control enabled state; unsupported
ARIA/hidden/type/direction/ID sources remain unknown and must not become matches
through negation. Standard attributes must not be tunneled through data-*.

The cases also cover independent complex ancestor paths, relative following
siblings, structural tests excluding raw text, all data attribute operators,
ASCII-only name/value folding, vertical-tab/NBSP nonseparators, data-data-x,
maximum argument specificity and WHERE's zero specificity.
