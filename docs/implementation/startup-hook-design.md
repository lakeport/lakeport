# Startup Hook Design Note (Non-Routed `StyledApp`)

Date: 2026-11-29  
Status: Option A chosen (Russell, 2026-11-30). Not implemented yet; it lands in a follow-up PR after WS4, hosts first.  
Related: `packages/lakeport-style/LakeportStyle/App.lean`, `packages/lakeport-router/src/LakeportRouter/Protocol.lean`, `docs/release-strategy.md`, `docs/implementation/agent-lifecycle-parity-plan.md` (L4 / WS4)

## Problem

`StyledApp` (`packages/lakeport-style/LakeportStyle/App.lean`) currently exposes only:

- `initial : Unit → D` (pure domain state, no commands `List C`),
- `view : D → StyledView E F`,
- `handleEvent : D → E → ViewApi.ElementEvent → Option (D × List C)`,
- `edit : D → F → String → Option (D × List C)`,
- `message : D → Msg → D × List C`.

For **routed** applications, every Lakeport host now delivers one initial `LP_NAMED_NAVIGATE` (`id = 3`) for the launch URL (including `/`) on fresh session startup, giving routed apps a reliable place to emit initial KV/HTTP/timer/sync commands.

**Non-routed** applications (`StyledApp` without a `RouterShell`) have no equivalent startup hook: `initial : Unit → D` cannot emit commands (`List C`), and hosts do not send `LP_NAMED_NAVIGATE` to unrouted apps because their `decodeNamed` does not accept router message IDs.

## Design Options

### Option A (Recommended): `start : D → D × List C` via a new named lifecycle message (`LP_NAMED_START = 6`)

Add an optional/defaulted field to `StyledApp` (and `ReactiveStyledApp` / `KeyedReactiveStyledApp`):

```lean
start : D → D × List C := fun d => (d, [])
```

Delivery mechanism:
- Reserve a new inbound named message ID `LP_NAMED_START = 6` (`moduleEpoch = 0`, `DataCodec` payload `Code.unit` / `Term.unit`, alongside `LP_NAMED_SAVE_ACK = 1`, `LP_NAMED_DRAG_DROP = 2`, `LP_NAMED_NAVIGATE = 3`, `LP_NAMED_BACK = 4`, `LP_NAMED_EFFECT_RESP = 5`).
- In `StyledApp.spec` / `StyledApp.prepare`, either route `id == 6` internally before user `decodeNamed` (or provide a typed `LifecycleMsg.start` combinator) so `app.start` runs once and produces `(d', cmds)` committed through the normal `prepareNamed` → `awaitAck` → `presented` command-release pipeline.
- Every host (`boot.mjs`, Linux GTK, Windows, Android, macOS, iOS) delivers `LP_NAMED_START` **once** immediately after `initialize` on a **fresh** session (before `LP_NAMED_NAVIGATE` if routed, or only when advertised), and **never** on HMR checkpoint/restore or remount handoff.
- SSG build-time pre-rendering (`ssg-prerender.mjs`) continues to capture/defer commands rather than executing host effects at build time.

**Pros:**
- Zero change to Wire2 `Request.Payload` tags (`LP_TAG_INITIALIZE = 0x2407`, `LP_TAG_NAMED = 0x2404`) or `Session2.State.pending → ready` genesis state machine.
- Works identically for both routed and non-routed apps, and decouples "app booted" from "route entered".
- Cleanly separates genesis rendering (`initialize`, pure view mount) from side-effectful startup (`named 6`), preserving HMR checkpoint/restore semantics without suppressing `initialize` commands.

**Cons:**
- Adds one extra synchronous round-trip (`named 6` + `ack`) during fresh startup (negligible in-process Wasm/native; identical cost to initial `LP_NAMED_NAVIGATE`).
- Requires capability/contract gating so hosts do not send `named 6` to older compiled apps whose `decodeNamed` rejects `id = 6`.

### Option B: `initialCommands : D → List C` (or `initial : Unit → D × List C`) emitted inside `initialize`

Allow `initialize` itself to produce held commands alongside the initial view commit (`awaitAck` → released on first `ack`).

**Pros:**
- Single startup round-trip (`initialize` + `ack`); no new named message ID.
- Matches the synthetic `ssg-synthetic-app.mjs` pattern where `initialize` holds a command released on `ack`.

**Cons:**
- **HMR checkpoint/restore conflict:** During `hotSwapWasm` / native HMR replacement, the candidate runtime still runs `initialize` after `restore(checkpoint)` to mount its new view tree. If `initialize` emitted startup commands, HMR restore would have to branch on "fresh vs restored" inside `Session2`/`Entry2` (or suppress commands on restored `initialize`), complicating `BootSequence`, `GenesisTrace`, and `CandidateSeed` invariants.
- **Breaking change to `StyledApp.initial`:** Changing `initial : Unit → D` breaks every existing `StyledApp` definition unless kept as a separate field `initialCommands : D → List C := fun _ => []`.
- **Deeper proof churn:** Requires changing `Session2.Spec`, `Pending`, `preparePending`, and genesis/boot simulation theorems that currently assume `initialize` produces zero application commands (empty held snapshot).

### Option C: Status quo (require `RouterShell` even for single-screen apps)

Keep `StyledApp` without a startup hook and instruct authors who need startup effects to wrap their view in `<RouterShell url="/" canBack={false}>` and handle `LP_NAMED_NAVIGATE`.

**Pros:** Zero wire, host, or proof changes.  
**Cons:** Unintuitive boilerplate for single-screen/utility apps; conflates navigation with one-time app initialization.

## Wire and Contract Impact (`docs/release-strategy.md`)

Under `docs/release-strategy.md` (**frontend-before-backend**, **no silent tag reinterpretation**, **capability negotiation**):

1. **No silent reuse of existing tags:** `LP_NAMED_START = 6` must be a new reserved ID in the shared Wire2/protocol contract (`lp2_wire_native.h`, `messages.mjs`, `LakeportSession.java`, `CLakeportLP2`, and Lean `LakeportStyle.App.Named`). Existing IDs `1..5` keep their exact codecs and meanings.
2. **Compatibility with older compiled apps (app-as-producer vs host-as-consumer):**
   - An older compiled Lean app whose `decodeNamed` rejects unknown IDs will refuse `named 6` (returning `InboundError` / `RejectX` or `noCommit`), which could trip strict host failure handling if sent unconditionally.
   - Therefore, under Option A, hosts must gate `LP_NAMED_START` on an explicit **advertised capability** emitted by the compiled app during `initialize` (e.g., a versioned flag in `LP_TAG_APP_INFO` descriptor bytes or a typed lifecycle capability bit in the initial `Reply2` metadata/descriptor).
   - **Rollout order:**
     1. **Step 1 (Hosts / frontends first):** Teach all hosts (Web, Linux, Windows, Android, macOS, iOS) to recognize the new `supportsStartHook` capability in `appInfo.descriptor` and send `LP_NAMED_START = 6` on fresh startup **only** when advertised; when absent, send nothing (100% compatible with all existing binaries).
     2. **Step 2 (SDK / compiled apps):** Add `start : D → D × List C := fun d => (d, [])` to `StyledApp`, handle `LP_NAMED_START = 6` in `StyledApp.spec`, and advertise `supportsStartHook` in `appInfo.descriptor` when `start` is wired.
     3. **Step 3 (Negative fixtures & cross-version matrix):** Test new host + old app (no `LP_NAMED_START` sent, zero refusal), old host + new app (app still boots and functions cleanly without `LP_NAMED_START`), and new host + new app (one `LP_NAMED_START` on fresh start, zero on HMR restore).
3. **SSG & Progressive Split Startup:** `ssg-prerender.mjs` runs `ssgOffline: true` and never executes host effects at build time; if `start` mutates `D` synchronously, `ssg-prerender.mjs` and `boot.mjs` must agree on whether `LP_NAMED_START` runs before `attachRenderer` so SSG hydration adopts with `created === 0`.

## Affected Proofs (`packages/lakeport-web` & `packages/lakeport-session`)

### Under Option A (`LP_NAMED_START = 6` via existing `Request.Payload.named`)

Because `Request.Payload.named` already exists and is proved end-to-end, **core Wire2 and `Session2` transport/step proofs remain unchanged**:
- **Unchanged (reused as-is):**
  - `packages/lakeport-web/LakeportWeb/Wire2/{Request2,InboundLaws,Model,ModelLaws,ProjectionLaws}.lean`
  - `packages/lakeport-web/LakeportWeb/Session2/{Step,Prepare,Input,Delivery,AckCausality,CommandAssignment,TraceCausality}.lean`
  - `packages/lakeport-web/LakeportWeb/Entry2/{Root,InstalledLaws,SemanticLaws,AdmissionLaws}.lean`
- **Touched / extended:**
  - `packages/lakeport-style/LakeportStyle/App.lean` (`StyledApp`, `ReactiveStyledApp`, `KeyedReactiveStyledApp`: `start` field, `Named.startId = 6`, `decodeStart`, and observational equivalence lemmas `toStyledApp_render_eq_full` / transition preservation).
  - `packages/lakeport-web/LakeportWeb/Session2/App.lean` & `AppLaws.lean` (if the lifecycle capability bit is encoded into `AppSpec.descriptor` / `CommandBytes.encodeDescriptor`, update descriptor round-trip and `App.mount` theorems).
  - `packages/lakeport-session/LakeportSession/Supervisor/{CandidateSeed,CheckpointLineage,ActivationAdmission,DriverActivationRequests}.lean` (document/assert that hot-replacement candidate activation transitions from restored state without injecting a fresh-start lifecycle message, preserving checkpoint lineage).

### Under Option B (commands emitted directly inside `initialize`)

Option B would require modifying a much larger proof surface:
- `packages/lakeport-web/LakeportWeb/Session2/{Spec,Types,Prepare,BootSequence,GenesisTrace,Delivery,CommandAssignment}.lean` (allow non-empty held commands on `preparePending` / `initialize`, and distinguish fresh genesis vs checkpoint-restored genesis).
- `packages/lakeport-web/LakeportWeb/Session2/{SimulationBoot,ByteBoot,AppOffsetBoot,AppLaws,AppPublication}.lean` (update boot simulation invariants that currently assume `initialize` releases zero commands).
- `packages/lakeport-web/LakeportWeb/Entry2/{Root,AppComposition,ConcreteLaws,EmptyLaws}.lean` (update initial context / held-buffer fit proofs).
- `packages/lakeport-session/LakeportSession/Supervisor/{CandidateSeed,CheckpointHealth,CheckpointLineage,DriverAdvanceExec}.lean` (prove restored candidates do not re-emit genesis commands across HMR cuts).

## Recommendation

Adopt **Option A** (`start : D → D × List C` via `LP_NAMED_START = 6`, gated by an advertised capability in `appInfo.descriptor`) in a dedicated follow-up after WS4a lands. It keeps `Session2` genesis and Wire2 transport proofs intact, aligns cleanly with `docs/release-strategy.md`, and avoids any HMR checkpoint/restore command-replay hazard.
