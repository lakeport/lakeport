#!/usr/bin/env python3
"""Remove COFF export directives from a PRIVATE static runtime archive copy.

Keep member/file lengths, symbol tables, code/data/relocations and every other
linker directive byte-identical. This suppresses allocator dllexport directives
without rewriting Lean or changing the installed toolchain. Unknown framing or
export syntax fails closed. The resulting DLL's actual export table is audited.
"""
import hashlib
import json
from pathlib import Path
import re
import struct
import sys

source, target, manifest_path = map(Path, sys.argv[1:])
manifest = json.loads(manifest_path.read_text())
original = source.read_bytes()
source_sha = hashlib.sha256(original).hexdigest()
assert source_sha == manifest['toolchain_archive_sha256']['LIBLEANRT'], 'runtime archive differs from validated toolchain'
assert original.startswith(b'!<arch>\n'), 'expected ordinary ar archive'
output = bytearray(original)
position = 8
changed = []
allowed = []
while position < len(original):
    assert position + 60 <= len(original), 'truncated ar header'
    header = original[position:position+60]
    assert header[58:60] == b'`\n', 'invalid ar header'
    size = int(header[48:58].strip())
    start = position + 60
    end = start + size
    assert end <= len(original), 'truncated ar member'
    obj = original[start:end]
    # Standard AMD64 COFF objects. Archive maps/long names/import records have
    # other magic and are retained without interpretation.
    if len(obj) >= 20 and struct.unpack_from('<H', obj)[0] == 0x8664:
        count = struct.unpack_from('<H', obj, 2)[0]
        optional = struct.unpack_from('<H', obj, 16)[0]
        table = 20 + optional
        assert count and table + count*40 <= len(obj), 'invalid COFF section table'
        for index in range(count):
            offset = table + index*40
            if obj[offset:offset+8] != b'.drectve':
                continue
            length, pointer = struct.unpack_from('<II', obj, offset+16)
            assert pointer + length <= len(obj), 'invalid directive span'
            raw = obj[pointer:pointer+length]
            matches = list(re.finditer(rb'(?i)(?<!\S)[/-]export:(?:"[^"\x00]*"|[^\s\x00]+)', raw))
            patched = bytearray(raw)
            for match in matches:
                a, b = match.span()
                patched[a:b] = b' '*(b-a)
                allowed.append((start+pointer+a, start+pointer+b))
            assert b'export:' not in bytes(patched).lower(), 'unrecognized COFF export syntax'
            if matches:
                output[start+pointer:start+pointer+length] = patched
                changed.append({'member_header': header[:16].decode('ascii').strip(),
                                'member_offset': start, 'section_offset': pointer,
                                'removed': [m.group().decode('ascii') for m in matches]})
    position = end + (size & 1)
assert position == len(original), 'trailing archive bytes'
assert changed, 'no allocator exports found; inspect changed toolchain rather than silently assuming isolation'
assert len(output) == len(original)
# Every changed byte must lie within an export token; all other directives,
# archive metadata, symbols, sections and relocations remain exactly unchanged.
cursor = 0
for a, b in sorted(allowed):
    assert original[cursor:a] == output[cursor:a]
    cursor = b
assert original[cursor:] == output[cursor:]
assert not target.exists(), 'never overwrite an existing archive copy'
target.write_bytes(output)
receipt = {'schema': 'lakeport.windows-private-module-archive/1', 'source': str(source),
           'source_sha256': source_sha, 'output': str(target), 'output_sha256': hashlib.sha256(output).hexdigest(),
           'bytes': len(output), 'removed_exports': sum(len(m['removed']) for m in changed),
           'rewrite': 'COFF export tokens replaced by same-length spaces; all other bytes identical', 'members': changed}
target.with_suffix('.receipt.json').write_text(json.dumps(receipt, indent=2)+'\n')
print('Private module archive: removed', receipt['removed_exports'], 'exports; other bytes unchanged')
