# App and Candidate reference consumers

[`Consumers.lean`](Consumers.lean) supplies independent current
`Reference.Consumer` configurations for the existing AppSlice and
AuthoringCandidate decisions. Delivery commit/index belong to the protocol
envelope; application command bodies retain their own ticket/key/request data.
The mapper receives the actual assigned CommandId before command encoding.

[`Entry.lean`](../../packages/lakeport-web/LakeportWeb/Entry.lean) configures
current Session2/Entry2 byte-boundary execution. Oracle, trace and runtime tests
exercise these real consumers with current schemas. The old Session and schema1
Reply engines are retired; archived original sources and guarantee migration
records remain under the unfreeze task evidence.

The ABI3 browser page, copied bundles and receipt-writing `host-check.mjs` campaign
are historical subjects. They do not verify current production sources and must
not overwrite accepted evidence. Current web applications build with
`lakeport build web`; fresh framework closure and actual application receipts are
separate requirements. See the [web package README](../../packages/lakeport-web/README.md)
and [unfreeze plan](../../docs/implementation/214-pre-release-unfreeze-plan.md).

Use unique disk-backed task directories including TMPDIR. No JavaScript domain
fallback or historical binary fixture is an application build. Physical browser
and OS input fidelity require separate platform evidence.
