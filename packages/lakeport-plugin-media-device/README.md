# Media/device adapter

The active consumer is Harbor Chat's photo attachment and private draft flow.
See `examples/lakeport-chat/src/Domain/MediaAttachments.lean` for the executed Lean
state machine and `docs/implementation/151-media-device-parity.md` for evidence and
unfinished gates. This package does not establish general RN/Capacitor/NSH parity.

Android's accepted combined app now exercises photo selection/preview, private
draft save and process-restart restoration, real upload/download byte identity,
named-link message persistence and an independent recipient protocol read.
Actual picker cancellation, OS camera denial and oversized image rejection were
also exercised. All service tests use an explicitly confirmed local loopback
origin. Remote delivery, full camera images, microphone recording and other
unfinished matrix entries remain open.

`attachment.owner.v1` is a subscription. It returns a random owner token; disposal
revokes that token and removes its live files. Commands use this token and random
handles, never app/remote raw filesystem paths. The live quota is 16MiB per owner.
Persist copies into the app-private attachment directory and returns a new opaque
persistent id. A new session restores that id to a fresh live handle. Release is
idempotent while the owner remains live. One bridge read per owner may be pending.

Versioned commands on `dev.lakeport.media-device`:

| Method | JSON arguments after `owner` | Result |
| --- | --- | --- |
| `attachment.pick.v1` | `source`: `library` or explicit `camera-thumbnail` | handle, name, MIME, byteLength |
| `attachment.read.v1` | handle, offset, maxBytes (1..24576 on the app bridge) | offset, byteLength, base64, eof |
| `attachment.persist.v1` | handle | persistent id |
| `attachment.restore.v1` | persistent id | new live descriptor |
| `attachment.release.v1` | handle | empty object |
| `attachment.import.v1` | name, MIME, bounded base64 | new live descriptor |
| `attachment.draft.save.v1` | text (up to8192 UTF8 bytes), attachment id or null | empty object |
| `attachment.draft.load.v1` | none | text and persistent attachment id or null |

Harbor Chat's first transport contract accepts **32768 decoded bytes**, constrained
by the existing64KiB effect codec. Read chunks are24576 bytes, divisible by3, so
canonical base64 chunks can be joined without intermediate padding. Library files keep picker-returned bytes. Apple requests the current asset
representation to avoid system transcoding where possible; no original-asset
byte identity is claimed without a device hash receipt. The camera control explicitly chooses a160px JPEG thumbnail;
Android's actual emulator camera has exercised capture/preview, private draft
restart/restore and real service upload/download byte identity. Physical camera
success is not yet verified. Full-size camera/chunked upload is
unfinished. The internal filesystem primitive's larger limits do not expand the
app wire limits. Oversized photos reject rather than silently shrinking.

Apple UI requires the mounted `dev.lakeport.media.attachment-host` and a foreground
controller. Camera requires a nonempty Info.plist usage description; PHPicker
restricts library access to selected items. Android installs its weak resumed
Activity observer before first resume through HarborApplication; an Activity-owned
Fragment routes permission and picker results. Missing foreground UI, hardware,
permissions, corrupt data, revoked owners and quota errors remain failures.

Host glue, OS APIs, decoder fidelity, filesystem durability and permission UI are
trusted. Lean proves the actual reducer's cancellation/late-result rules; native
and app tests provide separate execution evidence. Neither establishes the other.
Private attachment persistence is not secure credential storage. Persistent
orphan collection, full media-format coverage and all background transitions are
still unfinished. App-state/network/audio/BLE and the remaining media/device APIs retain the original
full parity scope. Their narrow tests are not production support claims. The
common-library shortlist does not replace that scope.

The browser adapter now uses real File/image decoding and origin-private IndexedDB.
The compiled Harbor Wasm app has exercised selection, preview, private draft save
and separate-browser-process restoration. The first three preserved artifacts
exhausted the Wasm stack before PUT. The later candidate with validated Binary,
WirePack and builtin word-packing fixes passed actual upload/download with exact
bytes and link enqueue; doc155 tracks the distinct trace/replay gates. Browser
storage is scoped to an origin, not a path or an
independent native app UID. The browser camera-thumbnail action remains explicitly
unfinished.

`LakeportMediaDevice.Video` provides the typed video contract. Negotiate
`media.capabilities.v1`, subscribe `media.owner.v1`, then mount
`dev.lakeport.media.video` with that owner and an app-chosen unique `id`. The media
owner also accepts the attachment commands above. A plain attachment owner is not
a video owner. Props admit bundled `asset:/relative` or HTTP(S) `src`, or an owned
opaque `handle`; no caller-supplied raw file path is supported. Attachment import
is still image-only, so this does not promise general video-file import.

Playback defaults to paused. `volumePermille` is0..1000, `ratePermille`0..4000
(0 pauses), and `progressMs`50..5000. Use a fresh nonempty `seekId` with
`seekMillis` for each seek command. OS/browser rate and autoplay refusal remain
structured failures. Events retain actual position/duration in milliseconds;
unknown duration is null. `fit` supports contain/cover/fill. Remote URL admission
and decoding are host responsibilities after frontend capability admission.

Real macOS AVPlayer, Android MediaPlayer/TextureView and Chromium HTMLVideoElement
fixtures cover load/progress/end, pause/seek, malformed input and owner disposal.
Android and Chromium sampled decoded frame pixels. The canonical browser renderer
fixture also checks that reparent preserves the decoder and real unmount/HMR
release closes it. iOS has typecheck evidence only. These are distinct native
fixtures, with no Harbor video, audible-output, full codec, PiP or background
playback claim. See the per-platform gaps in `parity.json`.
