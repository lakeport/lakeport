#!/usr/bin/env python3
"""Checks that the audit preserves source locations and never promotes static evidence."""
import sys
sys.dont_write_bytecode = True
from pathlib import Path
import unittest
import native_css_consumption_audit as audit


class AuditTests(unittest.TestCase):
    def test_nested_escaped_delimiters_and_locations(self):
        css = r'''/* header */
.a { color: red; &:hover { content: "semi; brace} quote\""; }
  @media (hover: hover) { padding: calc(2 * var(--x)); }
}
'''
        ds = audit.css_declarations(css, Path('fixture.css'))
        self.assertEqual([(x['property'], x['source']['line']) for x in ds],
                         [('color', 2), ('content', 2), ('padding', 3)])
        self.assertEqual(ds[1]['contexts'], ['.a', '&:hover'])
        self.assertEqual(ds[2]['contexts'], ['.a', '@media (hover: hover)'])
        self.assertEqual(ds[1]['value'], r'''"semi; brace} quote\""''')

    def test_truncated_source_not_claimed_complete(self):
        with self.assertRaises(ValueError):
            audit.css_declarations('.a { color: red;', Path('broken.css'))

    def test_prefixed_ignored_and_registered_values_distinct(self):
        sources = audit.Sources()
        for target in ('android', 'ios', 'macos'):
            ignored = audit.property_status(sources, target, '-webkit-backdrop-filter')
            candidate = audit.property_status(sources, target, '-webkit-line-clamp')
            missing = audit.property_status(sources, target, 'mask-image')
            self.assertEqual(ignored['status'], 'explicitly_without_native_effect')
            self.assertEqual(candidate['status'], 'candidate_consumer_static_only')
            self.assertEqual(missing['status'], 'absent_from_native_property_registry')
            self.assertNotIn('supported', (candidate['status'], candidate['valueStatus']))

    def test_windows_motion_reader_does_not_transfer_to_linux(self):
        sources = audit.Sources()
        self.assertEqual(audit.property_status(sources, 'windows', 'transition-property')['status'], 'candidate_consumer_static_only')
        self.assertEqual(audit.property_status(sources, 'linux', 'transition-property')['status'], 'no_consumer_found_in_shared_c_style_source')


if __name__ == '__main__':
    unittest.main()
