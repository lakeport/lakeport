# 262 — Vite-Style Pluggable Build Lifecycle, Turnkey Tailwind CSS v4.3.5 & First-Class Assets/Env

## Summary

Refactored `packages/lakeport-cli` from a monolithic imperative build/dev script into an ordered, composable Vite-inspired build and dev pipeline with zero-config Tailwind CSS v4.3.5 compilation across all 6 targets (`web`, `android`, `ios`, `macos`, `linux`, `windows`), millisecond CSS-only HMR in `lakeport dev`, first-class assets/fonts/SVG/`.env` isolation, and HTTP reverse-proxy support (`dev.proxy`).

---

## Owned Modules & Architecture

| Module | Role |
|---|---|
| `packages/lakeport-cli/src/LakeportCli/Config.lean` | Strict parser & resolver for `lakeport.json` (`define`, `alias`, `css`, `css.tailwind`, `assets`, `dev.proxy`, `env`, `targets`, `plugins`) with backwards-compatible fallback to `lakefile.toml` when `lakeport.json` is absent. |
| `packages/lakeport-cli/src/LakeportCli/PluginHooks.lean` | Vite-style `BuildPlugin` interface (`enforce := pre \| normal \| post`, `apply := serve \| build \| both`), hook I/O types (`ResolveIdInput/Result`, `LoadResult`, `TransformResult`, `CssTransformInput/Result`, `ServerHookContext`, `BundleState`, `HmrContext`/`HmrAction`), and external executable / JSON-RPC 2.0 (`stdio` / `stdio-json`) plugin adapter. |
| `packages/lakeport-cli/src/LakeportCli/Pipeline.lean` | Lifecycle orchestrator (`PipelineInstance`) running ordered plugins across `config` → `configResolved` → `resolveId` → `load` → `transform` → `cssTransform` → `configureServer` → `optimizeBundle` → `generateBundle` → `writeBundle` → `handleHotUpdate`, built-in Lean plugins (`lakeport:env-define`, `lakeport:alias-resolve`, `lakeport:asset-query`, `lakeport:css-import`, `lakeport:tailwind-v4`, `lakeport:hmr-router`, `lakeport:dev-proxy`, `lakeport:bundle-writer`), pure-Lean HTTP/1.1 chunked-aware `dev.proxy` client (`proxyHttpForward`), and per-phase timing recorder (`PhaseTiming`). |
| `packages/lakeport-cli/src/LakeportCli/Tailwind.lean` | Turnkey Tailwind CSS v4.3.5 engine: auto-detection (`@import "tailwindcss"` / `"tailwind": true`, preserving backwards compatibility for precompiled projects like `examples/tailwind-parity`), `.lp`/`.lean` utility class scanner (`class="..."`, `className="..."`, Lean strings, `@source` directives), binary discovery (pinned v4.3.5 CLI), content-addressed compile cache (`.lakeport/cache/tailwind/`), and cross-target `bundle.css` + `bundle.lpcss` emission. |
| `packages/lakeport-cli/src/LakeportCli/Assets.lean` | `.env` / `.env.local` / `.env.<mode>` / `.env.<mode>.local` loader with strict `LAKEPORT_PUBLIC_*` client isolation, content-hashed asset staging (`asset-manifest.json`), CSS `url(...)` rewriting, custom font discovery (`assets/fonts/`, `fonts/`, `assets/`) with `@font-face` deduplication, `?url`/`?raw`/`?inline` asset query loaders, Base64 data URI encoding, and verbatim `public/` static file copying. |
| `packages/lakeport-cli/src/LakeportCli/Build.lean` | Wired `PipelineInstance` into `stepLoadGlobals`, `stepLower`, `stepBundle`, `buildWeb`, `prepareNative` (all 5 native targets), and `rebundleCssDetailed` / `rebundleWebCssOnly`; injects `window.__LAKEPORT_ENV__` (public-only) and records `phaseTimings`, `tailwind_active`, `fonts`, and `assets` into `build-manifest.json` / `manifest.json`. |
| `packages/lakeport-cli/src/LakeportCli/DevServer.lean` | Wired `PipelineInstance` into `runDevServer`: runs `configureServer` hooks (registering `dev.proxy` & custom middlewares), routes HTTP requests via `onHttp` with `"000\n\n"` static/SPA fallthrough, dispatches file edits through `handleHotUpdate` for millisecond CSS-only Tailwind hot-swaps without Lean recompilation (plus eager Tailwind CSS pre-push when `.lp` changes), and prints Vite-style startup summary (plugin count, Tailwind status, loaded `.env` files, proxy rules). |
| `packages/lakeport-cli/c/cli_ffi.c` | Extended static MIME table (`.woff`, `.woff2`, `.otf`, `.webp`, `.gif`, `.avif`, `.ico`, `.map`, `.toml`, `.xml`), added `502`/`503`/`504` HTTP status reasons, and generalized `on_http` dispatch to accept `"000\n\n"` fallthrough while keeping strict `http_content_length` request/response framing intact for `tests/cli-io-bounds`. |
| `packages/lakeport-cli/src/LakeportCli/TestPipeline.lean` | Comprehensive unit & end-to-end test suite registered in `TestCompiler.lean` as `pipeline.vite_hooks_assets_env_tailwind_unit` and `integration.tailwind_v4_pipeline_and_dev_hmr_e2e`. |

---

## Plugin Lifecycle & Extension Points

Plugins execute in deterministic order: `pre` → `normal` → `post`, filtered by `apply` (`serve` vs `build` vs `both`).

1. **`config` / `configResolved`** — normalize config, load `.env*` files, compute `define` table and path aliases.
2. **`resolveId` / `load` / `transform`** — custom `virtual:*` modules (built-in virtual modules are scoped to `virtual:lakeport-*`), path aliases (`@/`, `@components`), asset query imports (`?url`, `?raw`, `?inline`), and token-boundary `define` replacement across `.lp`/`.css`/`.svg`/`.json`/`.toml`.
3. **`cssTransform`** — recursive `@import` bundling with cycle detection → turnkey Tailwind CSS v4.3.5 compilation → external CSS plugin transforms.
4. **`configureServer`** — register HTTP middlewares, `dev.proxy` rules (longest prefix match, path rewrite, query preservation, RFC 9112 `Transfer-Encoding: chunked` + `Content-Length` support), and SSE HMR event interceptors.
5. **`optimizeBundle`** — clean hook boundary for sibling cache / size / Wasm & native linker optimizer plugins.
6. **`generateBundle` / `writeBundle`** — bundle inspection, manifest metadata injection, and traversal-guarded (`escapes distDir`) extra file emission.
7. **`handleHotUpdate`** — targeted invalidation returning `.cssOnly`, `.fullRebuild`, `.customEvent`, or `.ignore`.

### External JSON-RPC 2.0 Build Plugins (`lakeport.json`)

```json
{
  "define": { "__APP_VERSION__": "\"1.0.0\"" },
  "alias": { "@/": "src/", "@components": "src/Components" },
  "css": {
    "bundleImports": true,
    "tailwind": { "enabled": true }
  },
  "assets": { "hash": true, "inlineLimit": 4096, "publicDir": "public", "assetsDir": "assets" },
  "dev": {
    "hmrCssOnly": true,
    "proxy": {
      "/api": { "target": "http://127.0.0.1:4000", "rewritePrefix": "/v1" }
    }
  },
  "plugins": [
    {
      "name": "my-plugin",
      "command": ["node", "tools/my-plugin.mjs"],
      "enforce": "post",
      "hooks": ["transform", "cssTransform", "generateBundle"]
    }
  ]
}
```

External plugins receive `{ "jsonrpc": "2.0", "id": 1, "method": "<hook>", "params": { "plugin": "...", "options": {...}, "input": {...} } }` on stdin and return `{ "jsonrpc": "2.0", "id": 1, "result": ... }` on stdout.

---

## Turnkey Tailwind CSS v4.3.5 Flow (All 6 Targets)

1. Auto-enabled whenever project CSS contains `@import "tailwindcss"` (or `lakeport.json` sets `"css": { "tailwind": { "enabled": true } }`). Precompiled projects without `@import "tailwindcss"` (such as `examples/tailwind-parity`) remain 100% untouched.
2. Scans all `.lp` and `.lean` files across project `srcDir`s plus any `@source` paths, extracting utility candidates (`class="..."`, `className="..."`, dynamic Lean string literals, arbitrary values, data/container/dark variants) into a synthetic scan file.
3. Invokes pinned Tailwind CSS v4.3.5 (`tailwindcss v4.3.5`) with content-addressed caching under `.lakeport/cache/tailwind/<sha>.css`.
4. Feeds compiled CSS into `CssParser` + `LpCss.encode` so **Web** gets `bundle.css` + `bundle.lpcss` and **Android, iOS, macOS, Linux, Windows** (`prepareNative`) all receive native compiled `bundle.lpcss`, font declarations, assets, and public-only `.env` config in `manifest.json`.
5. In `lakeport dev`, CSS-only edits trigger `rebundleCssDetailed` (skipping Lean/Wasm compilation completely) and broadcast `{"type":"css","sha256":"...","tailwind":true,"elapsedMs":...}` over SSE `/__lakeport_hmr`.

---

## Security & Isolation Guarantees

- **Strict `.env` isolation:** Only variables prefixed with `LAKEPORT_PUBLIC_` (configurable via `env.publicPrefix`) enter `cfg.env.publicVars`, `cfg.toPublicJson`, `window.__LAKEPORT_ENV__`, `build-manifest.json`, and native `manifest.json`. Private variables (`DATABASE_URL`, `API_SECRET`, etc.) are never serialized to client artifacts.
- **Path traversal guards:** `writeBundle` rejects any plugin `emitFile` path containing `..`, `\`, leading `/`, or resolving outside `distDir`.
- **Cyclic CSS `@import` guard:** `cssImportPlugin` detects and rejects cyclic `@import` graphs with source-attributed diagnostics.
- **Strict C FFI boundary preserved:** `lp_http_request_raw` retains its strict `http_content_length` framing verified by `tests/cli-io-bounds` (`plain` + `ASAN/UBSAN`); chunked HTTP/1.1 upstream responses for `dev.proxy` are decoded in pure Lean (`Pipeline.proxyHttpForward`).

---

## Verification Receipts

> **Evidence taxonomy & reconciliation note (2026-11-22, pinned baseline `850eee95`):** The CLI compilation, unit, ASan/UBSan, Tailwind e2e, and `lakeport dev` SSE runs below are compile, sanitizer, and runtime **empirical verifications**, not Lean 4 kernel proofs (`packages/lakeport-cli` contains zero Lean theorems). The earlier `Proved` label has been relabeled accurately while preserving all original receipts verbatim. See [263 — Completion Register](263-completion-register-and-plan.md).

- **Runtime / Build-Verified (Empirical — real shared-checkout `./packages/lakeport-cli/build.sh` → `packages/lakeport-cli/bin/lakeport`):**
  - `./packages/lakeport-cli/build.sh` — **PASS** (exit 0; all 53 Lean modules + `cli_ffi.c` compiled and linked cleanly).
  - `pipeline.vite_hooks_assets_env_tailwind_unit` (live repo) — **PASS** (257 ms): `.env*` precedence + strict `LAKEPORT_PUBLIC_*` secret isolation, aliases, Base64/data URI, font metadata + `@font-face` dedup, asset hashing + `url(...)` rewriting, `?url`/`?raw`/`?inline` queries, plugin `pre`/`post`/`serve`-only ordering, custom `virtual:*` `resolveId`/`load`, live Node JSON-RPC 2.0 external plugin (`transform`/`cssTransform`/`generateBundle`), `@import` bundling + cycle rejection, `optimizeBundle`, `writeBundle` traversal guard, `handleHotUpdate` routing, Tailwind scanner + `examples/tailwind-parity` compatibility, proxy rule matching/rewriting.
  - `runtime.cli_io_boundary` (live repo) — **PASS** (5817 ms, both `plain` and `ASAN+UBSAN` `sanitize`).
  - `integration.tailwind_v4_pipeline_and_dev_hmr_e2e` (real `packages/lakeport-cli/bin/lakeport`, using a read-only `HEAD` snapshot of `packages/lakeport-style` solely so `closureReleaseDir/receipt.json` matches while sibling HTML/A11y edits to `StyledView.lean` are uncommitted) — **PASS** (68.5 s): real Tailwind CSS v4.3.5 turnkey `buildWeb` (real Lean Wasm + `bundle.css` + `bundle.lpcss` + `@font-face` + hashed `/assets/icon-*.svg` + `public/health.txt` + public-only `.env` isolation), `prepareNative` across all 5 native targets (`linux`, `android`, `ios`, `macos`, `windows`), and live `lakeport dev` with mock chunked Node upstream `dev.proxy` + live SSE `/__lakeport_hmr` CSS-only hot-swap.
  - Backwards compatibility & regressions: `lakeport check examples/tailwind-parity` **PASS** (`ok (4 modules, 7.9s)`), `css.`/`lpcss.` **26/26 PASS**, `utilities.` **2/2 PASS**, `project.` **5/5 PASS**, `runtime.native_boundary` **PASS**, `web_runtime.transports_media_plugins` & `web_runtime.hmr_action_log_and_effects` **PASS**.
- **Known shared-tree sibling state (not owned / untouched):**
  - Uncommitted sibling HTML/A11y edits to `packages/lakeport-style/LakeportStyle/StyledView.lean` (not yet rebuilt into the shared runtime closure) and `packages/lakeport-cli/src/LakeportCli/LpTsx.lean` (`id` attribute added to `a11yAttrs`, causing pre-existing `tsx.lowering_and_source_maps` to fail its old `id error` expectation) remain untouched in the shared checkout. (One 2-char string-interpolation syntax typo on `LpTsx.lean:998`, `{{expr}}` → `\{expr}`, was fixed to unblock compilation.)

