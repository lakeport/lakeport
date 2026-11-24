# Linux native IME HMR guard preparation

The current Linux HMR predicate checks only the canvas fallback IM context
(`app->ime_composing` / `app->ime_preedit`). Mounted single-line `GtkText`,
multiline `GtkTextView` and custom password surfaces use separate IM contexts.
Their uncommitted preedit can therefore escape that predicate. This is a source
finding; no physical IME loss was reproduced in this preparation.

A separate unapplied patch adds a widget-owned boolean from the public
`preedit-changed` signals of `GtkText` and `GtkTextView`, and queries the custom
password surface's existing preedit count. The HMR predicate checks every
current mounted editor as well as the fallback context. Removed slots do not
retain a host-wide composition counter, and ordinary preedit callbacks carry no
`HostApp` pointer or retained preedit string. Existing manifest polling remains
the resumption route after native preedit clears; the callbacks do not perform
reentrant HMR admission inside GTK signal delivery.

The installed GTK 4 GIR declares the two widget signals with a string preedit
argument (`gtktext.c:1207`, `gtktextview.c:1472`). Added C tests emit synthetic
preedit signals on both ordinary widgets and set the password preedit count,
checking active, cleared and removed-slot cases. These tests are **uncompiled
and unrun**. Synthetic signal tests will not establish real IBus/Fcitx or CJK
composition behavior.

## Patch identity and application order

Apply the [password lifecycle review](linux-gtk-password-surface-independent-review.md)
patch first:

- Prerequisite: `/home/ubuntu/.cache/lakeport/tasks/linux-password-review-20261123/linux-password-surface-review-fixes.patch`
- Prerequisite SHA-256: `acda9701541acaaa1db26e34d992620a66fe2b6bdd64615d65f91997cd32feb7`
- Companion: `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/linux-native-ime-prep/linux-native-ime-hmr-guard.patch`
- Companion SHA-256: `191f1fec9f7975b7d6d46c03fdc83d681d8a3541531a6c0e881206c71d93cb5e`

The companion touches `host_native_inputs.inc`, `host_password_surface.inc`,
`dev_hmr.inc` and `password_accessibility_test.c`. A disk-backed source copy
accepted the prerequisite, and reverse dry-run verification of the companion
passed. The checkout's C files remain unchanged. Full before/after hashes are
in the neighboring `preparation.json`.

## Required compiled acceptance

After the reserved combined CLI wave finishes, compile production and dev host
configurations warning-clean, execute plain and sanitized password/host/HMR
regressions, and rerun private-bus accessibility plus current-221 compiled-Lean
conformance and positive HMR. Add actual admission tests proving no checkpoint,
module load or effect cancellation occurs while any native editor has preedit,
that the pending manifest sequence remains unconsumed, and that exactly the
newest eligible candidate is admitted after commit/cancel. Exercise simultaneous
fallback/native state and widget removal. Real IM daemon testing remains a
separate gate. This patch closes none of those gates by itself.
