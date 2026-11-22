# Local voice notes v1

`LakeportMediaDevice.Audio` is the typed frontend contract. Harbor consumes it
through `Domain.VoiceNote`; the existing image attachment/upload contract is
unchanged. Notes stay on the device. No audio upload capability is advertised.

Probe `audio.capabilities.v1` before exposing commands. Its version is1,
maxBytes32768, maxDurationMs8000, MIME `audio/mp4`, foregroundOnlytrue, with separate
record/playback/persistence/chooseFile flags. Missing methods, missing hardware,
denied permission and invalid files reject; no legacy or generated-audio fallback
runs. Capability flags describe current host admission, not proof that an OS call
will succeed. Android and Apple recording/playback require foreground admission.

Subscribe to `audio.owner.v1` to obtain a random `owner` token. Every method below
requires that owner. Unsubscribe revokes native resources, pending completions and
live files. Persistent copies survive. Tokens and handles are host-owned; the app
cannot submit a raw file path. This stream is independent of transport's owner
protocol and of image/media view subscriptions.

| Method suffix (all prefixed `audio.` and suffixed `.v1`) | Payload beyond owner | Result/events |
| --- | --- | --- |
| `record.start` | none | Starts actual microphone/AAC recording after permission; recording event |
| `record.pause`, `record.resume` | none | Actual paused/resumed capture; paused notes expire after60s |
| `record.stop` | none | Stops encoder; recorded descriptor only after validating actual output |
| `record.cancel` | none | Discards incomplete capture; recordingCancelled event |
| `play` | handle, volumePermille0–1000, ratePermille500–2000 | Owned native playback; playing/progress/ended/error |
| `play.pause`, `play.resume`, `play.stop` | none | Explicit native controls |
| `play.seek` | positionMs0–8000 within prepared note | Native seek |
| `note.choose` | none | System-selected audio candidate copied privately, then validated |
| `note.save` | handle | New persistent ID and selected descriptor |
| `note.restore` | none | Fresh live handle/descriptor, or absenttrue |

A file descriptor has handle, name, mime, byteLength and durationMs; persisted
responses additionally require a nonempty opaque id. Audio must be a single
AAC audio track in an MP4-family container, with no video, at most32768bytes and
8000ms. The picker offers audio candidates because platform/provider MIME aliases
vary; an offered file is not accepted until native inspection succeeds. Recording
uses a shorter active deadline to leave room for encoder/container padding; the
actual encoded duration and byte size are checked afterward. Foreground loss
cancels incomplete recording and pauses playback. No background service/mode,
automatic interruption resume, arbitrary codec or physical-signal guarantee exists.

Harbor allocates effects through the shared app allocator and permits one pending
voice operation. Its executed reducer retires pending/subscription identities on
close and ignores late responses. Native subscription disposal releases leases
and resources. These Lean decisions do not prove codec, permission, filesystem,
audio routing or OS behavior. Persistent orphan collection remains unfinished.

Current evidence is platform-specific:

- Android8d977 app: actual recorder/control observations on an emulator, denied
  permission, system picker import, playback ended, private save/restart restore,
  cancellation/background and nonAAC/overduration errors. Separate native fixture
  checks exact private bytes across different processes. The public app is not
  debuggable; app private byte hashes were not obtained.
- Apple: actual macOS AAC decode/private persistence and exact-byte separate-process
  restore; full iOS/macOS SDK typechecks. VM input/output devices are absent;
  playback returns unavailable and is not claimed successful. iOS UI remains
  stopped after the recorded watchdog recovery failure. System file pickers and
  microphone capture have source/typecheck evidence only.
- Browser/Linux/Windows: the new local-note backend remains unfinished; existing
  older audio paths are not silently substituted.

See `evidence/media-audio-20261116/android-app-verification.json`,
`evidence/media-audio-20261116/apple/v2/verification.json`, and workstream151.
Physical microphone fidelity and audible output remain open. Android's official
[MediaRecorder guide](https://developer.android.com/media/platform/mediarecorder)
requires real-device recording tests. Apple's
[AVAudioRecorder](https://developer.apple.com/documentation/avfaudio/avaudiorecorder)
and [audio interruption guidance](https://developer.apple.com/documentation/avfaudio/handling-audio-interruptions)
are implementation references, not cross-framework runtime parity receipts.
