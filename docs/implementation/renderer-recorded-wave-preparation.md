# Renderer recorded-wave preparation

The next renderer wave has a prepared disk-backed launcher at
`/home/ubuntu/.cache/lakeport/tasks/renderer-recorded-wave-prep-20261123/recorded_wave.py`
(SHA-256 `32559affbf05f05a7d82f7e6a3ac3b20a01674824090be68dcdeceb675ae2aa9`).
This is a tested launch preparation, not renderer acceptance. No Lean compiler,
kernel replay, SDK build or Wasm runtime was launched by this preparation.

It calls the maintained bounded runner through its explicit API. It does not
rewrite or execute the runner's source text. Every command gets a fresh UUID
directory, prelaunch argv/relevant environment/resource and source-input records,
content-addressed source snapshots, separate stdout/stderr, and a final result
with effective RSS/stack policy, sampled wave resource minima and output digests.
Repository Lean sources and explicit file inputs form a conservative snapshot;
the proof auditor and closure receipts must separately establish actual imports,
dependency artifacts, toolchain trust and runtime-source coherence.

The staged projection retains the existing floors and bounds: 96 MiB checkout,
200 MiB proof/evidence, 440 MiB closure, 96 MiB stress and 64 MiB scratch, plus a
temporary 32 MiB reservation for the concurrently owned pure initializer task.
Source snapshot allocations are checked against the scratch cap before writing.
The same original resource/OOM baseline is checked before and during child
execution. A refusal halts that launcher instance and rejects a following
command. Resource changes require a new explicit admission; no retry loop is
implemented. Runtime commands preserve the inherited stack; the maximum owned
process-group RSS is 3072 MiB.

Two small real-process controls passed. A successful Python child printed its
unique completion marker, retained 985 conservative source/file bindings and ran
under the recorded 3072 MiB cap with stack preservation (26.4 MiB observed peak).
A synthetic callback refusal terminated an owned sleeping child, propagated
`resource_guard_refused`, retained its complete result and rejected another
command on the halted instance. These controls do not allocate gigabytes or
cross a real resource floor. The first preparation attempt rejected a legitimate
Python executable symlink before launching a child; its original source remains
preserved. The revised launcher records canonical executable identity while
rejecting symlinked repository source inputs. All preparation artifacts are kept
under the directory above.

The [strict Operations candidate](renderer-runner-enforcement-and-strict-operations.md)
remains unapplied. Full renderer core is **NOT PASS**. A future exclusive wave
must freshly admit disk/memory/locks, finish statement/axiom and C-codegen checks,
replay six kernels, rebuild the coherent closure and execute the unchanged linked
1 MiB Wasm stress suite. The launcher controls provide no substitute for those
gates, nor for later app/browser, CLI, host or final benchmark acceptance.

The maintained indexed replay bundle now explicitly targets ten modules, adding
the changed `Diff.Forest` and `Diff.RemoveCreate` proof modules alongside Operations
and the existing renderer targets. Its six plumbing tests require both modules'
inspected theorem subjects in the export request; all 43 proof-audit Python tests
pass. This closes an export-selection gap in preparation. Fresh compilation and
six-kernel replay of those ten-module subjects remain unrun on the candidate.

The subsequent file-role controls pass on the current launcher: a long inline
program remains bound in argv rather than being treated as a filesystem name;
an existing owned output can change with before/after observations; changing a
captured immutable source refuses acceptance. Canonical executable identity is
recorded even for PATH-resolved commands. Repository/external sources and tools
are immutable within a command; owned generated files are observations whose
actual input/output roles must be bound by the compiler/closure admission tools.
Guard refusals retain unique detailed allocation/resource records, and a failed
final resource read is retained explicitly. Original launcher bytes and receipts
remain preserved with a separate relocation record.
