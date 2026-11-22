# Frozen missing-component interpolation inputs

Twelve cases and204 required probes cover direct analogous axes, complete and
partial residual sets, cross-space missing colours, alpha and nested mixing.
Inputs and original DPR2 browser screenshots were frozen before the shared C
correction. Expected pixels never come from native output.

Use `../gradient-interpolation/capture.js`, two-case batches and640×480 CSS
viewport at actual DPR2, then sample the original1280×960 PNGs with
`sample_reference.py`. Generate ordinary CSS/LPCS with `generate_native_fixture.py`
and native tables with `lakeport-desktop/linux/tests/generate_gradient_cases.py`.
Every probe remains required at channel tolerance1, including the two highly
saturated missing-alpha cases which still fail strict native/browser comparison.

The numeric counterexample test is `linux/tests/color_missing_test.c`. The
[implementation record](../../../../../docs/implementation/223-native-missing-colour-components.md)
distinguishes corrected semantics, executed results, browser-path diagnostics
and the still-unverified schema3 integration.
