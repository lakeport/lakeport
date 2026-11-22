# lakeport-style

Lean runtime library for checked semantic views, pure memoization and the ordinary
Entry2 application root. The `.lp` compiler lowers TSX into these functions; the
runtime library imports neither `Lean.*` nor `Lake.*`.

| Module | Contents |
| --- | --- |
| `StyledView` | Checked elements, typed content/properties/events, keyed children, class lists and authoring helpers. |
| `App` | `StyledApp D Msg E F C`, direct typed callbacks, named-message decoding and command imaging. Private handler/field/command values need no serialization instances. |
| `AppLaws` | Exact prior context on refusal, fixed 56/0 refusal sizes, empty terminal output and installed output bounds. |
| `KeyIndex` | Stable first-match index, binary lookup and unconditional construction/refinement proofs. |
| `Memo`, `StyleLaws` | Pure memo cells and keyed-list memoization laws. |

Every element can bind typed events, and buttons can own ordinary children.
Images, SVG, native views, disabled input, router state and animation identities
are semantic properties. CSS classes, custom properties and application data
attributes remain presentation. The canonical element frame carries both;
there is no LPST trailer, style shadow or second capacity admission.

`ToChildren` requires keys for dynamic lists. Template slot identities preserve
sibling identity across optional children, so a focused input can survive nearby
insertions. `StyledApp.render_tree` retains the exact checked application tree.

`tests/TypedElements.lean` checks authoring and validity. `tests/GenericApp.lean`
executes the actual Entry2 byte pipeline with function-valued handlers, fields and
commands, including ordered command release and Unicode/NUL edits.

The removed LPST implementation and its historical byte tests are retained as
non-importable fixtures under `evidence/historical/lpst`, with source hashes and
a guarantee migration map. They are historical evidence, not a second runtime.
Kernel statements and host runtime conformance remain separate evidence.
