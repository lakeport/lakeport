# Independent text wrapping and whitespace state: candidate

The initial candidate described below was task-only. The dated live adoption
checkpoint at the end records its subsequent promotion and exact limits. The
earlier grammar fix is [249](249-white-space-grammar-and-native-mode-mapping.md).
The broader Tailwind and all-platform conformance gates remain open.

`text-wrap: wrap` cannot be implemented correctly by resetting `white-space` to
`normal`: doing so loses independently preserved spaces and segment breaks.
The candidate therefore adds four computed fields to `LpComputedStyle`:

```c
LpWhiteSpaceCollapse white_space_collapse;
LpTextWrapMode text_wrap_mode;
LpTextWrapStyle text_wrap_style;
uint8_t white_space_trim;
```

The existing `white_space` enum becomes a derived paragraph/paint projection.
Its five modes do not represent every combination. Unrepresentable values stay
in the new fields and produce explicit lowering diagnostics; the projection uses
an explicitly approximate `normal` fallback. No alternate cascade, declaration
query, unchecked allocation path or private platform parser is added.

The [CSS Text 4 white-space shorthand](https://www.w3.org/TR/css-text-4/#white-space-property)
expands into collapse, wrap mode and trim, leaving wrap style unchanged. The
[text-wrap shorthand](https://www.w3.org/TR/css-text-4/#text-wrap) expands into
mode and style, leaving collapse and trim unchanged. Existing declaration
priority, variable substitution, revert-layer and checked allocation machinery
operate on the resulting longhands. Trim is noninherited; explicit `inherit`
still copies it. The other three fields inherit independently.

For example, `white-space: pre; text-wrap: wrap` retains preservation and produces
the existing `pre-wrap` projection. `text-wrap-style: balance; white-space: normal`
retains the balancing request. `text-wrap: wrap` resets style to `auto`. Invalid
substitution keeps the winning shorthand's priority across all of its longhands.
These distinctions are executable regression cases, not just proposed behavior.

Non-auto wrapping styles, trimming, additional collapse modes and
`preserve-breaks nowrap` remain paragraph implementation gates. Inherited
unsupported computed state also remains diagnosed; when its original source
is unavailable, the diagnostic uses `LP_CSS_SOURCE_UNKNOWN` rather than inventing
declaration provenance. Native supports queries for the new properties remain
unknown for valid grammar and false for recognized invalid grammar. Typed
metadata alone does not advertise a paragraph capability.

The current candidate passes 239 independent computed-state/cascade checks and
161 injected allocation failures under GCC ASan/UBSan with stock leak detection.
Failures preserve destination and deep-owned parent values and issue one
resource diagnostic. Clang C11 strict source checks pass. Real Tailwind 4.3.5
`text-wrap`, `text-nowrap`, `text-balance` and `text-pretty` rules in both output
modes reach the independent state with expected diagnostics under ASan/UBSan.
Full-import compiler warnings and unknown preflight selector context remain
recorded; no zero-warning Tailwind gate is claimed.

The existing Android projection generator, run only in the isolated source tree,
copies all four additional fields and passes its stale-output check. Strict
host and arm64/x86_64 Android API24 shared C/JNI links pass. An actual JNI/JVM
owning-frame test verifies all new fields, strict unsupported-style refusal,
permissive metadata/diagnostic retention and an unchanged prior snapshot. Java
compiles with warnings as errors, and the JVM runs with `-Xcheck:jni`. Its metrics
are synthetic test facts; this is not Android text shaping, an Activity test, an
APK/device test or JNI sanitizer evidence.

Promotion still requires migrating tests that manually construct parent styles
to populate canonical component fields, the affected CSS-wide/layout/frame
regressions, current native consumer checks and coordinated regeneration of the
live Android projection. No compatibility inference from an independently
mutated `white_space` projection should replace those migrations. The candidate
does not change checked cascade/frame signatures, LPCS encoding, layout
algorithms, renderer lifecycle/adoption or HMR hooks. No live generated projection
or shared CLI was changed.

Source, scripts, binaries and evidence:
`/home/ubuntu/.cache/lakeport/tasks/css-registration-grammar/text-wrap-v1/`.
Candidate C SHA-256:
`81f31c9c8345fed467a264d243197af91658d6e594b53da6b897798beb68dea1`.
Candidate header SHA-256:
`e08a11a9cbd498a9b859999e10cf8984cdac7e62306180abf776c930f3f1d76e`.
Receipt SHA-256:
`ffe844b5b5c4cc796b8fc4af8196065c06888922357995d26a850d7bd6b322e2`.
The initial JVM compile attempt omitted existing fixture dependencies; that
failure is retained separately from the completed compile/run.

## Live adoption checkpoint (2026-11-18)

The C/header candidate is now live, together with canonical component-based
parent fixtures, stronger CSS-wide expectations and regenerated Android snapshot
projection. The generator passes `--check`. Checked function signatures and LPCS
encoding are unchanged. Renderer lifecycle/adoption and HMR code were preserved;
the HMR owner was notified before header/projection promotion.

A fresh current-source snapshot passes 239 independent wrapping checks, 161
wrapping allocation failures, 161 earlier whitespace checks, and 208 whitespace
allocation failures under ASan/UBSan. The affected CSS-wide suite passes 274
checks, four animation-inheritance checks and 1,658 ownership/allocation checks.
Variable-winner edges and the existing 328 supports checks pass. A new live
runner repeats the five wrapping/whitespace/supports executables against another
fresh live-source snapshot, retaining stock leak checking.

Plain layout passes 207 geometry checks and structural layout passes ten. Both
sanitized Pango suites finish their assertions and then **fail** the existing
Fontconfig 320-byte/three-allocation leak. Non-Pango native frame preflight passes
plain and sanitized; the checked animation/frame suite passes 60 checks under
ASan/UBSan. The current GTK host compiles strictly with GCC and Clang. Fresh
task-local projection/host/Android API24 links and the JNI snapshot/refusal test
also pass against this current native snapshot. The synthetic metric and
platform-runtime limits of those JNI/frame checks remain as described above.

The new durable runner is
`packages/lakeport-desktop/linux/tests/run_css_text_wrap_tests.sh NEW_TASK_DIR`.
The CSS-wide allocation runner now links the canonical shared `json_mini.c`;
its earlier missing-`jm_read_file` link failure is retained. No shim or test
fallback replaces that dependency.

A fresh real Lean sample app was built with a retained, checksum-verified copy
of the current CLI and rendered by the production Linux host. A later CSS rule
replaces `white-space: pre-wrap` with `white-space: pre; text-wrap: wrap`. Its
640×640 headless PNG is pixel-identical to the retained previous native image,
with zero native source drift during build/render. This verifies equivalent
declarations through actual layout/paint. It is not a fresh browser result or a
pass for the earlier browser/native raster mismatch. The shared CLI was not
rebuilt or replaced by this work. Full CLI testing is recorded separately when
terminal.

Live regression evidence: `text-wrap-v2/receipt.json`, SHA-256
`4dbebffd33ff4bfd667f63d249cad5721759ad69746ce7286d5750cae2ed719f`.
Actual app evidence: `text-wrap-app-v1/native-receipt.json`, SHA-256
`89a238553b014fa74bb9d30f989f30dbec88c4f96e2d69051dc081a832385868`.

Balance/pretty/stable, additional collapse/trim paragraph algorithms, native
supports capability for the new properties, current Windows/Apple runtime
adoption and full Tailwind/root/browser-native parity remain explicit gates.

### Terminal full CLI result

The retained CLI `b2582ed4…` run finishes **38/40 passed, two failed**, exit1.
All 21 named `css.*`/`lpcss.*` cases in that run pass. The failures are
`web_runtime.transports_media_plugins` (legacy clean-reset/replacement assertions)
and `web_runtime.ssg_hydration_svg_pointer_drag` (the retained workspace-board
artifact is not a pristine SPA shell). The CSS lane did not suppress assertions,
replace that artifact or restart the run. The HMR owner subsequently reports a
separate corrected 19/19 transport/plugin run and 28/28 related model tests;
those later results do not change this failed full-suite receipt.

Some Node helpers invoke the root CLI, and its owner rebuilt that binary during
or after this long run. This receipt binds the retained driver and actual log;
it does not claim one immutable whole-repository snapshot or certify the newer
CLI's full suite. A fresh full-suite/SSG fixture gate remains required.
Receipt: `text-wrap-app-v1/cli-test-receipt.json`, SHA-256
`25a22a04765f75c36a043dc2a587757da5b15172e786aead4e798fee12b3ef35`.

### Fresh full-suite verification

A retained `a151837a…` CLI subsequently passes **40/40**, exit0, with the supported
`LAKEPORT_SSG_REAL_DIST` pointing to a fresh private Workspace Board SPA build.
The fixture uses the real copied Workspace Board/ui-kit source and compiled
2,832,697-byte Lean Wasm. Only its private build configuration selects SPA input;
no generated HTML or test assertion is rewritten. Critical source inventories
before/after the run show zero drift. The shared CLI and shared example output
were not replaced by the CSS lane.

The intervening guarded default-fixture run remains a separate **39/40 failure**:
fixture preparation tried writing the shared example's generated-source map.
The explicit private fixture avoids that write through the existing supported
interface. Both earlier failed receipts remain unchanged.

Fresh full-suite receipt: `full-suite-v3/with-private-spa/receipt.json`, SHA-256
`2e25cebe6965e93adfcbe806d5ab1504056bd67813670c69be3c47d974616cb6`.
This closes this full-suite execution gate; it does not establish the remaining
CSS paragraph, root construction, font leak or cross-platform rendering gates.
