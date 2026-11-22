# Large gradient raster controls

`large.css` compiles through the ordinary LPCS producer. Use `large_cases.inc`
as the generic native gradient harness's `gradient_cases.inc` to check actual C,
Cairo and Direct2D paint at full-HD and exact4M-pixel dimensions.

The six expected pixels are analytical opaque hex/encoded-sRGB values, not browser
captures. The middle DPR2 texel is sampled at normalized progress1024.5/2048,
so red→blue packs to `0xff7f0080`. Dimensions come from the explicit test request;
this does not test layout or synthesize a DPR1 browser reference.

`linux/tests/gradient_resource_test.c` separately tests memory/work refusal and
cleanup, including64-stop work exhaustion at a size within the memory cap.
See [implementation224](../../../../../docs/implementation/224-native-gradient-work-budget.md)
for the exact counter units, preserved bounds and incomplete gates.
