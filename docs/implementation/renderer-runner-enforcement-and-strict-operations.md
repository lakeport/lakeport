# Renderer runner enforcement and strict Operations preparation

The renderer core remains **NOT PASS**. This follow-up fixes the launch cap and
strict Operations code generation identified by the unaccepted final-core wave.
It does not replace that wave's receipts or close six-kernel, SDK or Wasm gates.

`tools/proof-audit/audit.py` now defaults to 3072 MiB and rejects larger,
non-finite or non-positive limits before starting a child or creating output.
Its bounded runner accepts an explicit continuously sampled resource callback
and a stack-preservation option. Failed resource reads terminate the owned
process group. Results record the effective cap and stack policy. Recording the
`wait4` exit status in `Popen` also prevents false live-child cleanup warnings.

The renderer stress runner routes both linked-Wasm inspection subprocesses
(`wasm-dis` and Node stack getters) through its bounded command path. All its
commands retain the original resource baseline during execution. Runtime and
inspection commands preserve the inherited stack limit; compiler commands retain
the existing compiler stack policy. There is no unbounded inspection fallback.
Other callers must explicitly supply their own continuous resource callback;
changing the default RSS cap does not prove their telemetry or guards complete.

Executed Python verification: 43 proof-audit tests and 13 renderer-runner tests
passed. Watchdog controls use small real owned children and synthetic RSS samples,
including a 3500 MiB sample that must terminate under the omitted/default limit,
prelaunch refusals, in-flight resource refusal/read failure, inherited 4 MiB stack
preservation and disk-spooled stderr larger than a pipe buffer. No multi-gigabyte
allocation was needed. Proof-audit tests also passed with ResourceWarning treated
as an error. Logs are retained in the task directory below.

## Strict Operations check

The supplied candidate's proof syntax had 49 strict diagnostics. Removing unused
simplifier arguments, replacing deprecated `if_neg` with `ite_eq_right`, and
using `simp` where `simpa` was unnecessary exposed two further unused arguments;
those were removed too. Executable definitions and all 90 candidate source theorem
declaration prefixes through `:=` remain unchanged. No linter was disabled.

The first focused strict check retained its two remaining diagnostics. The second
passed pinned Lean 4.35.0 with `-j1 -DwarningAsError=true`, emitting Operations C
and an olean: wall 7.458 s, peak process-group RSS 608.1 MiB, enforced 3072 MiB.
The focused check reserved 32 MiB on disk, acquired the canonical compile locks
nonblocking in order, and sampled host/ancestor memory, disk and OOM against its
initial baseline. Imports reused the hash-verified regular artifact copies from
the prior focused proof-transport check. It is not a fresh transitive rebuild.

Artifacts under `/home/ubuntu/.cache/lakeport/tasks/runner-enforcement-20261123/`:

| Artifact | SHA-256 |
| --- | --- |
| `src/LakeportHost/Renderer/Operations.lean` | `b577929b7b97accb77a3ae207386022f0180034b1fb3e3ca6ceaacdfbc6eea26` |
| `strict-9b960900e3394fd6ae16ced50b05a6ef/Operations.c` | `15ad72e69a16fb64df7902579da61ad2bd4d00d63350a018177d94c5895e3941` |
| `strict-9b960900e3394fd6ae16ced50b05a6ef/Operations.olean` | `d3a3195cc87d37b51a514585b5e1cfc4b316066feedc467599f2460a88acdb31` |
| `detach-strict-bounded-candidate.patch` | `6a01481f661cca6b099b1bb9191b52d43d0fc332edfa06c7b9d88b5782bcd226` |

The new combined nine-file candidate composes the previous detach/witness patch
with these proof fixes and preserves the new maintained runner guards when adding
mode-6 launch wiring. `git apply --check` passed. Candidate Lean and mode-6 launch
wiring remain unapplied in the checkout. Prior patches and evidence are untouched.

Fresh exact statement/axiom inventory, six-kernel replay, coherent 221-module SDK,
linked codegen and unchanged native/1 MiB Wasm stress remain **UNRUN** on this
candidate. Full core acceptance must run those gates under the corrected runner;
the focused strict check alone cannot close them.

The final launch-admission follow-up also rejects an over-cap recorded child peak
when live sampling missed it and rechecks the supplied resource callback after
exit. Two added real-child controls use synthetic peak/resource observations;
all 45 proof-audit Python tests pass. A successful child exit cannot override a
known resource violation. The watchdog samples process-group RSS; it is not an
OS-enforced hard memory limit. Earlier receipts retain their original runner.
