"""Explicit source contexts for the complete current harness inventory.

Imports come from the compiled official Lean header reporter, never a Python
Lean parser. This module resolves sources; it runs no compiler or test main.
"""
from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
from typing import Callable

from header_binding import module_names


class HarnessPlanError(ValueError):
    pass


EXTRA_ROOTS = {
    'lakeport-app': ('examples/reactive-app', 'examples/core-v0', 'packages/lakeport-core/tooling'),
    'lakeport-app-memo': ('examples/reactive-app-memo', 'packages/lakeport-app/tests',
                         'examples/reactive-app', 'examples/core-v0', 'packages/lakeport-core/tooling'),
    'lakeport-plugin-transport': ('examples/lakeport-chat/src', 'examples/lakeport-chat/shared'),
    'lakeport-web': ('examples/web-host', 'examples/core-v0', 'packages/lakeport-core/tooling'),
}

COUNTER_SOURCE_SHA256 = 'c27833769ad166f125a383a693616cdc04ce63b6263e29a4ef77532afc9e3365'
COUNTER_DELETION_COMMIT = '0838d1385b7e622f14e7a7ec108e91de407901cb'
COUNTER_HISTORICAL_PATH = 'experiments/web-runtime/app/LakeportCounter.lean'


@dataclass(frozen=True)
class Source:
    module: str
    path: Path
    root: Path
    kind: str


def select_harnesses(inventory: dict) -> list[dict]:
    rows = [dict(f, package=p['package']) for p in inventory['packages'] for f in p['files']
            if f['category'] == 'current_test_harness']
    paths = [f['path'] for f in rows]
    if not rows or len(paths) != len(set(paths)):
        raise HarnessPlanError('empty or duplicate current harness selection')
    return sorted(rows, key=lambda f: f['path'])


class Context:
    def __init__(self, repo: Path, harness: dict, libraries: dict[str, dict],
                 tc: Path, aliases: dict[str, Path] | None = None):
        self.repo = repo.resolve()
        self.harness = harness
        self.libraries = libraries
        self.tc = tc
        parent = (self.repo / harness['path']).parent
        self.roots = list(dict.fromkeys([parent, *[self.repo / p for p in EXTRA_ROOTS.get(harness['package'], ())]]))
        self.aliases = aliases or {}

    def resolve(self, module: str) -> Source:
        module_names([module])
        if module in self.libraries:
            f = self.libraries[module]
            kind = 'example_fixture' if f['category'] == 'example_bound_library' else 'library'
            return Source(module, self.repo / f['path'], self.repo / f['src_root'], kind)
        if module in self.aliases:
            p = self.aliases[module]
            return Source(module, p, p.parent, 'aliased_fixture')
        relative = Path(*module.split('.')).with_suffix('.lean')
        matches = {str((root / relative).resolve()): root for root in self.roots if (root / relative).is_file()}
        if len(matches) > 1:
            raise HarnessPlanError(f'ambiguous fixture import {module}: {sorted(matches)}')
        if matches:
            path, root = next(iter(matches.items()))
            return Source(module, Path(path), root, 'fixture')
        stock = (self.tc / 'lib/lean' / relative).with_suffix('.olean')
        if stock.is_file():
            return Source(module, stock, self.tc / 'lib/lean', 'toolchain')
        raise HarnessPlanError(f'unresolved fixture import {module} for {self.harness["path"]}')

    def closure(self, imports: list[str], header: Callable[[Path], dict]) -> tuple[list[Source], list[Source]]:
        """Topologically order fixture sources; keep pinned library/stock leaves separate."""
        state: dict[str, int] = {}
        fixtures: list[Source] = []
        leaves: dict[str, Source] = {}

        def visit(module: str) -> None:
            if state.get(module) == 1:
                raise HarnessPlanError(f'fixture import cycle at {module}')
            if state.get(module) == 2:
                return
            source = self.resolve(module)
            if source.kind in ('library', 'toolchain'):
                leaves[module] = source
                state[module] = 2
                return
            state[module] = 1
            for dependency in header(source.path)['imports']:
                visit(dependency)
            state[module] = 2
            fixtures.append(source)

        for module in imports:
            visit(module)
        return fixtures, list(leaves.values())
