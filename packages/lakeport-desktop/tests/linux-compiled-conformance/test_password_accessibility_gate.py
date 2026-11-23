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


if __name__ == '__main__': unittest.main()
