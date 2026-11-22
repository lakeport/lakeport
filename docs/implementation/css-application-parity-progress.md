# CSS application parity progress

Status: 2026-11-17. The [standards target](css-standards-target.md) remains active.
This records executed progress and failures, not full CSS or platform support.

The actual `examples/tailwind-parity` app passed a fresh41-module check and Linux
and compiled-Lean-Wasm web builds. Linux produced640×640 headless PNGs for the
initial state, hover, pointer leave, two explicit media environments and dark
theme toggling through the actual application click handler. The complete Linux
bundle is retained at
`/home/ubuntu/.cache/lakeport/tasks/css-selectors/parent/app-linux-subject-v3/`.
Its retention manifest pins the executable, LPCS, fonts and application metadata;
this is not a retroactive source-closure proof for every build input.

Live browser comparison exposed a web event routing bug: a typed semantic button
sent legacy capture and the executed Lean runtime refused it with `wrongKind`.
`LakeportSession.press` now routes typed elements through the indexed click
event. A real browser click then advanced generation2/commit1, changed the theme
to dark and reported no refusal. The added transport regression plus existing
web tests passed22 checks; the three CLI web-runtime suites passed after the fix.
Legacy buttons keep their existing event path.

Native pointer testing exposed a separate bug: hitting raw text did not hover
its ancestor button. Linux/Windows layout providers now aggregate hover and
active states through descendant queries; D2D motion matching uses the same
ancestor semantics. Focus remains local. Linux14 ASan/UBSan checks and Windows14
actual DirectWrite-layout checks pass; D2D's new motion controls pass9 checks.
The Windows receipt is
`/home/ubuntu/.cache/lakeport/tasks/css-interactions/windows/receipt.json`
(SHA256 `eeff3d4579e595c0367076c5386dc796b56f84becfb1d63adaff383f7963b10b`).
The full Windows host's retired-header integration remains a separate gate.
Mobile interaction aggregation and actual device rendering need their own
receipts; earlier supplied-state selector results do not establish those paths.

Linux headless `--pointer x y` uses production motion/hit testing, ordered with
click actions. `--media-environment mask` independently overrides the documented
[136 requirement bits](136-lpcss-v1-and-styled-wire-contract.md); unknown bits,
contradictory masks and nonfinite pointer coordinates are rejected. The default
headless environment still has no hardware input backend. In the real app,
desktop-capable hover changes12807 pixels; leaving the button, a non-hover
capability with the same pointer, and two theme clicks each restore the initial
image exactly. These are interaction observations, not whole-image browser parity.

The following comparison describes the retained application executable before
the subsequent shadow and precision-gradient changes. Strict sampled paint
comparison against the actual browser remains **failed**.
Flat backdrop, panel, palette, ring, button and transform-interior samples agree
within the fixed one-channel tolerance. The gradient midpoint differs by2 and
shadow samples differ by up to11. No failure was excluded or tolerance fitted.
The gradient still encounters the explicitly unknown Lab-gradient support query;
the native expanded-ring shadow approximation needs a Gaussian-reference
implementation. CSS defines that shadow reference with sigma equal to half the
blur radius, plus clipping, spread and layer-order rules:
[CSS Backgrounds3](https://www.w3.org/TR/css-backgrounds-3/#shadow-blur).
Glyphs, geometry, other devices and complete utility painting remain separate
verification subjects.

The pinned progress receipt is
`/home/ubuntu/.cache/lakeport/tasks/css-selectors/receipt.json`
(SHA256 `c6272be30b9cdb182567fde014b81438ef2ae90114638dab292da2b898985faa`).
Its nested app-render report retains every sampled mismatch and failed initial
web click. It also pins the earlier34/34 full CLI pass; the new media producer's
19/19 CSS/LPCS checks and later whole-suite run have distinct subjects.
The media-fixed producer subsequently passed the complete35/35 CLI suite after
the web event correction. `parent/full-cli-v2-receipt.json` binds that result;
the shared subprocess executable matched the immutable parent SHA at both
observations. This does not transfer the test run to later native paint changes.

Before native shadow changes,25 frozen cases and1425 probes were captured from
the actual Chrome156 browser at DPR2. Original1280×960 screenshots, metadata and
sampled expected pixels are pinned by
`/home/ubuntu/.cache/lakeport/tasks/css-shadows/browser-dpr2-v2/receipt.json`
(SHA256 `1924fec1e9e47dd92e356cb053dbaabf60af8d8371a00a4dd35eeaaaf6f4b088`).
Earlier downscaled captures were rejected and retained; changing only case
packing allowed original-resolution capture. DPR1 remains unverified. These
references precede implementation and cannot themselves count as native passes.

Subsequent [shared Gaussian shadows](220-native-shadow-mask.md) replace the
expanded-ring approximation. Their corrected used-box/fractional-origin matrix
still fails 34 of 1425 Cairo probes and 32 Direct2D probes at tolerance 1.
The independent border matrix fails 2 of 684 probes on each backend. These are
retained paint failures, not excluded reference cases.

The [shared precision gradient module](221-native-precision-gradients.md) now
selects the validated Lab-gradient support enhancement and removes packed-stop
platform interpolation. The actual sample CSS and isolated production Cairo
callback match all three browser gradient interior probes exactly. Its broader
32-case matrix still fails the same 18 of 544 probes on C/Cairo/Direct2D.
This does not update the historical application executable's receipt: a fresh
current application build is blocked by the unresolved `Core.Presentation`
module closure. Fresh full-app rendering remains unknown until that closure is
restored. Mac work is deferred and mobile/shared-core migration remains held.

The closure gate above has since been cleared with a newly observed current CLI
(`293a02d79ae8…`), while the earlier failed build stays retained. Fresh official
Linux and compiled-Lean-Wasm web builds now pass, and both actual browser theme
clicks return no refusal. Fresh screenshots at640×640, browser DPR2 and native
DPR1, agree at all33 original paint samples across light/hover/dark. Native
hover changes14622 pixels; pointer leave, a non-hover environment at the same
pointer and two theme clicks restore the initial PNG exactly. The current CLI
suite passes35/35. See [221](221-native-precision-gradients.md) and the reusable
sample oracle for this newer subject. These results supersede the sample's
earlier paint failures, **not** the broader matrices' failed gates or unknown
full-image, glyph and other-platform parity.
