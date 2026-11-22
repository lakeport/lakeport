# 113 — Independent Wire2 three-codec review

**Recommendation: accept the bounded pure Pack/Request2/Reject checkpoint.** No blocking, high or medium issue was found in this scope. This is a reviewer recommendation; the parent owns promotion. It does not accept Reply2, Snapshot, Entry2, model adapters, ABI or runtime behavior.

The reviewed owner receipt is `packages/lakeport-web/wire2-pure/final-receipt.json`, SHA256 `6e4e2db0a9077d5decedb5f5dc480d76eb41273d1ce44e0d24eb67da4c97b944`. No owner source, oracle, receipt or upstream file was changed. Review evidence is under `experiments/wire2-codec-review/`; its `inventory.json` binds the report and retained review files.

## Reproduction and provenance

All 35,350 current/retained bindings rehashed without mismatch. All 3,780 retired dependency mappings were checked against their exact 36 retirement records, retained hashes and sizes; their historical private copies remain absent. The ten historical helper/narrative remaps preserve exact predecessor bytes and exempt no imported Lean source or artifact.

The reviewer restored all 105 selected artifact parts into a private disk library, verifying every input. The original three modules and frozen Witnesses were freshly compiled using pinned Lean 4.35, executable SHA256 `bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38`. All 549 ordered propositions passed. These are propositions, not 549 independent scenarios. Their evaluation uses Lean's compiled evaluator, not a newly generated-C executable or Wasm target.

The isolated-path Reject and Witnesses artifacts matched the owner bytes. Pack and Request2 retained reviewer source paths in their artifacts and differed. A controlled recompilation reading the immutable original source paths, with reviewer-owned outputs, reproduced all three owner codec artifacts byte-for-byte. `artifact-comparison.json` preserves both results. Existing nonfatal lint/deprecation warnings were retained; no heartbeat or proof limit was increased.

One reviewer harness failure is retained under `setup-failures/01-search-root/`: Lean selected the first `LakeportWeb` library root and could not find Raw in that incomplete root. It failed before compiling Pack. The corrected runner merges verified dependencies with the private outputs. This was not a codec failure.

All compiler invocations used `-j1`, acquired the existing global compile lock separately, and explicitly set TMPDIR/TEMP/TMP/EM_TMPDIR to disk. No browser, server, native linker, Wasm build, device, network download or VM/host change was performed.

## Statements and audit

The complete implementations and all 55 public theorem declarations were read. The fresh exact-name/theorem-kind audit and both parsers agree with all frozen per-subject axiom sets: 17 empty, 7 propext-only, 15 propext/Quot.sound, and 16 propext/Classical.choice/Quot.sound. All 13 parser canaries reject, with the valid opposite control passing. The structure-instead-of-theorem control fails with its single intended diagnostic. No sorryAx or additional axiom appeared.

The laws concern the actual functions:

- Pack has checked narrowing, exact count and zero padding, both successful inverse directions, decoder image/length/range, and productivity when input length is below 2^32. Raw Images remain checked values.
- Request2's record and byte converses require successful parsing, not a supplied re-encode oracle. Productivity derives representability and Raw encodability from the complete size bound. Successful sizes are 72 plus UTF-8 bytes for capture, 56 for ack, 52 for failure/recovery, 56 plus four times ceiling(length/4) for named, and 48 for drain/retire/initialize. The decoder cannot produce pack.outOfRange.
- Reject has exact finite enum converses, canonical unused/reserved words, both full byte inverses, unconditional encode productivity and exactly 52 encoded bytes for every Reason. This rules out vacuous all-error encoding within the DTO domain.

Raw's relevant definitions and inverse/size signatures were inspected; its accepted imported artifacts were hash-verified, not rebuilt. Stock compiler/kernel/import handling and axiom collection remain trusted. The review is not an independent reimplementation of Lean's kernel or a clean rebuild of the entire toolchain/dependency closure.

## Falsification and literals

All twelve source mutations were independently reconstructed. Every runtime derivative omits exactly the same 55 hash-bound standalone theorem spans, preserves all executable definitions and proof-bearing fields, and has no proof-maintenance edits. Each separately compiled unchanged derivative passes the same 549 ordered propositions. Each mutant compiles and reproduces the owner's complete observed failure-name list, including its preregistered required subset.

| Mutation | False propositions |
|---|---:|
| checkedNat admits 2^32 | 1 |
| Pack count ignored | 7 |
| Pack padding ignored | 6 |
| Pack word endianness reversed | 6 |
| Request schema ignored | 4 |
| Initialize reserved word ignored | 1 |
| Input kind aliases click | 1 |
| Named message ID discarded | 1 |
| Legacy refusal code collapsed | 2 |
| Rejection command unused word admitted | 1 |
| Rejection reserved words ignored | 3 |
| Pack ceiling replaced by floor | 12 |

The twelve retained full-proof variants were separately reconstructed and their failed compiler logs inspected. They were not recompiled by this reviewer and receive no executable semantic-kill credit. Order-only resource assertions receive none either.

The independent Python literal builders regenerate the frozen tables, seed, expanded vectors and supplement byte-for-byte. They construct little-endian frames outside the Lean codecs and pin unequal field values, exact tags, finite enum codes, Unicode, canonical padding and reserved words. The failed first fixture and its logs remain preserved. Comparing old and new fixture sources confirms that the repair adds only `DecidableEq` for Except; all 549 expectations remain unchanged. No eval! workaround was used.

The reviewer froze and executed 59 additional selected assertions, all passing. They exercise count/padding combinations, large declared lengths with short word lists, narrowing at and beyond 2^32, malformed arity, reserved-before-enum/count precedence, schema-before-record handling, legacy-code holes, unused rejection words and unequal maximum capacity fields. Some intentionally overlap owner coverage. These are finite adversarial checks, not exhaustive byte fuzzing; no 4 GiB list was allocated.

## Findings and retained limits

No change is required to these three codecs for bounded acceptance. The following are integration limits, not newly discovered defects:

1. Request2 validates wire shape only. It intentionally does not validate named LPDT payloads or call Session2 Payload.valid. Future adapters must preserve retired/epoch/sequence precedence.
2. Rejection numeric fields are finite UInt32 DTOs. Model-Nat narrowing and concrete producer error/metadata correspondence remain unproved here. Report107's overflow refusal must be earned by the actual adapters.
3. The 52-byte theorem proves encoder geometry, not an installed Entry preflight minimum or successful allocation/copy. Pack checks count before flatten/take, but CPU, heap, stack and wasm32 safety are not established.
4. `terminalFaultSentinel = ([],[])` is a pure value. It proves neither exact-prior Entry behavior nor host retirement/physical termination.
5. Reply2/Snapshot, full installed metadata and descriptor app-info, one-prepare Entry2, dual-buffer capacity/copy-before-install, authority, Host2 recovery, runtime and all-platform conformance remain open. This review transfers no earlier Session1/Session2/runtime receipt to them.

The owner preparation failures, reviewer harness failure, actual warnings and artifact-path differences remain in the evidence. Duplicate reviewer task libraries are retired only after verifying retained outputs and canonical dependency mappings; no shared dependency, toolchain or lock was removed. The next implementation boundary remains the parent-authorized report107 sequence, with new evidence required for its own claims.
