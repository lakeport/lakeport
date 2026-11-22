# Independent consumer test receipt

**Final7 audit.** Final5 Core/full are earlier pin-free acceptance evidence. The original hand-authored pinned fixtures below are historical under the earlier record-retention rule; the current consumer rejects their extra unreachable record files. The authoritative current checks use the final7 bundles.

2026-11-10. Rebuilt with pinned stock Lean 4.35 using `build.sh`. Outputs stay in `/dev/shm/lakeport-context-consumer`.

| Executable | SHA-256 |
| --- | --- |
| `context-consumer` | `b5056d4886553f532d31c06bb1202281f7eaf57443347b2f9c79725a2f490a08` |
| `context-activation` | `41316ac1545b1e046288f175f3db38d4c9f59a7465ebd2ed084120b5c38c3cca` |

Source SHA-256: `Main.lean` `aea600592d2f5db17764c334ad2eb8623ef596d1800260b58b5807e87783dcae`; `Activation.lean` `0b2e58953f0dba104264e75e3cacefdd8daa2a09ab932ba454bdc56b5b949bbb`; `build.sh` `def081a390f580e2f2499fc435d338609b846e15436c12304139882efac9dc26`; `adversarial.py` `71137c5884e8ca771a2862f404a8c3b05f2b3168d059140330851289451c0fdc`; `clarified_adversarial.py` `c8c597ba7146e0567ca51b5cdb4557013ef250bc4750c563e412d1178cae7f58`.

## Clarified-rule verification

The current binary accepted seven unmodified authoritative native final7 TinyPins bundles with envID `a0340e07005d08d96f5506f8e46810b7447da57539eff39c56cddcafc9a32a61`: cut control (5 files; manifest `8e61ff0e…`), hidden cut (5; `c755d92b…`), hidden absent pin (3; `7db72ac7…`), hidden stale pin (5; `a45f0ddf…`), applied root pin (3; `7f0143c4…`), applied dependency server-part pin (4; `655300a3…`), and applied dependency `ir.sig` pin (4; `7900c559…`). Hidden cut/stale pins have no applied boundary; applied pins bind the exact provider part. These are exporter bundles, not hand adaptations.

The current binary accepted unmodified native final7 six-root Core (1,866 files, envID `75491927518f9d452526fe7e068519201b87113980ac0595870d7333c543201f`, manifest SHA-256 `26cb4574e0697e52d4d01b908c2d26bfd96edf689135f24a344ea94b741a1877`) and unmodified final7 full recorded fixture (433 files, envID `da387429612190e4923fc5a7ee741623381277c70b4e3719a4139f44eda6cd55`, manifest SHA-256 `8d4222640b4b4971c2d90cbf938afbbe7fa7c482f01f2b1c7eec0aa1ac829342`). Both were rerun after the final run-summary repair on the binary hash above.

Raw final binary success logs: `/dev/shm/lakeport-context-consumer/core7-final-consumer.log` (exit 0, SHA-256 `6ba2a581b4dd3125da1bf7fcc2258188441041720d5dcaab0dfbdb31e7f0c04f`) and `/dev/shm/lakeport-context-consumer/fixture7-final-consumer.log` (exit 0, SHA-256 `d457aec44e9040f3ce4facd8c9923faac358edce9a13f87b862d51118d824337`).

The previous consumer build (`Main.lean` SHA-256 `b8b6be82117b968f1bcb5bcb67bc3e3b465a7889d27352f59b44c468d0c91893`, binary `87049dceb4a79d5ba9eb09cd23399560ab1d9dafcd4780cfd66ec10b87b1732a`) rejected this same Core bundle with `axiom pair roots not sorted unique`. The run diagnostic arrays follow request root order; the wire supplement did not prescribe canonical sorting for them. The current validator requires unique roots and cross-run agreement without imposing a sort. This failed consumer receipt is retained rather than recast as an exporter failure.

`clarified_adversarial.py` passed **12 resealed rejections**: applied stale artifact hash, forged complete status, wrong node/depth cut reason, unsupported execution kind inventory, inconsistent backend-selected extern, restricted run enabling extension loading, unsupported run trust level, false equal axiom comparison, globally unused pin with all dimensions complete modulo pin, reduced whole-output byte limit, an extra unreached record with manifest and run IDs updated, and the wrong local null-target axiom frontier. It also accepted two resealed classification variants with the correct incoming frontier, one `unknown` and one `stub`. All mutations rewrite affected canonical JSON, file hashes, closure IDs, request IDs, attempt-start hashes where applicable, and receipt hashes. The negative cases therefore exercise semantic validation beyond file hashes. Final log: `/dev/shm/lakeport-context-consumer/clarified-final7-test.log`, SHA-256 `984ca032d023844deabc44b51783dc2d835632e70b908e7a35131cd1fa45509a`.

An additional hand-resealed combined nodes=1/depth=0 theorem fixture was accepted with a `node_limit` frontier and no record for the cut, pinned dependency. The historical hand-resealed `ir.sig` fixture used an outdated loadedParts shape and is superseded by the unmodified native final7 IR pin bundle above.

## Historical verification under the earlier rule

| Bundle | Result |
| --- | --- |
| Native final5 six-root Core, envID `e49d369b0178112cd7c0e0a17a4bf991b2134461469f03bbf460477ecedf9b26` | Accepted, 1,866 files |
| Native final5 full prefreeze fixture, envID `9266c4613e6750af4895465fd602434f7055ac4806bb364102bf8b8351033701` | Accepted, 433 files; 15.7 seconds |
| Native final3 Tiny, envID `75866038c3f09350432e712d7e7e5f4d7d878c9ab77a23f1455d765c9ba79ae5` | Accepted, 6 files |
| Hand-authored two-dimension pin fixture, envID `6ea0d4e37f8d72309caba78ce9108ae9e81cce33418ebc75efab0d9e7ff5e26c` | Accepted, 6 files; meaning leaves pin unused, proofAudit admits Witness and stops at pin |
| Hand-authored node-limit cut variant of the same pin fixture | Accepted, 6 files; meaning complete, proofAudit incomplete, Witness pin unreached |
| Hand-authored depth=0 and edges=0 variants of the same pin fixture | Both accepted by independent consumer and final5 native offline verifier; 6 files each; frozen frontier/counter rules exercised |

A fully resealed pin artifact-hash forgery against the hand-authored fixture was rejected as `pin artifact hash mismatch`.

The original native Core3 bundle was rejected for four quotient-family self-edges contrary to the frozen other-three rule. A *diagnostic test copy* removing only those four edges and resealing all affected IDs, edge counters, file hashes, closure IDs, and receipt passed (1,866 files). The corrected native final5 Core bundle above passed without adaptation.

The adversarial driver passed a baseline plus **25 rejections** on a synthetic V3-shaped adaptation of the historical small fixture, with no skips. It passed a baseline plus **23 applicable rejections** on native Tiny3; two body/recursor-edge mutations were skipped because its sole record is an axiom. Rejections covered duplicate JSON keys, invalid UTF-8, missing/tampered files, fully resealed malformed DAG/scope/Name/body cases, rehashed omitted body/structural edges, duplicate/invalid artifact parts, stale environment and latest-attempt mismatch, contradictory failure sidecar, path traversal/symlink/extra files, output-byte limit, and fully rehashed forged completion. The synthetic adaptation is test input, not exporter conformance evidence.

Activation with an explicit axiom Name and canonical typeHash allowlist refused the actual Tiny3 bundle because source binding is unknown. Separate read-only *package query* checks on native final5 Core returned found/claimUnknown for Lakeport.publishChecked and retrievalMissing/claimUnknown with no record for Lakeport.Transaction; these are integration checks, not an independent query implementation.

## Remaining limits

`lean --deps` shows direct source imports `Init`, `Lean.Data.Json.Parser`, and `Init.System.IO`. The default linked binary still contains Lean frontend helper symbols, so linked importer-code exclusion is unpassed. Semantic JSON string decoding shares stock `Lean.Json.parse`; duplicate-key scanning and canonical byte writing are separate. Node, edge, and depth partial frontier fixtures passed on the small pinned theorem graph. Larger limit-cut and timeout/kill export paths remain separate exporter tests. Offline integrity does not establish exporter fidelity for unseen environment edges, authentication, source freshness, kernel replay, or execution/runtime conformance.
