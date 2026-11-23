import tempfile
from pathlib import Path
import unittest

from check_docs_navigation import chapter_paths, inspect_html


class NavigationGateTests(unittest.TestCase):
    def test_real_links_with_native_destinations(self):
        html = '<a href="/docs/a"><span>A</span></a><a href="https://lakeport.dev/docs/b#x">B</a>'
        self.assertTrue(inspect_html(html, ["/docs/a", "/docs/b"])["ok"])

    def test_buttons_and_text_are_not_links(self):
        for html in ['<button data-node="42">A</button>', '<span href="/docs/a">A</span>',
                     '<a onclick="go()">A</a>', '<a href="/docs/a"> </a>']:
            with self.subTest(html=html):
                self.assertFalse(inspect_html(html, ["/docs/a"])["ok"])

    def test_hidden_inert_disabled_or_scripted_links_do_not_satisfy(self):
        for wrapper in ['<div hidden>{}</div>', '<div inert>{}</div>',
                        '<div aria-hidden="true">{}</div>', '<template>{}</template>']:
            self.assertFalse(inspect_html(wrapper.format('<a href="/docs/a">A</a>'), ["/docs/a"])["ok"])
        self.assertFalse(inspect_html('<a href="/docs/a" aria-disabled="true">A</a>', ["/docs/a"])["ok"])
        self.assertFalse(inspect_html('<script>"<a href=\"/docs/a\">A</a>"</script>', ["/docs/a"])["ok"])

    def test_external_and_javascript_urls_cannot_impersonate_chapters(self):
        for href in ['https://other.test/docs/a', '//other.test/docs/a',
                     'javascript:/docs/a', '/docs/aa', '?chapter=/docs/a']:
            self.assertFalse(inspect_html(f'<a href="{href}">A</a>', ["/docs/a"])["ok"])

    def test_accessible_link_names_and_relative_urls(self):
        html = '<a href="a" aria-label="Chapter A"></a><a href="b"><img alt="Chapter B" src="x"></a>'
        self.assertTrue(inspect_html(html, ["/docs/a", "/docs/b"], 'https://lakeport.dev/docs/')["ok"])

    def test_base_and_first_duplicate_attribute_match_browser_resolution(self):
        self.assertFalse(inspect_html('<base href="https://other.test/"><a href="/docs/a">A</a>', ['/docs/a'])["ok"])
        self.assertFalse(inspect_html('<a href="/wrong" href="/docs/a">A</a>', ['/docs/a'])["ok"])
        self.assertTrue(inspect_html('<base href="/docs/"><a href="a">A</a>', ['/docs/a'])["ok"])

    def test_catalog_is_required_and_duplicate_slugs_refused(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            with self.assertRaises(ValueError):
                chapter_paths(directory)
            (directory / '01-a.mdx').write_text('A')
            self.assertEqual(chapter_paths(directory), ['/docs/a'])
            (directory / '02-a.mdx').write_text('duplicate')
            with self.assertRaises(ValueError):
                chapter_paths(directory)


if __name__ == '__main__':
    unittest.main()
