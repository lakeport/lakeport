#!/usr/bin/env python3
"""Validate the independent captured browser fixture, not native colour algorithms."""
import hashlib
import json
from pathlib import Path
import unittest

FIXTURE=Path(__file__).parent/'fixtures/placeholder-reference'


class BrowserReferenceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.reference=json.loads((FIXTURE/'expected-chromium156-srgb.json').read_text())
        cls.rows=cls.reference['rows']
        cls.names=set((FIXTURE/'candidates-4.3.5.txt').read_text().splitlines())
        cls.by_key={(r['tag'],r['candidate']):r for r in cls.rows}

    def test_exact_candidate_tag_coverage_and_integrity(self):
        self.assertEqual(len(self.names),291)
        self.assertEqual(len(self.rows),582)
        self.assertEqual(len(self.by_key),582)
        self.assertEqual(set(self.by_key),{(tag,name) for tag in ('input','textarea') for name in self.names})
        m=json.loads((FIXTURE/'manifest.json').read_text())
        self.assertEqual(hashlib.sha256((FIXTURE/'expected-chromium156-srgb.json').read_bytes()).hexdigest(),m['expectedFileSha256'])
        self.assertEqual(hashlib.sha256((FIXTURE/'candidates-4.3.5.txt').read_bytes()).hexdigest(),m['candidateFileSha256'])

    def test_inheritance_currentcolor_and_alpha_controls(self):
        for tag in ('input','textarea'):
            for name in ('placeholder-current','placeholder-inherit'):
                self.assertEqual(self.by_key[tag,name]['rgba'],[18,52,86,255])
            self.assertEqual(self.by_key[tag,'placeholder-transparent']['rgba'],[0,0,0,0])
            self.assertEqual(self.by_key[tag,'placeholder-black']['rgba'],[0,0,0,255])
            self.assertEqual(self.by_key[tag,'placeholder-white']['rgba'],[255,255,255,255])

    def test_canvas_values_and_input_textarea_agreement(self):
        for row in self.rows:
            self.assertTrue(row['cssColorSupported'])
            self.assertEqual(row['pseudoOpacity'],'1')
            self.assertEqual(row['rgba'],row['effectiveRgba'])
            self.assertEqual(len(row['rgba']),4)
            self.assertTrue(all(isinstance(v,int) and 0<=v<=255 for v in row['rgba']))
        for name in self.names:
            self.assertEqual(self.by_key['input',name]['rgba'],self.by_key['textarea',name]['rgba'])
            self.assertEqual(self.by_key['input',name]['computedColor'],self.by_key['textarea',name]['computedColor'])

    def test_capture_boundary_is_explicit(self):
        self.assertEqual(self.reference['canvasContextAttributes']['colorSpace'],'srgb')
        self.assertEqual(self.reference['canvasContextAttributes']['colorType'],'unorm8')
        self.assertEqual(self.reference['devicePixelRatio'],2)
        self.assertFalse(self.reference['gamut']['p3'])
        self.assertIn('not glyph/native rendered parity',self.reference['scope'])


if __name__=='__main__':
    unittest.main()
