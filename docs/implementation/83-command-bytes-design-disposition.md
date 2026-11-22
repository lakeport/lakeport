# Command images and schema descriptors: parent disposition

Design authorization following Fable counsel d35de979-a99b-4767-9099-24654c91b24c
and its typed-schema refinement. Implementation report82 is reserved. This is
not compiled acceptance. Full codec acceptance81 and Producer64 stay frozen.

## Scope

Existing Sol owns new packages/lakeport-command-bytes, examples/command-bytes
and report82. Module namespace Lakeport.Producer.CommandBytes may be split into
additive files. Import accepted Producer/DataCodec/Signals only as needed; do not
edit accepted codec, Producer, Neutral, App, Signals, Session or runtime sources.
Preserve accepted inputs first. Shared compile lock and -j1, no new delegation,
download, runtime build or platform claim.

## Mount and command functions

Configuration contains moduleEpoch, declarations, commandCode and command Limits.
Typed mount uses Schema.registry.schema for schema validity. It checks only
refsKnown declarations commandCode, followed by encoding the minimal payload
(epoch, commandCode, Term.unit) under command limits. MountError is
unknownCommandReference or envelope DataCodec.Error. Retain the earned refs and
minimal-envelope Fits evidence in Mounted alongside limits; no assumed laws.
This check rules out an impossible minimal envelope, not all later command
capacity failures or an inhabited command type.

Include checkConfiguration for untyped configurations. Its error order is
nonunique declaration ids, unknown field reference, unknown command reference,
then minimal-envelope fit. Prove its schema checks equal the frozen schemaValid
conjuncts; typed mount agrees with configuration validation, and malformed-schema
errors are unreachable for configuration of an actual typed Schema. Use malformed
Configuration literals, never fabricate an invalid typed Schema witness.

encodeCommand first calls actual checkCommand at the declared commandCode;
then encodePayload in its existing depth/width/size order. Errors are notCommand
or codec Error. decodeCommand first decodes the whole payload, then checks exact
moduleEpoch, exact commandCode, and checkCommand, in that order. Malformed tails
therefore precede wrongEpoch. Return both canonical Term and transient typed
command; only Term/bytes may cross retention boundaries. This is an image
verification inverse, not an event or effect admission port.

BatchBounds maxCount/maxTotalBytes remain separate. encodeBatch checks count
first, then processes elements left to right: command encoding failure at index
then running byte sum. Errors: tooMany, command index EncodeError, totalTooLarge.
Sum counts canonical image bytes only, not future frame overhead. No truncation,
reordering, partial publication or physical emission.

## Descriptor representation

Use accepted codeBytes embedded in Term.bytes, avoiding another code-tag AST.
The exact right-nested shape is:

    pair (string "Lakeport.CommandSchema.v1")
      (pair (nat grammarVersion) (pair (nat moduleEpoch) (pair decls
      (pair (bytes (codeBytes commandCode))
      (pair (nat maxBytes) (pair (nat maxDepth) (nat maxNatBytes)))))))

Declarations preserve list order: each is pair (nat id) constructor-list;
constructors are cons-lists of field-code cons-lists, each field Term.bytes of
codeBytes. No sorting or deduplication. encodeDescriptor takes separate descriptor
Limits and calls encodeTerm. No descriptor decoder in this increment.

Command limits are identity data; descriptor encoding limits are not. Successful
equal descriptor bytes under possibly different descriptor limits must imply
exact Configuration equality, deriving embedded-code representability bounds
from successful outer encoding. Do not claim unbounded codeBytes injectivity
without its range premises. Embedded code depth is opaque to outer termDepth;
this is not a target stack/CPU bound.

Batch bounds and durability policy are outside this descriptor. A future Session
contract must bind its own admission policy separately. Equal descriptors establish
wire-schema configuration only, not equal commandRepr acceptance sets, registry
bodies, artifacts, capability authority, migration or reload safety. Handles remain
representable; add no handle-epoch or durable-only policy here.

## Required concrete evidence

Prove actual mount/configuration equivalence and unreachable typed schema errors;
encode image/soundness/cap and typed-command notCommand impossibility; both
command encode/decode correspondences; exact decode reason conditions; ordered
batch success characterization/count and total cap; descriptor successful-image
injectivity and limited wire/WT agreement. No law-field abstraction substitutes
for actual definitions.

Freeze independent literal vectors before running. Keep the real 52-byte initial
ReactiveApp command and add a real row command plus unequal field/nonempty text
coverage. Pin descriptor marker/version/embedded tags and declarations; test
same epoch with distinct declarations, declaration permutation, and equal
configuration with distinct command representations. Test unknown references
at configuration level; disclose any missing typed-schema witness.

Include exact/one-past command and minimal-envelope limits, malformed-tail versus
wrongEpoch ordering, wrongCode and notCommand, batch count/sum boundaries, empty
batch, unequal-image order and competing failures at successive indices. Keep
proof stops, structural controls and executable discriminators separate. Parent
reviews compiled signatures and source-bound receipts before integration.

Deterministic command failure and capacity failure remain distinguishable in
future Session2; neither grants permission to publish or consume a queued item.
Parking, held/Presented/snapshot equality, framing, ABI copies, handle authority,
target stack/heap and all-platform runtime conformance remain open.
