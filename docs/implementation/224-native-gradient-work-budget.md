# Native gradient raster work budget

Status: 2026-11-17. The shared C gradient rasterizer now charges actual work
instead of rejecting every raster above one million pixels. This admits common
full-HD and DPR2 backgrounds while preserving the existing memory and work bounds.

## Bounds and failure contract

Memory admission still limits scale to8, each axis to4096 and total pixels to
4,194,304: at most16 MiB of owned premultiplied pixel data per raster. The per-call
work budget remains128,000,000 logical units. A local checked counter charges
each stop probe, interpolation including an optional hint, output conversion/gamut
check, original-clip delta check and gamut-search iteration as they occur.
An ordinary in-gamut two-stop ramp no longer pays for64 absent stops and64
absent gamut iterations at every pixel. Public single-colour/sample API signatures
and computed styles are unchanged; there is no shared mutable budget.

On exhaustion, the unpublished buffer is freed and output is empty. A later call
gets its own full budget. Callers must free an owned raster before reusing its
output slot, as clarified in the header. This is raster failure cleanup, not a
whole-frame or mirror-install atomicity proof. Axis, area, scale and phase checks
still precede allocation. Raster sizes above the memory limit remain an explicit
RESOURCE gate; this does not establish arbitrary-resolution/tiled rendering.

## Verification

The resource regression prepares the same valid inputs against the old and new
kernels. Before, three of13 executed checks fail: simple1920×1080, a1024×1024
gradient at DPR2, and a later valid large call. Two pixel assertions are skipped
because no raster was produced. After, all15 checks pass under ASan/UBSan and in
a release build. They also cover the4096-axis/4M-area limits, fractional phase
crossing the area limit, actual128M stop-probe exhaustion without partial output,
and budget isolation between calls. The first test build's missing-loop-braces
warning/error is retained separately; it was corrected before the before/after
behaviour comparison.

Two ordinary CSS classes compile through the actual LPCS producer with two rules
and zero warnings. The direct C raster and production Cairo/Direct2D painters
each pass six exact analytical pixel probes: opaque `#123456` at full HD, and the
encoded-sRGB red→blue ramp at the exact4M-pixel cap. These verify actual large
bitmap upload as well as kernel allocation. Expected values come from authored
hex and analytical sRGB interpolation, **not** browser PNG references. The D2D
supplement enlarges only its test target; production paint/engine objects remain
the same frozen ones used by the other checks.

All existing pixel output is preserved: every decoded pixel in62 Cairo images
(4,064,514 pixels) and62 D2D images (12,697,600 pixels including test-target padding)
matches that backend's preceding missing-component checkpoint exactly. This is
same-backend regression evidence, not a browser parity pass. The complete204,
306 and544 probe matrices still retain34,30 and18 browser mismatches respectively.
All numerical, missing-component, polar, ownership and support controls pass.

On this Linux machine, the entire15-check release resource suite takes about
0.77 seconds and peaks at18,576 KiB child RSS. That includes multiple large
rasters and deliberate work exhaustion; it is neither a per-raster timing nor a
frame-rate guarantee. The initial timing wrapper was unavailable; the retained
measurement uses a fresh Python process with one child, `perf_counter` and Linux
`RUSAGE_CHILDREN`. No dependency or runtime fallback was introduced.

## Scope

This changes only the CSS-owned C kernel, its public header's contract comment
and tests. No LPCS fields, Core, semantic decoder, transport or layout algorithms
change. Platform engine ports remain held, Mac deferred. Verification uses the
same earlier pinned DTO/paint seam to avoid concurrent schema3 transport work;
it is not a current complete-element host/application receipt. Cache/frame-rate,
larger-than4M raster support and the outstanding paint/platform gates remain open.

Windows evidence is sealed at
`/home/ubuntu/.cache/lakeport/tasks/css-gradient-work/windows/receipt.json`, SHA256
`08f2194aabd6e5ef0c5e597158ad9a635c5929f7b6b3638d17e8229d4dba6784`.

The parent aggregate is
`/home/ubuntu/.cache/lakeport/tasks/css-gradient-work/receipt.json`, SHA256
`507dbe39ba528bd3257173578fcfc69f949bc6a08e697a7692ac70f4fd82c9d8`.
It pins378 artifacts and verifies73 nested Windows bindings with no mismatches.
The current CSS-owned changed files match their frozen tested snapshot.
