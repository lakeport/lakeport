import assert from "node:assert/strict";
import http from "node:http";
import crypto from "node:crypto";
import path from "node:path";
import { pathToFileURL } from "node:url";

const ROOT = "/home/ubuntu/.t3/projects/lakeport";
const load = (rel) => import(pathToFileURL(path.join(ROOT, rel)).href);

const transport = (await load("packages/lakeport-plugin-transport/native/web/transport.mjs")).default;
const storage = (await load("packages/lakeport-plugin-storage/native/web/storage.mjs")).default;
const media = (await load("packages/lakeport-plugin-media-device/native/web/media-device.mjs")).default;
const devicePlatform = (await load("packages/lakeport-plugin-device-platform/native/web/device-platform.mjs")).default;
const { validWebViewUrl, isOriginAllowed } = await load("packages/lakeport-plugin-media-device/native/web/webview-view.mjs");
const { validExternalUrl } = await load("packages/lakeport-plugin-device-platform/native/web/device-platform.mjs");
const { normalizeConnectionHeader, hasUpgradeToken } = await load("packages/lakeport-plugin-transport/native/web/ws-v2.mjs");

console.log("=== 1. Transport Web Adapter (Live Loopback HTTP + WS Server) ===");
const server = http.createServer((req, res) => {
  const chunks = [];
  req.on("data", (c) => chunks.push(c));
  req.on("end", () => {
    const body = Buffer.concat(chunks);
    if (req.url === "/binary") {
      res.writeHead(200, { "Content-Type": "application/octet-stream", "X-Echo-Len": String(body.length) });
      res.end(Buffer.from([0xde, 0xad, 0xbe, 0xef, ...body]));
      return;
    }
    if (req.url === "/multipart") {
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ ct: req.headers["content-type"] || "", bodyText: body.toString("utf8") }));
      return;
    }
    if (req.url === "/set-cookie") {
      res.writeHead(200, { "Content-Type": "application/json", "Set-Cookie": "lp_session=secret123; Path=/; HttpOnly" });
      res.end(JSON.stringify({ ok: true }));
      return;
    }
    if (req.url === "/check-cookie") {
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ cookie: req.headers["cookie"] || "" }));
      return;
    }
    if (req.url === "/slow") {
      setTimeout(() => { if (!res.writableEnded) { res.writeHead(200); res.end("late"); } }, 2000);
      return;
    }
    res.writeHead(404);
    res.end("not found");
  });
});

server.on("upgrade", (req, socket) => {
  const key = req.headers["sec-websocket-key"];
  const accept = crypto.createHash("sha1").update(key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").digest("base64");
  socket.write(
    "HTTP/1.1 101 Switching Protocols\r\n" +
    "Upgrade: websocket\r\n" +
    "Connection: Upgrade\r\n" +
    `Sec-WebSocket-Accept: ${accept}\r\n\r\n`
  );
  socket.on("data", (buf) => {
    const opcode = buf[0] & 0x0f;
    if (opcode === 0x8) { socket.end(); return; }
    const masked = (buf[1] & 0x80) !== 0;
    const len = buf[1] & 0x7f;
    let offset = 2;
    const mask = masked ? buf.subarray(offset, offset + 4) : null;
    if (masked) offset += 4;
    const payload = Buffer.alloc(len);
    for (let i = 0; i < len; i++) payload[i] = masked ? (buf[offset + i] ^ mask[i % 4]) : buf[offset + i];
    const reply = Buffer.from("echo:" + payload.toString("utf8"));
    socket.write(Buffer.concat([Buffer.from([0x81, reply.length]), reply]));
  });
});

await new Promise((r) => server.listen(0, "127.0.0.1", r));
const port = server.address().port;
const baseUrl = `http://127.0.0.1:${port}`;

try {
  // 1a. Binary request & response + progress stream
  const progressEvents = [];
  const unsubProg = transport.streams["transfer.progress.v2"]("{}", (ev) => progressEvents.push(JSON.parse(ev)));
  const binRes = JSON.parse(await transport.methods["transfer.v2"](JSON.stringify({
    schema: "lakeport.transfer.request/2",
    id: "req-bin-1",
    method: "POST",
    url: `${baseUrl}/binary`,
    body: { kind: "bytes", dataBase64: Buffer.from([1, 2, 3, 4]).toString("base64") },
    reportProgress: true,
  })));
  unsubProg();
  assert.equal(binRes.status, 200);
  const decoded = Buffer.from(binRes.bodyBase64, "base64");
  assert.deepEqual([...decoded], [0xde, 0xad, 0xbe, 0xef, 1, 2, 3, 4]);
  assert.ok(progressEvents.some((e) => e.phase === "uploading"));
  assert.ok(progressEvents.some((e) => e.phase === "complete"));
  console.log("  [PASS] binary request/response + upload/download progress callbacks");

  // 1b. Multipart FormData file upload
  const mpRes = JSON.parse(await transport.methods["transfer.v2"](JSON.stringify({
    schema: "lakeport.transfer.request/2",
    id: "req-mp-1",
    method: "POST",
    url: `${baseUrl}/multipart`,
    body: {
      kind: "multipart",
      boundary: "lp-boundary-test-123456",
      parts: [
        { kind: "bytes", name: "title", contentType: "text/plain", dataBase64: Buffer.from("hello-lakeport").toString("base64") },
        { kind: "bytes", name: "file", filename: "note.txt", contentType: "text/plain", dataBase64: Buffer.from("file-bytes-42").toString("base64") },
      ],
    },
  })));
  assert.equal(mpRes.status, 200);
  const mpBody = JSON.parse(Buffer.from(mpRes.bodyBase64, "base64").toString("utf8"));
  assert.match(mpBody.ct, /^multipart\/form-data;/);
  assert.ok(mpBody.bodyText.includes("hello-lakeport"));
  assert.ok(mpBody.bodyText.includes("file-bytes-42"));
  console.log("  [PASS] multipart FormData file upload");

  // 1c. Chunked upload
  const { uploadId } = JSON.parse(await transport.methods["upload.open.v2"](JSON.stringify({ contentType: "application/octet-stream" })));
  await transport.methods["upload.chunk.v2"](JSON.stringify({ uploadId, dataBase64: Buffer.from([10, 20]).toString("base64") }));
  await transport.methods["upload.chunk.v2"](JSON.stringify({ uploadId, dataBase64: Buffer.from([30, 40]).toString("base64") }));
  await transport.methods["upload.finish.v2"](JSON.stringify({ uploadId }));
  const chRes = JSON.parse(await transport.methods["transfer.v2"](JSON.stringify({
    schema: "lakeport.transfer.request/2",
    id: "req-chunk-1",
    method: "POST",
    url: `${baseUrl}/binary`,
    body: { kind: "chunkedUpload", uploadId },
  })));
  assert.deepEqual([...Buffer.from(chRes.bodyBase64, "base64")], [0xde, 0xad, 0xbe, 0xef, 10, 20, 30, 40]);
  console.log("  [PASS] chunked upload open/chunk/finish + transfer.v2");

  // 1d. AbortController cancellation token
  const tokenId = "tok-cancel-1";
  const slowPromise = transport.methods["transfer.v2"](JSON.stringify({
    schema: "lakeport.transfer.request/2",
    id: "req-slow-1",
    method: "GET",
    url: `${baseUrl}/slow`,
    abortToken: tokenId,
  }));
  await new Promise((r) => setTimeout(r, 30));
  const aborted = await transport.methods["abort.transfer.v2"](JSON.stringify({ tokenId, reason: "user_cancel" }));
  assert.equal(aborted, "1");
  await assert.rejects(slowPromise, (e) => e.code === 5);
  console.log("  [PASS] AbortController request cancellation (code 5)");

  // 1e. Persistent CookieJar (Set-Cookie capture + Cookie injection + query + clear)
  await transport.methods["transfer.v2"](JSON.stringify({
    schema: "lakeport.transfer.request/2",
    id: "req-ck-set",
    method: "GET",
    url: `${baseUrl}/set-cookie`,
    cookiePolicy: { mode: "persistent", jarId: "test-jar" },
  }));
  const ckRes = JSON.parse(await transport.methods["transfer.v2"](JSON.stringify({
    schema: "lakeport.transfer.request/2",
    id: "req-ck-check",
    method: "GET",
    url: `${baseUrl}/check-cookie`,
    cookiePolicy: { mode: "persistent", jarId: "test-jar" },
  })));
  const ckEcho = JSON.parse(Buffer.from(ckRes.bodyBase64, "base64").toString("utf8"));
  assert.ok(ckEcho.cookie.includes("lp_session=secret123"));
  const listRes = JSON.parse(await transport.methods["cookies.get.v2"](JSON.stringify({
    jarId: "test-jar", persistent: true, url: `${baseUrl}/`,
  })));
  assert.ok(listRes.cookies.some((c) => c.name === "lp_session" && c.value === "secret123"));
  await transport.methods["cookies.clear.v2"](JSON.stringify({ jarId: "test-jar", persistent: true }));
  console.log("  [PASS] CookieJar Set-Cookie capture + injection + list + clear");

  // 1f. Connection header normalization + live WebSocket v2
  assert.equal(normalizeConnectionHeader("keep-alive, Upgrade, upgrade"), "keep-alive, upgrade");
  assert.equal(hasUpgradeToken("keep-alive, Upgrade"), true);
  assert.equal(hasUpgradeToken("keep-alive"), false);
  if (typeof globalThis.WebSocket === "function") {
    let resolveMsg;
    const msgReady = new Promise((r) => { resolveMsg = r; });
    const unsubWs = transport.streams["ws.events.v2"]("{}", (evStr) => {
      const ev = JSON.parse(evStr);
      if (ev.id === "ws1" && ev.type === "open") {
        transport.methods["ws.send.v2"](JSON.stringify({ id: "ws1", kind: "text", data: "ping-lakeport" }));
      }
      if (ev.id === "ws1" && ev.type === "text") resolveMsg(ev);
    });
    transport.methods["ws.connect.v2"](JSON.stringify({ id: "ws1", url: `ws://127.0.0.1:${port}/ws` }));
    const msg = await Promise.race([msgReady, new Promise((_, rej) => setTimeout(() => rej(new Error("WS timeout")), 3000))]);
    assert.equal(msg.data, "echo:ping-lakeport");
    transport.methods["ws.close.v2"](JSON.stringify({ id: "ws1", code: 1000, reason: "done" }));
    unsubWs();
    console.log("  [PASS] WebSocket v2 live loopback connect/send/receive/close + Connection normalization");
  }

  console.log("=== 2. Storage Web Adapter ===");
  const kvCap = JSON.parse(await storage.methods["secure.capabilities.v1"]("{}"));
  assert.equal(kvCap.hardwareBacked, false);
  const sqlCap = JSON.parse(await storage.methods["sqlite.capabilities.v1"]("{}"));
  assert.equal(typeof sqlCap.available, "boolean");
  console.log("  [PASS] storage.mjs honest capabilities:", { kvLevel: kvCap.securityLevel, hardwareBacked: kvCap.hardwareBacked, sqliteAvail: sqlCap.available });

  console.log("=== 3. Media & Embedded Surfaces Web Adapter ===");
  assert.equal(validWebViewUrl("https://lakeport.dev/embed"), true);
  assert.equal(validWebViewUrl("javascript:alert(1)"), false);
  assert.equal(validWebViewUrl("file:///etc/passwd"), false);
  assert.equal(isOriginAllowed(["https://lakeport.dev"], "https://lakeport.dev"), true);
  assert.equal(isOriginAllowed(["https://lakeport.dev"], "https://evil.example"), false);
  const cCap = JSON.parse(await media.methods["canvas.capabilities.v1"]("{}"));
  const wvCap = JSON.parse(await media.methods["webview.capabilities.v1"]("{}"));
  const camCap = JSON.parse(await media.methods["camera.capabilities.v1"]("{}"));
  assert.equal(cCap.available, false);
  assert.equal(wvCap.available, false);
  assert.equal(camCap.cameraCapture, false);
  console.log("  [PASS] media-device.mjs URL/origin guards + honest headless capabilities");

  console.log("=== 4. Device Platform Web Adapter ===");
  assert.equal(validExternalUrl("https://lakeport.dev"), true);
  assert.equal(validExternalUrl("mailto:hi@lakeport.dev"), true);
  assert.equal(validExternalUrl("javascript:alert(1)"), false);
  assert.equal(validExternalUrl("file:///etc/shadow"), false);
  await assert.rejects(
    async () => devicePlatform.methods["deeplinks.openExternal.v1"](JSON.stringify({ url: "javascript:alert(1)" })),
    (e) => e.code === 3
  );
  const perm = JSON.parse(await devicePlatform.methods["permissions.check.v1"](JSON.stringify({ kind: "camera" })));
  assert.equal(perm.status, "unavailable");
  const bio = JSON.parse(await devicePlatform.methods["biometrics.capabilities.v1"]("{}"));
  assert.equal(bio.available, false);
  const hap = JSON.parse(await devicePlatform.methods["haptics.capabilities.v1"]("{}"));
  assert.equal(hap.available, false);
  console.log("  [PASS] device-platform.mjs external URL guard + honest headless capabilities");

  console.log("\nALL WEB ADAPTER TESTS PASSED!");
} finally {
  server.close();
}
