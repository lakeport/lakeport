# Proof-audit header source-binding review

Source review at `24ccfd1f` confirms an open dependency-discovery gate in the
independent proof-audit harness. This is separate from the CLI's repaired
official Lean header parser.

`tools/proof-audit/inventory.py:parse_header_imports_and_module` scans lines.
Four direct Python controls show that it omits `import` followed by a newline
and its module, omits newline-separated `public import`, omits `«DepA»`, and
inventories `def` and `fake` as imports in `import DepA def fake := 1`.
The controls are retained at
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/proof-audit-header-scanner-controls.json`.
These are observed scanner outputs; this review ran no Lean compiler and does
not claim a newly executed valid-Lean differential suite.

`audit.py:compile_module` uses those imports for dependency compilation and its
cache key's `dep_olean_sha256`. `_collect_transitive_sources` traverses the same
inventory. `inspect_module.lean` loads with `loadExts := false` and reports
declarations and axiom closures, but does not return compiled import metadata
for comparison with the source inventory. Thus the current source-binding path
has no independent check that the scanner found every repository import.

A fresh isolated cache may fail compilation on a missed import. An existing
cache can contain additional oleans; whether that permits a stale dependency to
be admitted needs a bounded compiled reproduction. No accepted historical
receipt is declared unsound by these Python controls, and no receipt is rewritten.

The next harness wave should use Lean's official header parser for scheduling
and cache identity, then compare actual compiled repository imports with the
source-verified dependency closure before issuing a receipt. Merely appending
current source hashes for extra imports would not establish that their cached
oleans were compiled from those sources. Refuse missing or unverified dependency
bindings, test stale-cache cold/warm cases, and retain exact source/artifact
identities. Parser, inspector, kernel and runtime acceptance remain separate.

No Lean/C source was changed or compiled for this review. The active combined
CLI compiler wave and all historical proof exports remain untouched.
