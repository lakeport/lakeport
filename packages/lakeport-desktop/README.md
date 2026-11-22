# Lakeport desktop hosts

Linux and Windows run compiled Lean through the per-instance `lp_*` ABI5 and
schema3 transport. Their platform shells consume shared C canonical codecs,
transactional mirrors, complete typed element properties and the owning C
style/layout/motion engine. Linux supplies GTK4/Cairo/Pango platform operations;
Windows supplies Win32/Direct2D/DirectWrite/WinHTTP operations. Host measurements,
paint adapters, native controls and operating-system effects remain trusted glue.
A model theorem or headless PNG does not prove physical platform conformance.

No pre-release interface is frozen. Changes must retain kernel guarantees,
checked bounds, explicit failures and source-bound evidence. Production packagers
require actual generated application roots, toolchains and native dependencies;
missing inputs fail rather than producing fixture binaries. Current builds use
`packages/lakeport-web/host/lakeport.h` and `lakeport_runtime.c`; old singleton
`lp2.h`/`lp2_shim.c` recipes and hashes describe historical artifacts only.

Build Linux from the repository root:

```sh
packages/lakeport-cli/bin/lakeport build linux examples/lakeport-chat
examples/lakeport-chat/dist/linux/lakeport-chat \
  --headless-png /path/in/owned/task/chat.png --width 1280 --height 800 \
  --url /g/lakeport/general --no-flush-effects
```

The distribution contains its stylesheet, fonts, assets and required
`lakeport-app.json`. The producer/reader contract is `lakeport.linux-app/2`:
exact name/title/bundle identity, epoch, viewport, stylesheet and initial
public/held capacities. Malformed metadata, missing stylesheet, bad CLI numbers
and allocation errors refuse explicitly. Captured input/effect strings are not
sliced to old fixed-size buffers. Desktop save commands refuse when no durable
executor exists; there is no timer that fabricates a save acknowledgement.

Windows builds use `windows/build_windows_app.sh <project-dir>` with explicit
`LAKEPORT_WIN_HOST`, `LAKEPORT_WIN_LEAN_TC`, `LAKEPORT_WIN_RUNTIME_CACHE` and
`LAKEPORT_WIN_REMOTE_BASE` configuration. Local scratch derives from the caller
task or user cache; no developer workstation is the default SSH target. `windows/run_chat_startup_captures.py` records safe
headless navigation, fresh process statuses and retrieved artifact hashes.
Runtime checks are described in [Windows runtime checks](windows/RUNTIME_TESTS.md).
Headless WebSocket work uses the real platform executor and real completions.

Current named checkpoints include fresh Chat channel/forum/post-card/mobile-drawer
PNG loops on Linux and Windows, canonical command/mirror tests, and sanitizer
checks of owned queues, timers and boundary admission. Broad CSS pixel parity,
all physical events and long-session behavior remain separate open gates.
Linux's default LSan check still detects Fontconfig process-initialization residue
reproduced by a Fontconfig-only probe; it is not reported as a leak-free pass.
macOS and Apple migration/verification are deferred by Russell; no current
ABI5/style-engine support is inferred for them from Linux or Windows results.

See [the unfreeze plan](../../docs/implementation/214-pre-release-unfreeze-plan.md),
[shared-engine handoff](../../docs/implementation/230-native-engine-extraction-handoff.md),
and the source-bound task receipts linked there. Earlier implementation reports
and `evidence/` images retain their historical subjects. They do not establish
current-source support.
