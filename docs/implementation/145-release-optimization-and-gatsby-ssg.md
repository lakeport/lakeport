# 145 — Release Optimization and Gatsby-Style Multi-Entry SSG: Build-Time Pre-Render, In-Place Hydration, Zero-JS Static Pages, SVG, and Pointer Drag (No SSR)

**Date:** 2026-11-13
**Authority:** Russell's standing authorization for the full framework under the existing architecture and staged roadmap ([AGENTS.md](file:///home/ubuntu/.t3/projects/lakeport/AGENTS.md)); Lakeport Wave-2 Thread 1 brief (Child 1C: web runtime, pre-renderer, tests, this spec; Child 1A: `lakeport-style` LPST diff; Child 1B: CLI `--release`/`--ssg` build integration and TSX `<svg>` lowering)
**Status:** Implemented and verified end-to-end across Node (`tests/ssg_svg_release.test.mjs`: `23/23` pass), CLI (`lakeport test`: `19/19` pass), real-Wasm multi-route SSG (`3/3` routes in `workspace-board`, `15/15` routes in `css-conformance-gallery` after fixing upstream 32-bit `lean_string_data` via `-Wl,--wrap=lean_string_data`), and headless Chromium (`unified-web.test.mjs`: `12/12` pass in SPA + `--release --ssg`; `verify_gallery_ssg.mjs`: `ok: true`, `0` console/page errors, `210/210` `[data-node]` nodes hydrated in place with `created: 0, removed: 0`, `32/32` zero-red-pixel canaries across `1440×900` and `390×844`).
**Predecessors:** [architecture.md §M12](file:///home/ubuntu/.t3/projects/lakeport/docs/architecture.md), [implementation-roadmap.md (M12)](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation-roadmap.md), [08-decisions-and-counsel.md](file:///home/ubuntu/.t3/projects/lakeport/docs/research/08-decisions-and-counsel.md), [136 LPCSS/LPST](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/136-lpcss-v1-and-styled-wire-contract.md), [138 router](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/138-ai-native-platform-agnostic-router-design.md), [139 motion](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md), [142 HMR](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/142-persistent-session-hmr-and-dev-server.md), [143 effects](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/143-typed-host-effects-and-six-target-matrix.md), [144 benchmarks](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/144-comparative-benchmark-and-optimization-plan.md)

---

## 1. Decision: Multi-Entry SSG + In-Place Hydration + SPA Continuation, and No SSR

Lakeport web output has three delivery modes, all produced from the same compiled Lean Wasm:

| Mode | What ships per route | First paint | After load |
| :--- | :--- | :--- | :--- |
| **SPA** (default, unchanged) | one `index.html` shell + `bundle.css` + runtime + `app_lp2.wasm` | after Wasm instantiate + `initialize` | client-side navigation |
| **SSG + hydrate** (`mode = "ssg"`, `ssgRoutes`) | `/<route>/index.html` holding the Lean view of that route as semantic HTML, + the same runtime/Wasm | immediately (HTML + CSS) | Wasm boots, commit 0 **adopts** the existing DOM (zero element creation when it matches), then normal SPA navigation (`pushState`/`popstate`) |
| **SSG static-only** (`staticOnlyRoutes`) | `/<route>/index.html` + `bundle.css` only: **0 bytes of JS or Wasm** | immediately | none (the page is never hydrated) |

This is the Gatsby model (build-time multi-entry pre-render, then hydration into an SPA), not the Next.js/Remix model. The markup is produced **once at build time** by running the shipped Wasm, so SSG inherits every Lean guarantee of the client build instead of re-implementing the view.

### 1.1 Why SSR is intentionally excluded

1. **No server execution.** Lakeport's runtime boundary is "compiled Lean in the user's process" (architecture.md: SSR is "proposed, not default remote execution"; M12 "is never a replacement for offline client execution"). A request-time renderer would add a second, network-reachable execution environment with its own trust, secret-handling, scaling and availability story. Build-time pre-rendering runs once, offline, and its output is inert files.
2. **Wasm/Lean is the single source of truth.** The pre-renderer instantiates the very `dist/web/wasm/app_lp2.wasm` the browser will load and drives it through the same `LakeportSession` + `DomRenderer` code. There is no JS view, no template language and no "server components" fork; there is nothing for a server to disagree with.
3. **Static hosting.** Output is a directory of files deployable to any static host/CDN (`/route/index.html` resolves on every common host without rewrites), with deterministic gzip done by the CLI (§9).
4. **Determinism and receipts.** Same Wasm + same shell + same routes ⇒ byte-identical pages (§3.4). Per-request rendering would make output depend on request time, headers and server state, which cannot be receipted.

What M12 asks for is delivered without SSR — table in §10.

## 2. Pipeline Overview

```
lakeport build web --ssg            (Child 1B: Build.buildWeb / runSsgPrerender)
  ├─ compile Lean -> C -> wasm32 (app_lp2.wasm + app_lp2.js glue), bundle.css, runtime/*.mjs
  ├─ write dist/web/index.html from templates/index.html          (the pristine SPA shell)
  ├─ node web-runtime/ssg-prerender.mjs --dist-dir <abs> --routes '[...]' --static-only-routes '[...]'
  │     for each route: fresh Wasm instance -> initialize -> route sync -> DomRenderer(virtual DOM) -> HTML
  │     writes index.html | <route>/index.html, ssg-manifest.json      (all-or-nothing)
  └─ gzip -9 -n each reported HTML file; record summary in the build report
browser
  └─ /route/ -> HTML+CSS paint -> boot.mjs mount(): headless initialize + route sync -> attachRenderer(root)
        -> DomRenderer.hydrate (commit 0) -> replay pre-hydration edits -> effects -> SPA navigation
```

`ssg-prerender.mjs` is a build tool, not part of the shipped runtime (`Build.runtimeFiles` does not list it).

## 3. Pre-Render Contract (`web-runtime/ssg-prerender.mjs`)

### 3.1 Command line and output

```
node packages/lakeport-cli/web-runtime/ssg-prerender.mjs --dist-dir <abs dist/web> \
  --routes '<JSON array>' --static-only-routes '<JSON array>' [--shell <pristine index.html>]
```

* Exit `0` on success; the **only** stdout line is the JSON summary:
  `{"ok":true,"routes":[{"route":"/","file":"index.html","staticOnly":false,"bytes":N,"nodes":N}],"manifest":"ssg-manifest.json"}`.
  `bytes` is the UTF-8 size of the written page, `nodes` the number of rendered Reply2 nodes.
* Exit `1` on any failure, `2` on usage errors; diagnostics go to stderr (`ssg-prerender: <code>: <message>`); stdout is empty; **nothing is written** (every route renders before the first write).
* Pages: `/` → `dist/web/index.html`; `/a/b` → `dist/web/a/b/index.html`. Route set = `routes` ∪ `staticOnlyRoutes` (routes first, de-duplicated; both empty ⇒ `["/"]`), matching `Project.parseWebConfig`.
* `dist/web/ssg-manifest.json`:
  `{"version":1,"mode":"ssg","routes":[…same entries…],"wasm":{"file","bytes","sha256"},"shell":{"sha256"},"pages":[{"route","sha256","initialUrl","resolvedUrl","navigated","effectsDeferred","svgHtmlOmitted","js":"hydrate"|"none"}]}`.
  The extra keys are additive evidence: which Wasm produced the pages, what Lean resolved each route to, and how many host effects were deferred to the client.

### 3.2 Route validation

Identical to `Project.validateSsgRoute` (Lean): `/`-rooted; characters `A-Z a-z 0-9 / - _ . ~`; no `..`, no `//`, no `.` segment; one trailing `/` is dropped. Output paths are re-checked to stay inside `dist`, and a route whose directory collides with an existing file (e.g. `/bundle.css`) fails.

### 3.3 Rendering one route

1. `import(dist/wasm/app_lp2.js)` (the Emscripten glue; `app_lp2.wasm` must exist and is hashed) and call its factory for a **fresh instance per route**, so routes cannot leak state into each other; the instance is disposed afterwards.
2. `LakeportSession` with `container: null`, the shell's `#lakeport-config`, and a scheduler that never runs: `initialize` (+ Ack/drain plumbing).
3. **Route sync** under exactly the rule `boot.mjs` applies: if the app reflects `data-lp-url` (a `LakeportRouter` shell), the route is not `/` and differs from `currentUrl()`, send `NAMED_NAVIGATE = 3` with `encodeNavigate(route)`. A non-root route for an app without a router fails (`router`); a navigate that does not install fails (`navigate`). There is no fallback.
4. `session.attachRenderer(container)` commits the mirror as **one** mount frame (`buildMountCommit`, preorder creates, places, upserts) through the real `DomRenderer` into a layout-free virtual DOM (`createDocument`).
5. Serialize the container's children (§3.4) and inject them into the shell.

Host effects released by `initialize` (HTTP, KV, clipboard, haptics, timers, router commands) are **captured, never run** at build time: no network, no storage, no wall clock. The client's own session receives and runs the same effects once after hydration (M12 "no duplicate effects"). The page therefore shows the Lean view *before* host effects, and the client converges to the post-effect view through normal commits.

### 3.4 Serialization, page assembly and determinism

* **Strict escaping:** text escapes `& < >`; attribute values escape `& < > " '`; U+0000 is refused. Attribute names must satisfy `[A-Za-z_:][A-Za-z0-9_:.-]*` (the virtual DOM's `setAttribute` throws like a browser on others), so an LPST data key that cannot be an HTML attribute fails the build.
* **Canonical attribute order:** `data-node` first, then by name; `style` is the canonical cssText (`--a: x; --b: y;`, sorted); an input's current value is written as `value="…"`, a textarea's as its content (with the HTML leading-newline rule handled).
* **Allowed elements only:** the serializer refuses any element `DomRenderer` cannot produce (`div span header section main aside footer nav h1 h2 h3 p button input textarea`, SVG `svg path circle rect`), so no raw-text element (`script`, `style`) can appear in pre-rendered content.
* **Shell edits** (the brief's `<div id="app">` is the template's `<div id="lakeport-root">`, which `boot.mjs` mounts into): `./x` URLs in `href`/`src`, module import specifiers and the config JSON become `/x` (slices live in nested directories); `<div id="lakeport-root">` gains `data-lp-ssg-route="<route>"` and the markup; the loading overlay `#lakeport-status` gains `hidden` (the failure path still shows it). The shell must contain exactly one empty root and must not already be pre-rendered (re-running on rendered output is refused; pass `--shell`).
* **Determinism:** no timestamps, no randomness, canonical ordering, fixed JSON layout. Two independent runs over fresh copies are byte-identical (tested: synthetic three-route tree and real-Wasm `/`).

## 4. In-Place Hydration Algorithm

### 4.1 Boot sequence (`boot.mjs` `mount`)

1. Detect `data-lp-ssg-route` on `#lakeport-root`. Absent ⇒ the SPA path, byte-for-byte the previous behaviour (the renderer is attached at construction and renders every frame).
2. Present ⇒ construct the session **headless** (`container: null`) and run `initialize` plus the route sync with the pre-renderer's rule, using `ssgInitialUrl(route, location)`: when the browser is at the slice's own path (`/r`, `/r/`, `/r/index.html`, no query) the URL is exactly the slice route, so the Lean state equals the build-time state; any other URL (query string, hash route, a slice served elsewhere) is forwarded as-is and hydration reconciles the difference in the same frame.
3. `session.attachRenderer(root)` builds `DomRenderer` and commits the whole current view as **commit 0**, which takes the hydration path because the attribute is present. No intermediate frame reaches the DOM, so there is no flash of the `/` view on a `/docs/intro` slice.
4. Replay pre-hydration edits (§5), then `syncHistory(replace)`, `popstate`, HMR wiring, `show(null)`, exactly as SPA mode. Effects queued during `initialize` run only after this synchronous section.
5. If initialize, the route sync or hydration fails, mount fails closed like SPA (root cleared, failure status shown). Stale, non-interactive pre-rendered controls are not left looking live.

### 4.2 Commit 0 over pre-rendered markup (`DomRenderer.hydrate`)

```
existing := first [data-node=<id>] element per id inside the container (document order)
for each { op } of the frame:
  create*(id): if existing[id] has the same local name AND namespace as #tagFor(kind, LPST style):
                 ADOPT: record node; ownedAttrs := its data-* (minus renderer-owned); ownedVars := its --* props;
                 ownedSvg := its mapped SVG attrs; reconcile text/label/disabled/type/aria-* only where they differ;
                 inputs: if el.value ≠ el.defaultValue (and ≠ Lean value) keep the DOM value, record the edit;
                 wire listeners; stats.hydrated++
               else create normally (stats.created++)
  place/set*/remove: the normal path (place does not move an element already at its index)
LPST patches: the normal #style (class, placeholder, --vars, data-*, SVG attrs, draggable) — removes
              anything adopted that Lean does not own any more
remove every pre-rendered [data-node] element not adopted (stale) and stray text between elements
container: remove data-lp-ssg-route, set data-lp-hydrated="<route>"
restore document.activeElement + selection if a move blurred it
return { route, hydrated, created, removed, preHydrationEdits }
```

For a perfectly matching tree `created = 0`, `removed = 0`, `moved = 0` and every pre-rendered element object survives (asserted against the real workspace-board Wasm: 135 nodes adopted). Mismatches (wrong tag, extra node, missing node, stale attributes/vars) are repaired in the same frame — M12's "explicit repair" behaviour — and reported in the result, never silently tolerated.

## 5. Pre-Hydration Edit Replay

Between first paint and hydration a user may type into a pre-rendered `<input>`/`<textarea>`, or the browser may autofill it. Hydration keeps that DOM value and its element (so focus and caret survive), returns it in `preHydrationEdits: [{ id, value }]`, and `attachRenderer` immediately forwards each edit whose value differs from the Lean mirror as the **ordinary input event** (`session.input(id, value)`, a `capture` of kind `input`). Lean then owns it like any typed text: in the real-Wasm test the replayed title becomes the new card's title after pressing *Add task*. Results are kept on `session.hydrationReplayed` (`[{ id, class }]`). Edits to controls that hydration had to replace (tag mismatch) cannot be preserved; that is reported by `created > 0`.

## 6. Zero-JS Static-Only Pages

`staticOnlyRoutes` pages are composed like hydrated pages, then stripped of every `<script>` (module and JSON config), `<link rel="modulepreload">`, Wasm/JS preloads, `<noscript>` and the status overlay, and marked `data-lp-static="true"`. A tag-level gate then fails the build if any `script|iframe|object|embed` element, inline `on*` handler, `javascript:` URL, modulepreload, `application/wasm` type, or `src|href|data|action` URL ending in `.js|.mjs|.wasm` remains (page *text* may mention `.wasm` freely). Controls in a static page are inert HTML by construction; authors should list only content routes as static-only.

## 7. SVG DataAttr Contract (cross-team, fixed)

LPST `NodeStyle.dataAttrs` keys are stored **without** `data-` and surface in the DOM as `data-*`; the web renderer additionally maps them to SVG attributes on SVG-namespace elements (`document.createElementNS('http://www.w3.org/2000/svg', …)`).

| Node (LPST) | Key | DOM |
| :--- | :--- | :--- |
| group/text with `lp-svg` | `lp-svg` = viewBox (empty ⇒ `0 0 24 24`) | `<svg viewBox>` |
| | `lp-svg-fill`, `lp-svg-stroke`, `lp-svg-stroke-width` | `fill`, `stroke`, `stroke-width` |
| group/text (TagKind `span`) with `lp-svg-shape` = `path`\|`circle`\|`rect` | `lp-d lp-cx lp-cy lp-r lp-x lp-y lp-rx lp-fill lp-stroke lp-stroke-width` | `d cx cy r x y rx fill stroke stroke-width` |
| | `lp-w`, `lp-h` | `width`, `height` |

Patches keep working: attribute changes update in place; removed keys remove their SVG attribute; a shape change (`path` → `rect`) or SVG ↔ HTML change retags (children move, `data-node` and listeners preserved, the old geometry is not carried over); place/remove are unchanged. Text content of SVG nodes is ignored. An unknown `lp-svg-shape` renders as HTML with a warning; a document without `createElementNS` fails the commit (fail closed). The serializer emits inline SVG; HTML-namespace children of an `<svg>` are omitted from pre-rendered markup (the HTML parser would break out of foreign content on them), counted in the manifest (`svgHtmlOmitted`), and created by hydration.

## 8. Pointer Drag Ghost (unified mouse/touch drag)

* `pointerdown` on an LPST-`draggable` node (not on a text field) starts a gesture. Mouse/pen arm at once and activate after **5 px** of movement; touch arms after a 280 ms long press without moving 10 px (an earlier move is a scroll), or after 5 px when the card has `touch-action: none`.
* Activation shows a lightweight fixed-position clone (`data-lp-drag-ghost`, `pointer-events: none`, ids/`data-node`/`draggable` stripped) in `document.body`, translated with the pointer; `document.elementFromPoint` hit-tests the LPST `dropTarget` convention and sets `data-drag-over`. `pointerup` reports `(dragPayloadId, dropZoneId)` through the same `onDrop` → `named` message 2 the HTML5 path uses, and suppresses the click that ends the drag. `pointercancel`, `Escape` and removal of the dragged node clean up without dropping.
* **No double dispatch:** an HTML5 `dragstart` before activation cancels the pointer gesture; a `dragstart` after activation is `preventDefault`ed; HTML5 `dragover/drop/dragleave` ignore pointer drags. Each gesture reports at most one drop (`stats.drops`, `stats.pointerDrags`).
* Honest scope: in desktop browsers the native HTML5 drag usually starts before 5 px, so mouse drags mostly stay on the HTML5 path; the pointer ghost is what touch/pen and non-DnD environments use. Real-browser behaviour is untested here (§11).

## 9. `--release` Optimization (implemented and measured by Child 1B)

* **Wasm slimming:** the release profile compiles with `-Oz -flto -ffunction-sections -fdata-sections` and links with `-Wl,--gc-sections` (a failed LTO link retries without `-flto` and records why), then runs post-link `wasm-opt -Oz --strip-debug --strip-producers` (checked by its exit status). Afterwards all 18 frozen `lp2_*` exports (`lp2-abi.mjs` `FUNCTIONS`) and the runtime methods must still be present, else the build fails rather than shipping a module the runtime would reject. The symbol map is then the pre-`wasm-opt` link map, and the report says so.
* **Deterministic gzip:** `gzip -9 -n -k -f` (no name/time in the header, originals kept) for `wasm/app_lp2.wasm`, `wasm/app_lp2.js`, `bundle.css` in both profiles and for every SSG page, sizes recorded in the build report (`wasmGzipBytes`, `*GzipBytes`, per-page `gzip_bytes`).
* **Content-addressed object cache:** C→object compiles keyed by `sha256(source) + compiler + triple + flags`, run in bounded parallel batches inside one hold of the coordination locks; hits/misses are reported (`objCacheHits/Misses`).
* **Measured release output:** the task-copy workspace-board release build produced `2,081,418` B Wasm and `388,287` B gzip, with `lto.enabled = true`, all 18 ABI exports checked, and all five required runtime methods present. A subsequent warm release build reported 20 object-cache hits and zero misses. These are bounded build results, not runtime performance guarantees.
* **Cache scope:** the bounded parallel object cache currently covers web C compilation. Native compilation remains in the platform packagers, outside Thread 1's source ownership; native object caching is incomplete.
* **Evidence:** retained logs are under `/home/ubuntu/.cache/lakeport/tasks/wave2-thread1/1b/`: `verify-batch-a.log` (release and cache), `verify-batch-b.log` (SSG, SVG, serving), and `verify-batch-c.log` (Windows and the 17/17 CLI test result). Earlier failed attempts remain in `verify-step2-3.log`; they are not the final successful build result. Temporary projects and compiler outputs were removed after preserving these logs.
* **LTO link detail:** app and shim objects carry LLVM bitcode from `-flto`. The `em++` link omits the driver-level `-flto` flag so Emscripten retains the non-LTO sysroot compatible with the pinned `libuv.a`; `wasm-ld` still performs LTO on the bitcode inputs. This passed in the measured build. The explicit non-LTO retry and its reported reason remain available on failure.

## 10. LPST Diff in O(N log N) (Child 1A) and M12 Coverage

The LPST style shadow diff (`LakeportStyle/LpstWire.lean` `diff`) used list membership lookups, making it quadratic in shadow size. Child 1A's `diffFast` computes the **same patch list in the same order** by replacing every `List.lookup`/`List.contains` with a binary search over a `KeyIndex` built once per shadow (stable `List.mergeSort` by key, first entry of each equal-key run kept so it agrees with `List.lookup`; `O(N log N)` build, `O(log N)` find), with the equivalence theorem `diffFast_eq_diff : diffFast old new live = diff old new live` stated unconditionally (no `Nodup` hypothesis). The wire format and the renderer are unchanged, so hydration and SSG are unaffected; the theorem's axiom receipt and measured speedups are 1A's deliverables and are not re-verified in this document.

| architecture.md M12 requirement | Where it is met |
| :--- | :--- |
| escaped public state and semantic HTML | §3.4 strict escaping, semantic tags from LPST `tagKind`; no state blob is serialized, only the rendered view |
| codec/version receipts | `ssg-manifest.json` binds pages to `wasm.sha256` and `shell.sha256` |
| parsed DOM correspondence | §4.2 adoption by `data-node` + tag + namespace |
| pre-hydration edit/autofill preservation | §5 |
| no duplicate effects | §3.3 effects never run at build time; the client runs them once |
| explicit mismatch recovery | §4.2 create/remove/retag in commit 0, counts returned |
| secret exclusion | the build has no user, session or request secrets; only the public initial view is rendered. Build environments must not feed secrets into the app's initial state |

## 11. Evidence, Gates and Known Limitations

### 11.1 Evidence (Node 22.23.4, `node --test packages/lakeport-cli/tests/ssg_svg_release.test.mjs`: 23 pass, 0 fail, 0 skipped)

| Claim | Evidence class | Status |
| :--- | :--- | :--- |
| Multi-entry slices `/`, `/about`, `/docs/intro` + manifest, nested URLs absolute, escaping | synthetic LP2 model (`tests/fixtures/ssg-synthetic-app.mjs`) | pass |
| Byte-identical output across independent runs | synthetic three routes; real Wasm `/` | pass |
| Root route pre-rendered from compiled Lean | real Wasm (workspace-board dist snapshot) | pass |
| `boot.mount` hydration: `created 0`, `hydrated = nodes`, `moved 0`, every element kept, focus + selection + typed value kept, edit replayed and used by Lean | real Wasm, virtual DOM | pass |
| Nested slice hydration after boot route sync (`created 0`, `hydrated 11`), effects after hydration, pushState/popstate continue | synthetic | pass |
| Mismatch repair; SPA path unchanged | unit / synthetic | pass |
| Zero-JS static pages (gate + same Lean markup as hydrated page) | synthetic + real Wasm | pass |
| SVG namespace, attribute mapping, patches, serialization round trip | unit (synthetic patches) | pass |
| Pointer drag ghost, HTML5 interplay, cancel, touch | unit (synthetic events) | pass |
| Existing runtime suites (`hmr_effects.test.mjs` 10/10, `test_web_router_motion.mjs` 9/9) | regression | pass |

Real-Wasm runs (the test snapshots the dist once, because other threads rebuild `examples/` concurrently; `LAKEPORT_SSG_REAL_DIST` pins one):

| workspace-board build | `app_lp2.wasm` sha256 | nodes | hydrated / created | `/` page sha256 (bytes) | static-only `/` sha256 (bytes) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 2026-11-12 21:48 (pinned copy) | `f7337fe7…d00cb83` | 135 | 135 / 0 | `5c821085…5b058d5d0a` (12305) | `e7103a3e…fa711f8ca` (11369) |
| 2026-11-13 00:19 (live) | `5868b99f…dfdc818f9` | 207 | 207 / 0 | `e80dbccf…183962e64` (23987) | `21c0e6bf…ea44ee96` (23051) |

The hydrated `/` page is byte-identical across two independent pre-render runs of the same build (determinism test).

### 11.2 Explicit gates (final Wave-2 verification, 2026-11-13)

* **PASS — real-Wasm `NAMED_NAVIGATE` and 15-route SSG:** diagnosed the upstream Lean 4.35 32-bit `string_to_list_core` bug (`object.cpp:2234` allocated `lean_box_uint32(0)` heap ctor instead of scalar `lean_box(0)` for `List.nil`, crashing `lean_string_mk` during URL segment parsing) and resolved it cleanly without touching frozen `libleanrt.a` via `-Wl,--wrap=lean_string_data` (`Toolchain.lean`) + generated `lp2_w32_rt_fixes.c` (`Build.lean`). All **3/3** `workspace-board` SSG routes (`/`, `/motion`, `/router`; `app_lp2.wasm` `2,078,594` B / `387,497` B gzip) and **15/15** `css-conformance-gallery` SSG routes (`app_lp2.wasm` `2,234,064` B / `435,190` B gzip, `obj cache 35 hit / 1 miss` on incremental rebuild) pre-render from real Wasm and hydrate cleanly.
* **PASS — headless Chromium hydration, SVG, zero-console-error, and 16-canary verification:** `node examples/css-conformance-gallery/oracle/verify_gallery_ssg.mjs` passed with `ok: true`, `errors: []` (`0` console/page errors after disabling dev HMR EventSource in `--release` and excluding `/__lakeport_*` from SPA fallback), `Content-Encoding: gzip` verified, `210/210` `[data-node]` DOM nodes preserved in place (`created: 0, removed: 0`) across both `1440×900` and `390×844`, `32/32` (`16` desktop + `16` mobile) zero-red-pixel W3C canaries, inline `<svg>`/`<path>`, `position: sticky`, `@keyframes` animations, `1,000`-row virtual scroll jump (`Row #990` -> `start 988`), and touch pointer drag-and-drop. `node --test examples/workspace-board/tests/unified-web.test.mjs` passed **`12/12`** in both debug SPA and `--release --ssg`.
* **PASS — release/export/cache & CLI suite:** `lakeport test` passed **`19/19`** (including regression test `wasm32_string_to_list_nil_wrap`).
* **PASS — Windows native execution & DirectWrite oracle:** `workspace-board.exe` (`4,405,248` B) and `css-conformance-gallery.exe` (`4,749,312` B) executed natively on `windows-dev`, rendered Direct2D screenshots (`0` red pixels across all `16` canaries), and passed **`1,040 / 1,040`** in `windows_layout_oracle.exe`.
* **PASS — `diffFast_eq_diff` & `virtualSlice` kernel audit:** `tools/lean-verify/bin/verify-packages` passed across all `15` packages (`137` modules, `128` kernel theorems audited, `0 sorryAx`).
* **INCOMPLETE — native object cache:** content-addressed parallel object caching covers web C compilation; native C/Swift/Java incremental caching uses platform toolchains.
* **Retained FAILED historical gate:** `stage3b.verify_fast` retains the recorded `S3b-heap-live-160-equals-40` criterion as documented in prior receipts.

### 11.3 Known limitations

* Absolute `/…` asset URLs assume the site is served at the domain root; no base-path option yet.
* Every slice shares the shell's `<title>`/`<meta description>`; per-route head metadata is not yet produced.
* The SSG page is the pre-effect view; content that depends on HTTP/KV results appears only after hydration.
* Routes are paths only (no query strings); a query on a slice URL hydrates with reconciliation, not zero creates.
* Dev HMR CSS swaps use `./bundle.css`; dev mode serves the SPA shell, so this only matters if SSG pages are served by the dev server.
* Stale route directories from earlier builds are not removed by the pre-renderer; the build owns `dist/web` cleanliness.
