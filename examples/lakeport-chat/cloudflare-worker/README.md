# Harbor Chat backend

A self-hostable backend for Harbor Chat v3 on Cloudflare Workers, D1 (SQLite) and Durable Objects with
WebSocket Hibernation. It speaks the client's domain: eight team personas, three communities, text,
announcement, forum and voice channels, threads, forum posts with tags and a solved bit, pins and
reactions.

## Local development

Requires Node.js 22+ and npm.

```sh
npm ci
npm run dev        # workerd on :8787 with a local D1 that creates and seeds itself
npm test           # seed drift check, codec unit laws, end-to-end run on an ephemeral port
npm run typecheck  # tsc --noEmit
```

`npm test` starts real local workerd, D1 and Durable Objects on an ephemeral port with an isolated,
disk-backed state directory under `/home/ubuntu/.cache/lakeport/tasks/cf-worker-v3`, and terminates the
whole process group afterwards. It never touches a server already running on 8787.

## Seed data

`src/seed-data.ts` is generated from the client's Lean seed, `../src/Domain/ChatSeed.lean`, by
`npm run seed:gen` (`scripts/gen-seed-data.mjs`). The Worker seeds the same ids in the same order, so
sequence numbers match and a live bootstrap deduplicates against the history the offline client ships.
`npm test` fails when the generated file is stale.

Seeding runs once per database as a single transactional `db.batch`, and every statement re-checks
`meta.seed_version`, so concurrent cold starts of the Worker and its Durable Objects are harmless.
Upgrading a v1 database (no `meta` table) adds the v3 columns and tables and replaces the v1 demo
catalog (`kernel-proofs` and friends) with the v3 one; messages in v1-only channels are discarded.

## Schema

`migrations/0001_init.sql` (v1) and `migrations/0002_v3.sql` (v3): `users`, `guilds` (+ `tagline`),
`channels` (`kind` is `text`, `announcement`, `forum` or `voice`), `messages` (+ `thread_id`, `reply_to`,
`stamp`, `pinned`; `UNIQUE(channel_id, client_msg_id)`), `threads` (`tags`, `solved`, `pinned`,
`activity`, `created`, `last_active`; one thread per parent message), `reactions` and `meta`.

## Wire protocol

Three formats: JSON (default), `format=lp1` (v1 records for older clients) and `format=lp1v2` (what
Harbor Chat v3 uses). LP1 records are tab-separated fields on one line; inside a field backslash, tab
and newline are written `\\`, `\t` and `\n` (CR is dropped). v2 records mirror `Harbor.Wire.Frame` in
`../src/Domain/WireLp1.lean`, whose round trip `decode (encode f) = some f` is kernel-checked:

| Record | Fields |
|---|---|
| `USER` | id, name, short, title, role, color, avatar, presence, status |
| `GUILD` | id, name, code, accent, tagline |
| `CHAN` | id, guild, category, name, topic, kind |
| `MSG` | seq, id, channel, client, thread, replyTo, author, stamp, created, reactions, pinned, body |
| `THREAD` | id, channel, parent, title, author, tags, solved, pinned, activity, created, lastActive |
| `REACT` / `PIN` / `SOLVED` | channel, message, spec · channel, message, pinned · channel, thread, solved |
| `ACK` | channel, client, seq, message (thread creation acknowledges client `thread:<id>`) |
| `TYPING` / `PRESENCE` / `ERROR` / `PONG` | channel, user, name, active · channel, count, names · text · — |

Commands: `SEND channel client thread replyTo author body`, `THREAD_NEW id channel parent title author`,
`POST_NEW id channel client title tags author body`, `TOGGLE_REACT channel message emoji user`,
`TOGGLE_PIN channel message user`, `TOGGLE_SOLVED channel thread user`, `TYPING channel user name active`,
`SUB channel user name` and `PING`. The v1 eight-field `SEND` is still accepted and answered in v1
records. Stamps are minutes since 2026-11-13 00:00 UTC; tags are comma-joined slugs from `proof`, `rfc`,
`bug`, `perf`, `native-ui`; booleans are `1` / `0`.

A URL-safe client id becomes the message id (falling back to a UUID on collision), so the client's
optimistic copy and the server echo share identity. Retries must keep `channel` and `client`: a retry
returns the original row. A thread reply to an unknown thread, or a plain `SEND` into a forum channel,
is an error.

## API

- `GET /api/health`
- `GET /api/bootstrap?format=lp1v2&user=walter`: users, communities, channels, then root messages, then
  threads, then replies (each thread follows its parent and precedes its replies), newest first up to 40
  per channel and per thread, under 48,000 bytes.
- `GET /api/channels/:id/messages?beforeSeq&limit&thread&format`
- `POST /api/channels/:id/messages`: JSON `{clientMsgId, authorId, body, threadId?, replyTo?}` or an LP1 `SEND`.
- `POST /api/messages/:id/reactions` `{emoji, userId}` · `POST /api/messages/:id/pin` `{userId}`
- `GET /api/threads?channel=` · `POST /api/threads` `{id, channelId, parentId, title, authorId}`
- `POST /api/posts` `{id, channelId, clientMsgId, title, tags, authorId, body}` · `POST /api/threads/:id/solved` `{userId}`
- `POST /api/lp1`: any LP1 command; answers in v2 records (v1 for v1 commands or `?format=lp1`).
- `/ws?format=lp1v2&user=walter&name=Walter`: the multiplexing hub. `SUB <channel>` follows one room,
  `SUB *` follows every room (live unread counts in other channels).
- `/ws/room/:channel?format=…`: a socket fixed to one room's Durable Object.

Each channel's Durable Object serialises that channel's mutations and handles commands one at a time in
arrival order (so a thread is created before its first reply). Changes fan out to room sockets and to
the hub, and each recipient gets its own reaction `me` bits. Socket identity comes from the connection
query, not from the command. All HTTP endpoints allow CORS `*`.

## Deploy to your Cloudflare account

```sh
npm ci
npx wrangler login
npx wrangler d1 create lakeport-harbor-chat-db
```

Put the printed database id in `wrangler.toml`, then:

```sh
npm run db:migrate:remote
npm run deploy
```

Set the deployed HTTPS URL as the Worker endpoint in the client's Settings.

This example trusts caller-supplied user identities, has public read and write access and seeds
demonstration conversations. Add authentication, authorization, abuse controls and narrower CORS before
using it beyond a team demo. Local runs do not establish behaviour of a remote deployment or of
Cloudflare hibernation billing.

The mutation policy now executes in compiled Lean Wasm. Run `npm run backend:build`
for a standalone build; npm dev/deploy/test rebuild it automatically. The actual
shared version inventory is served at `/api/capabilities` as an LP1 `CAPS` record.
See [the backend trust inventory](../backend/README.md) for checked properties,
artifact receipts, and remaining trusted adapter/database behavior.
