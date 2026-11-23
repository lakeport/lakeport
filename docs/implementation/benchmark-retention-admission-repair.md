# Benchmark retention evidence admission repair

Two controlled pre-fix tests reproduced false benchmark admission: a retained
selection with negative offsets was accepted, and the composition scenario was
accepted without its committed input value. The before log is preserved as
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/benchmark-caret-admission-before.log`.

Retention admission now requires nonnegative safe-integer ordered selection
bounds and a valid direction. Ordinary edits must preserve direction as well as
range. The composition scenario must report the shared expected committed text
and keep its caret within the committed string's UTF-16 code-unit length.
Lifecycle scenarios also require every mandatory retention assertion, so setting
`selectionRetained=false` cannot bypass that evidence check. The runner consumes
the same committed-text constant and checks its recorded caret bounds.

All twenty benchmark validator fixture tests pass, including missing/wrong
committed text, out-of-bounds/fractional carets, negative/unsafe offsets, changed
or invalid direction and false lifecycle retention assertions. No browser,
compiler, native host or new timing run was launched. The updated runner's live
browser path remains unrun after this small harness change.

Read-only validation of the retained historical two-sample real web HMR smoke
still returns `ok=true` with its manual-receipt/runtime-drift warnings. Its
composition record includes the expected committed text and valid caret. The
same artifact with `--require-final` still fails for manual provenance, runtime
asset drift and fewer than 100 samples per edit class. Neither those old bytes
nor their source identity was modified or relabeled. The two new validation
reports and the passing test log are retained beside the before log.

This repairs admission of contradictory records; it does not authenticate JSON
records or prove browser behavior. The [web re-acceptance](web-wasm-browser-hmr-reacceptance.md)
remains a historical bounded smoke result, not a final statistical benchmark.
