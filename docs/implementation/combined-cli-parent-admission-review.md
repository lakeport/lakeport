# Combined CLI parent admission review

The candidate `9ce1362e` is **not approved for promotion**. Its observed CLI
receipt independently verifies with exact input-closure reuse and matching
runtime assets: binary `1272e0a910b1f67751c0769b4a4fc4cc516bf462a6590712555372f320ffabf9`,
receipt `fc049f3a3e79f81bd3b1ea91f96f923055e7c7d3de2cd4df71e3a1296eaf7477`.
That validates build binding, not all optimizer behavior.

## Boundary classification does not establish production refusal

In the candidate's `initializer_cache_fixtures.py:1228`, the category
`documented_soundness_boundary` causes the Python harness to set
`optimization_admitted = False` directly, then link and run the same unpruned
reference again. No executed production eligibility/refusal decision supplies
that field. The candidate's `computeTreeshakePlanStrict` only wraps graph
integrity and C-identifier validation. Its planner deliberately excludes
initializer references from object-liveness BFS and can emit no-op stubs.

Retained actual synthetic-C/extracted-AWK results confirm both divergences:

- Scenario 02: unpruned stdout is `TRACE:boundary:side_effect_only_init`,
  pruned stdout is empty; both exit 0.
- Scenario 07: unpruned stdout is `TRACE:ffi:hook_ran` followed by `HOOK:1`,
  pruned stdout is `HOOK:0`; both exit 0.

The retained differential receipt SHA-256 is
`2d356deeb6936b498b4012f881268957c567fc7e11e00c4965daae24c0723bea`.
The parent copied these raw result rows and source hashes to
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/combined-cli-parent-review/boundary-admission-controls.json`.
Historical author receipts are untouched. These are actual synthetic C/AWK
traces, not a new Lean-planner execution or a demonstration that the sampled
counter application fails.

## Source-order claim remains unsupported

The report claims source/archive order preservation. In the candidate,
`topoSortInitTargets` sorts targets with `dedupSortedStrs` and explicitly breaks
independent sibling ties with `strCodepointLt`. Edges are also collected from
sorted undefined symbols. Dependency-order fixtures 08 and 09 do not establish
source order between independent siblings. Symbol tables alone do not encode
that call order.

Before promotion, supported observable initializer effects, failure propagation
and order must match the reference, or the actual production path must reject
unsupported rewrites and use the reference. A test-category label or operator
opt-out does not prove automatic refusal. The [independent initializer review](initializer-cache-independent-review.md)
remains the challenge list. Other observed setup, recovery, cache tamper and
counter-application results retain their narrower scopes and merit separate
review; these findings do not erase them.
