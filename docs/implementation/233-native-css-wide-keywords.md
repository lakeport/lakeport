# Represented computed values and CSS-wide defaulting

Status: 2026-11-17. Implemented and source-bound shared-C checkpoint. Full CSS
conformance and current native frame/paint adoption remain separate gates.
The diagnostic baseline in232 is preserved; its failures are not rewritten.

The computed-value dispatcher now has an explicit registry for 103 represented
property names, recording default inheritance and typed field/deep-copy actions.
Winning `inherit`, `initial` and `unset` declarations use that registry before
ordinary value parsing. Font-size, foreground colour and animation metadata use
their required earlier evaluation stages. The registry also supplies ordinary
implicit inheritance. It describes implementation paths, not complete property
grammar or rendering support.

Initial scalar values come from a heap-free initializer. Owned font/content/
animation strings, grid templates/areas/names and precision gradients are cloned
through the checked evaluation context. No child aliases a parent's owned data.
Clone failure rejects the candidate and preserves prior output and parent data.

Separate fields now retain the transform property before individual transforms
are composed, and distinguish the represented effects of overflow-wrap and
word-break before deriving the existing layout boolean. Explicit transform
inheritance therefore avoids copying an already composed parent transform and
applying individual transforms twice. The transform-property metadata also stays
synchronized after fractional animation fill at rest. Timing/interpolation
formulas were not changed.

`word-wrap` now canonicalizes to its legacy alias `overflow-wrap` before winner
selection, preserving declaration order, importance and original provenance.
The [CSS Text alias requirement](https://www.w3.org/TR/css-text-3/#overflow-wrap-property)
informs the six independent alias cases. Defaulting follows
[CSS Cascade](https://www.w3.org/TR/css-cascade-5/#explicit-defaulting).

Border width handling uses the parent's finalized computed width. In particular,
none/hidden yields zero; a solid child inheriting from a none parent receives
zero, not a hidden declared width. The initial medium width uses Lakeport's
existing native 3px policy before the child's border-style finalization. This
corrects the preliminary implementation plan without introducing a duplicate
border-width cache. See [Backgrounds and Borders](https://www.w3.org/TR/css-backgrounds-3/#the-border-width).

## Executed evidence

Immutable source:
`/home/ubuntu/.cache/lakeport/tasks/css-wide-keywords/frontend/candidate-v3`.

| Source | SHA-256 |
|---|---|
| `lpcss_native.c` | `508331e1645743c0a1ecf5a2615c67c839a96c852cc8995354d42d4d68078582` |
| `lpcss_native.h` | `39585af7bd775934325bf2b1a3c6193b63b18ce8b9b577ec329a43868e7b0577` |
| `lp_color_gradient_impl.h` | `f067d001e194a02121603fb6c450a7a743a1f161e8d4e697481a3f848368bca7` |

| Test subject | Result |
|---|---|
| Original inheritance relationship probe | 50/50; old public-v3 fails 42 |
| Expanded defaulting/owned-value/alias test | 258/258; identical test on public-v3 fails 61 |
| Fractional animated transform inheritance | 4/4; candidate 2 parent 50px/child 0px failure corrected to 50px/50px |
| Ordinary numeric/selector/diagnostic/precision suites | 19/19 |
| Existing checked compute/sampler/resource/budget suites | 1240/219/8/14/9, all pass |
| New owned keyword allocation sweeps | 1642/1642; 1614 injected allocation failures across 8 families |

Tests run without candidate switches under ASan/UBSan, leak and stack-return
checking. The unchanged checked-compute test visits 1181 allocation positions,
compared with 1206 previously; its dynamic check count changes with allocation
attempts, not by dropping cases. Earlier eight diagnostic-source failures remain
preserved: expansion trimmed values before synchronizing the authoritative
declaration origin, incorrectly reporting a guard-only reference. Entry now sets
the declaration origin before allocation. Actual guard failures keep their
unavailable declaration index and unevaluated-condition status.

The independent sealed receipt is
`css-wide-keywords/independent/candidate-v3-final/receipt.json`, SHA-256
`5c7ab73b88a623967dc2bb008e1f9a4a7c502ccec4f38c7e1004126ce28b7d45`.
Root verified source binding, independently ran the 258 and 4 tests, and executed
the durable runner's 258/4/1642 suites. Its receipt is
`/home/ubuntu/.cache/lakeport/tasks/css-wide-keywords/root-verification.json`, SHA-256
`eedb7d1ccd7f6cb1f0185618ef2832e6a29f23b22c3a364e0675f9789eeec524`.
Portable C++17 header syntax also passes; this is not a Windows SDK/runtime test.

The fixtures and independent tests live under CLI `tests/fixtures/css-wide-keywords`
and Linux `tests/css_wide_keywords_test.c`, `css_wide_animation_inherit_test.c`,
`css_wide_keywords_allocation_test.c`. `run_css_wide_keywords_tests.sh` snapshots
dependencies into a fresh disk-backed task directory and records commands,
hashes, logs and exit statuses.

## Remaining representation and integration gates

Native consumers must rebuild against the new style header. Live frame animation
materializers must maintain the distinction between transform-property data and
individual-composed output; this checkpoint tests at-rest cascade materialization,
not that external consumer. Complete ordered/3D transforms and current paint
origin differences remain open.

Grid line/span state still collapses some CSS distinctions; complete shorthand
constituents/overlap precedence, border-style variants, text wrapping distinctions
and full value admission remain open. Custom-property defaulting has its own
resolver and is not proved complete by this registry. No new layout geometry,
headless application, Windows/Android/Apple execution or browser pixel parity
pass is claimed. The C implementation remains trusted and tested, not kernel
proved. Subsequent transition work uses a new source snapshot under234.

Subsequent compiler gate: Android Clang rejected this snapshot's unbraced copy
loop with `-Wmisleading-indentation`. The transition snapshot in235 fixes it and
passes strict Clang/GCC object compilation. This does not rewrite the original
GCC-only receipt or claim that its bytes passed the Android gate.
