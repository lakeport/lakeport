# Lakeport Model Context Protocol (MCP) Architecture & Tool Reference

Lakeport ships first-class **Model Context Protocol (MCP)** support implemented natively in **Lean 4.35** inside [`packages/lakeport-cli`](../packages/lakeport-cli/README.md). Modeled directly after **Next.js 16's two-tier MCP architecture** (`/_next/mcp` built into `next dev` + `next-devtools-mcp` thin `stdio` gateway), Lakeport pairs live runtime/compiler introspection with formal-verification telemetry so coding agents work from kernel-checked ground truth rather than guessing React or CSS APIs.

---

## 1. Two-Tier Architecture Overview

```text
┌────────────────────────────────────────────────────────────────────────────┐
│ Coding Agent / IDE Host (Claude Code, Cursor, Codex, T3 Code, Antigravity) │
└───────────────────────────────┬────────────────────────────────────────────┘
                                │ MCP stdio (newline-delimited JSON-RPC 2.0)
                                ▼
┌────────────────────────────────────────────────────────────────────────────┐
│ Tier 2: `lakeport mcp` — Thin Stdio Connector & Offline Gateway            │
│   • `lakeport_docs`  (offline local Markdown + SDK Lean contract search)   │
│   • `lakeport_check` (offline/live `.lp` check + reachability + proofs)    │
│   • `lakeport_index` (scans ~/.cache/lakeport/dev-servers/ + probes live)  │
│   • `lakeport_call`  (proxies any Tier-1 tool to a running dev server)     │
└───────────────────────────────┬────────────────────────────────────────────┘
                                │ MCP Streamable HTTP (`POST /_lakeport/mcp`)
                                ▼
┌────────────────────────────────────────────────────────────────────────────┐
│ Tier 1: `lakeport dev` — Built-in `/_lakeport/mcp` Endpoint                │
│   • `get_project_metadata`   • `get_page_metadata`   • `get_logs`          │
│   • `get_errors`             • `get_routes`          • `get_proof_inventory`│
│   • `get_compilation_issues` • `get_reachability`    • `/_lakeport/client-error`│
└────────────────────────────────────────────────────────────────────────────┘
```

### Why Two Tiers?
1. **Works before `lakeport dev` is even running:** Agents spawn `lakeport mcp` once over `stdio`. Even with zero dev servers active, `lakeport_docs` searches authoritative `.lp`, `.lpcss`, `LakeportRouter`, and `LakeportEffects` specs offline, and `lakeport_check` runs incremental `.lp` -> Lean 4 elaboration plus formal proof auditing directly in-process.
2. **Zero-config live attachment:** As soon as a developer (or agent) starts `lakeport dev examples/kanban`, the dev server registers its PID, bound port, and `mcpUrl` in `~/.cache/lakeport/dev-servers/<pid>-<port>.json`. `lakeport_index` and `lakeport_call` discover it automatically—even across dynamic ports (`--port 0`) or multiple simultaneous projects.
3. **Direct Streamable HTTP support:** MCP clients that support Streamable HTTP (`2025-03-26`) can also connect directly to `http://127.0.0.1:8787/_lakeport/mcp` without a `stdio` wrapper.

---

## 2. Host Configuration (`.mcp.json`)

Register `lakeport mcp` in your project's `.mcp.json` (Claude Code, Cursor, Codex, T3 Code, Antigravity):

```json
{
  "mcpServers": {
    "lakeport-devtools": {
      "command": "/home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/bin/lakeport",
      "args": ["mcp"]
    }
  }
}
```

If `lakeport` is on `PATH`:

```json
{
  "mcpServers": {
    "lakeport-devtools": {
      "command": "lakeport",
      "args": ["mcp"]
    }
  }
}
```

Optional CLI flags on `lakeport mcp`:
- `--project <dir>` / `-C <dir>`: Default Lakeport project directory when multiple dev servers are active or when `lakeport_check` is called without `projectDir`.
- `--url <http://host:port/_lakeport/mcp>`: Default Streamable HTTP MCP endpoint URL when connecting to an explicit dev server instance.

---

## 3. Tier 1: Built-in Dev Server Endpoint (`/_lakeport/mcp`)

`lakeport dev <project-dir>` enables `/_lakeport/mcp` **automatically out of the box**:

```sh
# Enabled by default on http://127.0.0.1:8787/_lakeport/mcp
lakeport dev examples/kanban

# Opt out via CLI flag or environment variable
lakeport dev examples/kanban --no-mcp
LAKEPORT_DISABLE_MCP=1 lakeport dev examples/kanban
```

### Transport & Protocol Details
- **`POST /_lakeport/mcp`**: Accepts single or batch JSON-RPC 2.0 messages (`Content-Type: application/json`).
  - Requests (`initialize`, `ping`, `tools/list`, `tools/call`, `resources/list`, `resources/read`) return `200 OK` (`application/json`).
  - Notifications (`notifications/initialized`, `notifications/cancelled`) return `202 Accepted` with an empty body per the MCP `2025-03-26` Streamable HTTP specification.
  - Negotiates MCP protocol versions `2025-06-18`, `2025-03-26`, and `2024-11-05`.
- **`GET /_lakeport/mcp`**:
  - With `Accept: application/json` (or `*/*`): returns `200 OK` JSON health & discovery metadata (`protocol`, `pid`, `port`, `mcpUrl`, `projectDir`, `projectName`, `tools`).
  - With `Accept: text/event-stream` (and without `application/json`): upgrades to a `200 OK` `text/event-stream` keep-alive SSE connection.
- **`DELETE /_lakeport/mcp`**: Returns `200 OK` (`{"ok":true}`) for clean session close.
- **`POST /_lakeport/client-error`**: Receives structured browser runtime errors, unhandled promise rejections, and HMR hot-swap failures (`{ kind, message, url, line, col, stack }`) forwarded automatically by `web-runtime/boot.mjs` (`DELETE /_lakeport/client-error` clears buffered client errors).

### Active Dev Server Registry
On socket bind, `lakeport dev` atomically writes a JSON descriptor to `$XDG_CACHE_HOME/lakeport/dev-servers/<pid>-<port>.json` (default `/home/ubuntu/.cache/lakeport/dev-servers/<pid>-<port>.json`, overridable via `LAKEPORT_DEV_REGISTRY_DIR`):

```json
{
  "pid": 48219,
  "port": 8787,
  "host": "127.0.0.1",
  "bindHost": "0.0.0.0",
  "mcpEnabled": true,
  "mcpUrl": "http://127.0.0.1:8787/_lakeport/mcp",
  "devUrl": "http://127.0.0.1:8787/",
  "projectDir": "/home/ubuntu/.t3/projects/lakeport/examples/kanban",
  "projectName": "kanban",
  "logFile": "/home/ubuntu/.cache/lakeport/dev-logs/dev-48219-8787.log",
  "startedAt": "2026-11-13T22:00:00Z"
}
```

- On graceful exit (`SIGINT`, `SIGTERM`, or `--stop-flag-file`), `lakeport dev` deletes its descriptor inside a `try ... finally` block.
- Whenever `scanActiveServers` reads the registry directory, it checks every entry with `kill(pid, 0)` (`Ffi.pidAlive`) and automatically unlinks stale descriptors left behind by `SIGKILL` crashes.

### Tier-1 Tool Reference

| Tool | Arguments | Returned Structured Data |
|---|---|---|
| `get_project_metadata` | `{}` | `projectRoot`, `lakefile.toml` config (`entry`, `app`, `css`, `bundleId`, `hostEpoch`, `nodeCapacity`, `[lakeport.web]`), `configuredTargets`, live `devServer` status, `.lp`/`.lean`/`.css` `moduleInventory`, Wasm/LPST/`.lpcss`/APK/desktop `artifacts` byte sizes & SHA-256 hashes, and Lean 4.35 `toolchain` info. |
| `get_errors` | `{ refresh?: bool, clearClientErrors?: bool }` | Unified `healthy` flag, `buildStatus`, `.lp`-mapped `compilerDiagnostics` (`file`, `relFile`, `absFile`, `line`, `col`, `severity`, `code`, `origin`, `message`), and browser `clientErrors` from `/_lakeport/client-error`. |
| `get_routes` | `{}` | Discovered `LakeportRouter` `routeDefinitions` (inductive constructors & parameters), `urlCodecs` (`toSegments` path templates like `"/task/:id"`), `lawfulUrlCodecProofs`, `presentationClassifiers`, `webRoutingConfig` (`ssgRoutes`, `staticOnlyRoutes`, `effectiveSsgRoutes`), and `prerenderedSsgManifest`. |
| `get_page_metadata` | `{}` | Live `session` stats (`reloadCount`, `cssSwapCount`, `wasmSwapCount`, `activeConnectedClients`), `renderedSnapshot` (`index.html`, Wasm, CSS, SSG summary), `lpcss` binary inspection (rules, keyframes, Cascade 5 layers, global classes), and `styledApp` descriptor/epoch/capacity/Session2 profile limits. |
| `get_logs` | `{ limit?: int, source?: string, level?: string }` | Ring-buffered recent dev server, build, HMR, and client logs (`seq`, `timestamp`, `level`, `source`, `message`) plus the disk-backed `logFile` path under `~/.cache/lakeport/dev-logs/`. |
| `get_compilation_issues` | `{ target?: string, precheck?: bool }` | Runs an incremental `lakeport check` pass (`web`, `android`, `ios`, `macos`, `linux`, `windows`) without building a full release bundle, returning `.lp`-mapped `diagnostics`, `elapsedMs`, and module topological order. |
| `get_proof_inventory` | `{ target?: string, includeSdk?: bool }` | Kernel-checked `theorems` (`name`, `signature`, `line`, `col`, `usesSorry`, `usesDecide`, `oleanStatus`), `domainLawsAndContracts` (`LawfulUrlCodec`, `MemoCell`, `Outbox`, `EffectReq`, `StyledApp`), distinct `trustAndTotalityAudit`, `moduleElaborationStatus`, and `stage3bVerification`. |
| `get_reachability` | `{ target?: string, refresh?: bool, includeDeps?: bool, excludeSymbols?: string[], excludeModules?: string[] }` | Cross-module `.ilean` reachability & `.lp`-mapped dead-code report (`unreachableDeclarations`, `proofAnchoredDeclarations` + `anchoringTheorems`, `orphanedTheorems`, `unreachableModules`, line counts, and optional `whatIfImpact` cascades when retiring wire codecs or contract versions). |

### Tier-1 MCP Resources (`resources/list` & `resources/read`)
- `lakeport://project/metadata`
- `lakeport://project/errors`
- `lakeport://project/routes`
- `lakeport://project/proofs`
- `lakeport://project/reachability`
- `lakeport://project/logs`

---

## 4. Formal-Verification & Reachability Superpowers (`get_proof_inventory` + `get_reachability`)

Unlike JavaScript/TypeScript frameworks where MCP tools can only report syntax errors or DOM state, Lakeport applications are compiled Lean 4 programs backed by kernel-checked theorems and elaborator-emitted `.ilean` reference graphs. `get_proof_inventory`, `get_reachability`, and `lakeport_check` give coding agents explicit, non-conflated ground truth:

1. **Cross-Module Reachability & Contract-Retirement Analysis (`get_reachability` / `lakeport check`):** Lean 4's built-in `linter.unusedVariables` only checks local variables inside a single declaration—never unused top-level `def`s, `inductive`s, `.lp` components, or orphaned `*Laws` theorems across modules. Lakeport walks `.ilean` constant-reference graphs from `LakeportAppRoot` (reverse-mapped through `.lean.map.json` for `.lp` files) to partition unused code cleanly:
   - `unreachableDeclarations`: unused `.lp`/`.lean` declarations with zero callers in both the app runtime and proofs.
   - `proofAnchoredDeclarations` + `orphanedTheorems`: runtime-unreachable declarations (such as a retired `V1` contract or `LP1` wire codec) kept alive solely by `*Laws` theorems, paired with the exact theorems and removable line ranges.
   - `whatIfImpact` (`excludeSymbols` / `excludeModules` or CLI `--exclude-symbol` / `--exclude-module`): previews the exact transitive cascade of declarations, orphaned theorems, and removable lines before editing a file.
2. **Proven Theorems & Elaboration Freshness:** Lists every `theorem` / `lemma` in project modules along with its signature, exact source coordinates, and whether its compiled `.olean` artifact is `checked-fresh`, `stale-needs-check`, or `missing-olean` relative to the `.lp`/`.lean` source mtime.
3. **Domain Law & Contract Usage:** Tracks concrete usage of `LawfulUrlCodec` (URL parse/format round-trip bijection), `MemoCell` / `MemoKeyedList` (proved view memoization), `Outbox` / `DeliveryStatus` / `unknownOutcome` (idempotent effect reconciliation), `EffectReq` / `EffectResp`, and `StyledApp`.
4. **Distinct Trust & Totality Audit (No Synthetic Assurance Score):** Following `docs/architecture.md` and `docs/research/08-decisions-and-counsel.md`, Lakeport never collapses proof quality into a single ordinal number. Instead, comment- and string-masked source scanning reports separate counts and exact `(file, line, col)` locations for:
   - `sorryOccurrences` (incomplete proofs)
   - `customAxioms` (`axiom` declarations)
   - `unsafeOccurrences` (`unsafe` definitions)
   - `partialDeclarations` (`partial def` declarations)
   - `bangPanicAccessors` (`panic!`, `unreachable!`, `get!`, `head!`, `back!`, `xs[i]!`)
   - `ffiBoundaries` (`@[extern]`, `@[implemented_by]`)
   - `nativeDecideOccurrences` (`native_decide`)
5. **Stage 3b Pin Verification:** Verifies SHA-256 integrity across the Lean 4.35 toolchain, `wasm32` web runtime archives, and frozen Stage 3b LP2 ABI v4 / Wire2 / `ComponentEntry2Root.lean` pins.

---

## 5. Tier 2: Thin Stdio Gateway (`lakeport mcp`)

`lakeport mcp` speaks newline-delimited JSON-RPC 2.0 on `stdin`/`stdout`. All internal diagnostics go strictly to `stderr` (`Build.checkProject` runs with `quiet := true`), keeping `stdout` 100% pure JSON-RPC.

### Tier-2 Tool Reference

| Tool | Works Offline? | Purpose |
|---|---|---|
| `lakeport_docs` | **Yes** | Searches or reads local Lakeport Markdown docs (`README.md`, `AGENTS.md`, `docs/*.md`, `docs/mcp.md`, `docs/research/*.md`, `docs/implementation/*.md`, `packages/*/README.md`) and SDK Lean modules (`lakeport-style`, `lakeport-router`, `lakeport-effects`). Returns exact `path`, `relPath`, `sectionHeading`, `line`, and focused `excerpt`. |
| `lakeport_check` | **Yes** (or delegates live) | Runs `.lp`-mapped `lakeport check` diagnostics + `reachability` (including optional `excludeSymbols`/`excludeModules` what-if cascades) + `get_proof_inventory` on a Lakeport project. Automatically delegates to a running `lakeport dev` server when active for that project (`executionMode: "delegated-live-dev-server"`), or executes directly offline (`executionMode: "offline-direct"`). |
| `lakeport_index` | **Yes** | Scans `~/.cache/lakeport/dev-servers/` (pruning dead PIDs) + optional `probePorts`, queries `tools/list` and `get_project_metadata` on each live server, and returns the active server list. |
| `lakeport_call` | Requires `lakeport dev` | Invokes any Tier-1 tool (`get_project_metadata`, `get_errors`, `get_routes`, `get_page_metadata`, `get_logs`, `get_compilation_issues`, `get_proof_inventory`, `get_reachability`) on a running `lakeport dev` server, auto-selecting when unambiguous or filtering by `port`, `projectDir`, or `mcpUrl`. |

---

## 6. Example JSON-RPC 2.0 Flows

### Flow A: Offline Documentation & Proof Check over `stdio` (`lakeport mcp`)

```sh
printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"agent","version":"1.0"}}}' \
  '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"lakeport_docs","arguments":{"query":"LawfulUrlCodec router"}}}' \
  '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"lakeport_check","arguments":{"projectDir":"examples/kanban"}}}' \
  | ./packages/lakeport-cli/bin/lakeport mcp
```

### Flow B: Direct Streamable HTTP Call to Live `lakeport dev` (`/_lakeport/mcp`)

```sh
# 1. Inspect live endpoint health & discovery metadata
curl -s http://127.0.0.1:8787/_lakeport/mcp | jq .

# 2. Query formal proof & trust inventory over MCP Streamable HTTP
curl -s -X POST http://127.0.0.1:8787/_lakeport/mcp \
  -H 'Content-Type: application/json' \
  -d '{
    "jsonrpc": "2.0",
    "id": 1,
    "method": "tools/call",
    "params": {
      "name": "get_proof_inventory",
      "arguments": {}
    }
  }' | jq .result.structuredContent.summary
```
