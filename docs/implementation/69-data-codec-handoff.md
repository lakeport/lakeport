# Neutral data codec: counsel disposition and serial handoff

2026-11-10. Parent design disposition after source-inspecting Fable counsel. This authorizes an additive serial implementation, not schema2, runtime or source-import acceptance. Implementation report70 is reserved.

## Dependency and ownership

Use a new `packages/lakeport-data-codec` above frozen `LakeportCodec.Basic` and Signals data. No web/backend import. Leave Raw, UInt32, Reply, Request, Neutral and all accepted upstream sources/checkers unchanged. The current raw codec merely imports Checked; its u32 implementation is independently defined in Web.Wire.UInt32. No equivalence between those primitives and the shared ByteArray codec is assumed. Do not relocate Raw or transfer its receipts.

Own new package, examples/data-codec, and report70. Later producer command validation may be additive, but starts only after the codec signatures compile. Use canonical selected artifacts, exact destination identities and stock Lean4.35. Every Lean/C invocation holds `/dev/shm/lakeport-pure-compile.lock` and uses one job. No download, native/Wasm build, shared cache edit or further delegation.

## Proposed grammar to prove before freezing

Carrier is `List UInt8`; lengths are checked u32 little-endian. Reuse existing `natLE` and ByteArray u32 primitives through explicit list conversion lemmas, rather than adding an unrelated arithmetic implementation. Add the missing converse laws in owned modules. Basic/Checked remain frozen.

Nat is a u32 byte-length followed by canonical unsigned little-endian magnitude: zero uses zero bytes; a nonempty magnitude has nonzero final byte. Strings are u32 byte-length plus strict UTF-8; raw bytes use the same prefix without UTF-8 validation. NUL and leading FEFF are preserved, with no normalization.

DataCode u8 tags: 0 unit, 1 bool, 2 nat, 3 int, 4 string, 5 bytes, 6 prod, 7 sum, 8 list, 9 option, 10 handle, 11 named. Composite codes contain their ordered recursive code arguments; named contains Nat id.

Term u8 tags: 0 unit, 1 false, 2 true, 3 nat, 4 nonnegative Int magnitude, 5 Int.negSucc magnitude, 6 string, 7 bytes, 8 pair, 9 left, 10 right, 11 nil, 12 cons, 13 none, 14 some, 15 handle, 16 ctor. Handle fields are exactly graphEpoch, moduleEpoch, namespaceId, owner, index, generation, then outputCode. Ctor contains Nat id, Nat constructor tag, then payload Term. These literal orders must be tested independently; inverse laws alone cannot detect a consistent field swap.

Provisional Payload: u32 magic `0x5444504c` (bytes `LPDT`), u32 grammarVersion 1, Nat moduleEpoch, DataCode, Term, exact EOF. This is distinct from the accepted LPRT raw frame. No redundant total lengths or tree element counts. Session2 owns batch framing later.

Limits are maxBytes (validated at most 2^31−1), maxDepth and maxNatBytes. Nat/Int values are not silently narrowed to u32, but not every mathematical value fits the fixed framing and global byte ceiling. Encoder success/completeness is conditional on total encoded size, every u32-prefixed length, numeral width and depth meeting the protocol and deployment bounds. Values outside those bounds reject explicitly; raising deployment limits cannot exceed the protocol ceiling. Define depth precisely on code/term/embedded handle-code structure before proving either inverse. A cons spine consumes depth. This cap and the existing non-tail WT checker require target stack measurements later; no stack-safety theorem or automatic safe default is claimed.

Errors are finite: truncated, badMagic, badVersion, badTag, nonCanonicalNat, malformedUTF8, trailingBytes, tooLarge, tooDeep, natTooWide. State deterministic parsing order and distinguish grammar errors from later schema/command errors. Check the whole byte cap before parsing and advertised lengths against remaining bytes before slicing. Carry remaining counts rather than repeatedly computing suffix length. Check numeral byte width before allocating natLE output; reject encoding over-limit structures before constructing the complete output buffer. Claims about time/heap costs need their own evidence.

## Proof and work order

1. Prim: actual u32 list bridges, both inverse directions; canonical nat converse; strict UTF-8 inverse laws from pinned representation; prefix size/consumption. No assumed codec-law fields, project axioms, sorry, unsafe, partial, implemented_by or native_decide.
2. Code and Term: concrete encoder/parser prefix inverses, exact consumed-byte canonicality, size and depth/width predicates. Define the structural specification first; any accumulator/tail implementation must be proved equivalent, not just observed on fixtures.
3. Payload: both whole-message inverse laws, exact EOF and size/cap guarantees on actual executable functions. ByteArray conversion at a future ABI is a separate bridge, not silently inferred from List laws.
4. Additive Producer.CommandBytes: actual checkCommand, known declarations and code, canonical encoding; bounded ordered batch images; concrete reactive-app command witness. Only after steps1–3 are checked and parent has reviewed the signatures.

Stop at the first compiled primitive/signature checkpoint with exact named axiom sets and source/artifact receipts. Do not fan out across unstable codec interfaces. Grammar is proposed until its concrete definitions, vectors and laws compile; changes must be explicit and preserve the accepted protocol boundaries.

Freeze hand-written hex vectors before evaluating: every tag, pair(nat1,stringq), arbitrary-width numeral, negative/zero Int, unequal handle fields, recursive ctor, empty data, Unicode/NUL/FEFF. Independently construct expected bytes in Python; do not generate expectations with the codec under test. Include strict prefixes, trailing bytes, unknown tags, noncanonical magnitudes, advertised-length overrun, invalid UTF-8, magic/version mismatch and exact/one-past limits. Mutations must violate named laws or concrete expected bytes; setup/proof maintenance is not a semantic kill. Field-swap must die on literal bytes even if roundtrips still hold.

## Producer and Session2 decisions retained

Mount validation needs `schemaValid declarations` and `refsKnown declarations commandCode`: WT alone admits e.g. nil at a list of an unknown named code. The concrete App command image checks its declared code and canonical representation, then envelopes epoch/code/term under limits. Batch count and summed bytes are checked before staging a commit. Command handles remain representable; this does not grant authority or prove liveness. Grant/enrollment and any handle-use admission remain explicit integration gates.

A descriptor of moduleEpoch, declarations, commandCode and limits identifies the exact **wire-schema configuration**, not the code registry or a migration theorem. Equal descriptor bytes do not prove equal bodies or accepted artifact identity. No epoch→declarations uniqueness is assumed. Cross-version activation requires the separate M7/M6 artifact and schema checks.

Session2 physical press/edit requests still carry current mounted node IDs and text; their retained Term routes are resolved in Lean. Named external payloads need data bytes. Do not expose a host-selected arbitrary route Term merely because the generic producer accepts one internally.

Deterministically unencodable commands require a reasoned Session2 delivery failure above unchanged Neutral. They preserve the whole old state and must not auto-retry forever. A queued candidate rejected by command limits retains its old queue; this is an explicit parked/resource condition, not permission to consume an administrative commit or claim queue progress under persistent host rejection. Future readiness changes and recovery policy must be named. Inbound malformed bytes reject without consumption.

Held image, Presented image and coordinator-only snapshot must be the same ordered canonical command bytes. This codec milestone emits no physical effects and proves no pre-ack public-byte policy. Raw embedding/extraction, schema2 framing, grants, dual-buffer publication/callback/trap behavior, target stack/heap measurements and compiled platform correspondence remain separate gates. The isolated import trial is not an accepted dependency revision and supplies no receipt transfer.
