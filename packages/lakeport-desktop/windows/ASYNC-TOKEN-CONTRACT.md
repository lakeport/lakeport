Windows native completion lifetime contract

The SDK registry and plugin-owner queue share g_sdk_lock, which pins the owner
through enqueue and close. The built-in HTTP manager is embedded in HostApp;
workers carry its explicit pointer. There is no process active-app selection.
Logical lock order is registry -> owner manager; the plugin queue needs no
second lock. No built-in manager-lock path acquires the SDK registry lock.
Close removes authority under the registry lock, then invokes cancellation
outside locks. Close must precede freeing owner storage. Workers must finish
before freeing the built-in manager (lpw_async_shutdown provides this barrier).

Known live, correct-role, bounded completions that fail codec, queue-entry or
payload admission latch the owner's preallocated completion_fault while holding
the registry lock. False is final, never retryable. All subsequent completions
refuse. Forged, closed, consumed, wrong-role and invalid-span calls refuse in
isolation. Sequence UINT64_MAX refuses without overflow. Exact lengths, NUL and
large codec-admissible spans remain authoritative.

Owner drain/poll closes the owner, discards queued completions and revokes all
pending capabilities. Session dispatch, effect batches and window messages poll
before later work. A periodic Win32 timer is installed before callbacks; failure
to install it is terminal. Polling needs no allocated event or successful
PostMessage. Headless queue drain and dispatch poll the same latch. The host
enters explicit HostInvariant resource/admission terminal; external outcomes
remain UNKNOWN. Built-in HTTP admission failure similarly faults its explicit
manager, wakes blocked queue producers and causes owner shutdown.

A v1 transport stream binds its producer lease to the existing call entry.
Resolve consumes reply authority but retains cancellation ownership until stream
retirement; it does not retain retry authority. The registry lease owns a
producer reference. Successful explicit retirement removes the entry and returns
that reference; otherwise close removes it and invokes cancellation outside the
registry lock. This revokes already-open v1 producers on unrelated owner faults.
Scoped v2 producers retain their existing owner-subscription cancellation path.
Pull open/read false retires the producer immediately. Finished settle, reject,
release and cancellation callbacks clean up on either bool result. No callback
borrows HostApp. Shared image cache data has no session wake target: each window
periodically paints cache results; image workers never select an active app.

Evidence scope and remaining release gates are in the task RECEIPT.md. Native
compiler/ASan success is not a model or appRoot runtime conformance proof.
