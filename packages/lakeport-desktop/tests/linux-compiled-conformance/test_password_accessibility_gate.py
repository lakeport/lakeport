#!/usr/bin/env python3
"""Exercise the production confidentiality gate without GTK, X11 or a live bus."""
import ast
from pathlib import Path
from types import SimpleNamespace
import unittest

DRIVER = Path(__file__).with_name('drive_linux_gtk_e2e.py')
module = ast.parse(DRIVER.read_text())
function = next(n for n in module.body if isinstance(n, ast.FunctionDef)
                and n.name == 'require_redacted_password_accessibility')
namespace = {'Atspi': SimpleNamespace(Text=SimpleNamespace(get_text=lambda node, start, end: node.read(start, end)))}
exec(compile(ast.Module(body=[function], type_ignores=[]), str(DRIVER), 'exec'), namespace)
require_redacted = namespace[function.name]


class Node:
    def __init__(self, text='•••••••', name='Passcode', description='', interface=True, fail=False):
        self.text, self.name, self.description, self.interface, self.fail = text, name, description, interface, fail
        self.queried = False

    def get_name(self): return self.name
    def get_description(self): return self.description
    def get_text_iface(self): return self if self.interface else None

    def read(self, start, end):
        self.queried = True
        assert (start, end) == (0, -1)
        if self.fail: raise RuntimeError('AT-SPI unavailable')
        return self.text


class PasswordGateTests(unittest.TestCase):
    def test_masked_and_absent_text_interface(self):
        node = Node()
        self.assertTrue(require_redacted(node, 'Secr3t!')['text_interface_exposed'])
        self.assertTrue(node.queried)
        self.assertFalse(require_redacted(Node(interface=False), 'Secr3t!')['text_interface_exposed'])

    def test_plaintext_in_any_exposed_field_is_rejected(self):
        for kwargs in [{'text':'Secr3t!'}, {'name':'Passcode Secr3t!'}, {'description':'Secr3t!'}, {'text':'prefix Secr3t! suffix'}]:
            with self.subTest(kwargs=kwargs), self.assertRaisesRegex(AssertionError, 'plaintext exposed'):
                require_redacted(Node(**kwargs), 'Secr3t!')
        with self.assertRaises(AssertionError): require_redacted(Node(text='秘密'), '秘密')

    def test_failed_or_unknown_text_read_does_not_pass(self):
        with self.assertRaises(RuntimeError): require_redacted(Node(fail=True), 'Secr3t!')
        with self.assertRaises(AssertionError): require_redacted(Node(text=None), 'Secr3t!')


def _load_deep_gates():
    fns = {
        n.name: n
        for n in module.body
        if isinstance(n, ast.FunctionDef)
        and n.name in (
            'require_redacted_password_accessibility',
            'require_deep_redacted_password_accessibility',
            'require_redacted_text_changed_events',
        )
    }
    mock_atspi = SimpleNamespace(
        Text=SimpleNamespace(
            get_text=lambda node, start, end: node.get_text(start, end),
            get_character_count=lambda node: node.get_character_count(),
            get_character_at_offset=lambda node, idx: node.get_character_at_offset(idx),
            get_string_at_offset=lambda node, off, gran: node.get_string_at_offset(off, gran),
            get_caret_offset=lambda node: node.get_caret_offset(),
            get_n_selections=lambda node: node.get_n_selections(),
            get_selection=lambda node, num: node.get_selection(num),
            get_default_attributes=lambda node: node.get_default_attributes(),
            get_text_attributes=lambda node, off: node.get_text_attributes(off),
            get_attribute_run=lambda node, off, inc: node.get_attribute_run(off, inc),
            get_text_attribute_value=lambda node, off, name: node.get_text_attribute_value(off, name),
        ),
        TextGranularity=SimpleNamespace(
            CHAR='CHAR', WORD='WORD', SENTENCE='SENTENCE', LINE='LINE', PARAGRAPH='PARAGRAPH'
        ),
        Component=SimpleNamespace(
            get_accessible_at_point=lambda comp, x, y, ctype: comp.get_accessible_at_point(x, y, ctype),
        ),
        CoordType=SimpleNamespace(WINDOW='WINDOW'),
    )
    ns = {'Atspi': mock_atspi}
    for name in (
        'require_redacted_password_accessibility',
        'require_deep_redacted_password_accessibility',
        'require_redacted_text_changed_events',
    ):
        exec(compile(ast.Module(body=[fns[name]], type_ignores=[]), str(DRIVER), 'exec'), ns)
    return (
        ns['require_deep_redacted_password_accessibility'],
        ns['require_redacted_text_changed_events'],
    )


require_deep_redacted, require_redacted_events = _load_deep_gates()


class DeepNode:
    def __init__(
        self,
        text='•••••••',
        name='Passcode',
        description='',
        child_count=0,
        editable_iface=None,
        caret=7,
        selection=None,
        subrange_override=None,
        char_override=None,
        gran_override=None,
        def_attrs=None,
        run_attrs=None,
        component_hit=None,
        fail_on=None,
    ):
        self.text = text
        self.name = name
        self.description = description
        self.child_count = child_count
        self.editable_iface = editable_iface
        self.caret = caret
        self.selection = selection
        self.subrange_override = subrange_override
        self.char_override = char_override
        self.gran_override = gran_override
        self.def_attrs = {} if def_attrs is None else def_attrs
        self.run_attrs = {} if run_attrs is None else run_attrs
        self.component_hit = component_hit
        self.fail_on = fail_on

    def _maybe_fail(self, op):
        if self.fail_on == op:
            raise RuntimeError(f'AT-SPI failure on {op}')

    def get_name(self): return self.name
    def get_description(self): return self.description
    def get_child_count(self): return self.child_count
    def get_editable_text_iface(self): return self.editable_iface
    def get_text_iface(self): return self
    def get_component_iface(self): return self

    def get_character_count(self):
        self._maybe_fail('count')
        return len(self.text)

    def get_text(self, start, end):
        self._maybe_fail('text')
        if end == -1:
            return self.text
        if self.subrange_override is not None:
            return self.subrange_override
        return self.text[start:end]

    def get_character_at_offset(self, idx):
        self._maybe_fail('char')
        if self.char_override is not None and idx == 0:
            return ord(self.char_override)
        return ord(self.text[idx])

    def get_string_at_offset(self, off, gran):
        self._maybe_fail('string_at')
        if self.gran_override is not None and gran == self.gran_override[0]:
            return self.gran_override[1]
        if gran == 'CHAR':
            return SimpleNamespace(content=self.text[off:off + 1], start_offset=off, end_offset=off + 1)
        return SimpleNamespace(content=self.text, start_offset=0, end_offset=len(self.text))

    def get_caret_offset(self):
        self._maybe_fail('caret')
        return self.caret

    def get_n_selections(self):
        return 1 if self.selection is not None else 0

    def get_selection(self, num):
        assert num == 0 and self.selection is not None
        return SimpleNamespace(start_offset=self.selection[0], end_offset=self.selection[1])

    def get_default_attributes(self):
        self._maybe_fail('attrs')
        return self.def_attrs

    def get_text_attributes(self, off):
        return (self.run_attrs, 0, len(self.text))

    def get_attribute_run(self, off, inc):
        return (self.run_attrs, 0, len(self.text))

    def get_text_attribute_value(self, off, name):
        return ''

    def get_extents(self, ctype):
        return SimpleNamespace(x=10, y=20, width=200, height=30)

    def get_accessible_at_point(self, x, y, ctype):
        return self.component_hit


class DeepPasswordGateTests(unittest.TestCase):
    def test_deep_masked_ascii_and_unicode_pass(self):
        res = require_deep_redacted(DeepNode(text='•••••••', caret=7, selection=(0, 7)), 'Secr3t!', expected_len=7)
        self.assertEqual(res['char_count'], 7)
        self.assertEqual(res['selection'], [0, 7])
        self.assertFalse(res['editable_text_exposed'])
        self.assertEqual(res['child_count'], 0)
        self.assertTrue(res['attrs_checked'])
        self.assertTrue(res['component_hit_checked'])
        self.assertEqual(len(res['granularities_checked']), 5)

        # Multi-byte Unicode secret ("é秘密🔐!" = 5 Unicode chars) masked as 5 bullets
        res_u = require_deep_redacted(DeepNode(text='•••••', caret=5), 'é秘密🔐!', expected_len=5)
        self.assertEqual(res_u['char_count'], 5)

    def test_deep_rejects_child_editable_subrange_char_granularity_attr_and_component_escapes(self):
        with self.assertRaisesRegex(AssertionError, 'child accessibles'):
            require_deep_redacted(DeepNode(child_count=1), 'Secr3t!')
        with self.assertRaisesRegex(AssertionError, 'EditableText'):
            require_deep_redacted(DeepNode(editable_iface=object()), 'Secr3t!')
        with self.assertRaisesRegex(AssertionError, 'subrange'):
            require_deep_redacted(DeepNode(subrange_override='Sec'), 'Secr3t!')
        with self.assertRaisesRegex(AssertionError, 'GetCharacterAtOffset'):
            require_deep_redacted(DeepNode(char_override='S'), 'Secr3t!')
        with self.assertRaisesRegex(AssertionError, 'GetStringAtOffset'):
            require_deep_redacted(
                DeepNode(gran_override=('WORD', SimpleNamespace(content='•••', start_offset=0, end_offset=3))),
                'Sec r3t',
            )
        with self.assertRaisesRegex(AssertionError, 'text attributes'):
            require_deep_redacted(DeepNode(def_attrs={'leak': 'Secr3t!'}), 'Secr3t!')
        with self.assertRaisesRegex(AssertionError, 'plaintext exposed'):
            require_deep_redacted(DeepNode(component_hit=DeepNode(text='Secr3t!')), 'Secr3t!')
        with self.assertRaisesRegex(AssertionError, 'EditableText'):
            require_deep_redacted(DeepNode(component_hit=DeepNode(editable_iface=object())), 'Secr3t!')
        with self.assertRaises(RuntimeError):
            require_deep_redacted(DeepNode(fail_on='attrs'), 'Secr3t!')

    def test_text_changed_event_payloads(self):
        good = [
            {'type': 'object:text-changed:insert', 'detail1': 0, 'detail2': 1, 'any_data': '•'},
            {'type': 'object:text-changed:insert', 'detail1': 1, 'detail2': 6, 'any_data': '••••••'},
            {'type': 'object:text-changed:delete', 'detail1': 6, 'detail2': 1, 'any_data': '•'},
        ]
        summary = require_redacted_events(good, 'Secr3t!', require_insert=True, require_delete=True)
        self.assertEqual(summary, {'total_events': 3, 'insert_events': 2, 'delete_events': 1})

        for bad_payload in ['Secr3t!', 'S', '••r••', 'é']:
            ev = [{'type': 'object:text-changed:insert', 'detail1': 0, 'detail2': len(bad_payload), 'any_data': bad_payload}]
            with self.subTest(bad_payload=bad_payload), self.assertRaises(AssertionError):
                require_redacted_events(ev, ['Secr3t!', 'é秘密🔐!'])

        for missing_payload in [None, '', '•']:
            ev = [{'type': 'object:text-changed:insert', 'detail1': 0, 'detail2': 3, 'any_data': missing_payload}]
            with self.subTest(missing_payload=missing_payload), self.assertRaisesRegex(AssertionError, 'unverifiable payload'):
                require_redacted_events(ev, 'Secr3t!')

        with self.assertRaisesRegex(AssertionError, 'insert'):
            require_redacted_events([], 'Secr3t!', require_insert=True)
        with self.assertRaisesRegex(AssertionError, 'delete'):
            require_redacted_events(
                [{'type': 'object:text-changed:insert', 'detail1': 0, 'detail2': 1, 'any_data': '•'}],
                'Secr3t!',
                require_insert=True,
                require_delete=True,
            )

    def test_runner_script_log_and_source_manifest_hygiene(self):
        # Lightweight runner-script check only (not C/GTK/AT-SPI runtime proof).
        runner = Path(__file__).resolve().parents[2] / 'linux' / 'tests' / 'run_password_accessibility_tests.sh'
        text = runner.read_text()
        self.assertIn('test_password_accessibility_gate.py" 2>&1', text)
        self.assertIn('"$L/host/host_frame_pipeline.inc"', text)
        self.assertIn('"$L/dev_hmr.inc"', text)


if __name__ == '__main__': unittest.main()
