# LakeportWeb API Reference

> Generated directly from Lean 4.35 `Lean.Environment` declarations by `tools/api-docs/generate.sh`.
> Do not edit by hand; update docstrings in the Lean sources and run `bash tools/api-docs/generate.sh`.

**Modules:** `LakeportWeb.Session2.Spec`, `Lakeport.Producer.CommandBytes.Batch`
**Public declarations:** 19 API declarations, 15 theorems/proofs

## Namespaces

- `Lakeport.Producer.CommandBytes` (6 API, 7 proofs)
- `Lakeport.Web.Session2` (9 API, 5 proofs)
- `Lakeport.Web.Session2.CallClass` (0 API, 1 proofs)
- `Lakeport.Web.Session2.Mode` (0 API, 1 proofs)
- `Lakeport.Web.Session2.Profile` (1 API, 0 proofs)
- `Lakeport.Web.Session2.Spec` (3 API, 0 proofs)
- `Lakeport.Web.Session2.Spec.ConsumedCause` (0 API, 1 proofs)

## Namespace `Lakeport.Producer.CommandBytes`

### `Lakeport.Producer.CommandBytes.BatchBounds` (structure)

- **Module:** `Lakeport.Producer.CommandBytes.Batch`
- **Source:** `packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean:5`

```lean
structure Lakeport.Producer.CommandBytes.BatchBounds : Type
```

Per-step outbound command batch limits enforced by `encodeBatch` and `Lakeport.Web.Session2.Profile`.

**Fields:**

- `maxCount` : `Lakeport.Producer.CommandBytes.BatchBounds → Nat` — Maximum number of outbound commands admitted in a single step; exceeding this returns `.tooMany` (`commandTooMany`). (`packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean:8`)
- `maxTotalBytes` : `Lakeport.Producer.CommandBytes.BatchBounds → Nat` — Maximum combined encoded byte length across all commands in a single step; exceeding this returns `.totalTooLarge` (`commandTotalTooLarge`). (`packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean:10`)

### `Lakeport.Producer.CommandBytes.BatchError` (inductive)

- **Module:** `Lakeport.Producer.CommandBytes.Batch`
- **Source:** `packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean:12`

```lean
inductive Lakeport.Producer.CommandBytes.BatchError : Type
```

Failure modes returned by `encodeBatch` when an outbound command batch violates `BatchBounds` or fails command encoding.

**Constructors:**

- `tooMany` : `Lakeport.Producer.CommandBytes.BatchError` — Command list length exceeded `BatchBounds.maxCount`. (`packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean:14`)
- `command` : `Nat → Lakeport.Producer.CommandBytes.EncodeError → Lakeport.Producer.CommandBytes.BatchError` — Encoding failed for the command at 0-based `index`. (`packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean:16`)
- `totalTooLarge` : `Lakeport.Producer.CommandBytes.BatchError` — Combined encoded byte length exceeded `BatchBounds.maxTotalBytes`. (`packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean:18`)

### `Lakeport.Producer.CommandBytes.byteTotal` (def)

- **Module:** `Lakeport.Producer.CommandBytes.Batch`
- **Source:** `packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean:22`

```lean
def Lakeport.Producer.CommandBytes.byteTotal : List Lakeport.DataCodec.Bytes → Nat
```

Sum of encoded byte lengths across a list of command payloads.

### `Lakeport.Producer.CommandBytes.images` (def)

- **Module:** `Lakeport.Producer.CommandBytes.Batch`
- **Source:** `packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean:26`

```lean
def Lakeport.Producer.CommandBytes.images : {s : Lakeport.App.Schema} →
  Lakeport.Producer.CommandBytes.Mounted s →
    List Lakeport.Signals.Term → List Lakeport.DataCodec.Bytes → Prop
```

Specification predicate relating each command `Term` to its encoded `Bytes` under `mounted`.

### `Lakeport.Producer.CommandBytes.encodeItems` (def)

- **Module:** `Lakeport.Producer.CommandBytes.Batch`
- **Source:** `packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean:32`

```lean
def Lakeport.Producer.CommandBytes.encodeItems : {s : Lakeport.App.Schema} →
  Lakeport.Producer.CommandBytes.Mounted s →
    Nat →
      Nat →
        Nat →
          List Lakeport.Signals.Term →
            Except Lakeport.Producer.CommandBytes.BatchError (List Lakeport.DataCodec.Bytes)
```

Encode commands sequentially while enforcing cumulative byte cap `cap`.

### `Lakeport.Producer.CommandBytes.encodeBatch` (def)

- **Module:** `Lakeport.Producer.CommandBytes.Batch`
- **Source:** `packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean:41`

```lean
def Lakeport.Producer.CommandBytes.encodeBatch : {s : Lakeport.App.Schema} →
  Lakeport.Producer.CommandBytes.Mounted s →
    Lakeport.Producer.CommandBytes.BatchBounds →
      List Lakeport.Signals.Term →
        Except Lakeport.Producer.CommandBytes.BatchError (List Lakeport.DataCodec.Bytes)
```

Encode a list of outbound command terms while enforcing `bounds.maxCount` and `bounds.maxTotalBytes`.

<details>
<summary>Proofs / Theorems in `Lakeport.Producer.CommandBytes` (7)</summary>

- **`Lakeport.Producer.CommandBytes.images_count`** (proof, `packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean:46`)
  ```lean
  theorem Lakeport.Producer.CommandBytes.images_count : ∀ {s : Lakeport.App.Schema} (mounted : Lakeport.Producer.CommandBytes.Mounted s) (terms : List Lakeport.Signals.Term) (bytes : List Lakeport.DataCodec.Bytes), Lakeport.Producer.CommandBytes.images mounted terms bytes → bytes.length = terms.length
  ```
- **`Lakeport.Producer.CommandBytes.items_sound`** (proof, `packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean:57`)
  ```lean
  theorem Lakeport.Producer.CommandBytes.items_sound : ∀ {s : Lakeport.App.Schema} (mounted : Lakeport.Producer.CommandBytes.Mounted s) (cap : Nat) (terms : List Lakeport.Signals.Term) (used index : Nat) (bytes : List Lakeport.DataCodec.Bytes), used ≤ cap → Lakeport.Producer.CommandBytes.encodeItems mounted cap index used terms = Except.ok bytes → Lakeport.Producer.CommandBytes.images mounted terms bytes ∧ used + Lakeport.Producer.CommandBytes.byteTotal bytes ≤ cap
  ```
- **`Lakeport.Producer.CommandBytes.items_complete`** (proof, `packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean:75`)
  ```lean
  theorem Lakeport.Producer.CommandBytes.items_complete : ∀ {s : Lakeport.App.Schema} (mounted : Lakeport.Producer.CommandBytes.Mounted s) (cap : Nat) (terms : List Lakeport.Signals.Term) (used index : Nat) (bytes : List Lakeport.DataCodec.Bytes), Lakeport.Producer.CommandBytes.images mounted terms bytes → used + Lakeport.Producer.CommandBytes.byteTotal bytes ≤ cap → Lakeport.Producer.CommandBytes.encodeItems mounted cap index used terms = Except.ok bytes
  ```
- **`Lakeport.Producer.CommandBytes.batch_success`** (proof, `packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean:89`)
  ```lean
  theorem Lakeport.Producer.CommandBytes.batch_success : ∀ {s : Lakeport.App.Schema} (mounted : Lakeport.Producer.CommandBytes.Mounted s) (bounds : Lakeport.Producer.CommandBytes.BatchBounds) (terms : List Lakeport.Signals.Term) (bytes : List Lakeport.DataCodec.Bytes), Lakeport.Producer.CommandBytes.encodeBatch mounted bounds terms = Except.ok bytes ↔ terms.length ≤ bounds.maxCount ∧ Lakeport.Producer.CommandBytes.images mounted terms bytes ∧ Lakeport.Producer.CommandBytes.byteTotal bytes ≤ bounds.maxTotalBytes
  ```
- **`Lakeport.Producer.CommandBytes.batch_count_cap`** (proof, `packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean:105`)
  ```lean
  theorem Lakeport.Producer.CommandBytes.batch_count_cap : ∀ {s : Lakeport.App.Schema} (mounted : Lakeport.Producer.CommandBytes.Mounted s) (bounds : Lakeport.Producer.CommandBytes.BatchBounds) (terms : List Lakeport.Signals.Term) (bytes : List Lakeport.DataCodec.Bytes), Lakeport.Producer.CommandBytes.encodeBatch mounted bounds terms = Except.ok bytes → bytes.length = terms.length ∧ bytes.length ≤ bounds.maxCount ∧ Lakeport.Producer.CommandBytes.byteTotal bytes ≤ bounds.maxTotalBytes
  ```
- **`Lakeport.Producer.CommandBytes.images_canonical`** (proof, `packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean:112`)
  ```lean
  theorem Lakeport.Producer.CommandBytes.images_canonical : ∀ {s : Lakeport.App.Schema} (mounted : Lakeport.Producer.CommandBytes.Mounted s) (terms : List Lakeport.Signals.Term) (bytes : List Lakeport.DataCodec.Bytes), Lakeport.Producer.CommandBytes.images mounted terms bytes → bytes = List.map (fun term ↦ Lakeport.DataCodec.payloadBytes (Lakeport.Producer.CommandBytes.commandPayload s term)) terms
  ```
- **`Lakeport.Producer.CommandBytes.batch_order`** (proof, `packages/lakeport-command-bytes/Lakeport/Producer/CommandBytes/Batch.lean:124`)
  ```lean
  theorem Lakeport.Producer.CommandBytes.batch_order : ∀ {s : Lakeport.App.Schema} (mounted : Lakeport.Producer.CommandBytes.Mounted s) (bounds : Lakeport.Producer.CommandBytes.BatchBounds) (terms : List Lakeport.Signals.Term) (bytes : List Lakeport.DataCodec.Bytes), Lakeport.Producer.CommandBytes.encodeBatch mounted bounds terms = Except.ok bytes → bytes = List.map (fun term ↦ Lakeport.DataCodec.payloadBytes (Lakeport.Producer.CommandBytes.commandPayload s term)) terms
  ```

</details>

## Namespace `Lakeport.Web.Session2`

### `Lakeport.Web.Session2.AppCommit` (structure)

- **Module:** `LakeportWeb.Session2.Spec`
- **Source:** `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:7`

```lean
structure Lakeport.Web.Session2.AppCommit : Type
```

Monotonic application-level state commit counter reported to the host.

**Fields:**

- `value` : `Lakeport.Web.Session2.AppCommit → Nat` — Non-negative commit counter value. (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:10`)

### `Lakeport.Web.Session2.Profile` (structure)

- **Module:** `LakeportWeb.Session2.Spec`
- **Source:** `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:29`

```lean
structure Lakeport.Web.Session2.Profile : Type
```

Per-step command batch limits for Session2 input and drain steps.
Override `StyledApp.profile` when an app emits more commands or larger payloads (e.g. HTTP/KV effects) than the default caps.

**Fields:**

- `input` : `Lakeport.Web.Session2.Profile → Lakeport.Producer.CommandBytes.BatchBounds` — Command count and total encoded byte limits for external input steps (`handleEvent`, `edit`, `message`). (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:33`)
- `drain` : `Lakeport.Web.Session2.Profile → Lakeport.Producer.CommandBytes.BatchBounds` — Command count and total encoded byte limits for drain steps. (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:35`)

### `Lakeport.Web.Session2.Spec` (structure)

- **Module:** `LakeportWeb.Session2.Spec`
- **Source:** `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:80`

```lean
structure Lakeport.Web.Session2.Spec : Type → Type → Type → Type → Type → Type → Type → Type → Type → Type
```

Trusted static operations. No correctness or retained-data laws are assumed.

**Fields:**

- `producer` : `{D Message Metadata Refusal CommandError InboundError E F C : Type} → Lakeport.Web.Session2.Spec D Message Metadata Refusal CommandError InboundError E F C → Lakeport.ProducerNeutral.Interface D E F C Message Metadata Refusal` (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:82`)
- `unready` : `{D Message Metadata Refusal CommandError InboundError E F C : Type} → Lakeport.Web.Session2.Spec D Message Metadata Refusal CommandError InboundError E F C → Lakeport.ProducerNeutral.Readiness → Refusal` (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:83`)
- `emptyDrain` : `{D Message Metadata Refusal CommandError InboundError E F C : Type} → Lakeport.Web.Session2.Spec D Message Metadata Refusal CommandError InboundError E F C → Refusal` (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:84`)
- `consumedCause` : `{D Message Metadata Refusal CommandError InboundError E F C : Type} → Lakeport.Web.Session2.Spec D Message Metadata Refusal CommandError InboundError E F C → Metadata → Lakeport.Web.Session2.Spec.ConsumedCause` (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:85`)
- `commandImage` : `{D Message Metadata Refusal CommandError InboundError E F C : Type} → Lakeport.Web.Session2.Spec D Message Metadata Refusal CommandError InboundError E F C → Lakeport.Host.Protocol.CommandId → C → Except CommandError Lakeport.DataCodec.Bytes` (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:86`)
- `decodeNamed` : `{D Message Metadata Refusal CommandError InboundError E F C : Type} → Lakeport.Web.Session2.Spec D Message Metadata Refusal CommandError InboundError E F C → Nat → Lakeport.DataCodec.Bytes → Except InboundError Message` (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:87`)
- `fuel` : `{D Message Metadata Refusal CommandError InboundError E F C : Type} → Lakeport.Web.Session2.Spec D Message Metadata Refusal CommandError InboundError E F C → Nat` (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:88`)
- `profile` : `{D Message Metadata Refusal CommandError InboundError E F C : Type} → Lakeport.Web.Session2.Spec D Message Metadata Refusal CommandError InboundError E F C → Lakeport.Web.Session2.Profile` (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:89`)
- `mode` : `{D Message Metadata Refusal CommandError InboundError E F C : Type} → Lakeport.Web.Session2.Spec D Message Metadata Refusal CommandError InboundError E F C → Lakeport.Web.Session2.Mode` (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:90`)
- `appCommit` : `{D Message Metadata Refusal CommandError InboundError E F C : Type} → Lakeport.Web.Session2.Spec D Message Metadata Refusal CommandError InboundError E F C → D → Lakeport.Web.Session2.AppCommit` (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:91`)
- `descriptor` : `{D Message Metadata Refusal CommandError InboundError E F C : Type} → Lakeport.Web.Session2.Spec D Message Metadata Refusal CommandError InboundError E F C → Lakeport.DataCodec.Bytes` (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:92`)

### `Lakeport.Web.Session2.Mode` (inductive)

- **Module:** `LakeportWeb.Session2.Spec`
- **Source:** `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:13`

```lean
inductive Lakeport.Web.Session2.Mode : Type
```

Session2 command handling mode: `publicOnly` emits no held commands; `coordinator` stages held commands until host acknowledgement.

**Constructors:**

- `publicOnly` : `Lakeport.Web.Session2.Mode` — Public presentation updates only (no coordinator command staging). (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:15`)
- `coordinator` : `Lakeport.Web.Session2.Mode` — Coordinator mode staging outbound commands for delivery after host acknowledgement. (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:17`)

### `Lakeport.Web.Session2.CallClass` (inductive)

- **Module:** `LakeportWeb.Session2.Spec`
- **Source:** `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:21`

```lean
inductive Lakeport.Web.Session2.CallClass : Type
```

Classification of a Session2 dispatch step used to select `Profile.input` or `Profile.drain` bounds.

**Constructors:**

- `input` : `Lakeport.Web.Session2.CallClass` — External input step (element event, text edit, or inbound named message). (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:23`)
- `drain` : `Lakeport.Web.Session2.CallClass` — Deferred drain step flushing queued work. (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:25`)

### `Lakeport.Web.Session2.BatchFailure` (inductive)

- **Module:** `LakeportWeb.Session2.Spec`
- **Source:** `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:42`

```lean
inductive Lakeport.Web.Session2.BatchFailure : Type → Type
```

Failure returned when encoding an outbound command batch against `BatchBounds`.

**Constructors:**

- `tooMany` : `{ε : Type} → Lakeport.Web.Session2.BatchFailure ε` — Command count exceeded `BatchBounds.maxCount` (wire reject `commandTooMany`). (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:44`)
- `command` : `{ε : Type} → Nat → ε → Lakeport.Web.Session2.BatchFailure ε` — Command encoder returned `error` at 0-based `index`. (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:46`)
- `totalTooLarge` : `{ε : Type} → Lakeport.Web.Session2.BatchFailure ε` — Sum of encoded command bytes exceeded `BatchBounds.maxTotalBytes` (wire reject `commandTotalTooLarge`). (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:48`)

### `Lakeport.Web.Session2.encodeItems` (def)

- **Module:** `LakeportWeb.Session2.Spec`
- **Source:** `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:52`

```lean
def Lakeport.Web.Session2.encodeItems : {C : Type u_1} →
  {ε : Type} →
    (C → Except ε Lakeport.DataCodec.Bytes) →
      Nat →
        Nat →
          Nat →
            List C → Except (Lakeport.Web.Session2.BatchFailure ε) (List Lakeport.DataCodec.Bytes)
```

One traversal derives all ordered batches from the common command image.

### `Lakeport.Web.Session2.encodeBatch` (def)

- **Module:** `LakeportWeb.Session2.Spec`
- **Source:** `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:62`

```lean
def Lakeport.Web.Session2.encodeBatch : {C : Type u_1} →
  {ε : Type} →
    (C → Except ε Lakeport.DataCodec.Bytes) →
      Lakeport.Producer.CommandBytes.BatchBounds →
        List C → Except (Lakeport.Web.Session2.BatchFailure ε) (List Lakeport.DataCodec.Bytes)
```

Encode `terms` using `image`, failing with `.tooMany` if `terms.length > bounds.maxCount`
or `.totalTooLarge` if total encoded bytes exceed `bounds.maxTotalBytes`.

### `Lakeport.Web.Session2.assignedTerms` (def)

- **Module:** `LakeportWeb.Session2.Spec`
- **Source:** `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:108`

```lean
def Lakeport.Web.Session2.assignedTerms : {C : Type u_1} →
  Lakeport.Host.Protocol.CommitId → List C → List (Lakeport.Host.Protocol.CommandId × C)
```

Assign once using the commit actually earned by stageCommit.

<details>
<summary>Proofs / Theorems in `Lakeport.Web.Session2` (5)</summary>

- **`Lakeport.Web.Session2.encodeItems_map`** (proof, `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:94`)
  ```lean
  theorem Lakeport.Web.Session2.encodeItems_map : ∀ {B : Type u_1} {ε : Type} {A : Type u_2} (image : B → Except ε Lakeport.DataCodec.Bytes) (f : A → B) (cap index used : Nat) (terms : List A), Lakeport.Web.Session2.encodeItems image cap index used (List.map f terms) = Lakeport.Web.Session2.encodeItems (fun term ↦ image (f term)) cap index used terms
  ```
- **`Lakeport.Web.Session2.encodeBatch_map`** (proof, `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:102`)
  ```lean
  theorem Lakeport.Web.Session2.encodeBatch_map : ∀ {B : Type u_1} {ε : Type} {A : Type u_2} (image : B → Except ε Lakeport.DataCodec.Bytes) (f : A → B) (bounds : Lakeport.Producer.CommandBytes.BatchBounds) (terms : List A), Lakeport.Web.Session2.encodeBatch image bounds (List.map f terms) = Lakeport.Web.Session2.encodeBatch (fun term ↦ image (f term)) bounds terms
  ```
- **`Lakeport.Web.Session2.assignedTerms_length`** (proof, `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:113`)
  ```lean
  theorem Lakeport.Web.Session2.assignedTerms_length : ∀ {C : Type u_1} (commit : Lakeport.Host.Protocol.CommitId) (terms : List C), (Lakeport.Web.Session2.assignedTerms commit terms).length = terms.length
  ```
- **`Lakeport.Web.Session2.assignedTerms_values`** (proof, `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:116`)
  ```lean
  theorem Lakeport.Web.Session2.assignedTerms_values : ∀ {C : Type u_1} (commit : Lakeport.Host.Protocol.CommitId) (terms : List C), List.map Prod.snd (Lakeport.Web.Session2.assignedTerms commit terms) = terms
  ```
- **`Lakeport.Web.Session2.encodeBatch_ignore_id`** (proof, `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:121`)
  ```lean
  theorem Lakeport.Web.Session2.encodeBatch_ignore_id : ∀ {C : Type u_1} {ε : Type} (image : C → Except ε Lakeport.DataCodec.Bytes) (bounds : Lakeport.Producer.CommandBytes.BatchBounds) (commit : Lakeport.Host.Protocol.CommitId) (terms : List C), Lakeport.Web.Session2.encodeBatch (fun pair ↦ image pair.snd) bounds (Lakeport.Web.Session2.assignedTerms commit terms) = Lakeport.Web.Session2.encodeBatch image bounds terms
  ```
  ID-independent applications keep their exact prior command payload bytes.

</details>

## Namespace `Lakeport.Web.Session2.CallClass`

<details>
<summary>Proofs / Theorems in `Lakeport.Web.Session2.CallClass` (1)</summary>

- **`Lakeport.Web.Session2.CallClass.ofNat_ctorIdx`** (proof, `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:1`)
  ```lean
  theorem Lakeport.Web.Session2.CallClass.ofNat_ctorIdx : ∀ (x : Lakeport.Web.Session2.CallClass), Lakeport.Web.Session2.CallClass.ofNat x.ctorIdx = x
  ```

</details>

## Namespace `Lakeport.Web.Session2.Mode`

<details>
<summary>Proofs / Theorems in `Lakeport.Web.Session2.Mode` (1)</summary>

- **`Lakeport.Web.Session2.Mode.ofNat_ctorIdx`** (proof, `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:1`)
  ```lean
  theorem Lakeport.Web.Session2.Mode.ofNat_ctorIdx : ∀ (x : Lakeport.Web.Session2.Mode), Lakeport.Web.Session2.Mode.ofNat x.ctorIdx = x
  ```

</details>

## Namespace `Lakeport.Web.Session2.Profile`

### `Lakeport.Web.Session2.Profile.bounds` (def)

- **Module:** `LakeportWeb.Session2.Spec`
- **Source:** `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:37`

```lean
def Lakeport.Web.Session2.Profile.bounds : Lakeport.Web.Session2.Profile →
  Lakeport.Web.Session2.CallClass → Lakeport.Producer.CommandBytes.BatchBounds
```

Select the `BatchBounds` for `CallClass.input` or `CallClass.drain`.

## Namespace `Lakeport.Web.Session2.Spec`

### `Lakeport.Web.Session2.Spec.ConsumedCause` (inductive)

- **Module:** `LakeportWeb.Session2.Spec`
- **Source:** `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:71`

```lean
inductive Lakeport.Web.Session2.Spec.ConsumedCause : Type
```

Reason an input was consumed without committing new state.

**Constructors:**

- `denied` : `Lakeport.Web.Session2.Spec.ConsumedCause` — Input was explicitly denied/ignored by the application handler. (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:73`)
- `noHandler` : `Lakeport.Web.Session2.Spec.ConsumedCause` — No handler was bound for the input. (`packages/lakeport-web/LakeportWeb/Session2/Spec.lean:75`)

### `Lakeport.Web.Session2.Spec.assignedImage` (def)

- **Module:** `LakeportWeb.Session2.Spec`
- **Source:** `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:128`

```lean
def Lakeport.Web.Session2.Spec.assignedImage : {D Msg Meta Ref CE IE E F C : Type} →
  Lakeport.Web.Session2.Spec D Msg Meta Ref CE IE E F C →
    Lakeport.Host.Protocol.CommandId × C → Except CE Lakeport.DataCodec.Bytes
```

Apply `spec.commandImage` to a `(CommandId, C)` pair assigned by `assignedTerms`.

### `Lakeport.Web.Session2.Spec.batch` (def)

- **Module:** `LakeportWeb.Session2.Spec`
- **Source:** `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:133`

```lean
def Lakeport.Web.Session2.Spec.batch : {D Msg Meta Ref CE IE E F C : Type} →
  Lakeport.Web.Session2.Spec D Msg Meta Ref CE IE E F C →
    Lakeport.Web.Session2.CallClass →
      Lakeport.Host.Protocol.CommitId →
        List C → Except (Lakeport.Web.Session2.BatchFailure CE) (List Lakeport.DataCodec.Bytes)
```

Encode outbound commands for `kind` (`CallClass.input` or `CallClass.drain`) under `spec.profile`.

## Namespace `Lakeport.Web.Session2.Spec.ConsumedCause`

<details>
<summary>Proofs / Theorems in `Lakeport.Web.Session2.Spec.ConsumedCause` (1)</summary>

- **`Lakeport.Web.Session2.Spec.ConsumedCause.ofNat_ctorIdx`** (proof, `packages/lakeport-web/LakeportWeb/Session2/Spec.lean:1`)
  ```lean
  theorem Lakeport.Web.Session2.Spec.ConsumedCause.ofNat_ctorIdx : ∀ (x : Lakeport.Web.Session2.Spec.ConsumedCause), Lakeport.Web.Session2.Spec.ConsumedCause.ofNat x.ctorIdx = x
  ```

</details>

