"""Emit every frozen browser case as ordinary CSS plus its native class map.

This prepares compiler inputs, not expected pixels or a native rendering pass.
Usage: python3 generate_native_fixture.py cases.json output-directory
"""
import json
from pathlib import Path
import sys

cases_file, output = map(Path, sys.argv[1:])
fixture = json.loads(cases_file.read_text())
output.mkdir(parents=True, exist_ok=True)
lines = ['/* Derived without exclusions from frozen browser cases. */']
mapping = []
for index, case in enumerate(fixture['cases']):
    selector = '.gradient-reference-' + str(index)
    declarations = [
        'width:' + str(case['width']) + 'px',
        'height:' + str(case['height']) + 'px',
        'color:' + case['ownerColor'],
        'background-color:' + case['background'],
        'background-image:' + case['gradient'],
        *[name + ':' + value for name, value in case['variables'].items()],
    ]
    lines.append(selector + ' {' + ';'.join(declarations) + ';}')
    for enhancement in case.get('enhancements', []):
        values = ';'.join(name + ':' + value for name, value in enhancement['variables'].items())
        lines.append('@supports ' + enhancement['condition'] + ' {' + selector + ' {' + values + ';}}')
    mapping.append({'id': case['id'], 'class': selector[1:]})
(output / 'cases.css').write_text('\n'.join(lines) + '\n')
(output / 'case-map.json').write_text(json.dumps(mapping, indent=2) + '\n')
