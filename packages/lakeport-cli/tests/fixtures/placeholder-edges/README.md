This fixture separates placeholder IACVT from ordinary parse-time invalid values.
The independent expected JSON comes from an owned T3 managed preview tab running
Chrome 156 at 1280x800, DPR 2, light/sRGB. It records computed styles and 1px sRGB Canvas
RGBA, not native glyph painting. The tab and task HTTP server were closed.

`edge.css` controls owner colour #123456 and leaves the `absent` case without an
author placeholder rule. Both input and textarea are checked. `native-fixture.css`
is an unchanged snapshot of the production test CSS named in the manifest. Its
HTML input is the first child of div.parent, its value is empty and placeholder
is Search. The same input is sampled unfocused/focused and with inline --hint:red.
The document palette and @property registration stay intact. Print is not active.

`reference.js` is the actual browser sampling method. The source/expected hashes
are pinned in `manifest.json`. Run:

    python3 packages/lakeport-cli/tests/placeholder_edge_reference_test.py

The UA absent colour 117/117/117 and browser gamut conversion are this captured
browser subject, not universal OS defaults. Preserve native differences rather
than modifying the expected values to match a native implementation.
