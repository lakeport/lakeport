# Build Progress, Heartbeats & `--progress=json`

Long-running Lakeport commands (`build` for all targets, `check`, `prepare-native`, and `test`) stream live phase lines, periodic subprocess heartbeats, a final stdout completion line, and optional NDJSON events (`lakeport.progress/1`) so humans and agents can observe progress without polling loops.

## Quick Start

```bash
# Default text output (stdout): phase starts, 10 s heartbeats, ✓ summary, final completion line
lakeport build web ./my-app --release

# Machine-readable NDJSON on stderr + unchanged human text on stdout
lakeport build web ./my-app --release --progress=json

# Enable JSON progress globally for all commands in a shell/agent session
export LAKEPORT_PROGRESS=json
lakeport check ./my-app --target web
lakeport prepare-native ./my-app --target android
lakeport test ./my-app --target web
```

## Human Output (`stdout`)

Every progress line is flushed immediately to `stdout` even when redirected to a pipe or log file:

1. **Phase start lines (`▶`):** printed as soon as a phase begins, before any work starts:
   ```text
   ▶ config …
   ▶ css:load …
   ▶ lower …
   ▶ css:bundle …
   ▶ lean (9 module(s)) … [measured 10–30 s cold]
   ▶ wasm:link (release) … [measured 25–45 s release link, ~0 s on a link-cache hit]
   ```
2. **Subprocess heartbeats (`…`):** printed every 10 seconds while a blocking subprocess or compiler batch is active (`lean`, `emcc`, `em++`, `wasm-opt`, `tailwindcss`, Android/iOS/desktop packagers, test runners):
   ```text
   … wasm:link 10s (em++ running: release lto)
   … wasm:link 20s (em++ running: release lto)
   … wasm:link 30s (em++ running: release lto)
   ```
   Override the interval with `LAKEPORT_HEARTBEAT_MS` (milliseconds; default `10000`, minimum `50`, `0` disables heartbeats).
3. **Phase summary lines (`✓`):** retained at the end of builds/checks for concise timing totals:
   ```text
     ✓ config           0ms (6 plugins, mode=production, env=0 public)
     ✓ css:load         1ms (1 sheet(s), 22 classes)
     ✓ lower           11ms (3 .lp module(s))
     ✓ css:bundle       4ms (75 native rules, 11177 B lpcss)
     ✓ lean           14.5s (9 module(s))
     ✓ wasm:link     310.0s (2258550 B (release, cache 0/16))
     ✓ assets+bundle    11.8s (0 assets, 5 fonts, 0 public, 0 plugin file(s))
   ```
4. **Reliable completion line (last line of `stdout`):** every `build`, `check`, `prepare-native`, and `test` run ends with a single-line status stating `ok` or `failed`, elapsed time, and the artifact or project path:
   ```text
   lakeport build web (release): ok -> /path/to/app/dist/web (wasm 2258550 bytes, gzip 416631 bytes, obj cache 0 hit/16 miss, 341.9s)
   lakeport build android (release): failed in apk (1 error(s), 44.2s)
   lakeport check: ok (9 modules, 29.0s) -> /path/to/app
   lakeport prepare-native linux: ok -> /path/to/app/.lakeport/native/linux (9 C sources), /path/to/app/dist/linux/bundle.lpcss (12.4s)
   lakeport test: ok (9 module(s) verified, 1 test file(s) passed, 3.2s) -> /path/to/app
   ```

## NDJSON Schema (`lakeport.progress/1`)

Pass `--progress=json` (or set `LAKEPORT_PROGRESS=json`) to stream newline-delimited JSON objects on `stderr`. Human-readable output remains on `stdout`.

### Common Fields (present on every event)

| Field | Type | Description |
|---|---|---|
| `v` | `number` | Schema version integer (`1`). |
| `schema` | `string` | Schema identifier (`"lakeport.progress/1"`). |
| `event` | `string` | One of `phase_start`, `phase_end`, `heartbeat`, `subprocess_start`, `subprocess_end`, `diagnostic`, `done`. |
| `phase` | `string` | Phase identifier (`config`, `css:load`, `lower`, `css:bundle`, `lean`, `wasm:link`, `assets+bundle`, `native:stage`, `apk`, `ios`, `macos`, `linux`, `windows`, `reachability`, `test`, or `done`). |
| `elapsed_ms` | `number` | Monotonic milliseconds elapsed since command start. |
| `ts_ms` | `number` | Unix epoch timestamp in milliseconds. |

### Event-Specific Fields

| `event` | Additional fields | Notes |
|---|---|---|
| `phase_start` | `detail?` (`string`), `hint?` (`string`) | Balanced 1:1 with `phase_end`. |
| `phase_end` | `ok` (`bool`), `ms` (`number`), `detail?` (`string`) | Always emitted on both success and failure (open phases auto-close with `ok: false` before `done`). |
| `heartbeat` | `subprocess` (`string`), `status` (`"running"`), `phase_elapsed_ms` (`number`), `subprocess_elapsed_ms` (`number`), `detail?` (`string`) | Emitted every `LAKEPORT_HEARTBEAT_MS` (default 10 s) while a subprocess/batch is active. |
| `subprocess_start` | `subprocess` (`string`), `detail?` (`string`) | Emitted immediately before launching a tracked tool (`lean`, `emcc`, `em++`, `wasm-opt`, `tailwindcss`, `clang`, `aapt2`, `d8`, etc.). |
| `subprocess_end` | `subprocess` (`string`), `ok` (`bool`), `exit_code` (`number`), `ms` (`number`), `detail?` (`string`) | Emitted when the subprocess settles. |
| `diagnostic` | `severity` (`string`), `file` (`string`), `line` (`number`), `col` (`number`), `code` (`string`), `message` (`string`) | Emitted on stderr in JSON mode instead of raw text diagnostics so stderr remains pure NDJSON. |
| `done` | `ok` (`bool`), `command` (`string`), `target?` (`string`), `output_path` (`string \| null`), `report_path` (`string \| null`), `error?` (`string`) | Terminal event; always the last NDJSON line. |

### Example NDJSON Stream

```json
{"v":1,"schema":"lakeport.progress/1","event":"phase_start","phase":"config","elapsed_ms":0,"ts_ms":1795969001000}
{"v":1,"schema":"lakeport.progress/1","event":"phase_end","phase":"config","elapsed_ms":1,"ts_ms":1795969001001,"ok":true,"ms":1,"detail":"6 plugins, mode=production, env=0 public"}
{"v":1,"schema":"lakeport.progress/1","event":"phase_start","phase":"lean","elapsed_ms":30,"ts_ms":1795969001030,"detail":"9 module(s)","hint":"measured 10–30 s cold"}
{"v":1,"schema":"lakeport.progress/1","event":"subprocess_start","phase":"lean","elapsed_ms":45,"ts_ms":1795969001045,"subprocess":"lean","detail":"LakeportRouter.Protocol"}
{"v":1,"schema":"lakeport.progress/1","event":"subprocess_end","phase":"lean","elapsed_ms":1060,"ts_ms":1795969002060,"subprocess":"lean","ok":true,"exit_code":0,"ms":1015,"detail":"LakeportRouter.Protocol"}
{"v":1,"schema":"lakeport.progress/1","event":"phase_end","phase":"lean","elapsed_ms":14530,"ts_ms":1795969015530,"ok":true,"ms":14500,"detail":"9 module(s)"}
{"v":1,"schema":"lakeport.progress/1","event":"phase_start","phase":"wasm:link","elapsed_ms":14540,"ts_ms":1795969015540,"detail":"release","hint":"measured 25–45 s release link, ~0 s on a link-cache hit"}
{"v":1,"schema":"lakeport.progress/1","event":"subprocess_start","phase":"wasm:link","elapsed_ms":16200,"ts_ms":1795969017200,"subprocess":"em++","detail":"release lto"}
{"v":1,"schema":"lakeport.progress/1","event":"heartbeat","phase":"wasm:link","elapsed_ms":26200,"ts_ms":1795969027200,"subprocess":"em++","status":"running","phase_elapsed_ms":11660,"subprocess_elapsed_ms":10000,"detail":"release lto"}
{"v":1,"schema":"lakeport.progress/1","event":"subprocess_end","phase":"wasm:link","elapsed_ms":315516,"ts_ms":1795969316516,"subprocess":"em++","ok":true,"exit_code":0,"ms":299316,"detail":"release lto"}
{"v":1,"schema":"lakeport.progress/1","event":"phase_end","phase":"wasm:link","elapsed_ms":324540,"ts_ms":1795969325540,"ok":true,"ms":310000,"detail":"2258550 B (release, cache 0/16)"}
{"v":1,"schema":"lakeport.progress/1","event":"done","phase":"done","elapsed_ms":341900,"ts_ms":1795969342900,"ok":true,"command":"build","target":"web","output_path":"/abs/path/dist/web","report_path":"/abs/path/.lakeport/build/web/build-manifest.json"}
```

## Measured Reference Timings (Mobile Template, 9 Modules)

Observed on a 12-core Linux x64 host (`t3-dev`) against the 9-module mobile template:

| Command | Cache State | Machine Load | Observed Phase Breakdown | Total Wall |
|---|---|---|---|---|
| `lakeport check --target web` | cold | 6.6–9.0 | `lean` ~29 s | 29.0 s |
| `lakeport build web` (debug) | cold em-cache | 7.8–9.4 | `lean` 5.1 s, `wasm:link` 441.8 s (`em++` 430.4 s), `assets+bundle` 0.6 s | 457.9 s |
| `lakeport build web` (debug) | warm cache | 8.1 | `lean` 2.7 s, `wasm:link` 4.1 s (`em++` 2.5 s), `assets+bundle` 0.8 s | 12.9 s |
| `lakeport build web --release` | cold | 4.0 | `lean` 14.5 s, `wasm:link` 310.0 s (`em++` 299.3 s), `assets+bundle` 11.8 s | 341.9 s |

## Consuming Progress in Coding Agents

- **Do not poll `ps` or `tail` every few seconds.** Run the command asynchronously with a notification timeout (or stream `stderr` with `--progress=json`) and wait for the `"event":"done"` line or process exit.
- **Keep stdout parsers intact:** `--progress=json` writes NDJSON strictly to `stderr`; existing `stdout` parsers continue to see all existing `✓` lines and the final `lakeport <cmd>: ok|failed ...` line.
- **Check `done.ok`, `done.output_path`, and `done.report_path`** to locate the built artifact and `build-manifest.json` without scraping prose.
