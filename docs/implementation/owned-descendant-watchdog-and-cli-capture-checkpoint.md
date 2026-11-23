# Owned descendant watchdog and CLI capture checkpoint

The initializer production integration remains committed at `26836ae6` with strict Lean consumer compilation and its scoped runtime evidence. The following fresh full-CLI capture is **not admitted**.

## Failed capture and preserved output

The capture ran for 453.7 seconds and produced a 90,462,072-byte CLI binary, SHA-256 `5ca7f0c93297b8e475a2ff3e0af05bfad3e15fa992928826674217ced687427e`. Its projected-disk guard then refused finalization: free space was 10,817,028,096 bytes with 148,344,832 bytes still reserved, giving 10,668,683,264 projected bytes below the 10,737,418,240-byte floor. The node capture was terminated and no v2 build receipt exists. This is not a successful observed build and is not a performance benchmark.

The binary was never used for acceptance. It is stream-verified and preserved in `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/unadmitted-cli-binary-preservation-20261123/5ca7f0c93297b8e475a2ff3e0af05bfad3e15fa992928826674217ced687427e.gz` (compressed SHA-256 `a400765f9462bcadb02aac6dd5b52e7169359e78a3de739cb132ab01d8235ca1`). The runnable path was removed and replaced by `lakeport.RELOCATED.json`. The first build's retained object manifest and artifacts are preserved before any rebuild; their inventory and archive are recorded by `first-unadmitted-build-preservation/completion.json` under the task directory.

The C log contains a pre-existing `snprintf` path-truncation warning in `cli_ffi.c:1392`. No warning-free C build is claimed.

## Monitoring finding and repair

`captureCliBuild` launches its build in a separate process group. The old `run_bounded` monitor sampled only the outer node group, so its reported 87.1 MiB peak is incomplete for the build. It cannot establish that this capture enforced a 3072 MiB descendant cap. This gap is independent of the real disk refusal; neither is retroactively converted into a passing gate.

`OwnedProcessTree` now records observed descendants by PID and start time, including descendants that start a new session. RSS sums observed descendants; termination uses Linux pidfds and revalidates identities to avoid signaling reused PIDs. Observed children that outlive their root make the command fail and are terminated. Unreadable owned RSS observations fail closed, and unexpected observation exceptions clean up and reap the owned root. Linux pidfd support is required before launch.

This remains a sampled trusted-build watchdog, not a hostile-process sandbox or proof against arbitrary fork/exit races. RSS is conservatively aggregated across observed processes, including shared pages.

The Python proof-audit suite passes **52/52** tests. New actual small-child controls cover a detached 32 MiB allocation refused by a 24 MiB limit, detached-child timeout cleanup, and a detached child outliving its root. Controlled tests cover reused PID refusal, unreadable RSS and unexpected observation failures. No Lean/C compilation or independent-kernel replay is claimed by those tests.

## Real disk recovery and next admission

A combined two-binary preservation proposal was refused before launch. A separately bounded smaller action first preserved the 90 MB unadmitted CLI; a later action then preserved the old 119 MB initializer runtime and rejected `1272e0a9...` CLI, each after exact identity checks and stream verification. Original bytes and modes remain restorable. No resource floor was lowered.

An additional **1,076** byte-identical files in the terminal failed Operations closure were retired against the protected current SDK, reclaiming 245,260,288 allocated bytes. Distinct files, historical receipts and the protected provider were untouched. The exact plan is `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/failed-operations-closure-duplicate-retirement-20261123/plan.json`, SHA-256 `7e3ec1ac03f0758c2a3f7ba3518ec25ac9228a81b0ea9b6e1eb2219fff25a075`. `verify-runtime-closure.py` subsequently verified all 221 current modules.

The failed compiler wave ended, with no owned compiler/capture processes left. A future capture requires fresh admission, descendant-aware monitoring, sufficient reservation for finalization's temporary copies, and a new observed v2 receipt. Actual-planner semantic corpus execution, final-binary setup and scheduling gates, and downstream app/host admission remain open.

Test log SHA-256: `064f557188f783d70c2bdc25695ab3069349b49caab44cb00f311f2a97310c66`. All raw commands, resource observations, refusals and preserved-source manifests remain under `/home/ubuntu/.cache/lakeport/tasks/initializer-production-io-20261123`.
