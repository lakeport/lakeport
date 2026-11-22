# Harbor Chat v3

Harbor Chat is Lakeport's flagship team and community chat: Discord-style communities, channels and
voice rooms, Slack-style threads, Discord forum channels, direct messages and a quick switcher, with
the look of [Walt's Chat](https://chat.walt.online/). It is authored in Lean 4, Lakeport `.lp` TSX and
one CSS file. On the web it runs as compiled Lean Wasm (no JavaScript application fallback); the same
view tree and stylesheet target GTK, AppKit, Direct2D, Android and iOS. The backend is a Cloudflare
Worker with D1 and Durable Objects in `cloudflare-worker/`.

Every state change goes through one total reducer, `Harbor.step`, and **210 kernel-checked theorems**
(`0` `sorry`, `0` custom axioms, `0` `native_decide`) are stated about that reducer and the code it uses.

## What you get

- **Guild rail (72px).** A Direct Messages home button, community icons that are 48px circles and
  morph to 16px squircles in the community accent when active, the white left-edge pill (8px for
  unread, 40px for the active community), red mention badges, and round Jump (quick switcher) and
  Inspector buttons at the bottom.
- **Sidebar (240px).** A 48px community header (badge, name, verified mark, menu with *Mark All as
  Read*), collapsible categories and four channel kinds: text (`#`), announcement (megaphone), forum
  (with a post count) and voice (speaker, with the people in each room listed underneath as 20px
  portraits). Unread channels are bold with a 6px white dot; mentions show a red pill. A *Voice
  Connected* panel appears while you are in a room. The 56px self-bar has your portrait with a
  presence cutout and mute, deafen and settings controls.
- **Portraits everywhere.** Every person is a true circle (`border-radius: 9999px`) showing their
  portrait through `data-lp-img`: 40px in messages, 44px on forum cards, 32px in lists and the
  self-bar (with a surface-coloured presence cutout: online, idle, do not disturb, offline), 20px in
  thread stacks, reply references and voice rooms, 80px on the voice stage and profiles. The eight
  portraits live in `assets/avatars/`.
- **Header (48px).** Kind glyph, name, divider and topic, then one canonical icon per action:
  Threads, Pinned Messages (with a count), Member List (Profile in DMs), a 144px Search pill and the
  light/dark toggle. Sidebar, main column and right pane headers align to the pixel.
- **Timeline.** Walt's unread banner (*N new messages since 10:05 AM*, *Mark as read*), a red NEW
  divider, day dividers, Discord grouping (same author within five minutes collapses into a
  continuation row with a hover timestamp), role-coloured names with role badges, inline `code`
  pills, fenced code cards with a language header, `>` quotes, @mention and #channel pills, a gold
  highlight for messages that mention you, reply references with a curved connector, compact
  reaction pills (your reactions get a blurple border) and a reaction picker. Hovering a message
  shows the action bar: react, reply, start or open a thread, pin.
- **Threads.** Messages with a thread show an inline spine: an L-shaped connector into a card with up
  to three participant portraits, the thread name, *N replies*, the last activity and *View Thread*.
  Threads open in the 360px right pane with Follow/Following, the parent message, every reply and a
  thread composer. *Create thread* on a message without one opens *New Thread* with the name
  prefilled from the message.
- **Forum channels** (`#lean-proofs`, `#rfc-design`, `#bug-triage`, `#proof-review`). A search
  field (*Search or create a post…*; *New Post* prefills the title from it), the tag strip (*All
  Posts*, *Solved*, Proof, RFC, Bug, Perf, Native UI; combinable), sort (Recent Activity, Newest, Top
  Reactions), pinned posts first, and cards with SOLVED and tag pills, title, author and preview,
  replies, top reaction, activity and commenter portraits. A post opens in the main column with *Back
  to #channel*, Follow, *Mark Solved* / *Reopen*, the full starter post and its replies.
- **Voice, DMs and overlays.** Voice rooms join on click and show a stage of portrait tiles; deafen
  forces mute and unmuting while deafened undeafens. DMs list people with presence and status, and the
  right pane shows the other person's profile. The quick switcher searches channels, threads and
  posts, people and message text. Settings holds the Worker endpoint, *Apply & Connect*, *Simulate
  Drop* and *Retry Outbox*. The Inspector shows the proof inventory and live telemetry.
- **Mobile (below 760px).** One column: the header gains a menu button that slides in the rail and
  sidebar over a scrim, and every right pane becomes a full-screen sheet. Desktop above 760px keeps
  the full layout. Verified at 390×844 and 412×915.
- **Offline first.** The seeded history renders immediately. The first interaction (or a deep link)
  restores the durable outbox from key/value storage and connects. Sends, thread replies, new threads
  and new posts wait in an idempotent outbox while offline and retry with their original identity.

## Architecture

Wire contracts and codecs live in the [shared package](shared/README.md); the
`Domain.ChatTypes` and `Domain.WireLp1` modules preserve existing import paths.
The frontend negotiates backend capabilities before network feature commands.
The [Cloudflare adapter](cloudflare-worker/README.md) runs Lean business policy
compiled to Wasm. See [frontend-first releases](../../docs/release-strategy.md)
for compatibility, staged rollout, and rollback requirements. Existing theorem
counts and platform receipts below describe their dated build subjects; they do
not automatically certify the newly changed sources or backend.

| Module | Role | Compiled |
|---|---|---|
| `src/App.lp` | Shell: event and field decoding, memoised timeline, routes, every view | Wasm / native |
| `src/Domain/ChatTypes.lean` | People, communities, channel kinds, messages, threads, tags, `RightPane`, `Overlay`, `MobilePane`, tallies | Wasm / native |
| `src/Domain/ChatSeed.lean` | Personas, communities, 24 channels, 111 messages, 18 threads and posts, voice rooms | Wasm / native |
| `src/Domain/WireLp1.lean` | LP1 v2 codec and the `Frame` type (21 record kinds) | Wasm / native |
| `src/Domain/ChatStore.lean` | Merge, thread partition, forum filter/sort, reactions, rich text, time labels | Wasm / native |
| `src/Domain/ChatState.lean` | `ChatState`, `ChatAction` (48 constructors) and the reducer `step` | Wasm / native |
| `src/Routes.lean` | Typed routes and the lawful URL codec | Wasm / native |
| `src/Domain/ChatSpec.lean` | `WellFormedState` and its slices (`Prop` only, outside the runtime closure) | not linked |
| `src/Domain/*Laws.lean` (six) | Theorems only | **`[proof-only, 0 B C]`** |

- **One reducer.** `App.press`, `App.edit` and `App.message` decode into `ChatAction`s and fold
  them through `Harbor.step : ChatState → ChatAction → ChatState × List EffectReq`. The laws are about
  that function, so the invariant covers the code that runs.
- **One surface at a time, by type.** `RightPane` (hidden, members, pins, threads, one thread, a new
  thread), `Overlay` (switcher, settings, inspector, community menu) and `MobilePane` (chat, nav,
  sheet) are sum types: two right panels or two modals cannot exist.
- **Outbox as a command queue.** Entries carry the LP1 v2 command (`SEND`, `THREAD_NEW`, `POST_NEW`)
  under the key `(channel, clientId)`. A dropped socket marks entries uncertain rather than failed; a
  retry resends the same frame; the service deduplicates on the same key. Client ids double as message
  ids on the Worker, so optimistic copies and echoes reconcile without remapping.
- **Stack safety.** Compiled Wasm has a 1 MiB stack, so the codec's split, escape and unescape run as
  loops. Each loop is proved equal to its structural specification and registered with
  `attribute [csimp]`: the compiler runs the loop while every codec law keeps talking about the
  specification. A 40 KB bootstrap therefore decodes without deep recursion.
- **Routes.** `/`, `/g/<guild>/<channel>`, `/g/<guild>/<channel>/t/<thread>`,
  `/g/<guild>/<forum>/p/<post>` and `/dm/<member>`. The web build is SSG (`mode = "ssg"`): nine routes
  are prerendered by the real Wasm and asset URLs are absolute, so any deep link (including dynamic
  thread and post URLs) loads from the SPA fallback.
- **Timeline memo.** The main timeline is a `MemoCell`; typing in the composer reuses the cached
  view, and `timeline_memo_exact` proves the cached view equals a fresh render.

## Formal verification

Official inventory (`get_proof_inventory`, 2026-11-14): **210 project theorems**, `sorryCount` 0,
`customAxiomCount` 0, `native_decide` 0, `partial` 0, `unsafe` 0, `!` accessors 0, FFI 0. The six law
modules are built `[proof-only, 0 B C]` (listed as `proof_only_modules` in the build manifest).

Headline laws:

| Law | Statement |
|---|---|
| `StateLaws.step_preserves_wellFormed` | `WellFormedState s → WellFormedState (step s a).1`, one arm per `ChatAction` constructor, no wildcard |
| `StateLaws.initialState_wellFormed`, `reachable_wellFormed` | the seed is well formed, so is every state reachable by any action sequence |
| `WellFormedState` slices | catalog, focused channel exists in its community, deafened ⇒ muted, outbox keys `Nodup`, message keys and ids `Nodup`, thread ids `Nodup` and parent/reply integrity, pane/reply/post targets in the focused channel, tag lists `Nodup`, focused channel has zero unread and mentions |
| `StateLaws.receiveFrames_wf` | any batch of server frames, in any order and with repeats, preserves the invariant |
| `ThreadLaws.partition_complete`, `threadReplies_unique`, `root_not_reply` | the main timeline and threads partition a channel's messages |
| `ThreadLaws.threadReplies_merge_fresh`, `rootTimeline_merge_reply`, `threadReplies_merge_other` | a reply adds exactly one message to its thread and changes nothing else |
| `ForumLaws.mem_filterForumPosts` | a post is listed iff it has every active tag, passes the solved filter and matches the query |
| `ForumLaws.filterForumPosts_identity`, `filterForumPosts_narrow` | the empty filter is the identity; adding a tag only narrows |
| `ForumLaws.toggleTag_involutive`, `togglePostSolved_involutive`, `togglePostSolved_frame` | toggles are involutions and leave other posts untouched |
| `NavigationLaws.parseAppUrl_formatRoute`, `formatRoute_injective` | string-level route bijection for channels, threads, posts and DMs |
| `NavigationLaws.selectChannel_no_leak`, `reply_target_in_channel`, `thread_pane_in_channel` | no thread pane, reply target or open post survives a channel switch |
| `NavigationLaws.focus_unread_frame`, `markGuildRead_zeroes`, `markGuildRead_frame`, `receive_focused_unread`, `receive_other_unread` | unread and mention frame laws |
| `CodecLaws.decode_encode`, `decodeLines_encodeLines`, `escapeField_delimiter_free` | every LP1 v2 record and batch round-trips; escaped fields contain no delimiter |
| `ChatLaws.mergeMessage_idempotent`, `ack_settles`, `drop_preserves_outbox`, `retry_preserves_identity` | idempotent echo and history merge; outbox convergence |
| `WireLp1.splitSep_eq_TR`, `escapeChars_eq_TR`, `unescapeChars_eq_TR` | the compiled loops equal their specifications (`csimp`) |

Complete catalog (210):

- Domain.ChatLaws (23): isKnown_self, isKnown_mergeMessage, mergeMessage_idempotent, mergeMessage_keys_nodup, mergeMessage_ids_nodup, mergeMessage_mono, ack_sets_delivered, ack_settles, drop_preserves_outbox, rearmRetry_payloads, retry_preserves_identity, enqueue_twice, retryOutbox_keys, wsClosed_keys, httpFailure_keys, containsKey_enqueue, enqueueCommand_tracks, foldl_dedup_nodup, categoriesOf_nodup, dedupStrings_nodup, le_lastStamp, clock_periodic, timeline_memo_exact
- Domain.CodecLaws (27): unescapeChars_cons_ne, unescape_escapeChar_append, unescapeChars_escapeChars, unescapeField_escapeField, escapeChar_no_tab, escapeChar_no_newline, escapeChars_no_tab, escapeChars_no_newline, escapeField_delimiter_free, splitSep_ne_nil, splitSep_append_free, splitSep_free, splitSep_free_sep, splitSep_joinSep, decodeFields_encodeFields, parseBool_boolField, ofSlug_slug, slug_comma_free, slug_ne_nil, mapM_slugs, decodeTags_encodeTags, fields_ne_nil, ofFields_fields, decode_encode, encodeFields_no_newline, encode_single_line, decodeLines_encodeLines
- Domain.ForumLaws (20): mem_filterForumPosts, matchesSearch_empty, filterForumPosts_identity, filterForumPosts_narrow, filterForumPosts_solved_narrow, filterForumPosts_idempotent, filterForumPosts_sound, toggleTag_nodup, toggleTag_on, toggleTag_toggleTag_off, toggleTag_involutive, togglePostSolved_involutive, togglePostSolved_length, togglePostSolved_ids, togglePostSolved_frame, togglePostSolved_flips, sortPosts_perm, mem_sortPosts, pinnedFirst_perm, filter_sort_comm
- Domain.NavigationLaws (24): splitSlashAux_cons_ne, splitSlashAux_append, splitSlashAux_joinSep, takeWhile_all, mem_joinSep, slug_segOk, segments_ok, segOk_char, parseAppUrl_formatRoute, formatRoute_injective, ssg_routes, focus_clears_surfaces, selectChannel_no_leak, selectGuild_no_leak, reply_target_in_channel, thread_pane_in_channel, focus_unread_frame, markGuildRead_zeroes, markGuildRead_frame, receiveMessage_channel, receive_focused_unread, receive_other_unread, setOverlay_exclusive, setOverlay_twice
- Domain.StateLaws (95): tallyGet_tallyClear, tallyGet_tallyClear_self, tallyGet_tallyClear_ne, tallyGet_tallyBump, tallyGet_tallyBump_ne, tallyGet_tallyClearAll, nodup_map_append_single, foldl_preserves, foldl_keys, wf_outbox_keys, wf_enqueue, enqueueCommand_wf, wf_ack, msg_fields_of_sig, thread_fields_of_sig, wf_map_messages, wf_map_threads, setReactionsIn_sig, setPinnedIn_sig, togglePinIn_sig, touchThread_sig, touchThreadOpt_sig, toggleFollowIn_sig, togglePostSolved_sig, setSolvedIn_sig, refreshThread_sig, wf_add_message, wf_add_thread, paneValid_of_unbound, wf_with_pane, wf_with_thread_pane, wf_with_new_thread_pane, wf_with_reply, wf_without_reply, wf_with_post, wf_without_post, wf_with_tags, focus_wf, findChannel_mem, focusOn_wf, focusOn_threads, focusOn_messages, toggleMuteA_law, toggleDeafenA_law, toggleDeafenA_forces_mute, toggleMuteA_unmute_undeafens, wf_audio, joinVoiceS_wf, leaveVoiceS_wf, selectChannelS_wf, rememberedChannel_mem, landingChannel_mem, selectGuildS_wf, togglePaneS_wf, closePaneS_wf, threadOf_spec, openThreadS_wf, openPostS_wf, startThreadS_wf, setReplyS_wf, sendMessageS_wf, sendReplyTo_wf, sendThreadReplyS_wf, sendPostReplyS_wf, addThreadPane_wf, createThreadS_wf, publishWith_wf, publishPostS_wf, toggleReactionS_wf, togglePinS_wf, toggleSolvedS_wf, markGuildReadS_wf, connectS_wf, bootS_wf, rearm_fold_keys, retryOutboxS_wf, wsOpenedS_wf, simulateDropS_wf, wf_bump, appendMessage_wf, ackMessage_wf, countMessage_wf, receiveMessage_wf, receiveThread_wf, applyFrame_wf, receiveFrames_wf, restoreStep_wf, restoreOutbox_wf, kvValueS_wf, editS_wf, step_preserves_wellFormed, run_preserves_wellFormed, threadOk_spec, initialState_wellFormed, reachable_wellFormed
- Domain.ThreadLaws (14): rootTimeline_sound, threadReplies_sound, partition_complete, threadReplies_unique, root_not_reply, mergeMessage_cases, threadReplies_merge_le, threadReplies_merge_fresh, rootTimeline_merge_reply, threadReplies_merge_other, receiveMessage_messages, receive_reply_frame, openThread_preserves_history, open_close_thread_clean
- Domain.WireLp1 (7): escapeCharsTR_go, escapeChars_eq_TR, unescapeCharsTR_go, unescapeChars_eq_TR, splitSep_ne_nil', splitSepTR_go, splitSep_eq_TR

These are statements about the pure Lean model and its reducer. They do not by themselves prove
renderer conformance on each host, browser behaviour or Worker correctness; those are covered by the
runs below and by separate platform receipts.

## Run locally

Backend, from `cloudflare-worker/`: `npm ci`, then `npm run dev` (workerd on port 8787 with a local D1
that seeds itself). Client, from the repository root:

```sh
packages/lakeport-cli/bin/lakeport dev examples/lakeport-chat
packages/lakeport-cli/bin/lakeport build web examples/lakeport-chat --release   # SSG bundle in dist/web
```

The default endpoint is `http://100.122.98.33:8787` (Tailnet). Open Settings (gear in the self-bar),
set *Worker endpoint* to `http://127.0.0.1:8787` or your `workers.dev` URL and press *Apply & Connect*.
Deploy steps for the Worker are in `cloudflare-worker/README.md`.

## Verification receipts (2026-11-14)

- `lakeport_check` delegated to the live dev server, and `get_compilation_issues`: 31 modules, 0 errors,
  0 warnings, 0 client errors; every project module `checked-fresh`; Stage 3b pins verified.
- `lakeport build web examples/lakeport-chat --release`: wasm 2,488,186 bytes (497,642 gzip), SSG 9 routes,
  avatars staged to `dist/web/assets/avatars/`.
- Headless Chromium against that bundle (network to the default endpoint blocked): 51 functional checks
  passed with no page errors (banner, unread, offline send into the outbox, reactions, thread creation,
  forum filters, publishing, solved, voice audio law, switcher, DMs, theme, community menu, deep links,
  history).
- Live run, compiled client against `cloudflare-worker/` on real workerd, D1 and Durable Objects: 15
  checks passed (connect over LP1 v2, echo reconciliation with the client id, live unread from another
  room, typing, live mention highlight, thread and first reply persisted in order, forum post with tags
  and solved bit, drop and HTTP retry storing exactly one row).
- `cloudflare-worker`: `npm test` 6/6 and `npx tsc --noEmit` clean; no workerd processes left behind.
- Screenshots (1440×900 at 2x, 390×844 and 412×915): `/home/ubuntu/.cache/lakeport/tasks/opus-chat/final/`.

Not covered here: native GTK, AppKit, Direct2D, Android and iOS renders of this version, and a remote
Cloudflare deployment.

## Known limits

- The signed-in user is Walter Lim and the Worker trusts caller-supplied identities; add
  authentication before using it beyond a team demo.
- Voice rooms model presence and audio state only; there is no media transport.
- The feed anchors to the newest message on the web through `flex-direction: column-reverse`; native
  hosts may start at the top.
- Hover action bars rely on `:hover` over a message row; native hosts match `:hover` only on the exact
  node, and touch browsers show the bar on tap.
- The bootstrap carries the newest 40 root messages per channel and 40 replies per thread; older history
  is available from the REST API but the client does not page it in yet.
