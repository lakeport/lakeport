# Actual Harbor upload: Wasm stack exhaustion

2026-11-16. Parent/core investigation, coordinated with media (browser fixture)
and transport (codec). The captured upload stack-overflow regression is fixed:
the original trace and actual browser upload/download now pass. Three preceding
failed artifacts remain preserved. See the
[final verification](../../evidence/lp2-upload-stack-20261116/verification.json).

## Exact reproduction

The accepted normal CLI web artifact has SHA-256
`b9fbf9ec79da4b635cea96cd0a9b4c7f9f09c871646084119b616f225a0f8112`.
Media exercised the actual compiled Harbor app on a real loopback HTTP origin,
without disabling browser security. Photo selection, read, draft persistence,
preview and browser-process restart/restore passed. Actual WebSocket connection
and host/server attachment capability checks succeeded. Clicking Upload trapped
before any HTTP PUT.

Task-local wrapper instrumentation captured init and every dispatch from before
mount. It caught and rethrew the original native exception before the wrapper's
retirement observer. It did not insert LP2 getters during dispatch or change
arguments, results or capacities. The frozen eighteen-function ABI has no
`last_error` export; none was invented.

Parent replayed all 81 captured calls (init plus 80 dispatches) against the exact
original Wasm and original, uninstrumented ABI wrapper in Node. Every status,
lifecycle, public packet and held packet matched the browser trace, including
the terminal call. See [replay result](../../evidence/lp2-upload-stack-20261116/original-replay.json)
and [raw trace](../../evidence/lp2-upload-stack-20261116/raw-terminal-process.json).

At zero-based call 80, the valid 72-byte captured Upload click (transport sequence
74, generation 37) entered `lp2_dispatch` with public/held capacities
524,288/262,144. Native dispatch threw `RangeError: Maximum call stack size
exceeded`; it did not return `-7`. The original JS wrapper caught that exception,
observed retirement and reported `LP2_E_RETIRED` with `trapped: true`, lifecycle 4.
Heap size remained 33,554,432 bytes in the browser capture. The exception stack
repeats Wasm function 2495 at offset `0x18c9da`.

This distinguishes stack exhaustion in executed application code from an LP2
status-table, output-capacity or reentry defect. Increasing caps, swallowing the
exception or continuing a retired session would not repair this failure.

## Source investigation and correction gate

`Harbor.AttachmentTransfer.step` decodes the photo's base64 on Upload before
issuing the transport effect. `LakeportTransport.Binary.decode64List` recursively
decodes the rest and then constructs output bytes. Its generated C retains that
post-recursion continuation. The 27,741-byte photo produces 36,988 base64
characters / 9,247 groups. The original encoder also retains a recursive
continuation and must receive separate compiled-Wasm regression coverage.

The trapped Wasm function has a self-call followed by a constructor continuation
(disassembler defined function 2479, plus 16 imported functions = runtime index
2495). This and the source path identify the non-tail codec as the candidate
cause; the final causal check is replay of the same trace against the corrected
codec artifact plus actual browser upload/download verification.

Transport owns the narrow bounded-stack codec correction and canonical-base64
regressions, including independent RFC 4648 vectors, all byte values, malformed
padding/unused bits, and 27,741/32,768-byte encode/decode. Parent owns trace replay;
media owns the real-app browser rerun. Native C success alone does not prove
Wasm stack safety. No shared LP2, effect algebra, runtime capacity or frozen
shim changes are authorized by this investigation.

## Base64-only candidate still fails

Transport validated its bounded-stack encoder and decoder with 943 independent
native and actual compiled-Wasm checks. Media then built exactly the frozen
consumer with only `Binary.lean` changed to SHA-256
`890920576664d737bd2ff43bfecc02f9bc9d841904592ff1acf20428820c5a81`.
The resulting Wasm is
`e47284ce5097953d615536f064964fe4d09dfe469c4b1c1564096abeca31ffe6`;
the factory, wrapper, runtime, capacities and ABI remain unchanged.

The [candidate replay](../../evidence/lp2-upload-stack-20261116/candidate-replay.json)
still matches all 81 original calls, including terminal failure. Its exception
now repeats function 360 at `0x52ce0`: `WirePack.escSeg` recursively constructs
the serialized transport payload after the base64 work succeeds. Media also
confirmed actual browser failure before any PUT on this candidate. The exact
frontend origin recorded in its receipt is `http://127.0.0.1:39171`.
The base64 fix therefore establishes codec stack safety only, not app success.

Parent owns a second narrow correction in `LakeportEffects.Types`: accumulator
implementations of `escSeg` and the inverse `unescSegFuel`, preserving exact
escape and fuel semantics. Kernel-checked equality theorems install these via
`@[csimp]`; the original logical definitions and existing proofs remain intact.
Both generated C workers have loop back-edges and no recursive self-calls.
All 69 checks pass natively, with a 1 MiB native process stack, and in actual
compiled Wasm with the unchanged 1 MiB stack and 32 MiB initial memory. Tests
cover large plain, escaped and Unicode fields through 60,000 repetitions,
malformed escapes, missing delimiters and fuel boundaries. The two equality
proofs depend only on `propext` and `Quot.sound`. See the
[WirePack receipt](../../evidence/wirepack-stack-20261116/verification.json).
The validated Types source is
`c9456a3276fd7c1b3754724e2576d0f4c0ac8412b415a3e18e5feef998e37589`.
The next frozen consumer build succeeded with only Binary and Types changed:
Wasm `5db975c8696d2840040a0cc15a7bd0a7fabe61c32e5a5a83938ab65a5d00016b`.
However, [its replay](../../evidence/lp2-upload-stack-20261116/wirepack-candidate-replay.json)
again matches all 81 calls including the final stack overflow. This time the
exception repeats function 2560 at `0x19a79b`. Media independently confirmed
failure before PUT on `http://127.0.0.1:37571` with the same artifact.

The third function groups bytes in fours, invokes the little-endian word packer,
recurses, then constructs the output list. The exact artifact's
[linker symbol](../../evidence/pack-stack-20261116/trap-symbol.json) confirms
function 2560 is `Wire2.Pack.words`.

A kernel-proved `@[csimp]` loop replacement passes 115 native checks (including
a 1 MiB stack) and 115 actual compiled-Wasm checks with unchanged production
stack/memory settings. Independently calculated expected words cover partial
groups and payloads through 131,071 bytes, plus decoding, wrong counts, nonzero
padding and the u32 length bound. The original isolated Wasm passes its first
96 checks then traps on a 60,000-byte encoding; unexecuted checks are not counted
as passed. Sources and results live in
[packing evidence](../../evidence/pack-stack-20261116/wasm-results.json).

This function belongs to the prebuilt closure, not the app's source-module
list. The [versioned closure receipt](../../evidence/pack-stack-20261116/closure-release.json)
records exactly one changed member (`LakeportWeb.Wire2.Pack.o`) out of 178,
with member order retained and all other members byte-identical. The accepted
Stage 3b archive and receipt are preserved. CLI changes select and hash-check
the new closure release separately from the unchanged Std archive. No wire
layout, count, padding, capacity, shim, runtime-library or status changes are
made. The subsequent normal CLI consumer and browser results follow.

## Corrected consumer trace

The normal CLI build with the versioned closure passed in 46.5 seconds with
45 application-object cache hits and no misses. Its Wasm SHA-256 is
`f877a900e8512e8152cc9d4637f30f3406dc37fccabf434c984d87bb9d7863b1`.
The factory and wrapper remain byte-identical. Media independently checked
all five link libraries, original archive, closure member delta, CLI, manifest,
frozen sources, header and shim before and after the build.

The [original 81-call replay now passes](../../evidence/lp2-upload-stack-20261116/pack-candidate-replay.json).
The first 80 calls match original statuses, lifecycle and packet bytes exactly.
Call 80 now returns status 2 (`installed`), lifecycle 1 (`READY`), no trap,
no native exception and no fault, with 325 public bytes and 37,332 held bytes.
All captured input bytes and capacities are unchanged. This establishes the
captured Upload dispatch regression is fixed. Network success was checked
separately in the actual browser flow below.

## Actual browser result

The [browser receipt](../../evidence/lp2-upload-stack-20261116/actual-browser-receipt.json)
records Chromium 158.0.8127.18 on real loopback HTTP origin
`http://127.0.0.1:34809`, using that same compiled Wasm and the actual local worker.
Photo selection/read/preview and private draft restoration across separate
browser processes passed. The actual upload returned HTTP 201 and download
returned HTTP 200; the app confirmed exact identity of all 27,741 bytes with
SHA-256 `f50e34bcf51f6dc5a2ce67d7c9a34ed05d0755533c047e2dc682348cfc8d85b0`.
The compiled client completed 125 dispatches with no terminal fault or app error.
Oversize rejection and app cancellation of a pending picker also passed.

The [independent recipient receipt](../../evidence/transport-browser-app-20261116/verification.json)
also passes and binds to the exact browser receipt and Wasm hash. A separate
LP1v2 protocol client (`maya`) observed exactly one stored message, sequence 113,
ID `c-walter-1052`, with the expected caption and new attachment URL. Following
that observed URL returned HTTP 200 and the exact 27,741-byte PNG hash above.
A read-only SQLite audit found one matching ID row and one new object-URL row,
with no conflicting stored body. The verifier made no writes or retries.

This closes local message persistence and independent protocol-recipient
download for this concrete flow. It is not deployment, remote-origin or
second-GUI evidence; no sender personal ACK frame was observed. Browser camera remains explicitly
unfinished, OS dialog Cancel is unverified, and the existing heap-growth and
full-platform-parity gates are not closed by this repair.

## Preserved artifacts

Original Wasm, JS factory, ABI wrapper, generated codec C and source, failures,
hash inventory and offline replay runner are retained under
`/home/ubuntu/.cache/lakeport/tasks/lp2-upload-investigation-20261116`.
Media's original/instrumented wrapper hashes and instrumentation diff live under
`/home/ubuntu/.cache/lakeport/tasks/media-device-20261115/core-lp2-trace`.
The [artifact receipt](../../evidence/lp2-upload-stack-20261116/artifact-receipt.json)
binds the original artifact and task-local observer.

Replay command (the retained `.mjs` factory is byte-identical to the original `.js`):

```sh
node evidence/lp2-upload-stack-20261116/replay.mjs \
  evidence/lp2-upload-stack-20261116/raw-terminal-process.json \
  /home/ubuntu/.cache/lakeport/tasks/lp2-upload-investigation-20261116/original/app_lp2.mjs \
  /home/ubuntu/.cache/lakeport/tasks/lp2-upload-investigation-20261116/original/app_lp2.wasm \
  /home/ubuntu/.cache/lakeport/tasks/lp2-upload-investigation-20261116/replayed-original.json
```

The frozen header remains `6033d2db2af52c9db3ef46d9330ef7f3027194b12791836c0fde5e5fd205aa6d`;
the shim remains `149b64fa32d19fd26eb0b47c68cfb5ab73eb0803198d06d15679888061194e7c`.
