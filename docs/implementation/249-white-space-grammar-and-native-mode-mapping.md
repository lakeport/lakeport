# White-space grammar and native mode mapping

The shared C cascade now distinguishes invalid `white-space` declarations from
valid forms that its paragraph modes cannot represent. Previously, any value
other than the five recognized keywords fell through to `normal`. For example,
`white-space: pre; white-space: banana` silently lost `pre`. Unrepresented modern
combinations also silently became `normal`.

Invalid recognized literal grammar now leaves earlier declarations eligible.
Invalid values after variable substitution retain their winning priority and
follow inherited-property `unset` behavior. Diagnostic provenance points to the
original declaration. Valid or conservatively unclassified forms that cannot be
lowered emit `unsupported-lowering`; strict owning-frame admission refuses them.
Permissive admission keeps the diagnostic and inherited/default native mode.
That fallback is not a claim to implement the unrepresented value.

The allocation-free bounded grammar recognizes the components in
[CSS Text 4's white-space shorthand](https://www.w3.org/TR/css-text-4/#white-space-property).
Forms equivalent to existing modes map directly:

| Components | Existing native mode |
| --- | --- |
| `collapse wrap` | `normal` |
| `collapse nowrap` | `nowrap` |
| `preserve nowrap` | `pre` |
| `preserve wrap` | `pre-wrap` |
| `preserve-breaks wrap` | `pre-line` |

Component order is unordered, omitted components use their initial values, and
comments/case are handled. Explicit trim `none` is representable. Duplicate
components and mixtures of a special legacy keyword with additional components
are invalid. Escaped identifiers and functions remain explicit lowering gates.
Native supports queries return true for represented forms, false for recognized
invalid grammar, and unknown for unrepresented forms.

This does not implement independent `white-space-collapse`, `white-space-trim`,
`text-wrap-mode` or `text-wrap-style` longhand cascade state. `break-spaces`,
trimming, `preserve-spaces`, `discard` and `preserve-breaks nowrap` remain gated.
Complete whitespace collapsing, paragraph/bidi behavior and paint parity are
separate from mapping equivalent computed modes. No shared header, LPCS encoding,
layout algorithm, renderer, JNI, CLI or HMR source changes were needed.

Fresh live-source GCC ASan/UBSan checks with stock leak detection pass:

- 161 checks across 37 cascade cases and 13 capability queries;
- 144 injected allocation failures across seven actual cascade paths, preserving
  deep-owned parent and destination values with exactly one resource diagnostic;
- the existing 328-check supports suite;
- actual owning-frame strict refusal before metric callbacks, preserving the
  published frame, with permissive diagnostics and retained-old-frame checks.

Clang `-Wall -Wextra -Werror` source checks also pass. The supports test runners
now link the canonical shared `json_mini.c`, fixing their missing `jm_*` symbols;
the original native supports runner passes against the live source.

Real Tailwind 4.3.5 arbitrary-property output, both nested and optimized, retains
all six targeted selector rules and computes the expected modes/diagnostics under
ASan/UBSan. The full import still has **64 compiler warnings per mode** and emits
unknown selector-context messages in this narrow query fixture. These are retained
gates, not a full Tailwind or zero-warning pass. An initial fixture used an
unrecognized functional utility spelling and generated no targeted utilities;
that attempt is retained separately from the corrected arbitrary-property fixture.

Thirty explicit-font Pango callback comparisons verify equivalence to the old
mode spellings over wrapped/unwrapped text, tabs and segment breaks. System fonts
are disabled. Plain execution passes. All checks also finish under sanitizers,
then the process **fails** with the existing Fontconfig 320-byte leak in three
allocations; no suppression is used. These comparisons are not fresh browser or
all-platform application rendering evidence.

The repeatable live runner is
`packages/lakeport-desktop/linux/tests/run_css_white_space_tests.sh NEW_TASK_DIR`.
Retained source snapshots, initial failures, real compiler artifacts, frame/Pango
harnesses and logs are under
`/home/ubuntu/.cache/lakeport/tasks/css-registration-grammar/white-space-v1/` and
`white-space-live-v1/`. Receipt SHA-256:
`cc9a17af1777e8ae8c3d69a8cac46aebfe92cd1c444bde66963fbe3db626e470`.
The full CLI/platform suites and original81 strict closure remain incomplete.
