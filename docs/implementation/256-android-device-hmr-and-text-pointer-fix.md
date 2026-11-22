# Android on-device HMR and text-node pointer fix

2026-11-18. This closes the Android Activity gate left open in
[217](217-android-native-dev-generations.md). Genuine native behavior replacement
now passes inside one resident `LakeportActivity` process on an Android 15
x86_64 emulator. Other platforms and the gates listed below are unchanged.

## What ran

`lakeport dev . --platform android` ran with the published CLI
`e451ac2d…` on a task copy of the counter fixture, which declares
`hmrSave/hmrLoad/hmrLaw`. The emulator was a new task-owned AVD,
`lakeport-hmr-20261118` (Android 15, google_apis x86_64). It was opened through the
T3 device tools, and every launch, tap and screenshot used the bound
`agent-device` command. `adb` was used only for `reverse` port forwarding and
logcat. The shared `emulator-5554` was again refused with
`DEVICE_IN_USE … owned by session "t3-5a932d87800ebd2c075630eb"`, and was neither
reused nor closed.

The script `device_hmr_test.py` edits real Lean and CSS sources and checks three
kinds of evidence: the app PID, the Activity log, and pixel crops of the rendered
count and button. All steps ran against one PID (7603):

| Step | Device result |
| --- | --- |
| Built-in runtime, tap on the button label | 0 → 1 |
| `lakeport://hmr?url=…` connects; initial signed generation admitted (`reload=2`) | 1 retained, then taps → 3 |
| CSS edit `#ddeeff` → `#ff8800` | Button pixel (221,238,255) → (255,136,0); count stays 3 |
| Broken `CounterLaws` proof | Nothing published; old app still handles a tap → 4 |
| `count + 1` → `count + 2` with corrected proof | `Native HMR admitted reload=3`; 4 retained; tap → 6 |
| Incompatible `Hmr.save` encoding | `candidate cannot restore canonical state`; still 6; tap → 8 |
| Compatible decoder restored | `reload=4` admitted; 8 retained |

I checked all twelve count crops visually against the expected values
(`evidence/counts-montage.png`). The APK receipt binds the renderer source hash
`7723f938…`, which includes the fix below.

Evidence is in `/home/ubuntu/.cache/lakeport/tasks/cross-hmr/android-device-run/`:
`evidence-run1/receipt.json` (SHA256 `c241eb24…`), `device-test-run1.log`, the
screenshots, and `dev-test.log`. After the run the fixture sources were restored
byte-for-byte.

## Renderer bug found and fixed

Taps on a button's label never reached Lean, even without HMR. Text mirror nodes
never receive an `enabled` flag, because only element records set
`n->enabled`. As a result every `LP_LN_TEXT` view is disabled (the view flags
read `V..D`). `FrameTextView.dispatchTouchEvent` returned `true` for any disabled
node, so the label absorbed the DOWN/UP pair, the way a disabled control should.
An instrumented task APK showed root → box 5 → text consuming the gesture, with
no touch or click listener running.

The fix is in `LakeportAndroidRenderer.java` (`f56a543f…` → `7723f938…`). A text
view now returns `pointerVisible(node) && super.dispatchTouchEvent(event)`, which
lets its element ancestor own the pointer policy. Disabled elements still refuse
through their own element views. No C, header, projection, Activity, session or
JNI source changed. The CSS owner was notified.

The new test is `widget-test/src/dev/lakeport/runtime/ui/TextPointerTest.java`,
with `TextPointerFixture.java` and a `text-pointer` fixture added to `run.sh`.
The registered widget runner passes 4/4 (`android-widget-text-pointer/run2.log`).
The same test fails against the pre-fix renderer `f56a543f…`
(`old-renderer.log`). Like the existing widget tests, it uses a synthetic session
and the real C/JNI frame engine, under Robolectric.

## Developer commands

```sh
lakeport dev . --platform android --host 127.0.0.1 --port 8787
adb reverse tcp:8787 tcp:8787            # emulator/device reaches the dev server
adb install <apk from the lakeport.dev-artifacts line>
adb shell am start -a android.intent.action.VIEW \
  -d 'lakeport://hmr?url=http://127.0.0.1:8787/__lakeport_hmr'
```

The initial development APK embeds the session's public key. Signed publications
from that dev session are admitted in place without reinstalling or relaunching.
Each new `lakeport dev` session has a new key, so a new initial APK must be
installed.

## Dev server keeps serving during rebuilds

The first device run showed that `lakeport dev` stopped answering HTTP during
every full rebuild. The rebuild ran inside the serve loop's poll callback, so
native clients polling their signed manifest logged
`Native HMR refused: SocketTimeoutException` and retried. In `DevServer.lean`,
full rebuilds now run on a dedicated task, and later polls collect the result.
An edit made while a build is running marks the state dirty, and exactly one
follow-up build runs afterwards. CSS-only rebundling stays synchronous. The
`[hmr] … candidate` lines are now flushed: they had been block-buffered and
appeared only when the server exited.

`packages/lakeport-cli/tests/dev_server_responsive.test.py` runs an actual
`lakeport dev --platform web` server on a copy of the counter app. It edits the
view, edits again mid-build, and probes HTTP throughout. With the private CLI
`76ee9746…` it made 3,391 probes with a worst latency of 64 ms. Exactly
generations 2 and 3 were published, and generation 3's Wasm carries the final
edit (`async-rebuild/green2/`). Against the shared CLI `e451…`, a probe hit the
5 s timeout during a rebuild (`async-rebuild/red.log`). A second device run with
the private CLI repeated all steps in one PID and added a passing check that the
Activity logged no poll timeouts (`evidence/receipt.json`, SHA256 `b49a6cbc…`;
run 1 is kept under `evidence-run1/`). Its count crops are identical to the
visually verified run 1.

The private CLI also passed the full `lakeport test` suite, 40/40
(`async-rebuild/full-suite/run.log`). It was **not** published. While the suite
ran, the CSS lane promoted CLI source changes (Types, LpCss, CssParser, Cli and
the packagers), and this binary predates them. The shared binary is still
`e451ac2d…`. The next CLI built from the current tree will include both sets of
changes. Not yet verified: what happens when the stop flag arrives during an
in-flight rebuild. The serve loop returns at once, but process exit may wait for
the dedicated build task.

## Still open

- arm64-v8a execution on a physical device. Only x86_64 emulator execution ran;
  arm64 modules pass build, signing and download checks.
- Styles admission is not logged by the Activity. The CSS step above was verified
  from pixels.
- The accessibility label of the scroll root omits the count text ("Counter,
  Increment"). That is a separate semantics gap.
- The gates in 217 are unchanged: effect reconciliation, native-view/focus/IME
  retention, CSS-only widget rollback, process-fault containment, module
  reclamation and cross-version migration relations.
- Windows device-shell and Apple execution remain as recorded in 250 and 252–255.
  The Mac VM was not accessed.
