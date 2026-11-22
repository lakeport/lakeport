# 149 — Harbor Chat (`examples/lakeport-chat`): Discord-Style Community Chat on Cloudflare Workers, Durable Objects & D1

Status: 2026-11-13 · Active Implementation Specification (Wave 3)

2026-11-15 revision: the original TypeScript business-logic placement below is
superseded by the Lean backend work in `examples/lakeport-chat/backend` and shared
versioned contracts in `examples/lakeport-chat/shared`. Cloudflare bindings remain
an explicitly trusted adapter boundary. See the current backend/shared READMEs
for the implemented scope and evidence, and the framework
[frontend-first release policy](../release-strategy.md) for rollout requirements.
The original plan's guarantees are specification targets, not proof receipts.
Inspiration: Walter Lim's [`chat.walt.online`](https://chat.walt.online/) ("open-source Discord-style community chat deployed on your own Cloudflare account")
Targets: Web (`--release --ssg`), Android (`arm64-v8a` + `x86_64` APK), iOS (`arm64` Simulator `.app`), Linux (`x86_64` GTK4), macOS (`arm64` AppKit `.app`), Windows (`x86_64` Win32/Direct2D `.exe`), plus Cloudflare `workerd` (`wrangler dev` + `wrangler deploy`).

---

## 1. Architecture Overview

`examples/lakeport-chat` ("Harbor Chat") is an end-to-end multi-platform real-time community chat application authored in Lakeport (`.lp` TSX + `.lean` + `.css`) backed by a self-hostable **Cloudflare Workers + Durable Objects (WebSocket Hibernation) + D1 (SQLite)** backend under `examples/lakeport-chat/cloudflare-worker/`.

```mermaid
flowchart LR
  subgraph Clients["6 Compiled Lakeport Clients (Zero App JS Semantics)"]
    Web["Web (Lean -> Wasm + SSG)"]
    Mobile["iOS & Android Native"]
    Desktop["Linux, macOS & Windows Native"]
  end
  subgraph CF["Cloudflare Edge / Local workerd (wrangler dev)"]
    Worker["Cloudflare Worker Router (src/index.ts)"]
    DO["ChatRoom Durable Object (WebSocket Hibernation)"]
    D1[("Cloudflare D1 SQLite (Guilds, Channels, Messages, Reactions)")]
  end
  Web <-->|"HTTP + WS (LakeportEffects)"| Worker
  Mobile <-->|"HTTP + WS (LakeportEffects)"| Worker
  Desktop <-->|"HTTP + WS (LakeportEffects)"| Worker
  Worker --> D1
  Worker <-->|"Room Upgrade / Broadcast"| DO
  DO --> D1
```

### Authority Split
- **Client Lean Core (`examples/lakeport-chat/src/`):** Owns all client state, URL routing (`LawfulUrlCodec`), optimistic `DurableOutbox` (`sending` / `delivered` / `unknownOutcome`), idempotent `(channelId, clientMsgId)` deduplication, unread counters, thread filter projections, `MemoCell`/`MemoKeyedList` timeline memoization, and `.lp` TSX views.
- **Host Ports (`packages/lakeport-*`):** Thin transport/UI executors only (`httpGet`, `httpPost`, `wsConnect`, `wsSend`, `wsClose`, `kvGet`/`kvSet`, `clipboardWrite`, `haptic`).
- **Cloudflare Backend (`examples/lakeport-chat/cloudflare-worker/`):** Standard Cloudflare TypeScript Worker + Durable Object + D1 database runnable locally via `npx wrangler dev` (real `workerd` runtime) and deployable to any Cloudflare account via `npm run deploy`.

---

## 2. Cloudflare Backend Contract (`examples/lakeport-chat/cloudflare-worker/`)

### 2.1 D1 Schema (`migrations/0001_init.sql`)

- `guilds (id TEXT PRIMARY KEY, name TEXT NOT NULL, short_code TEXT NOT NULL, accent_hex TEXT NOT NULL, icon_kind TEXT NOT NULL, sort_order INTEGER NOT NULL)`
- `channels (id TEXT PRIMARY KEY, guild_id TEXT NOT NULL, category TEXT NOT NULL, name TEXT NOT NULL, topic TEXT NOT NULL, kind TEXT NOT NULL, sort_order INTEGER NOT NULL)` (`guild_id = '@me'` represents Direct Message threads)
- `messages (seq INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT NOT NULL UNIQUE, channel_id TEXT NOT NULL, client_msg_id TEXT NOT NULL, parent_id TEXT NOT NULL DEFAULT '', author_id TEXT NOT NULL, author_name TEXT NOT NULL, author_role TEXT NOT NULL, author_color TEXT NOT NULL, body TEXT NOT NULL, created_label TEXT NOT NULL, created_ms INTEGER NOT NULL, UNIQUE(channel_id, client_msg_id))`
- `reactions (channel_id TEXT NOT NULL, message_id TEXT NOT NULL, emoji TEXT NOT NULL, user_id TEXT NOT NULL, PRIMARY KEY (message_id, emoji, user_id))`

Auto-bootstrapped / seeded on first request (`ensureSeeded(env.DB)`) so `npx wrangler dev` works zero-config out of the box with 3 rich communities + DMs:
1. **`lakeport` ("Lakeport Core", `#6366f1`)**: `#announcements`, `#kernel-proofs`, `#css-conformance`, `#wasm-perceus`, `#showcase`
2. **`lean-oss` ("Lean 4 Systems", `#10b981`)**: `#general`, `#perceus-rc`, `#tactics-help`
3. **`edge-cloud` ("Cloudflare Edge", `#f59e0b`)**: `#durable-objects`, `#d1-sqlite`, `#deployments`
4. **`@me` ("Direct Messages")**: `@walter` (Walter Lim), `@maya` (Maya Lin — Kernel Team), `@theo` (Theo Park — Renderer)

### 2.2 Wire Format Between Worker & Lean Clients (Line-Delimited Pipe/Tab Compact Envelope + Standard JSON REST)

To make both external curl/browser inspection AND pure-`Init` Lean parsing effortless, total, and fast (with `0` third-party JSON parser bloat in Wasm!), the Worker supports:
- Standard JSON on `POST` / `GET` REST APIs (`Accept: application/json`), **and**
- Deterministic line-oriented TSV/pipe wire framing (`?format=lp1` on REST and native `LP1` text frames on `/ws/room/:channelId?format=lp1&user=...&name=...`) alongside JSON WebSocket frames!

#### Compact `LP1` Line Protocol (UTF-8, `\n`-separated records, `\t`-separated escaped fields: `\n`→`\\n`, `\t`→`\\t`, `\\`→`\\\\`)

- **Server → Client (`GET /api/bootstrap?format=lp1` or WS `SYNC` / `MSG` / `REACT` / `TYPING` / `PRESENCE`):**
  - `GUILD\t<id>\t<name>\t<shortCode>\t<accentHex>\t<iconKind>`
  - `CHAN\t<id>\t<guildId>\t<category>\t<name>\t<topic>\t<kind>`
  - `MSG\t<seq>\t<id>\t<channelId>\t<clientMsgId>\t<parentId>\t<authorId>\t<authorName>\t<authorRole>\t<authorColor>\t<createdLabel>\t<reactionsSpec>\t<body>`
    - `<reactionsSpec>` is comma-separated `<emojiCode>:<count>:<me0or1>` (e.g. `fire:4:1,rocket:2:0,check:5:0`)
  - `REACT\t<channelId>\t<messageId>\t<reactionsSpec>`
  - `TYPING\t<channelId>\t<userId>\t<userName>\t<active0or1>`
  - `PRESENCE\t<channelId>\t<onlineCount>\t<csvUserNames>`
  - `ACK\t<channelId>\t<clientMsgId>\t<seq>\t<messageId>`

- **Client → Server (over WebSocket `wsSend` OR `POST /api/lp1` fallback):**
  - `SEND\t<channelId>\t<clientMsgId>\t<parentId>\t<authorId>\t<authorName>\t<authorRole>\t<authorColor>\t<body>`
  - `TOGGLE_REACT\t<channelId>\t<messageId>\t<emojiCode>\t<userId>`
  - `TYPING\t<channelId>\t<userId>\t<userName>\t<active0or1>`
  - `SUB\t<channelId>\t<userId>\t<userName>` (switches/subscribes socket room or pings presence)

*(The Worker ALSO accepts & serves standard JSON at `GET /api/health`, `GET /api/bootstrap`, `GET /api/channels/:id/messages`, `POST /api/channels/:id/messages`, `POST /api/messages/:id/reactions`, and JSON WebSocket frames so curl, browser devtools, and external integrations inspect clean JSON!)*

### 2.3 Durable Object Hibernation (`ChatRoomDO`)

- Bound as `CHAT_ROOM` in `wrangler.toml` (`new_sqlite_classes = ["ChatRoomDO"]`).
- Uses Cloudflare's **WebSocket Hibernation API** (`this.ctx.acceptWebSocket(server, [userId, userName, format])`, `webSocketMessage`, `webSocketClose`, `webSocketError`) so idle rooms consume `0` billable wall-clock memory/duration on Cloudflare!
- On `SEND`: inserts into D1 (`INSERT INTO messages ... ON CONFLICT(channel_id, client_msg_id) DO NOTHING` + `SELECT`), guaranteeing **strict server-side idempotency** when a client retries an `UnknownOutcome` outbox message, then broadcasts `MSG` + `ACK` to every hibernated/connected WebSocket in the room!

---

## 3. Lakeport Client Application (`examples/lakeport-chat/`)

### 3.1 Routes (`LawfulUrlCodec` + SSG Pre-Render)
- `/` → Redirects/renders default `#kernel-proofs` in `lakeport` guild
- `/channels/:guildId/:channelId` → Guild text channel view (SSG pre-rendered for seeded channels!)
- `/dms/:dmId` → Direct Message conversation view (SSG pre-rendered for seeded DMs!)

### 3.2 Pure Domain & Proof-Only Laws (`src/Domain/ChatTypes.lean`, `ChatStore.lean`, `WireLp1.lean`, `ChatLaws.lean`)
- `WireLp1.lean`: Total pure-`Init` encoder/decoder for `LP1` escaped records with round-trip proof (`unescape_escape`).
- `ChatLaws.lean` (**proof-only module**, not imported by `Main.lp` → `0` C bytes emitted!):
  1. `unescapeField_escapeField`: Exact `LP1` field escaping round-trip for arbitrary UTF-8 strings.
  2. `mergeMessage_idempotent`: Receiving a message via both optimistic HTTP `ACK` and WebSocket `MSG` broadcast produces at most one timeline entry per `(channelId, clientMsgId)`.
  3. `reconcileOutbox_transitions`: Inbound `ACK` transitions matching `OutboxEntry` to `.delivered seq` and never duplicates messages.
  4. `selectChannel_clears_unread`: Focusing `channelId` resets its unread count to `0` while preserving all other channels' unread counts.
  5. `toggleReaction_involutive`: Toggling an emoji reaction twice for the same user restores the prior reaction state.

### 3.3 UI Polish & Proof-Driven Runtime Performance (`src/Views/*.lp`, `src/Styles/app.css`)
- **Visual Design (`chat.walt.online` / Discord Dark & Light Harbor Themes):**
  - **Guild Rail (`72px`):** Pill hover/active indicator on left edge, crisp inline `<svg>` community emblems, DM home button, unread count badges, theme toggle (`Dark` / `Light`), and connection status pill (`Live · DO` / `Syncing` / `Offline Outbox`).
  - **Channel & DM Sidebar (`240px`):** Guild header banner, collapsible section headers, `#` / `🔊` / `@` channel rows with unread pills, active user profile footer bar (`@you · Online` + customizable display handle persisted via `kvSet`).
  - **Main Chat Stage (`flex: 1`):**
    - Top header bar: `#channel-name`, channel topic, search filter input, Pinned / Thread drawer toggle, Member roster toggle, and `Simulate Drop / Reconnect` resilience test button (demonstrates `UnknownOutcome` outbox retry!).
    - **Memoized Message Stream (`MemoCell`):** Wrapped in `LakeportStyle.MemoCell` over `(activeChannelMessages, activeThreadId, reactionState, currentTheme)` so typing in the message composer or updating typing indicators runs in **`O(1)`** without rebuilding the message tree!
    - Each message row displays avatar badge, author name colored by role, role chip (`CORE`, `PROVER`, `EDGE`), timestamp, multi-line body with styled code callouts, reaction bar (`🔥`, `🚀`, `✅`, `🎉` with optimistic `+1` + haptic feedback), `Reply in Thread` counter button, and `Copy` (`clipboardWrite`) action.
    - Optimistic Outbox Footer: Pending/unknown messages show `Sending…` or `Network uncertain · Retry idempotently` badge using the exact `clientMsgId`.
    - Typing Indicator Bar + Multiline/Single-line Composer + Quick Send button.
  - **Right Inspector Drawer (`280px`):** Switches cleanly between **Thread Replies** (contextual thread conversation on any parent message) and **Online Members Roster** (live presence from Durable Object `PRESENCE` + seeded community members).
  - **Responsive Mobile Layout (`@media (max-width: 760px)`):** Compact bottom/top navigation bar switching cleanly between `Servers/Channels`, `Chat`, and `Thread/Members` so `390×844` iOS and `412×915` Android screens look native and uncluttered!
