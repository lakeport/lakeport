# Agent lifecycle parity: learnings from the first cross-framework run, and the fix plan

Date: 2026-11-29. Status: plan, with execution starting. The evidence comes from the first team-inbox benchmark run
(research note 16, `docs/research/16-cross-framework-app-benchmark-plan.md` on branch `t3/cross-framework-benchmark`): four Gemini 4 Neon builds of the same frozen spec, with
the same budget, on the same machine. Russell stopped the run at about 105 min. The data is complete enough to show
why Lakeport lost. Raw evidence is kept under
`~/.cache/lakeport/tasks/bench-team-inbox-20261129/runs/` (`learnings/`, `activity-final.json`, transcripts by run
marker, oracle results, canaries).

## What happened

| Arm | First final answer | Spend (Neon list-price equiv.) | Turns | Web acceptance (28) | Android (10, oracle unverified) | Route actually delivered |
|---|---|---|---|---|---|---|
| NSH TSX | 57.6 min | $9.76 | 99 | 26 | 8 | native NSH web + Android |
| Expo SDK 58 | 81.4 min | $10.10 | 79 | 27 | 8 | RN web + native Android |
| NSH Rust | not finished at 112 min (stopped) | $8.54 | 76 | not scored | not scored | mostly idle on Rust compiles |
| **Lakeport** | ~105 min, not delivered as specified | **$22.91** | **321** | not scored | not scored | Wasm web; **Android = WebView wrapper around the web bundle**, plus a patched boot script |

Lakeport's spend was 2–2.5× the others'. The difference is turn count, not price per turn. Where Lakeport's 105 min
went (turn-attributed):

- writing code: 30 min
- polling builds: 29 min over 140 turns, **$10 of its $23**
- testing: 15 min
- reading SDK/runtime internals: 13 min over 57 turns
- build: 9 min
- check: 4 min

## Learnings (each has evidence in the run record)

**L1. The release Wasm link dominates the build.** In a cold `lakeport build web --release` of a trivial template app
(1631 s total), `link app_lp2.wasm (release, lto=true, cache 0 hit/16 miss)` took **1245 s (76%)**. Every Lean/C
compile unit took under 1.4 s. The equivalent NSH TSX `nsh package --target web` took **46 s**. This one fact made
the agent sit and poll for half an hour and pushed it into a background-build/poll pattern for the rest of the run.

**L2. `lakeport check` is too slow for an inner loop.** It took 50 s on the template and 1–3 min per iteration on the
app, over ≥8 iterations. NSH and Expo type-check in seconds. Check cost scales with the whole closure, not the edit.

**L3. Agents cannot find the API surface, so they read the SDK.** There were 57 turns (and `lean --stdin #print`
probes) spent reading SDK sources. Without them the agent could not answer:
- `LakeportEffects`: HTTP request/response, KV storage, timers/sleep, the outbox, codec and limits.
- `LakeportJson` codec.
- `LakeportStyle.StyledView`: elements, attributes, events and their payloads (it had to discover that **`scroll.y`
  is in milli-pixels** from `event_value.h`), `ViewApi.KeyData`, focus, and `VirtualWindow` for virtual lists.
- `LakeportRouter`: protocol, URL and state, and **how initial navigation/startup effects run**.
- **Session/Profile command limits.** It hit `commandTooMany` at a default cap of 4 commands per step, then had to
  find `Lakeport.Web.Session2.Profile`/`CommandCaps` and override them. The payload cap (64 KiB) was also undocumented.
- How test IDs and accessibility attributes are expressed.
- `lpcss` behaviour (`compile-lpcss`/`inspect-lpcss`).
- The Lean 4.35 `String` API (`#check String.trim/dropRight/toNat?…`).

The public docs (lakeport.dev) and `--help` did not cover these. There is no `llms.txt` and no offline
`lakeport docs` command. NSH ships `https://nsh.dev/llms.txt` and generated TS declarations.

**L4. Startup/lifecycle and input defects in the web runtime forced a hand-patched boot.** The agent wrote
`patch-web-boot.mjs`, which rewrites the generated `index.html` boot module, because:
- at `/`, `boot.mjs` skips the initial `navigate`, so the app's startup effects (load persisted state, start sync)
  never run;
- document-level keys (`/`, `j`, `k`, `Enter`, `Escape`) never reach the app root.

**L5. The consumer release cannot build Android at all.** `lakeport build android` from a consumer install fails:
- `APK packager failed: Configure sha256 manifest entry for …/ndk/28.2…/clang in LAKEPORT_TOOLCHAIN_CONFIG`;
- `no Java sources found` (`lakeport-android` is **not in the runtime bundle**).

The agent fell back to writing its own `aapt2`/`d8` WebView APK around the Wasm bundle. My zero-token canary found
the same failure before launch.

**L6. Consumer setup needs undocumented environment plumbing.** The agent needed `XDG_CACHE_HOME`,
`LAKEPORT_RUNTIME_TARBALL`, `lakeport setup --web --android`, and LLVM tools on `PATH`. It also hit
`elan: no default toolchain configured` twice and an `'Std.o': Invalid/Unsupported object file format`. In contrast,
`nsh init`/`nsh package` and `create-expo-app` work after one install.

**L7. The release pipeline itself is not reproducible from a clean checkout.**
`scripts/release/package-cli.sh --with-runtime-tarball` reads `.lakeport/toolchain.json`, which points into
developer task caches (`tasks/renderer/...`, `runtime-closure-...`, `wire2/...`), some of them already archived. I had
to restore an em-cache from the 2026-11-25 archive to produce a bundle. The CLI also took 41 min to compile from
source.

**L8. Elaboration ergonomics in `.lp` views cost a fix-up loop.** There were 12× `Invalid dotted identifier
notation: expected type of .inbox could not be determined` and 7× type mismatches. Error messages should suggest the
fully-qualified constructor and point to the docs section.

**L9. Proof friction is self-inflicted but avoidable.** The agent volunteered `Laws.lean` proofs and fought `split`,
`rewrite`, `simp`, `omega`, a heartbeat timeout and a termination proof. The template's `RouteLaws.lean` invites
this. Templates and docs should make proofs opt-in, with a clear "app code compiles without proofs; add laws later"
path, and give tactic recipes for the common state-machine laws.

**L10. Long, silent commands induce expensive polling.** Builds print little until they finish. Agents then run
`ps`/`tail`/status every few seconds, and each check re-reads about 300k cached tokens. Fast builds fix most of this.
Streaming progress (`--progress=json`) and clear phase lines help the rest.

**L11. (Benchmark harness, mine.)**
- Arm workspaces under `~/.cache/lakeport/...` made `ps aux | grep lakeport` leak other processes' command lines.
- The Android oracle was not calibrated against a known-good APK, and ANR dialogs on a loaded emulator invalidated
  the first pass.
- The run started under machine load of about 55–60.

These are fixed before any rerun.

## Target: lifecycle parity with NSH and Expo

These are measurable goals, not claims. Each workstream reports its actual numbers. The reference workload is the
`mobile` template plus the Tidewater app on t3-dev under a quiet load (with a load ≥ 4 note when not quiet).

| Lifecycle step | NSH / Expo observed | Lakeport now | Target |
|---|---|---|---|
| Install → first `init` → `doctor` green | one command each | install + 2 env vars + setup + LLVM PATH | one installer, `lakeport init`, no env vars |
| Type-check after a one-file edit | seconds | 50 s – 3 min | ≤ 5 s warm (daemon/incremental) |
| Cold web build (dev) | 46 s (NSH TSX) | minutes | ≤ 60 s |
| Release web build (cold) | 46 s – few min | **27 min** | ≤ 3 min; incremental ≤ 30 s |
| Android release APK from a consumer install | works (NSH, Expo) | **fails** | works on Linux/macOS/Windows hosts, native Lean, signed |
| iOS / desktop from a consumer install | NSH works | unverified | works per supported host, or explicit unsupported cell |
| Find an API without reading sources | llms.txt, `.d.ts` | sources + `#print` | `llms.txt`, `lakeport docs <topic>`, generated API reference |
| Startup effects / keyboard on web | work | patched by hand | work out of the box, with a test |

## Workstreams

**WS1 — Release and consumer lifecycle, all platforms.** Owner: a dedicated Opus 5.5 orchestration chat with
Gemini 4 Neon workers (Russell, 2026-11-29). Scope:
1. Hermetic release pipeline from a clean checkout. No reads from developer task caches. The toolchain manifest is
   generated from pinned inputs.
2. Self-contained consumer bundles per host (linux-x64/arm64, darwin-arm64/x64, win32-x64), including
   `lakeport-android` (Java/host sources, prebuilt std/closure for every Android ABI), iOS host sources, and desktop
   hosts.
3. `lakeport setup` with zero env vars: auto-detect the bundled runtime, create the toolchain manifest (NDK/SDK hashes)
   itself, configure `elan` defaults, and point to LLVM tools.
4. `lakeport build android|ios|macos|linux|windows` from a consumer install produces signed, installable artifacts
   (keystore and identity flags like `nsh package`).
5. Per-host consumer canaries in CI: install → init → check → build every target → launch a probe.
6. Documentation of the lifecycle commands, mirroring `nsh`/`expo`.

**WS2 — Build and check speed.**
1. Remove the 1245 s release link:
   - ship pre-linked/pre-optimized runtime closure objects or archives in the bundle;
   - cache the linked runtime across apps;
   - make ThinLTO or no-LTO the default, with full LTO an explicit `--lto` option;
   - parallelise the link;
   - measure `wasm-opt` separately.
2. Incremental `check`: reuse oleans, check only the affected closure, and add a `lakeport check --watch`/daemon.
3. Stream progress events.

Coordinates with the existing edit-loop thread
(T3 thread "Lakeport .lp and Lean edit-loop performance", `mcp:launch:c04410da…`),
which owns the dev serve/HMR path (`t3/optimize-edit-visible-loop`). WS2 must not duplicate that work.

**WS3 — Agent-findable docs.** Priority is exactly the L3 topic list.
- Generated API reference from the Lean declarations, with docstrings required on public API.
- `llms.txt` on lakeport.dev.
- An offline `lakeport docs <topic>` in the CLI bundle.
- A cookbook with runnable snippets: HTTP + JSON, KV persistence, timers/backoff, the outbox, virtual lists, events
  and their units, keyboard/focus, test IDs/accessibility, routing and startup effects, Profile/command limits, the
  Lean `String` cheat sheet, lpcss.
- Elaboration errors that point to these pages (L8).
- Opt-in proofs in templates, with tactic recipes (L9).

**WS4 — Runtime defects found by the run.**
- Initial navigation at `/` must run startup effects.
- Document-level keyboard events must reach the app.
- Default command caps must be sane (or documented, with a precise error that names the `Profile` field).

Each fix ships with a regression test on web and native.

**WS5 — Benchmark harness (this thread).**
- Neutral workspace root.
- A calibrated Android oracle with a known-good reference APK and ANR handling.
- A quiet-load gate.

Rerun the four-arm pilot once WS1–WS4 land, using the same frozen package so that results are comparable.

Execution order: WS1, WS2 and WS4 can start now in parallel. WS3 starts now with the reference/`llms.txt` skeleton
and fills in topics as WS4 lands. All changes follow AGENTS.md (no `/dev/shm`, disk-backed task dirs, protected
toolchain paths, explicit unknown/failed gates, compiled Lean Wasm only, frontend-before-backend contracts).
