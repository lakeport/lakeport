import Domain.ChatTypes
/-!
# Harbor Chat v3 seed

The team, three communities, four channel kinds, threads, forum posts, DMs and voice rooms. The
Cloudflare Worker seeds the same identifiers in the same order (`cloudflare-worker/src/seed-data.ts`),
so a live bootstrap deduplicates against this offline seed instead of doubling it.

Stamps are minutes since 2026-11-13 00:00 UTC: day 0 renders as "Yesterday", day 1 as "Today".
-/
namespace Harbor.Seed

def members : List Member := [
  { id := "walter", name := "Walter Lim", short := "Walter", title := "Founder · Release Lead", role := "LEAD",
    color := "#f59e0b", avatar := "avatars/walter.png", presence := .online, status := "Shipping Lakeport v0.4" },
  { id := "maya", name := "Maya Lin", short := "Maya", title := "Layout & CSS Engine", role := "CORE",
    color := "#60a5fa", avatar := "avatars/maya.png", presence := .online, status := "Flexbox all the way down" },
  { id := "russell", name := "Russell", short := "Russell", title := "Compiler & Lean Kernel", role := "CORE",
    color := "#a78bfa", avatar := "avatars/russell.png", presence := .online, status := "Deep in the kernel" },
  { id := "sarah", name := "Sarah Chen", short := "Sarah", title := "Design Systems", role := "DESIGN",
    color := "#f472b6", avatar := "avatars/sarah.png", presence := .idle, status := "Pixel-pushing forum cards" },
  { id := "diego", name := "Diego Alvarez", short := "Diego", title := "Cloudflare Edge & DO", role := "EDGE",
    color := "#34d399", avatar := "avatars/diego.png", presence := .online, status := "Hibernating sockets" },
  { id := "priya", name := "Priya Natarajan", short := "Priya", title := "Formal Verification", role := "PROVER",
    color := "#818cf8", avatar := "avatars/priya.png", presence := .dnd, status := "Proving things" },
  { id := "theo", name := "Theo Brooks", short := "Theo", title := "iOS & Android Runtimes", role := "NATIVE",
    color := "#22d3ee", avatar := "avatars/theo.png", presence := .offline, status := "" },
  { id := "aria", name := "Aria Lindqvist", short := "Aria", title := "Desktop GTK · AppKit · D2D", role := "NATIVE",
    color := "#2dd4bf", avatar := "avatars/aria.png", presence := .offline, status := "" }]

def guilds : List Guild := [
  { id := "lakeport", name := "Lakeport Core", code := "LC", accent := "#5865f2", tagline := "Verified UI on six native targets" },
  { id := "provers", name := "Lean 4 Provers", code := "L4", accent := "#0ea5e9", tagline := "Kernel-checked everything" },
  { id := "edge", name := "Edge Workers", code := "EW", accent := "#f97316", tagline := "Durable rooms at the edge" }]

def channels : List Channel := [
  { id := "general", guild := "lakeport", category := "General", name := "general",
    topic := "Team-wide chatter, standups and wins", kind := .text },
  { id := "releases", guild := "lakeport", category := "General", name := "releases",
    topic := "Release notes and launch threads", kind := .announcement },
  { id := "ship-log", guild := "lakeport", category := "General", name := "ship-log",
    topic := "What shipped today, with receipts", kind := .text },
  { id := "lean-proofs", guild := "lakeport", category := "Forums & RFCs", name := "lean-proofs",
    topic := "Kernel-checked laws, proof reviews and erasure tricks", kind := .forum },
  { id := "rfc-design", guild := "lakeport", category := "Forums & RFCs", name := "rfc-design",
    topic := "Design proposals before they become code", kind := .forum },
  { id := "bug-triage", guild := "lakeport", category := "Forums & RFCs", name := "bug-triage",
    topic := "Repro first, then fix", kind := .forum },
  { id := "compiler-internals", guild := "lakeport", category := "Engineering", name := "compiler-internals",
    topic := "Lean 4 to C to Wasm, Perceus and the LP2 ABI", kind := .text },
  { id := "native-parity", guild := "lakeport", category := "Engineering", name := "native-parity",
    topic := "Six renderers, one stylesheet", kind := .text },
  { id := "lounge", guild := "lakeport", category := "Voice Rooms", name := "Lounge",
    topic := "Drop in, hang out", kind := .voice },
  { id := "pairing", guild := "lakeport", category := "Voice Rooms", name := "Native UI Pairing",
    topic := "Pair on renderers and layout", kind := .voice },
  { id := "standup", guild := "lakeport", category := "Voice Rooms", name := "Standup Stage",
    topic := "Daily standup at 10:30", kind := .voice },
  { id := "provers-general", guild := "provers", category := "General", name := "general",
    topic := "Welcome, provers", kind := .text },
  { id := "tactics", guild := "provers", category := "General", name := "tactics-help",
    topic := "Bring a goal, leave with a proof", kind := .text },
  { id := "proof-review", guild := "provers", category := "Forums", name := "proof-review",
    topic := "Ask for a second pair of eyes on a proof", kind := .forum },
  { id := "proof-pairing", guild := "provers", category := "Voice Rooms", name := "Proof Pairing",
    topic := "Pair-prove live", kind := .voice },
  { id := "durable-objects", guild := "edge", category := "General", name := "durable-objects",
    topic := "Hibernation, fan-out and room coordination", kind := .text },
  { id := "d1-sqlite", guild := "edge", category := "General", name := "d1-sqlite",
    topic := "SQLite at the edge", kind := .text },
  { id := "deploys", guild := "edge", category := "General", name := "deploys",
    topic := "Deploy notes and rollbacks", kind := .announcement },
  { id := "edge-standup", guild := "edge", category := "Voice Rooms", name := "Edge Standup",
    topic := "Edge team sync", kind := .voice },
  { id := "dm-maya", guild := "@me", category := "Direct Messages", name := "Maya Lin",
    topic := "Layout & CSS Engine", kind := .text },
  { id := "dm-priya", guild := "@me", category := "Direct Messages", name := "Priya Natarajan",
    topic := "Formal Verification", kind := .text },
  { id := "dm-diego", guild := "@me", category := "Direct Messages", name := "Diego Alvarez",
    topic := "Cloudflare Edge & DO", kind := .text },
  { id := "dm-sarah", guild := "@me", category := "Direct Messages", name := "Sarah Chen",
    topic := "Design Systems", kind := .text },
  { id := "dm-theo", guild := "@me", category := "Direct Messages", name := "Theo Brooks",
    topic := "iOS & Android Runtimes", kind := .text }]

/-- Yesterday at `h:m` (UTC minutes). -/
private def yd (h m : Nat) : Nat := h * 60 + m
/-- Today at `h:m`. -/
private def td (h m : Nat) : Nat := 1440 + h * 60 + m

/-- One seeded message; its client id equals its id. -/
private def say (id ch au : String) (stamp : Nat) (body : String) (reactions : String := "")
    (thread : Option String := none) (replyTo : String := "") (pinned : Bool := false) : Message :=
  { id, channel := ch, client := id, author := au, stamp, created := "", body, reactions, thread, replyTo, pinned }

private def raw : List Message := [
  -- #general
  say "g1" "general" "walter" (yd 21 2) "Evening all. The v0.4 release candidate is cut: tag `v0.4.0-rc.1`. Notes go up in #releases tomorrow morning." "rocket:5:0,fire:3:1" (pinned := true),
  say "g2" "general" "walter" (yd 21 3) "Huge thanks to everyone who pushed native parity over the line this week.",
  say "g3" "general" "maya" (yd 21 10) "The `flex-wrap` + `gap` fixtures now match Chromium to the pixel on all six targets. Receipts are in #native-parity." "check:4:0",
  say "g4" "general" "sarah" (yd 21 14) "> One stylesheet. Six native platforms.\nPutting that line on the landing page. Avatars and presence dots are finally true circles everywhere." "fire:2:0,eyes:2:0",
  say "g5" "general" "priya" (yd 21 31) "The chat example crossed 50 kernel-checked laws today. Zero `sorryAx`, zero custom axioms, and every law module compiles to 0 bytes of C." "check:5:1,rocket:2:0",
  say "g6" "general" "russell" (td 8 58) "Morning! Perceus traces for the composer path are flat now: in-place reuse kicks in on every keystroke.",
  say "g7" "general" "russell" (td 8 59) "```ts\n// before: 3 allocations per keystroke\n// after:  0 (in-place reuse)\nconst view = memo.refresh(input).get\n```",
  say "g8" "general" "diego" (td 9 20) "Edge update: hibernating sockets survive eviction and the hub fans out to every subscribed room. @walter can you sanity-check the bootstrap size?" "eyes:1:0",
  say "g9" "general" "walter" (td 9 24) "On it. The full seed bootstrap is about 31 KB, comfortably under the 48 KB cap." (replyTo := "g8"),
  say "g10" "general" "theo" (td 9 41) "iOS and Android builds are green. Circular portraits render through `data-lp-img` on both, so no more square initials." "fire:4:1,check:3:0,rocket:2:0,eyes:2:0",
  say "g11" "general" "aria" (td 9 52) "GTK and AppKit are next. Direct2D already clips portraits to the circle.",
  say "g12" "general" "sarah" (td 10 5) "Design review for the forum cards at 11. I am dropping the Figma link in #rfc-design.",
  say "g13" "general" "maya" (td 10 7) "I will bring the 390px captures. The drawer + sheet pattern feels right on iOS." "check:2:0",
  say "g14" "general" "priya" (td 10 16) "Reminder: `step_preserves_wellFormed` must cover every `ChatAction` constructor before we tag. No wildcard cases." "check:3:0" (pinned := true),
  say "g15" "general" "diego" (td 10 21) "Standup in the Standup Stage voice room in ten minutes. Bring receipts, not vibes." "rocket:2:0",
  -- thread: v0.4 release checklist (on g1)
  say "g1-r1" "general" "maya" (yd 21 20) "CSS conformance receipts are attached to the release issue." (thread := some "t-rc"),
  say "g1-r2" "general" "diego" (yd 21 26) "Worker and D1 migrations are tagged. Rollback is one `wrangler` command." (thread := some "t-rc"),
  say "g1-r3" "general" "russell" (yd 21 40) "Wasm bundle is 467 KB gzipped. Shipping it." "rocket:3:0" (thread := some "t-rc"),
  -- thread: native avatar pipeline (on g10)
  say "g10-r1" "general" "maya" (td 9 44) "Does the GTK path cache the decoded PNG per node or per URL?" (thread := some "t-avatars"),
  say "g10-r2" "general" "theo" (td 9 46) "Per URL. The image cache is keyed by asset path, so all eight portraits decode once." (thread := some "t-avatars"),
  say "g10-r3" "general" "aria" (td 9 49) "Same on AppKit: `NSImage` cache keyed by path. The circle is a path clip, not a mask image." "check:2:0" (thread := some "t-avatars"),
  say "g10-r4" "general" "walter" (td 9 55) "Love it. Let's make the presence-dot cutout match the surface colour on every target." (thread := some "t-avatars"),
  say "g10-r5" "general" "sarah" (td 10 2) "The cutout border is 2.5px in the spec. Adding it to the design tokens now." "fire:1:0" (thread := some "t-avatars"),
  -- #releases
  say "r1" "releases" "walter" (yd 18 0) "v0.3.2 is a hotfix for outbox retries: a retry now always reuses the original `clientMsgId`, so the service deduplicates it." "check:5:0",
  say "r2" "releases" "walter" (td 8 30) "Lakeport v0.4.0 is out.\n> One stylesheet, six native targets, and 50+ kernel-checked laws in the flagship chat.\nHighlights: forum channels, first-class threads, voice rooms and circular portraits everywhere." "rocket:9:1,fire:6:0,check:4:0" (pinned := true),
  say "r2-r1" "releases" "maya" (td 8 41) "The mobile drawer is my favourite part of this release." (thread := some "t-launch"),
  say "r2-r2" "releases" "priya" (td 8 47) "And the proof inventory is in the README, module by module." "check:2:0" (thread := some "t-launch"),
  say "r2-r3" "releases" "diego" (td 9 2) "Edge deploy is live in all regions." (thread := some "t-launch"),
  -- #ship-log
  say "s1" "ship-log" "aria" (td 7 50) "Shipped: Direct2D circle clipping for `data-lp-img` nodes.",
  say "s2" "ship-log" "theo" (td 8 12) "Shipped: Android presence dots with surface-coloured cutouts." "fire:2:0",
  say "s3" "ship-log" "diego" (td 9 5) "Shipped: D1 schema v2 with threads, forum posts and pins.",
  say "s4" "ship-log" "maya" (td 10 30) "Shipped: the `@media (max-width: 760px)` drawer and sheet layout." "rocket:1:0",
  -- #compiler-internals
  say "c1" "compiler-internals" "russell" (yd 16 10) "Proof-only modules now emit zero bytes of C. The build marks them `[proof-only, 0 B C]` and skips `emcc` for them entirely." "fire:3:0",
  say "c2" "compiler-internals" "russell" (yd 16 11) "The rule: an unreferenced leaf module with at least one theorem and no computational declarations.",
  say "c3" "compiler-internals" "priya" (yd 16 30) "This is the shape I want for the master theorem:\n```lean4\ntheorem step_preserves_wellFormed (s : ChatState) (a : ChatAction)\n    (h : WellFormedState s) : WellFormedState (step s a).1 := by\n  cases a <;> simp only [step] <;> ...\n```" "check:2:0",
  say "c3-r1" "compiler-internals" "russell" (yd 16 42) "One frame lemma per state slice keeps each case to a couple of lines." (thread := some "t-master"),
  say "c3-r2" "compiler-internals" "walter" (yd 16 50) "Agreed. No wildcard arm, so a new action cannot slip through unproved." (thread := some "t-master"),
  say "c4" "compiler-internals" "maya" (td 9 10) "Is `List.mergeSort` stable in the compiled Wasm? The timeline ordering relies on it.",
  say "c5" "compiler-internals" "russell" (td 9 15) "Yes. `mergeSort` is stable by construction and the permutation law is in core." "check:1:0",
  say "c6" "compiler-internals" "priya" (td 10 40) "@walter the codec round trip covers all 21 frame kinds now, including tag lists and the solved bit." "rocket:2:0",
  say "c7" "compiler-internals" "diego" (td 10 44) "Nice. The worker mirrors the exact escaping for backslash, tab and newline.",
  -- #native-parity
  say "n1" "native-parity" "maya" (yd 14 0) "Matrix for today:\n```text\nweb      ok    gtk      ok    appkit   ok\nd2d      ok    ios      ok    android  ok\n```" "check:4:0",
  say "n2" "native-parity" "aria" (yd 14 20) "AppKit hover now matches only the exact node under the pointer, same as GTK.",
  say "n2-r1" "native-parity" "maya" (yd 14 31) "So `:hover` stays on buttons only. Good, that is what the stylesheet assumes." (thread := some "t-hover"),
  say "n2-r2" "native-parity" "theo" (yd 14 45) "Android has no hover at all, so the buttons carry the affordance." (thread := some "t-hover"),
  say "n3" "native-parity" "theo" (td 9 30) "Android: the sticky composer is fixed and the keyboard no longer covers the input." "fire:1:0",
  -- #lean-proofs (forum)
  say "p-wf" "lean-proofs" "priya" (td 8 5) "Goal: one master theorem covering every constructor of `ChatAction`.\n> Prove one frame lemma per state slice, then case-split the action.\n```lean4\ntheorem step_preserves_wellFormed (s : ChatState) (a : ChatAction)\n    (h : WellFormedState s) : WellFormedState (step s a).1\n```" "fire:5:1,check:2:0" (pinned := true),
  say "p-wf-1" "lean-proofs" "russell" (td 8 20) "Split `WellFormedState` into slices: catalog, focus, audio, outbox, messages, threads, panes." (thread := some "p-wf"),
  say "p-wf-2" "lean-proofs" "walter" (td 8 34) "UI-only actions should fall out of one congruence lemma." (thread := some "p-wf"),
  say "p-wf-3" "lean-proofs" "maya" (td 9 3) "What about `receive`? It folds arbitrary server frames." (thread := some "p-wf"),
  say "p-wf-4" "lean-proofs" "priya" (td 9 11) "Prove `applyFrame` preserves the invariant for any frame, then induct over the batch." "check:3:0" (thread := some "p-wf"),
  say "p-wf-5" "lean-proofs" "diego" (td 9 40) "So a hostile server can reorder or repeat frames and the client stays well formed. Love it." (thread := some "p-wf"),
  say "p-wf-6" "lean-proofs" "sarah" (td 10 12) "Can the pane exclusivity law go on the design doc too?" (thread := some "p-wf"),
  say "p-erasure" "lean-proofs" "russell" (yd 19 0) "Can a law module ship with literally zero bytes of C? Yes: nothing at runtime imports it and it contains only theorems." "rocket:4:0",
  say "p-erasure-1" "lean-proofs" "priya" (yd 19 20) "Confirmed on all six law modules: `[proof-only, 0 B C]`." (thread := some "p-erasure"),
  say "p-erasure-2" "lean-proofs" "maya" (yd 19 33) "And the Prop predicates erase anyway, so the spec module costs nothing either." (thread := some "p-erasure"),
  say "p-erasure-3" "lean-proofs" "russell" (yd 20 1) "Marking solved." "check:1:0" (thread := some "p-erasure"),
  say "p-filter" "lean-proofs" "priya" (yd 15 30) "Tag filter soundness and completeness as one `iff`: a post is shown exactly when it has every active tag, passes the solved filter and matches the search." "check:2:0",
  say "p-filter-1" "lean-proofs" "walter" (yd 15 52) "Plus monotonicity: adding a tag can only narrow the list." (thread := some "p-filter"),
  say "p-filter-2" "lean-proofs" "priya" (yd 16 5) "Both proved. Marking solved." (thread := some "p-filter"),
  say "p-unread" "lean-proofs" "maya" (td 7 40) "Unread accounting: focusing a channel zeroes its counters and leaves every other channel alone. Is a frame law enough?" "eyes:2:0",
  say "p-unread-1" "lean-proofs" "russell" (td 7 55) "Add `markGuildRead` too: zero inside the guild, identity outside." (thread := some "p-unread"),
  say "p-unread-2" "lean-proofs" "maya" (td 8 10) "On it." (thread := some "p-unread"),
  say "p-routes" "lean-proofs" "walter" (yd 11 15) "Route bijection for `/g/<guild>/<forum>/p/<post>`: formatting then parsing must return the same route." "check:1:0",
  say "p-routes-1" "lean-proofs" "priya" (yd 11 40) "Proved at the string level, not just on segments." (thread := some "p-routes"),
  -- #rfc-design (forum)
  say "q-pane" "rfc-design" "sarah" (yd 13 0) "RFC: the right contextual pane is one sum type. Members, pins, threads or one thread, never two at once." "fire:3:0,check:2:0",
  say "q-pane-1" "rfc-design" "maya" (yd 13 22) "On mobile the same value drives a bottom sheet." (thread := some "q-pane"),
  say "q-pane-2" "rfc-design" "walter" (yd 13 40) "And switching channel clears a thread pane, so replies can never leak across channels." (thread := some "q-pane"),
  say "q-pane-3" "rfc-design" "sarah" (yd 14 2) "Accepted. Marking solved." (thread := some "q-pane"),
  say "q-voice" "rfc-design" "diego" (td 9 0) "RFC: voice rooms follow Discord's law. Deafened implies muted, and unmuting while deafened also undeafens." "rocket:2:0",
  say "q-voice-1" "rfc-design" "priya" (td 9 25) "That is a one-line invariant. I will add it to `WellFormedState`." (thread := some "q-voice"),
  say "q-voice-2" "rfc-design" "theo" (td 9 50) "iOS audio session agrees." (thread := some "q-voice"),
  say "q-mobile" "rfc-design" "maya" (td 10 0) "RFC: below 760px, a navigation drawer and a right sheet instead of four squished columns." "check:4:0",
  say "q-mobile-1" "rfc-design" "sarah" (td 10 9) "Figma link for the forum cards and drawer is in the post above. Review at 11." (thread := some "q-mobile"),
  say "q-mobile-2" "rfc-design" "aria" (td 10 18) "Desktop hosts keep the full layout above 760px." (thread := some "q-mobile"),
  -- #bug-triage (forum)
  say "b-dot" "bug-triage" "aria" (yd 17 0) "Presence dot clipped on AppKit at 125% scale. Repro: open the member list on a Retina display at 125%." "eyes:3:0",
  say "b-dot-1" "bug-triage" "maya" (yd 17 20) "The dot was positioned with a fractional inset. Snapping to device pixels fixes it." (thread := some "b-dot"),
  say "b-dot-2" "bug-triage" "aria" (yd 17 45) "Fixed in the AppKit host. Marking solved." "check:2:0" (thread := some "b-dot"),
  say "b-focus" "bug-triage" "theo" (td 8 40) "Composer loses focus after a reaction toggle on Android." "eyes:1:0",
  say "b-focus-1" "bug-triage" "maya" (td 8 58) "Can you check whether the input node is retagged? The renderer restores focus only on in-place patches." (thread := some "b-focus"),
  say "b-render" "bug-triage" "russell" (td 7 30) "Timeline re-render cost on 1k messages. The memo cell hits, but the outbox scan is still linear." "fire:2:0",
  say "b-render-1" "bug-triage" "priya" (td 7 45) "The memo law guarantees the cached view is exact, so caching the scan is safe." (thread := some "b-render"),
  say "b-render-2" "bug-triage" "russell" (td 8 2) "Prototype keyed by channel lands this afternoon." (thread := some "b-render"),
  -- Lean 4 Provers
  say "pg1" "provers-general" "priya" (yd 10 0) "Welcome to Lean 4 Provers! Introduce yourself and the theorem you are proudest of.",
  say "pg2" "provers-general" "russell" (yd 10 12) "Mine is boring but useful: `decodeNatSeg (encodeNatSeg n) = some n`." "check:3:0",
  say "pg3" "provers-general" "maya" (yd 10 30) "Flex layout monotonicity, still in progress.",
  say "th1" "tactics" "maya" (td 9 0) "Does `omega` handle goals with `List.length` in them?",
  say "th2" "tactics" "priya" (td 9 6) "Only after you generalize the lengths to plain `Nat` variables." "check:2:0",
  say "th3" "tactics" "russell" (td 10 50) "@walter there is a neat `simp` set for structure updates in the chat laws. Worth a look before the tag.",
  say "pr-perm" "proof-review" "maya" (td 8 0) "Second pair of eyes: is `mergeSort_perm` enough to show forum sorting never drops a post?" "eyes:2:0",
  say "pr-perm-1" "proof-review" "priya" (td 8 15) "Yes. A permutation preserves membership, so filter and sort commute on membership." (thread := some "pr-perm"),
  say "pr-dec" "proof-review" "russell" (yd 12 0) "Kernel `decide` on seed data: 6 seconds for 160 string pairs. Acceptable?" "check:1:0",
  say "pr-dec-1" "proof-review" "priya" (yd 12 20) "Acceptable for seed facts. Keep it out of the hot laws." (thread := some "pr-dec"),
  -- Edge Workers
  say "do1" "durable-objects" "diego" (td 8 0) "Hub subscription `*` now fans every room into one socket, so unread counts update live.",
  say "do2" "durable-objects" "walter" (td 10 33) "Verified: unread badges tick on the rail while I sit in another community." "fire:2:0",
  say "do3" "durable-objects" "diego" (td 10 47) "Next: per-recipient reaction `me` bits on the hub path as well.",
  say "d1a" "d1-sqlite" "diego" (yd 20 0) "`UNIQUE(channel_id, client_msg_id)` reconciles retried sends into one row.",
  say "d1b" "d1-sqlite" "russell" (yd 20 15) "And the client keeps that identity on every retry, by theorem." "check:2:0",
  say "dp1" "deploys" "diego" (yd 22 0) "Deployed worker v0.4.0-rc.1 to staging." "rocket:2:0",
  say "dp2" "deploys" "diego" (td 9 1) "Deployed worker v0.4.0 to production. Rollback plan is in the thread." "check:3:0",
  -- Direct messages
  say "dm1" "dm-maya" "maya" (td 9 12) "Can you look at the 390px captures before the design review?",
  say "dm2" "dm-maya" "walter" (td 9 15) "Yes. The sheet pattern looks great, ship it.",
  say "dm3" "dm-maya" "maya" (td 9 16) "Thank you!" "fire:1:0",
  say "dm4" "dm-priya" "priya" (td 10 41) "@walter I pushed the forum filter laws. The `iff` direction was the fun part.",
  say "dm5" "dm-priya" "priya" (td 10 42) "Also: all six law modules are proof-only now. Zero bytes of C.",
  say "dm6" "dm-diego" "diego" (yd 19 5) "Edge bootstrap is 31 KB with the full seed. Want me to add history pagination to the drawer?",
  say "dm7" "dm-diego" "walter" (yd 19 9) "Yes, after the release.",
  say "dm8" "dm-sarah" "sarah" (td 9 33) "New forum card spec: 12px radius, 44px author portrait on the right.",
  say "dm9" "dm-sarah" "walter" (td 9 40) "Perfect. Matches Discord's density without the clutter." "check:1:0",
  say "dm10" "dm-theo" "theo" (yd 18 20) "Android build is uploading to the device farm.",
  say "dm11" "dm-theo" "walter" (yd 18 31) "Thanks Theo, ping me when it is green."]

/-- Seeded messages with their service sequence numbers (`1 .. n`, matching the worker seed). -/
def messages : List Message := raw.zipIdx.map fun (m, i) => { m with seq := i + 1 }

private def thread (id ch parent title author : String) (tags : List ForumTag := []) (solved : Bool := false)
    (pinned : Bool := false) (following : Bool := false) (activity created : Nat) (lastActive : String) : Thread :=
  { id, channel := ch, parent, title, author, tags, solved, pinned, following, activity, created, lastActive }

def threads : List Thread := [
  thread "t-rc" "general" "g1" "v0.4 release checklist" "walter" (following := true) (activity := yd 21 40) (created := yd 21 5) (lastActive := "Yesterday"),
  thread "t-avatars" "general" "g10" "Native avatar pipeline" "theo" (following := true) (activity := td 10 2) (created := td 9 42) (lastActive := "3m ago"),
  thread "t-launch" "releases" "r2" "v0.4.0 launch discussion" "walter" (activity := td 9 2) (created := td 8 31) (lastActive := "1h ago"),
  thread "t-master" "compiler-internals" "c3" "Master theorem structure" "priya" (activity := yd 16 50) (created := yd 16 31) (lastActive := "Yesterday"),
  thread "t-hover" "native-parity" "n2" "Hover semantics across hosts" "aria" (activity := yd 14 45) (created := yd 14 21) (lastActive := "Yesterday"),
  thread "p-wf" "lean-proofs" "p-wf" "Proving total preservation of WellFormedState across every ChatAction" "priya" [.proof] (pinned := true) (following := true) (activity := td 10 12) (created := td 8 5) (lastActive := "4m ago"),
  thread "p-erasure" "lean-proofs" "p-erasure" "Zero-byte proof erasure for ForumLaws" "russell" [.proof, .perf] (solved := true) (activity := yd 20 1) (created := yd 19 0) (lastActive := "Yesterday"),
  thread "p-filter" "lean-proofs" "p-filter" "Tag filter soundness: the iff direction" "priya" [.proof] (solved := true) (activity := yd 16 5) (created := yd 15 30) (lastActive := "Yesterday"),
  thread "p-unread" "lean-proofs" "p-unread" "Unread accounting frame laws" "maya" [.proof, .rfc] (activity := td 8 10) (created := td 7 40) (lastActive := "2h ago"),
  thread "p-routes" "lean-proofs" "p-routes" "Route bijection for /g/<guild>/<forum>/p/<post>" "walter" [.proof, .rfc] (solved := true) (activity := yd 11 40) (created := yd 11 15) (lastActive := "Yesterday"),
  thread "q-pane" "rfc-design" "q-pane" "RFC: the right contextual pane as a single sum type" "sarah" [.rfc, .nativeUi] (solved := true) (activity := yd 14 2) (created := yd 13 0) (lastActive := "Yesterday"),
  thread "q-voice" "rfc-design" "q-voice" "RFC: voice rooms where deafen implies mute" "diego" [.rfc] (activity := td 9 50) (created := td 9 0) (lastActive := "35m ago"),
  thread "q-mobile" "rfc-design" "q-mobile" "RFC: mobile drawer and sheet instead of four columns" "maya" [.rfc, .nativeUi] (following := true) (activity := td 10 18) (created := td 10 0) (lastActive := "8m ago"),
  thread "b-dot" "bug-triage" "b-dot" "Presence dot clipped on AppKit at 125% scale" "aria" [.bug, .nativeUi] (solved := true) (activity := yd 17 45) (created := yd 17 0) (lastActive := "Yesterday"),
  thread "b-focus" "bug-triage" "b-focus" "Composer loses focus after a reaction toggle" "theo" [.bug] (activity := td 8 58) (created := td 8 40) (lastActive := "1h ago"),
  thread "b-render" "bug-triage" "b-render" "Timeline re-render cost on 1k messages" "russell" [.perf, .bug] (activity := td 8 2) (created := td 7 30) (lastActive := "2h ago"),
  thread "pr-perm" "proof-review" "pr-perm" "Is mergeSort_perm enough for forum sorting?" "maya" [.proof] (solved := true) (activity := td 8 15) (created := td 8 0) (lastActive := "2h ago"),
  thread "pr-dec" "proof-review" "pr-dec" "Kernel decide on seed data" "russell" [.proof, .perf] (activity := yd 12 20) (created := yd 12 0) (lastActive := "Yesterday")]

/-- Who is connected to each voice room. -/
def voice : List (String × List String) :=
  [("lounge", ["diego", "sarah"]), ("pairing", ["maya", "russell"]), ("standup", []),
   ("proof-pairing", ["priya"]), ("edge-standup", [])]

def unread : Tally :=
  [("ship-log", 3), ("compiler-internals", 5), ("native-parity", 1), ("lean-proofs", 2),
   ("tactics", 3), ("durable-objects", 2), ("dm-priya", 2)]

def mentions : Tally := [("compiler-internals", 1), ("tactics", 1), ("dm-priya", 2)]

/-- The Walt's Chat unread banner on the landing channel. -/
def banner : Option Banner := some { channel := "general", count := 4, since := "10:05 AM", firstId := "g12" }

end Harbor.Seed
