# Firefox verified split startup acceptance

The production verified-eager loader merged in PR 9 now has real Firefox
159 Nightly acceptance, using the same fresh emitted compiled-Lean app and
current-221 SDK artifacts as the [Chromium/CLI acceptance](verified-eager-split-startup-acceptance.md).
No compiler, production runtime or app source changed for this wave.

The extended [Firefox suite](../../packages/lakeport-web/tests/firefox_cross_browser.test.mjs)
passes **8/8, zero skips** through WebDriver BiDi:

- Default verified Blob factory import and shared-table split initialization
  match the monolithic reference across five canonical states (267, 172, 131,
  267, 172 nodes) and four typed route replies.
- The unchanged emitted page auto-boots with only its shipped runtime files.
  Its request log includes pinned manifest/factory/primary/secondary/map, with
  no monolithic `app_lp2.js` or `app_lp2.wasm` request.
- Missing secondary and corrupted secondary/factory/map/manifest plus Blob CSP
  denial each settle visibly with one reported error, zero mounted sessions,
  zero unhandled rejections and no reference fallback.
- Unmount and superseding remount cancel a genuinely stalled secondary response.
  The retired mount resolves null, reports no error/unhandled rejection, and
  leaves no stale session. The replacement is the ready actual 267-node Lean
  app. The server observes the stalled body close **before** navigation or
  server teardown; this checks physical fetch cancellation separately from
  local promise settlement.
- The four preceding Gecko checks still pass: ordinary streaming/wrong-MIME/404,
  keyed native `moveBefore`, anchored fallback, and cross-parent move/refusal.
  Their synthetic DOM composition-event boundary remains unchanged: no native
  Gecko IME or physical OS input claim follows.

Profiles are private and disk-backed, with canonical parent resolution before
creation, including refusal of symlinks into `/dev/shm`. Required split fixture
absence fails before browser launch. The actual profile is removed after the
owned browser closes; no profile remains. No tools or browser downloads,
account actions, remote builds or hosted CI reruns were used.

## Exact evidence

Source/fixture/tool SHA-256s before and after are in `v3/admission.json` under
`/home/ubuntu/.cache/lakeport/tasks/firefox-verified-split-20261124`.
The retained split fixture remains
`verified-split-startup-20261124/consumer-v2/split-dist`, manifest
`7801a77af3bca7c779f4dc634f6688f769651d01cdf8bc023331e87a367b657b`.
Its CLI is still `856b937a`, original source capture `9a1a4a68`; no new CLI
capture is implied by this test-only change. PR 9 merged as `9d7a408c` with a tree
identical to its tested head `3b52a69c`.

| Record | SHA-256 |
| --- | --- |
| `v3/admission.json` | `04a510b3a90dc30ed59c768e42809bce87147520bb833a073ec90100a073199f` |
| `v3/result.json` | `c7104152733ba5b9ff3c4193fb99917b2a682dd95a952f8d98e6db0deaba899c` |
| `v3/stdout.log` | `6a79d524f927e6076df68e107d200b43c86aaa2d9936b2cc4ea3c63a73309f33` |
| `v3/stderr.log` | `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855` |
| `v3/complete.json` | `5763c164c75a45bc6b2022acbdc462a675bb52096ae6eb9662bc7b2fee89a4f0` |

Final run: 10.637 seconds, observed child-process peak RSS
1300.7 MiB under the 3072 MiB cap. The 10 GiB disk and
16 GiB host/raw-cgroup memory floors held; OOM counter remained 11. Earlier V1
and V2 were passing intermediate test revisions; V3 adds server-side closure
assertions and is the accepted test source. None is a performance benchmark.

The prior historical startup note lists Firefox among then-open gates; this
wave closes that bounded browser gate. WebKit/Safari, other-host reacceptance,
general split semantic proofs, progressive scheduler/root integration, physical
IME and final statistical performance/delivery remain open. Both partitions are
still eager; this establishes no progressive loading or latency improvement.
