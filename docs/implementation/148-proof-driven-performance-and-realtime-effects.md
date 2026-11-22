# 148 — Proof-Driven Build & Runtime Performance and Realtime WebSocket Host Effects

Status: 2026-11-13 · Active Implementation Specification (Wave 3)
Scope: `packages/lakeport-style`, `packages/lakeport-effects`, `packages/lakeport-cli`, `packages/lakeport-android`, `packages/lakeport-ios`, `packages/lakeport-desktop`.

## 1. Motivation & Lean-Specific Advantage

Lakeport's core thesis is that Lean 4's dependent type system, `Prop` erasure, pure functional semantics, and Perceus reference-counting runtime enable **free build-time and runtime performance optimizations** that JavaScript/TypeScript frameworks cannot apply soundly without developer heuristics:

1. **`Prop` Erasure (`0` Runtime Proof Overhead):** Every invariant, codec bijection, outbox idempotency law, and memoization coherence witness (`coherent : output = f input`) lives in `Prop` and is erased completely by Lean's compiler (`0` heap bytes, `0` runtime branches).
2. **Proved Observational Equivalence (`MemoCell` & `MemoKeyedList`):** In pure Lean, a `MemoCell α β f` pairs `(input : α)` and `(output : β)` with an erased proof `coherent : output = f input`. On `c.input = x`, `MemoCell.refresh` returns `c` itself (`0` allocations, Perceus RC sharing), and `c.get` is kernel-proved equal to `f c.input` (`MemoCell.get_eq`). Applying this to a 500-message chat timeline turns composer keystrokes and typing-indicator ticks from `O(N)` view + erasure reconstruction into `O(1)`.
3. **Compile-Time Persistent `NodeStyle` Hoisting (`m_rc == 0`):** Top-level closed Lean definitions (`private def _lp_ns_k : NodeStyle`) are initialized once at module startup and marked persistent (`m_rc == 0`) by Lean's C runtime (`lean_mark_persistent`). Passing them into `elStatic` / `buttonStatic` / `inputStatic` allocates `0` bytes per render, runs `0` `" ".intercalate` string concatenations per frame, and skips atomic reference-counting operations (`lean_inc`/`lean_dec` short-circuit on `m_rc == 0`).
4. **Kernel-Proved Algorithmic Refinements (`dedupKeysFast` & `KeyIndex`):**
   - `StyledView.dedupKeys` was previously `O(M^2)` and non-tail-recursive over sibling lists `M`. `dedupKeysFast` checks strict `Identity` monotonicity in a single tail-recursive `O(M)` scan—returning `cs` with `0` allocations whenever keys are strictly increasing (which holds for every ordinary JSX template and monotonic keyed list)—and falls back to an `O(M log M)` sorted `Identity` index otherwise, accompanied by `theorem dedupKeysFast_eq_dedupKeys (cs) : dedupKeysFast cs = dedupKeys cs` (`0 sorryAx`).
   - `StyledCtx` caches the sorted `KeyIndex` array of the installed `StyleShadow` alongside `shadow`, and `KeyIndex.build` fast-paths strictly increasing `UInt32` node-ID runs in `O(N)` without merge-sort allocation (`buildFast_eq_build`).
5. **DAG-Parallel Pure Module Compilation & Proof-Only Zero-Codegen Split:**
   - Because Lean module compilation is a pure function of `(source_sha256, dep_olean_sha256s, toolchain_pins)`, `stepCompileLean` partitions `st.order` into topological waves and compiles independent modules concurrently via `Toolchain.runLeanUnlocked` inside a single `Toolchain.withCompileLocks` hold (checking toolchain pins once before and once after, preserving existing lock files and order per `AGENTS.md`).
   - Proof-only modules (`name ∉ computeClosure st rootModuleName`, e.g., `Domain/ChatLaws.lean`) are kernel-checked into `.olean`/`.ilean` without `-c` C emission or C/Wasm object compilation—making application proofs literally free in binary size and C compile time while still enforcing `0 sorryAx`.
   - Content-addressed `.olean`/`.c` caching (`~/.cache/lakeport/shared/lean-mod-cache`) and native C `.o` caching (`~/.cache/lakeport/shared/obj-native`) eliminate redundant SDK and C recompilation across builds.

---

## 2. Public Lean Interfaces (`packages/lakeport-style`)

### 2.1 `LakeportStyle.Memo` (`packages/lakeport-style/LakeportStyle/Memo.lean`)

Pure, kernel-proved memoization combinators (no `IO`, no `unsafe`, `0 sorryAx`):

```lean
namespace LakeportStyle

/-- A pure memoization cell whose cached `output` is kernel-proved equal to `f input`.
    `coherent` lives in `Prop` and erases to 0 bytes at runtime. -/
structure MemoCell (α β : Type) (f : α → β) where
  input : α
  output : β
  coherent : output = f input

namespace MemoCell
def init (f : α → β) (x : α) : MemoCell α β f := ⟨x, f x, rfl⟩
def get (c : MemoCell α β f) : β := c.output
theorem get_eq (c : MemoCell α β f) : c.get = f c.input := c.coherent

def refresh [DecidableEq α] (c : MemoCell α β f) (x : α) : MemoCell α β f :=
  if h : c.input = x then
    ⟨x, c.output, h ▸ c.coherent⟩
  else
    ⟨x, f x, rfl⟩

@[simp] theorem refresh_input [DecidableEq α] (c : MemoCell α β f) (x : α) :
    (c.refresh x).input = x
@[simp] theorem refresh_get [DecidableEq α] (c : MemoCell α β f) (x : α) :
    (c.refresh x).get = f x
end MemoCell

/-- Keyed row memoizer for dynamic lists (e.g. chat messages): reuses cached `KeyedView E F`
    entries whenever an item's `DecidableEq` value matches its prior entry under the same key. -/
structure MemoKeyedList (α E F : Type) (keyOf : α → Nat) (renderOne : α → StyledView E F) where
  entries : List (α × KeyedView E F)
  coherent : entries.map Prod.snd = entries.map (fun p => keyed (keyOf p.1) (renderOne p.1))
```

### 2.2 Static `NodeStyle` Smart Constructors (`StyledView.lean` & `LpTsx.lean`)

In `LakeportStyle.StyledView`:

```lean
/-- Pre-computed static `NodeStyle` element constructor (`elStatic (attrs.style tag) slots = el tag attrs slots`). -/
def elStatic (style : NodeStyle) (slots : List (List (Child E F))) : StyledView E F :=
  let children := slotted slots
  if style.tag.isTextTag then
    match plainText? children with
    | some s => .text (some style) s
    | none => .group style children
  else .group style children

theorem elStatic_eq_el (tag : TagKind) (attrs : Attrs) (slots : List (List (Child E F))) :
    elStatic (attrs.style tag) slots = el tag attrs slots := rfl

def buttonStatic (style : NodeStyle) (label : String) (press : E) (enabled : Bool := true) : StyledView E F :=
  .button style label enabled press

def inputStatic (styleDisabledFalse styleDisabledTrue : NodeStyle)
    (label value : String) (field : F) (error : Option String := none) (enabled : Bool := true) : StyledView E F :=
  .input (if enabled then styleDisabledFalse else styleDisabledTrue) label value field error
```

In `LakeportCli.LpTsx`:
- Whenever a native HTML/SVG element's presentation attributes (`class="..."`, literal string/bool `data-*`, literal `--*`, literal `draggable`/`dropZone`, literal `placeholder`/`multiline`) contain no dynamic `{expr}` splices, `LpTsx.lower` hoists a deduplicated module-preamble constant `private def _lp_ns_k : LakeportStyle.NodeStyle := ...` on the header preamble line (preserving the 1-to-1 `.lp` ↔ `.lean` line-count invariant!) and emits `LakeportStyle.elStatic _lp_ns_k ...` / `LakeportStyle.buttonStatic _lp_ns_k ...`.
- Existing `verifySvgFixtures` and `.lp` diagnostic/source-map contracts remain intact.

---

## 3. Realtime WebSocket & Durable Outbox Contract (`packages/lakeport-effects`)

### 3.1 Backward-Compatible `moduleEpoch = 1` 4-Tuple Wire Extension

All existing `opTag` `1..8` and `respTag` `1..6` encodings, `effectReqCode`, `effectRespCode`, `effectLimits = ⟨65536, 32, 16, by decide⟩` (matching frozen `lp2_shim.c` `LP2_IN_CAP_BYTES = 65536u`), `moduleEpoch = 1`, and `EFFECT_RESPONSE_ID = 5` remain **100% unchanged**. Host WebSocket/HTTP receivers truncate/cap single inbound frame payloads at `65000` UTF-8 bytes so every inbound `named 5` Wire2 frame fits strictly inside `LP2_IN_CAP_BYTES` (`65536`).

#### Outbound `EffectReq` (`(opTag : Nat) × (reqId : Nat) × (arg1 : String) × (arg2 : String)`)

| `opTag` | Lean Constructor | Wire Tuple `(opTag, reqId, arg1, arg2)` | Semantics |
|---:|---|---|---|
| `1..8` | *(existing `httpGet`..`haptic`)* | *(unchanged)* | *(unchanged)* |
| `9` | `wsConnect (reqId : Nat) (url : String) (protocol : String)` | `(9, reqId, url, protocol)` | Opens a WebSocket to `ws://` or `wss://` `url` (optional single subprotocol token in `protocol`, `""` if none). **`connId = reqId`** is the logical socket handle. |
| `10` | `wsSend (reqId : Nat) (connId : Nat) (payload : String)` | `(10, reqId, Nat.repr connId, payload)` | Sends a UTF-8 text frame `payload` on open socket `connId`. Emits `wsSent reqId connId` on send (or `wsClosed connId 1006 reason` if closed/missing). |
| `11` | `wsClose (reqId : Nat) (connId : Nat) (reason : String)` | `(11, reqId, Nat.repr connId, reason)` | Initiates normal close (`1000`) on socket `connId` with `reason`. Host emits `wsClosed connId 1000 reason` once closed. |

#### Inbound `EffectResp` (`(respTag : Nat) × (reqId : Nat) × (statusOrCode : Nat) × (payload : String)`)

| `respTag` | Lean Constructor | Wire Tuple `(respTag, reqId, statusOrCode, payload)` | Semantics |
|---:|---|---|---|
| `1..6` | *(existing `httpResult`..`hapticAck`)* | *(unchanged)* | *(unchanged)* |
| `7` | `wsOpened (connId : Nat) (protocol : String)` | `(7, connId, 101, protocol)` | Delivered when socket `connId` completes its HTTP `101` WebSocket upgrade (`protocol` is negotiated subprotocol or `""`). |
| `8` | `wsMessage (connId : Nat) (seq : Nat) (payload : String)` | `(8, connId, seq, payload)` | Streaming inbound UTF-8 text frame `payload` on `connId` with monotonic per-socket 0-based `seq`. Multiple `wsMessage` events may arrive over the socket's lifetime! |
| `9` | `wsSent (reqId : Nat) (connId : Nat)` | `(9, reqId, connId, "")` | Confirms host handoff of `wsSend reqId connId payload`. |
| `10` | `wsClosed (connId : Nat) (code : Nat) (reason : String)` | `(10, connId, code, reason)` | Delivered when `connId` closes or fails (`code = 1000` clean close, `1001` headless/offline stub, `1006` abnormal/network error). |

### 3.2 Kernel-Proved `LakeportEffects.Outbox` (`Outbox.lean`)

Models `docs/architecture.md` §"Observable semantics before optimization" (`UnknownOutcome`, service-backed idempotency, never inferring exactly-once external action without acknowledgement):

```lean
inductive DeliveryStatus where
  | sending
  | delivered (serverSeq : Nat)
  | unknownOutcome (attempts : Nat) (reason : String)
  deriving DecidableEq, Repr, Inhabited

structure OutboxEntry (Payload : Type) where
  clientMsgId : String
  channelId : String
  payload : Payload
  status : DeliveryStatus
  reqId : Nat
  deriving DecidableEq, Repr
```

Proved laws (`0 sorryAx`):
1. `enqueue_nodup_clientMsgId`: Enqueuing with a fresh `clientMsgId` preserves `Nodup` over `clientMsgId`s; re-enqueuing an existing `clientMsgId` is idempotent (no duplicate entry).
2. `ackDelivered_transitions`: Matching `(channelId, clientMsgId)` transitions `.sending` or `.unknownOutcome` → `.delivered serverSeq` while preserving entry count and order.
3. `markUnknown_preserves_entries`: Transport timeout / `wsClosed 1006` transitions `.sending` → `.unknownOutcome (attempts + 1) reason` rather than silently dropping or falsely marking delivered.
4. `pendingRetries_sound`: `pendingRetries` returns only `.unknownOutcome` entries eligible for idempotent resend using the **same** `clientMsgId`.

### 3.3 Six-Platform Host WebSocket Implementations

Every host runtime implements `opTag` `9, 10, 11` and delivers `respTag` `7, 8, 9, 10` on `EFFECT_RESPONSE_ID = 5`, closing all active sockets cleanly on session `dispose` / teardown:

1. **Web (`packages/lakeport-cli/web-runtime/lpst.mjs` + `boot.mjs`):**
   - Uses `globalThis.WebSocket` (standard in all browsers and Node 22+).
   - Tracks `Map<connId, { ws, seq, closed }>` per `LakeportSession`; cleans up sockets in `#cancelPendingEffects()` / `dispose()`.
   - When `config.wsFactory` is supplied (tests/SSG) or SSG pre-render runs (`LakeportSsg` headless mode), SSG pre-render either defers/skips live network sockets or closes with `1001` `"ssg_offline"` so build-time pre-rendering remains deterministic and offline.
2. **Android (`packages/lakeport-android/java/dev/lakeport/runtime/session/HostEffects.java`):**
   - Self-contained RFC 6455 client over `java.net.Socket` / `javax.net.ssl.SSLSocketFactory` (`ws://` and `wss://`, masked client frames, ping/pong auto-reply, fragmented/extended-length UTF-8 frame assembly, capping UTF-8 frames at `Wire2.EFFECT_LIMIT_MAX_BYTES - 256` to fit `LP2_IN_CAP_BYTES = 65536`) with zero external Gradle/Maven dependencies, dispatching responses onto `session` via the existing `Executor` synchronization.
3. **iOS (`packages/lakeport-ios/Sources/LakeportIOS/Session/HostEffects.swift`):**
   - Uses `Foundation.URLSessionWebSocketTask` (`urlSession.webSocketTask(with: url)`), recursive `receive` loop, `send(.string(payload))`, and `cancel(with: .normalClosure, reason:)`.
4. **macOS (`packages/lakeport-desktop/macos/LakeportMacRenderer.swift`):**
   - Extends `MacEffectsExecutor` with `URLSessionWebSocketTask` (`ws://` and `wss://`); in `headlessMode` (`--screenshot`), immediately emits `(10, connId, 1001, "headless")` without blocking screenshot capture.
5. **Linux (`packages/lakeport-desktop/linux/lakeport_linux_host.c` + `lp2_wire_native.c`):**
   - Implements a POSIX `pthread` RFC 6455 client (`ws://` via `getaddrinfo` + `socket`, plus `wss://` via `openssl s_client -quiet -connect host:port` pipe fallback if `wss://` is used) that queues inbound `(respTag, reqId, statusOrCode, payload)` (UTF-8 truncated ≤ `65000` bytes) onto a mutex-protected ring drained via `g_idle_add` on the GTK4 main thread! In `--headless` screenshot mode, immediately responds `(10, connId, 1001, "headless")`.
6. **Windows (`packages/lakeport-desktop/windows/effects_win.h/.c` + `lakeport_windows_host.cpp`):**
   - Uses Win32 `WinHttpOpen` → `WinHttpSetOption(WINHTTP_OPTION_UPGRADE_TO_WEB_SOCKET)` → `WinHttpWebSocketCompleteUpgrade` → `WinHttpWebSocketSend` / background reader thread `WinHttpWebSocketReceive`, posting inbound events via `PostMessageW(hwnd, WM_APP + 7, ...)` to the Win32 UI thread! In `--headless` screenshot mode, immediately responds `(10, connId, 1001, "headless")`.

---

## 4. Verification Gates

1. `lakeport test` passes all existing + new unit suites (`MemoCell`, `dedupKeysFast`, `LpTsx` static `NodeStyle` hoisting, DAG-parallel `stepCompileLean`, `LakeportEffects` WebSocket & `DurableOutbox` laws).
2. `lakeport verify-stage3b` passes with `0` failures; `0` `.py` files exist in the repository; `0 sorryAx` across all SDK and app modules.
3. Multi-client loopback E2E test verifies Web + Native WebSocket clients exchanging real-time frames against the Cloudflare `workerd` Durable Objects backend.
