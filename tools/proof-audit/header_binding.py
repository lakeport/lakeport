"""Pure JSON/metadata admission for official-header and compiled-import bindings.

No Lean parser is implemented in Python. `audit.py` invokes the compiled Lean
4.35.0 `inspect_module --headers` (`Lean.Parser.parseHeader`) and declaration
inspector (`ModuleData.isModule` / `ModuleData.imports`) and passes their output
through these fail-closed admission checks.
"""
from __future__ import annotations

import json
from typing import Any


class HeaderBindingError(ValueError):
    pass


def _unique_object(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    result = {}
    for key, value in pairs:
        if key in result:
            raise HeaderBindingError(f"duplicate header JSON key: {key}")
        result[key] = value
    return result


def module_names(value: Any) -> list[str]:
    if not isinstance(value, list) or any(not isinstance(v, str) or not v or
            any(c in v for c in ('\0', '/', '\\')) or any(not part for part in v.split('.')) for v in value):
        raise HeaderBindingError("invalid import module names")
    return list(dict.fromkeys(value))


def admit_headers(text: str, expected_paths: set[str]) -> dict[str, dict[str, Any]]:
    value = json.loads(text, object_pairs_hook=_unique_object)
    if not isinstance(value, dict) or set(value) != {'schema', 'headers'} or value['schema'] != 'lakeport.proof-audit.headers/1':
        raise HeaderBindingError("invalid official header envelope")
    if not isinstance(value['headers'], list):
        raise HeaderBindingError("invalid official header rows")
    admitted = {}
    for row in value['headers']:
        if not isinstance(row, dict) or set(row) != {'path', 'is_split_module', 'imports'}:
            raise HeaderBindingError("invalid official header row")
        path = row['path']
        if not isinstance(path, str) or path not in expected_paths or path in admitted:
            raise HeaderBindingError("unexpected or duplicate header path")
        if type(row['is_split_module']) is not bool:
            raise HeaderBindingError("invalid module-system flag")
        admitted[path] = {**row, 'imports': module_names(row['imports'])}
    if set(admitted) != expected_paths:
        raise HeaderBindingError("missing official header rows")
    return admitted


def check_compiled_imports(module: str, data: dict[str, Any], info: dict[str, Any], known_repo_modules: set[str]) -> None:
    if type(data.get('is_split_module')) is not bool or data['is_split_module'] != info['is_split_module']:
        raise HeaderBindingError(f"compiled module-system flag mismatch: {module}")
    actual = set(module_names(data.get('imports'))) & known_repo_modules
    declared = set(module_names(info['imports'])) & known_repo_modules
    if actual != declared:
        raise HeaderBindingError(f"compiled repository imports mismatch for {module}: unexpected={sorted(actual-declared)}, missing={sorted(declared-actual)}")


def admit_inspected_modules(text: str, expected: set[str], mod_info: dict[str, dict[str, Any]]) -> dict[str, dict[str, Any]]:
    data = json.loads(text, object_pairs_hook=_unique_object)
    if not isinstance(data, dict) or set(data) != expected:
        raise HeaderBindingError("missing or unexpected inspected modules")
    for module, row in data.items():
        if not isinstance(row, dict):
            raise HeaderBindingError("invalid compiled inspection row")
        check_compiled_imports(module, row, mod_info[module], set(mod_info))
    return data
