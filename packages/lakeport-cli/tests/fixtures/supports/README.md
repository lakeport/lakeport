# Supports references

`expected-chromium156-srgb.json` was captured in the shared managed browser
before native Lab/LCH mixing or supports evaluation was implemented. Query truth
uses CSS.supports. Colour values use a one-pixel sRGB/unorm8 Canvas conversion,
not glyph sampling. The canvas was attached and had computed owner colour
rgb(18,52,86), which is essential for currentColor. DPR2 and the browser user-agent
are recorded; the browser reported no P3 gamut. The owned tab was closed.

These browser results do not define native feature availability. In particular,
the browser supports selector() while the initial native condition program keeps
it as an explicit unknown capability. Unsupported native declaration capabilities
must be inventoried independently rather than copying browser truth.

The Lab/LCH comparison tolerance is fixed at one per channel. Canvas alpha
premultiplication/unpremultiplication can itself introduce a one-unit difference.
Larger differences remain failed/unknown gates; do not change expected values or
exclude cases to obtain a pass. The reference does not establish wide-gamut,
full-precision colour representation, glyph or whole-application parity.

`../css/supports.css` exercises guarded cascade, registered custom properties,
nested boolean groups, invalid literal declarations, general-enclosed false,
opaque unknown, media and placeholder capability composition. Opaque queries
are deliberate incomplete gates, never unconditional rules.
