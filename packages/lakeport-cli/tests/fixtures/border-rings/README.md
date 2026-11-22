# Independent solid border-ring paint references

Twelve cases use the frozen shadow capture/sampling helpers with transparent
zero-blur shadows, 57 probes each and fixed absolute RGBA tolerance1. They cover
nonuniform widths, asymmetric/overlapping radii, fractional dimensions/origins,
translucent composition, absent sides and borders exceeding authored dimensions.
Every probe is required; no exceptions or tolerance changes apply.

Use `../box-shadows/capture.js` with this `cases.json`, `frameColumns:1`, two-case
batches and an actual640×480 browser viewport at DPR2. Sample original1280×960
PNGs with `../box-shadows/sample_reference.py`. Preserve actual DPR; resized
images cannot establish references. DPR1 remains a separate unverified target.

The native generator passes captured **used** border-box dimensions to the
production paint helpers and preserves fractional device phase. In particular,
opposing borders can expand a border-box beyond its authored CSS dimensions.
These are isolated paint callbacks; feeding their independently recorded used
geometry is not a native layout-conformance pass.

Run the Linux callback matrix with:

```sh
LAKEPORT_SHADOW_FIXTURE=packages/lakeport-cli/tests/fixtures/border-rings/cases.json \
LAKEPORT_SHADOW_TASK=/home/ubuntu/.cache/lakeport/tasks/css-border-rings/run \
bash packages/lakeport-desktop/linux/tests/run_shadow_cairo_tests.sh \
/home/ubuntu/.cache/lakeport/tasks/css-border-rings/browser-dpr2
```

The source matrix was frozen and actual browser pixels captured before the
single-fill border change. Current strict results remain failed at two corner
probes per backend; see implementation evidence rather than treating the
existence of these tests as a pass.
