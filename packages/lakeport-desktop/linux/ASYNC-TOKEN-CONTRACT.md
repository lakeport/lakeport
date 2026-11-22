Linux SDK completion lifetime contract

The SDK registry lock pins a live token's HostApp until completion admission
returns. Lock order is registry then manager. No plugin callback runs under
these locks. Close removes authority under the registry lock, then invokes
unsubscribe outside it; late callbacks never dereference the released app.
The owner must close plugins before freeing the app/manager. Global registry
reset remains a quiescent shutdown operation, not concurrent app teardown.

For a known live, correctly typed/bounded completion, codec validation or
queue-entry/payload allocation failure returns false AND latches the owning
manager's preallocated completion_fault under its lock. No emergency payload,
retry record, substitute success or fallback response is allocated. Subsequent
completion attempts refuse. Owner drain/poll enters explicit HostInvariant
resource/admission terminal state and revokes all that instance's pending
authority via plugin_close outside the manager lock. External effects may
already have happened: their exact outcome is UNKNOWN, never rolled back.

GTK installs a periodic source when the manager is issued, before callbacks
can run. Fault delivery does not need an allocated wake event. Headless drain
and normal queue processing poll the same flag. Session dispatch checks the
flag before admitting later work. Manager and identifier allocation failures
at issue have no external operation yet: explicit UNAVAILABLE refusal, or
terminal if even refusal delivery fails.

Closed, forged, consumed, wrong-role and invalid pointer/length bounds refuse
without faulting another app. A codec-invalid payload on a valid live token is
an admission fault. There is no retry contract after completion false.

Production transport audit: HTTP settle and pull retire/open/read/error/cancel
completion sites may release finished operation/wire storage after false:
authority is either already gone or the owning host fault is latched.
They must not retry. Pull owner subscription setup already checks emit_event's
result and closes its transport owner on false, because it otherwise retains
an active producer. Pull open and buffered read delivery also explicitly retire the producer on
false, so it cannot wait for inaccessible future demand. Finished terminal
completion sites have identical cleanup on either bool result. Transport callbacks hold no borrowed HostApp pointer.

Windows handoff: this policy is Linux-only. Its delegate must implement its own
synchronized, allocation-free live-completion terminal latch, owner poll and
safe authority revocation; this document claims no Windows implementation.
