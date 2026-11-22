# Legacy WebSocket integrity regression

Run `./run.sh` on t3-dev. It creates only disk-backed task artifacts and needs
GTK4 development files, the existing Android35 SDK jar, a JDK and OpenSSL. It
compiles the production Linux adapter and the full current Android Java runtime,
then runs both against actual raw TCP peers. No emulator, mock socket, JNI/Lean
compilation or production backend write is involved.

The corpus checks exact text65000/binary48750 boundaries, fragmented UTF8 and
binary, interleaved ping/pong, oversize closure without a shortened message,
malformed lengths/masking/RSV/control/continuation/UTF8/close data, network loss,
queue overflow, local close and12 sequential reconnects. A separate four-socket
admission test and real TLS tests cover untrusted certificates, a task-only test
CA with matching SAN, and hostname mismatch. Test-only trust injection appears
only in the probes; it is not a production verification bypass.

Linux's existing C-string effect bridge cannot represent NUL text, so it closes
1003/text_nul_unavailable; Java preserves it. Java scheduling is paused explicitly
for queue tests; Linux's main loop is paused. Neither asserts native OS buffers
are hard bounded. API24 DEX/package/device tests and interactive app networking
are separate gates. These native tests do not establish full transport parity or
close the historical failed heap-growth gate.

The same runner now exercises outbound admission and lifecycle using the actual
native sockets: canonical base64 (including unused-bit/raw-tail rejection), empty
binary data, mixed text/binary order, bounded queue overflow, and a real TCP peer
that upgrades then leaves its small receive window unread. Production 10-second
write deadlines run unchanged. Explicit cancel and owner disposal must return
promptly and suppress later completions. Linux also disposes from inside its own
response callback; the ASan/UBSan receipt is separate and does not accept leaks.

`send-probe.c` and `SocketSendProbe.java` are test clients, not alternate adapters.
The Java fixture uses reflection only to shrink the real socket send buffer and
hold its queue mutex for a deterministic admission race. It does not replace IO.
The Linux callback fixture likewise invokes the production host entry points.
The queue bounds do not bound OS or TLS-library buffers, and `WS_SENT` is native
send acceptance rather than peer receipt. macOS/Windows native runs and platform
consumer receipts are separately pinned under `evidence/transport-websocket-*`.
