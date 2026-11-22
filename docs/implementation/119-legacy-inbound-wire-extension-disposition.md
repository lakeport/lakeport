# 119 — Selected Legacy inbound wire extension

Parent adopts a bounded additive rejection-table extension after Fable counsel c3210862, retained in `experiments/wire2-design-parent/legacy-inbound-counsel.json`. This is design authorization, not codec acceptance. Parent inspected the actual LegacyDifferential translation/observation functions, Legacy refusal type, ModelReject mappings and Session2 named-request gates. Accepted115 Reject, accepted108 Session2 and the original fixture remain unchanged.

## Correct evidence domains

The Session1 differential covers successfully translated typed requests. Session1 has no counterpart for the fixture's wrongCode, malformed or unknownId LPDT errors; `newObservation` already excludes inbound rejections. These errors require separate new-side model-to-wire conformance negatives, not a fabricated legacy oracle. Prove that a successful `translate` of an external request yields bytes which decode to that same external value. Do not state total translation for all Nat-valued externals: bounded `encodePayload` can fail.

The fixture's wrongEpoch means disagreement with its literal expected payload epoch zero. A relation to the concrete schema epoch requires its own actual equality. The fixture's InboundError remains owned by examples; production grammar modules must not import it.

## Additive grammar and adapters

Add `Wire2.RejectX` importing frozen Reject. Its closed Reason is `base Reject.Reason | legacyInbound LegacyInbound`, with LegacyInbound constructors wrongCode, malformed and unknownId. Freeze kind11 and codes256,257,258 respectively; fields a/b and both reserved words are zero. Preserve tag0x2500, schema2 and six-number geometry. The parser first recognizes the unchanged base grammar and otherwise only the exact new kind/code shape. No alias into a refusal, codec error or terminal fault is permitted.

Earn both codec inverse directions and exact52-byte laws, reusing the existing enum and Raw laws. Prove base encoding byte equality, base decoding iff, old-reader rejection of each new image as invalidCode, and preservation of old decoder errors whenever the extension also rejects. Freeze independent literal bytes rather than relying only on roundtrips.

Add a model extension adapter wrapping actual App reasons in base. Place the concrete LegacyDifferential inbound/rejection adapter in a new examples module, leaving the accepted fixture unchanged. Earn inbound injectivity, successful checked rejection-map injectivity, class disjointness, App exclusion of legacyInbound and precise decodeNamed branch/precedence characterizations. Generic narrowing remains an explicit Except failure; do not claim arbitrary model reasons have lossless fixed-width encodings.

## Compatibility and Entry gate

Name this rejection table revision1 in receipts. Revision0 images remain byte-identical; revision0 readers reject the new images. This is an extension, not universal bidirectional compatibility. No in-band schema bump or app-info field is added now. Before Host2/ABI deployment, bind the exact supported rejection vocabulary/revision on both sides and reject an unsupported pairing. A numeric revision comparison is sufficient only if the tested monotone-extension relation has also been established. Future flattening or unrelated extensions require their own disposition and reacceptance.

The future single Entry2 path targets concrete RejectX.Reason, with its proven fixed rejection minimum. App rejections remain revision0-decodable. Normal inbound rejection returns exact prior, consumes nothing, has empty held output and bypasses candidate capacity evaluation; it never uses the terminal fault sentinel. Retain actual precedence: preflight, frame decoding, then Session2's prior-state/envelope/payload/phase/readiness gates before named payload decoding. Pending initialization has its own existing gate path. Do not move LPDT decoding ahead of stale-sequence rejection.

## Serial implementation and evidence

At the existing owner's natural proof boundary, preregister the supplementary table/vectors and implement these additive modules serially. No new worker, review or broad campaign. Preserve the current117 work first. Include all base vectors, three new images, unknown codes/kinds, nonzero inactive/reserved words, old-reader rejection, wrong schema and truncation. New-side fixtures distinguish code before term shape, epoch before message ID, and codec failure before either. Require matched mutations for swapped/collapsed classes, accepted aliases/inactive words and base-byte/size drift. Entry-only fault/capacity/sequence-order mutants remain unexecuted until Entry exists; pure duplicate-evaluation changes receive structural credit only.

This releases117's design hold for the explicit additive route, not its implementation/acceptance hold. The historical gap record remains historical. Entry2 implementation still waits for the pure codec/adapter handoff. ABI, physical dual-buffer copy, Host2, coordinator, HMR, native and all-platform gates remain open.
