#!/usr/bin/env python3
"""Independent browser-reference checks for IACVT and registered placeholder data."""
import hashlib
import json
from pathlib import Path
import unittest
P=Path(__file__).parent/'fixtures/placeholder-edges'


class EdgeReferenceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.edge=json.loads((P/'edge-expected-chromium156-srgb.json').read_text())
        cls.native=json.loads((P/'native-expected-chromium156-srgb.json').read_text())
        cls.rows={(r['tag'],r['name']):r for r in cls.edge['rows']}
        cls.native_rows={r['name']:r for r in cls.native['rows']}

    def test_source_and_expected_bytes(self):
        manifest=json.loads((P/'manifest.json').read_text())
        for name,expected in manifest['files'].items():
            self.assertEqual(hashlib.sha256((P/name).read_bytes()).hexdigest(),expected,name)
        self.assertEqual(len(self.rows),22)
        self.assertEqual(len(self.native_rows),6)

    def test_computed_invalid_winner_inherits_without_reviving_blue_or_ua(self):
        for tag in ('input','textarea'):
            for name in ('inherit','current','missing','wrong','prior-missing','prior-wrong','wrong-fallback'):
                self.assertEqual(self.rows[tag,name]['rgba'],[18,52,86,255],(tag,name))
            for name in ('absent','literal-only'):
                self.assertEqual(self.rows[tag,name]['rgba'],[117,117,117,255])
            for name in ('prior-literal','missing-fallback'):
                self.assertEqual(self.rows[tag,name]['rgba'],[0,0,255,255])

    def test_registered_noninheritance_and_focus_winner(self):
        n=self.native_rows
        self.assertEqual(n['hint-inline-noninheriting']['ownerHint'],'red')
        self.assertEqual(n['hint-inline-noninheriting']['pseudoHint'],'oklch(0.7 0.15 180)')
        self.assertEqual(n['hint-inline-noninheriting']['rgba'],n['hint-unfocused']['rgba'])
        self.assertEqual(n['hint-inline-focused']['rgba'],n['hint-focused']['rgba'])
        self.assertNotEqual(n['hint-focused']['rgba'],n['hint-unfocused']['rgba'])
        self.assertTrue(n['hint-focused']['focused'])

    def test_actual_fixture_alpha_typography_and_scope(self):
        n=self.native_rows
        self.assertEqual(n['hint-unfocused']['effectiveRgba'],[0,188,162,191])
        self.assertEqual(n['hint-focused']['effectiveRgba'],[140,83,162,191])
        self.assertEqual(n['plain-input']['effectiveRgba'],[43,127,255,191])
        self.assertEqual(n['textarea']['effectiveRgba'],[171,205,239,128])
        self.assertEqual((n['hint-unfocused']['fontWeight'],n['hint-unfocused']['fontStyle'],n['hint-unfocused']['letterSpacing']),('600','italic','1px'))
        self.assertFalse(self.native['printMedia'])
        self.assertEqual(self.native['canvas']['colorSpace'],'srgb')
        self.assertIn('not glyph/native painter parity',self.native['scope'])


if __name__=='__main__':unittest.main()
