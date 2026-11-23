# Renderer launch manifest storage

The [parent proof wave](renderer-detach-parent-proof-acceptance.md) passed its
logical gates but stopped at the SDK disk projection. Each command previously
stored the same repository input rows again in its own prelaunch JSON. Retained
source bytes were already content-addressed; repeated metadata was still growing.

A prepared launcher now stores the full repository observation map once per
SHA-256 digest under `source-manifests/`. Each prelaunch record binds that map's
path, digest and entry count, alongside its explicit non-repository observations.
It retains the complete source snapshots and the same before/after source/tool
checks. No observation is discarded. Old launcher bytes and old receipts are
unchanged.

Two small real Python commands reused exactly one repository manifest. The
control re-read every referenced source and snapshot and verified all digests.
A subsequent owned-file mutation was refused by the immutable-source check.
These are launcher storage/custody controls, not compiler, SDK or Wasm acceptance.

Artifacts are under
`/home/ubuntu/.cache/lakeport/tasks/renderer-manifest-storage-prep-20261123/`.
The final launcher SHA-256 is
`b6653c900ac1de192f9ed4617719cb728dd309609be539076f062e4d34d8ae85`.
The control used a 64 MiB scratch reservation. The prepared SDK/stress launcher
reserves 128 MiB for complete upstream source capture and generated C snapshots,
440 MiB for closure output and 96 MiB for stress output. It reserves no new proof
cache: the prior exact-source 462-subject replay remains separately retained.
The checkout ceiling stays 96 MiB. A fresh admission must account for the entire
664 MiB task reservation and remaining checkout space before any compiler launch;
the 10 GiB disk floor, 16 GiB memory floors and 3072 MiB process-group watchdog
remain unchanged. This is a new SDK/stress phase after owned-source retirement,
not a restart or alteration of the halted wave.
