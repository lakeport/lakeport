# Runtime bundle member-mutation fixture admission

The long-name GNU archive encoder was already repaired in the integrated test
helpers. A subsequent parent check found a separate problem in
`runtime_bundle_mutations.py`: appending a standalone GNU archive with its magic
removed also appended a second `//` long-name table. The production streaming
inspector and system GNU `ar t` then reported different member lists. Thus a
checksum-coherent extra/duplicate-object test could exercise ambiguous archive
encoding instead of the intended exact-member-bijection rejection.

The mutation helper now appends one BSD extended-name member (`#1/<UTF-8 byte
length>`), including its own inline name and alignment padding. All original
archive bytes and GNU long-name offsets remain unchanged. The helper updates the
same receipt, relocation and manifest hashes as before. It does not change the
production packager or installer.

Five focused Python test groups pass. They execute the production packager's
extracted archive-inspection functions on small synthetic Wasm-v1-header objects,
and independently check system `ar t` member names. Extra and duplicate cases
must differ from the base archive by exactly the intended member. Unicode names,
long names, odd/even payload and name alignment, invalid basenames, unchanged
input dictionaries and all mutated hashes are checked.

The retained before/after control is
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/runtime-bundle-member-table-control.json`
(SHA-256 `e79e8814ffbc10550a05b59f523c5ba2ea45d41a0902c6a38abbf3e289281a43`).
For both extra-object and duplicate-object controls, the two readers disagree
before repair and agree afterwards. The objects contain format headers only;
this establishes fixture encoding and checksum coherence, not linkability.

The isolated managed-Setup compiler wave must use this current helper with the
prepared selective Setup patch. Actual installer rejection of all three coherent
mutations, fresh CLI receipt capture, kernel checks, recovery faults and isolated
fresh-project check/build remain unrun on that prepared component. No historical
receipt or archived bundle was modified, and no compiler or browser was launched.
