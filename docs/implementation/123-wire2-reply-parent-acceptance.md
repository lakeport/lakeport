# Wire2 reply, snapshot and model boundary — bounded parent acceptance

Date: 2026-11-11.

Parent accepts the frozen bounded pure checkpoint `reply-complete-checkpoint-v1.json` (SHA256 `5a2bb52294bbf0a7c344cfce06bf5fa0c6b12939ce442159f1cac1c965bd2ef6`). This disposition supersedes its historical pending-parent status without editing that receipt.

The independent review is `experiments/wire2-reply-review/REPORT.md` (SHA256 `b58b692414f46b756716f44bb4a24bfd2dfc8176a08aa9f63cb4a1a2c64b1d77`). Parent read the full report, rehashed all 16,253 checkpoint bindings immediately before disposition, and independently checked all 831 reviewer inventory files and all 409 archive members. No mismatches were found. Parent verification records reside in `experiments/wire2-design-parent/`.

Accepted scope: actual pure Reply2/Snapshot canonical codecs, checked model projections, App and selected Legacy rejection mappings, RejectX revision-1 compatibility, actual Session2 image correspondence and mount-qualified descriptor provenance. The owner baseline rebuilt 31 modules with 1,048 ordered propositions and 241 exact public audits. Fourteen matched compiled semantic mutants were killed; their 254 identical standalone theorem omissions carry no full-proof sensitivity credit. The reviewer independently rebuilt the baseline, audited exact closures, reconstructed every pair, freshly ran four mutants and passed 84 additional assertions. Failed attempts remain retained.

The three informational findings are adopted as explicit boundaries:

- A canonical DTO may be outside the actual Session2 image. Decode success alone does not prove initialization or mount authority.
- Checked model conversions are partial. Entry2 must implement the specified narrowing, capacity, fault and exact-prior behavior and the single-prepare composition.
- RejectX vocabulary compatibility and hostile-input resource policy require runtime gates. Mathematical byte/depth bounds do not establish target stack, CPU or allocation safety.

No Entry2, ABI, physical copy, native/Wasm/browser, coordinator authority, hot reload or all-platform runtime acceptance follows. Imported dependencies are pinned rather than fully rebuilt. The broader framework objective remains incomplete.

Preservation: `packages/lakeport-web/wire2-pure/checkpoints/accepted-reply-report123/manifest.json` binds copied owner and reviewer archives, their inventories/receipts, this disposition and parent verification records. Frozen sources and historical receipts remain unchanged. Additive Entry2 work requires its concrete handoff and preregistered expectations; this acceptance does not authorize changing frozen codecs or claiming runtime completion.
