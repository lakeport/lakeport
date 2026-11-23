# Site semantic navigation gate

The saved public `/docs` response from 22 November 2026 contains 43 buttons and
zero anchors. Its SHA-256 is
`0bd0c50d84d9ff8de7c4de6496dacef4c993595b9c3a2c0da201fd1699efedc3`.
The new [static navigation checker](../../site/tools/check_docs_navigation.py)
rejects that response: all 15 chapter destinations lack a named native link.
This is historical saved HTML, not a new observation of the live deployment.

Run the gate against a newly generated docs-index HTML before site acceptance:

```sh
python3 site/tools/check_docs_navigation.py /absolute/path/to/docs/index.html
python3 -m unittest discover -s site/tools -p test_docs_navigation.py -v
```

Expected chapters come from the checked-out `site/content/docs/*.mdx` filenames.
The checker requires same-origin named anchors, resolves relative URLs and the
first base URL, and excludes explicitly hidden, inert, disabled and template
links. Seven fixture groups challenge buttons masquerading as links, unnamed
anchors, external/script URLs, hidden content, image/ARIA names, base resolution,
duplicate attributes and missing/duplicate chapter catalogs. They pass.

This gate covers static chapter discovery only. It does not prove CSS visibility,
HTML validity, route availability, focus behavior, modifier-click handling,
hydration, browser history, crawl indexing or screen-reader usability. Those
require compiled site output and browser acceptance.

The source defect is application-owned: [DocsView](../../site/src/DocsView.lp)
and [Components](../../site/src/Components.lp) use buttons for route destinations;
the [MDX renderer](../../site/packages/lakeport-mdx/src/LakeportMdx/Render.lp)
uses buttons for internal links and spans for external links. The existing
[DOM renderer](../../packages/lakeport-cli/web-runtime/dom-renderer.mjs) already
has typed link handling that retains native modified-click behavior and routes
eligible ordinary clicks. A later site repair should use real anchors, retain
buttons for actions, and verify SSG navigation both before and after hydration.
No production site source, branding asset or deployment changed in this gate.
