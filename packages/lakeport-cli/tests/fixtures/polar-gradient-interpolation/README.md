# Frozen polar-gradient references

This extends the existing gradient-interpolation fixture with18 cases and306
required paint probes. Inputs were frozen and original browser screenshots
captured before native implementation. All four hue paths, Oklch/LCH, wrapped
and equal hues, alpha, explicit missing hue, authored low chroma, radial geometry,
direction/method order and custom-property/currentColor chains are included.
Four malformed grammar controls are separate from valid held conic geometry.

Reuse `../gradient-interpolation/capture.js` and `sample_reference.py`, with
two-case batches, viewport640×480, actual DPR2 and original1280×960 PNGs.
`generate_native_fixture.py` emits ordinary CSS for the real LPCS compiler;
`lakeport-desktop/linux/tests/generate_gradient_cases.py` retains used dimensions
and device phase when generating the native matrix. No expected pixels come
from the native implementation. Every probe remains required at tolerance1.

The frozen `*-powerless` names describe authored near-achromatic inputs. CSS
Color4 §4.4.1 preserves manually authored powerless hue in the same space;
conversion has different missing-component handling. Do not silently replace
those cases with converted colours to obtain a passing result.

Current implementation and explicit failures are described in
[implementation222](../../../../../docs/implementation/222-native-polar-gradients.md).
