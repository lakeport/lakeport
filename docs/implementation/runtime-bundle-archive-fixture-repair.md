# Runtime bundle archive fixture repair

The combined CLI wave reported that `test_runtime_bundle_packager.py` could not
construct its full closure mutation fixtures: `make_ar` placed every name in the
16-byte ar header field, so module names longer than fifteen bytes tripped its
60-byte header assertion before the production inspector ran.

The helper now emits GNU `//` long-name tables and byte-offset references for
long, Unicode or edge-space names, preserving duplicate members and alignment.
It rejects names containing path separators, line breaks or NUL rather than
constructing ambiguous fixtures. Production packager and CLI sources are
unchanged.

Six lightweight unittest groups pass: long/Unicode/duplicate member roundtrip
through the actual production archive inspector extracted from `package-cli.sh`,
invalid fixture names, exact closure membership rejection, owned process timeout
cleanup, canonicalizer refusal and direct/symlink shared-memory path refusal.
No Lean, C, Emscripten, native host, real Wasm or full SDK packaging command ran.

```bash
PYTHONPATH=packages/lakeport-cli/tests python3 -B -m unittest -v \
  test_runtime_bundle_packager.ArchiveFixtureTests \
  test_runtime_bundle_packager.RuntimeBundlePackagerTests.test_exact_closure_membership_without_sdk_or_compilers \
  test_runtime_bundle_packager.RuntimeBundlePackagerTests.test_timeout_stops_owned_child_group_and_propagates_error \
  test_runtime_bundle_packager.RuntimeBundlePackagerTests.test_missing_canonicalizers_fails_closed \
  test_runtime_bundle_packager.RuntimeBundlePackagerTests.test_refuses_dev_shm_direct_and_via_symlink_without_creating_target
```

The full positive/negative SDK packaging matrix remains **UNRUN after this
repair**. Its default external overlay/source fixture still names the explicitly
historical 220-module component. A future productive packaging replay must bind
the selected source/SDK and preserve separate current-221 acceptance evidence.
This test-helper change neither approves the [combined CLI candidate](combined-cli-parent-admission-review.md)
nor closes its initializer behavior findings.
