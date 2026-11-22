/**
 * Lakeport Essential Mobile & Desktop Platform Capabilities — Web Adapter (`dev.lakeport.device-platform`)
 * Covers Permissions, Biometrics (WebAuthn platform authenticator probe), Geolocation, Haptics,
 * Clipboard (text + image/MIME via Async Clipboard API), Web Share API, Deep Links, and Notifications.
 */

const err = (code, msg) => Object.assign(new Error(msg), { code });

function parseObj(raw) {
  const p = raw ? JSON.parse(raw) : {};
  if (!p || typeof p !== "object" || Array.isArray(p)) throw err(3, "Expected JSON object");
  return p;
}

export function validExternalUrl(url) {
  if (typeof url !== "string" || url.length === 0 || url.length > 4096) return false;
  const low = url.toLowerCase();
  if (low.startsWith("javascript:") || low.startsWith("data:") || low.startsWith("file:") || low.startsWith("vbscript:")) {
    return false;
  }
  return low.startsWith("https://") || low.startsWith("http://") || low.startsWith("mailto:") || low.startsWith("tel:");
}

const deepLinkSubs = new Set();
const notifSubs = new Set();
const scheduledNotifTimers = new Map();

function b64ToBytes(b64) {
  const bin = atob(b64);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return bytes;
}

function bytesToB64(bytes) {
  let bin = "";
  for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
  return btoa(bin);
}

const methods = {
  // ---- Permissions ----
  async "permissions.check.v1"(raw) {
    const p = parseObj(raw);
    const kind = String(p.kind || "");
    if (kind === "notifications" && typeof globalThis.Notification !== "undefined") {
      const st = Notification.permission === "default" ? "prompt" : Notification.permission;
      return JSON.stringify({ kind, status: st, canAskAgain: st === "prompt", shouldShowRationale: false, note: "Web Notification.permission" });
    }
    const map = {
      camera: "camera",
      microphone: "microphone",
      locationWhenInUse: "geolocation",
      locationAlways: "geolocation",
      notifications: "notifications",
      clipboardRead: "clipboard-read",
    };
    const webName = map[kind];
    if (!webName || typeof globalThis.navigator?.permissions?.query !== "function") {
      return JSON.stringify({ kind, status: "unavailable", canAskAgain: false, shouldShowRationale: false, note: "Permissions API unavailable for this kind on Web" });
    }
    try {
      const res = await navigator.permissions.query({ name: webName });
      return JSON.stringify({ kind, status: res.state, canAskAgain: res.state === "prompt", shouldShowRationale: false, note: "Web Permissions API" });
    } catch {
      return JSON.stringify({ kind, status: "unavailable", canAskAgain: false, shouldShowRationale: false, note: "Browser does not expose this permission query" });
    }
  },
  async "permissions.request.v1"(raw) {
    const p = parseObj(raw);
    const kind = String(p.kind || "");
    if (kind === "notifications" && typeof globalThis.Notification?.requestPermission === "function") {
      const res = await Notification.requestPermission();
      const st = res === "default" ? "prompt" : res;
      return JSON.stringify({ kind, status: st, canAskAgain: st === "prompt", shouldShowRationale: false, note: "Notification.requestPermission" });
    }
    return methods["permissions.check.v1"](raw);
  },
  "permissions.rationale.v1"(raw) {
    parseObj(raw);
    return JSON.stringify({ shouldShowRationale: false });
  },
  "permissions.openSettings.v1"() {
    return JSON.stringify({ opened: false });
  },

  // ---- Biometrics ----
  async "biometrics.capabilities.v1"() {
    let avail = false;
    try {
      if (typeof globalThis.PublicKeyCredential?.isUserVerifyingPlatformAuthenticatorAvailable === "function") {
        avail = await PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable();
      }
    } catch {}
    return JSON.stringify({
      available: avail,
      enrolled: avail,
      biometryType: avail ? "webAuthnPlatform" : "none",
      deviceCredentialFallback: false,
      backend: avail ? "WebAuthnPlatform" : "unavailable",
      note: avail ? "WebAuthn platform authenticator detected" : "No WebAuthn platform authenticator in this runtime",
    });
  },
  async "biometrics.authenticate.v1"(raw) {
    const p = parseObj(raw);
    if (!p.reason || typeof p.reason !== "string") throw err(3, "reason required");
    if (typeof globalThis.navigator?.credentials?.get !== "function") {
      throw err(4, "WebAuthn credentials API unavailable");
    }
    throw err(4, "WebAuthn biometric authentication requires RP challenge & registered credential ID");
  },

  // ---- Geolocation ----
  "geolocation.capabilities.v1"() {
    const avail = typeof globalThis.navigator?.geolocation?.getCurrentPosition === "function";
    return JSON.stringify({
      available: avail,
      highAccuracySupported: avail,
      backgroundSupported: false,
      backend: avail ? "WebGeolocation" : "unavailable",
      note: avail ? "Browser navigator.geolocation" : "Geolocation unavailable",
    });
  },
  "geolocation.currentPosition.v1"(raw) {
    const p = parseObj(raw);
    if (typeof globalThis.navigator?.geolocation?.getCurrentPosition !== "function") {
      throw err(4, "Geolocation unavailable");
    }
    return new Promise((resolve, reject) => {
      navigator.geolocation.getCurrentPosition(
        (pos) => resolve(JSON.stringify({
          latitude: pos.coords.latitude,
          longitude: pos.coords.longitude,
          accuracyMeters: pos.coords.accuracy,
          altitudeMeters: pos.coords.altitude,
          headingDegrees: pos.coords.heading,
          speedMps: pos.coords.speed,
          timestampMs: Math.round(pos.timestamp),
        })),
        (e) => reject(err(e.code === 1 ? 2 : 4, e.message || "Geolocation failed")),
        { enableHighAccuracy: Boolean(p.highAccuracy), timeout: Number(p.timeoutMs || 15000), maximumAge: Number(p.maximumAgeMs || 0) }
      );
    });
  },

  // ---- Haptics ----
  "haptics.capabilities.v1"() {
    const vib = typeof globalThis.navigator?.vibrate === "function";
    return JSON.stringify({
      available: vib,
      impactSupported: vib,
      notificationSupported: vib,
      selectionSupported: vib,
      vibrateSupported: vib,
      backend: vib ? "WebVibrationAPI" : "unavailable",
    });
  },
  "haptics.impact.v1"(raw) {
    const p = parseObj(raw);
    if (typeof globalThis.navigator?.vibrate !== "function") throw err(4, "Vibration API unavailable");
    const map = { light: 10, soft: 12, medium: 20, rigid: 25, heavy: 35 };
    navigator.vibrate(map[p.style] ?? 20);
    return "1";
  },
  "haptics.notification.v1"(raw) {
    const p = parseObj(raw);
    if (typeof globalThis.navigator?.vibrate !== "function") throw err(4, "Vibration API unavailable");
    const map = { success: [15, 40, 25], warning: [25, 50, 25], error: [35, 40, 35, 40, 50] };
    navigator.vibrate(map[p.type] ?? [20]);
    return "1";
  },
  "haptics.selection.v1"() {
    if (typeof globalThis.navigator?.vibrate !== "function") throw err(4, "Vibration API unavailable");
    navigator.vibrate(8);
    return "1";
  },
  "haptics.vibrate.v1"(raw) {
    const p = parseObj(raw);
    const ms = Number(p.durationMs ?? 0);
    if (!Number.isInteger(ms) || ms < 0 || ms > 5000) throw err(3, "durationMs must be 0..5000");
    if (typeof globalThis.navigator?.vibrate !== "function") throw err(4, "Vibration API unavailable");
    navigator.vibrate(ms);
    return "1";
  },

  // ---- Clipboard ----
  "clipboard.capabilities.v1"() {
    const cb = globalThis.navigator?.clipboard;
    const hasText = typeof cb?.readText === "function" && typeof cb?.writeText === "function";
    const hasImg = typeof cb?.read === "function" && typeof cb?.write === "function" && typeof globalThis.ClipboardItem === "function";
    return JSON.stringify({
      available: hasText || hasImg,
      readText: hasText,
      writeText: hasText,
      readImage: hasImg,
      writeImage: hasImg,
      backend: (hasText || hasImg) ? "WebAsyncClipboard" : "unavailable",
    });
  },
  async "clipboard.read.v1"(raw) {
    const p = parseObj(raw);
    const cb = globalThis.navigator?.clipboard;
    if (!cb) throw err(4, "Web Clipboard API unavailable");
    if (p.mime && p.mime !== "text/plain" && typeof cb.read === "function") {
      const items = await cb.read();
      for (const item of items) {
        if (item.types.includes(p.mime)) {
          const blob = await item.getType(p.mime);
          if (p.mime.startsWith("text/")) {
            return JSON.stringify({ mime: p.mime, text: await blob.text() });
          }
          const bytes = new Uint8Array(await blob.arrayBuffer());
          return JSON.stringify({ mime: p.mime, dataBase64: bytesToB64(bytes) });
        }
      }
    }
    if (typeof cb.readText === "function") {
      const text = await cb.readText();
      return JSON.stringify({ mime: "text/plain", text });
    }
    throw err(4, "Clipboard read unavailable");
  },
  async "clipboard.write.v1"(raw) {
    const p = parseObj(raw);
    const cb = globalThis.navigator?.clipboard;
    if (!cb) throw err(4, "Web Clipboard API unavailable");
    const mime = String(p.mime || "text/plain");
    if (mime === "text/plain" && typeof p.text === "string" && typeof cb.writeText === "function") {
      await cb.writeText(p.text);
      return "1";
    }
    if (typeof cb.write === "function" && typeof globalThis.ClipboardItem === "function") {
      const blob = typeof p.dataBase64 === "string"
        ? new Blob([b64ToBytes(p.dataBase64)], { type: mime })
        : new Blob([String(p.text || "")], { type: mime });
      await cb.write([new ClipboardItem({ [mime]: blob })]);
      return "1";
    }
    throw err(4, "Clipboard write unavailable for requested MIME");
  },

  // ---- Share ----
  "share.capabilities.v1"() {
    const hasShare = typeof globalThis.navigator?.share === "function";
    const hasFiles = typeof globalThis.navigator?.canShare === "function";
    return JSON.stringify({
      available: hasShare,
      shareText: hasShare,
      shareUrl: hasShare,
      shareFiles: hasFiles,
      backend: hasShare ? "WebShareAPI" : "unavailable",
    });
  },
  async "share.present.v1"(raw) {
    const p = parseObj(raw);
    if (typeof globalThis.navigator?.share !== "function") throw err(4, "Web Share API unavailable");
    const data = {};
    if (p.title) data.title = String(p.title);
    if (p.text) data.text = String(p.text);
    if (p.url) data.url = String(p.url);
    if (Array.isArray(p.files) && p.files.length > 0 && typeof globalThis.File === "function") {
      data.files = p.files.map((f) => new File([b64ToBytes(f.dataBase64)], f.name, { type: f.mime }));
    }
    await navigator.share(data);
    return JSON.stringify({ completed: true, activityType: "web.share" });
  },

  // ---- Deep Links ----
  "deeplinks.initialUrl.v1"() {
    return JSON.stringify({ url: globalThis.location?.href ?? null });
  },
  "deeplinks.openExternal.v1"(raw) {
    const p = parseObj(raw);
    if (!validExternalUrl(p.url)) throw err(3, "disallowed or invalid external URL scheme");
    if (typeof globalThis.open !== "function") return JSON.stringify({ opened: false });
    const w = globalThis.open(p.url, "_blank", "noopener,noreferrer");
    return JSON.stringify({ opened: Boolean(w) });
  },

  // ---- Notifications ----
  "notifications.capabilities.v1"() {
    const hasNotif = typeof globalThis.Notification === "function";
    const hasPush = typeof globalThis.PushManager === "function";
    return JSON.stringify({
      localAvailable: hasNotif,
      pushAvailable: hasPush,
      permissionStatus: hasNotif ? (Notification.permission === "default" ? "prompt" : Notification.permission) : "unavailable",
      backend: hasNotif ? "WebNotificationAPI" : "unavailable",
      note: hasNotif ? "Browser Notification API" : "Notification API unavailable in headless runtime",
    });
  },
  "notifications.scheduleLocal.v1"(raw) {
    const p = parseObj(raw);
    if (!p.id || !p.title) throw err(3, "id and title required");
    if (typeof globalThis.Notification !== "function") throw err(4, "Web Notification API unavailable");
    if (Notification.permission !== "granted") throw err(2, "Notification permission not granted");
    const fire = () => {
      scheduledNotifTimers.delete(p.id);
      const n = new Notification(String(p.title), { body: String(p.body || ""), tag: String(p.id) });
      n.onclick = () => {
        const msg = JSON.stringify({ kind: "tapped", id: p.id, title: p.title, body: p.body || "", dataJson: p.dataJson ?? null });
        for (const emit of notifSubs) emit(msg);
      };
      const recMsg = JSON.stringify({ kind: "received", id: p.id, title: p.title, body: p.body || "", dataJson: p.dataJson ?? null });
      for (const emit of notifSubs) emit(recMsg);
    };
    const delay = Number(p.delayMs || 0);
    if (delay > 0) {
      const tid = setTimeout(fire, delay);
      scheduledNotifTimers.set(p.id, tid);
    } else {
      fire();
    }
    return "1";
  },
  "notifications.cancelLocal.v1"(raw) {
    const p = parseObj(raw);
    const tid = scheduledNotifTimers.get(p.id);
    if (tid) { clearTimeout(tid); scheduledNotifTimers.delete(p.id); }
    return "1";
  },
  "notifications.cancelAllLocal.v1"() {
    for (const tid of scheduledNotifTimers.values()) clearTimeout(tid);
    scheduledNotifTimers.clear();
    return "1";
  },
  "notifications.registerPush.v1"() {
    throw err(4, "Web Push registration requires a ServiceWorkerRegistration and VAPID applicationServerKey");
  },
};

const streams = {
  "geolocation.watch.v1"(raw, emit, fail) {
    const p = parseObj(raw);
    if (typeof globalThis.navigator?.geolocation?.watchPosition !== "function") {
      fail(4, "Geolocation watch unavailable");
      return () => {};
    }
    const id = navigator.geolocation.watchPosition(
      (pos) => emit(JSON.stringify({
        latitude: pos.coords.latitude,
        longitude: pos.coords.longitude,
        accuracyMeters: pos.coords.accuracy,
        altitudeMeters: pos.coords.altitude,
        headingDegrees: pos.coords.heading,
        speedMps: pos.coords.speed,
        timestampMs: Math.round(pos.timestamp),
      })),
      (e) => fail(e.code === 1 ? 2 : 4, e.message || "Geolocation watch error"),
      { enableHighAccuracy: Boolean(p.highAccuracy), timeout: Number(p.timeoutMs || 15000), maximumAge: Number(p.maximumAgeMs || 0) }
    );
    return () => navigator.geolocation.clearWatch(id);
  },
  "deeplinks.events.v1"(_raw, emit) {
    deepLinkSubs.add(emit);
    const onHash = () => emit(JSON.stringify({ url: globalThis.location?.href ?? "", source: "web.hashchange", timestampMs: Date.now() }));
    if (typeof globalThis.addEventListener === "function") {
      globalThis.addEventListener("hashchange", onHash);
      globalThis.addEventListener("popstate", onHash);
    }
    return () => {
      deepLinkSubs.delete(emit);
      if (typeof globalThis.removeEventListener === "function") {
        globalThis.removeEventListener("hashchange", onHash);
        globalThis.removeEventListener("popstate", onHash);
      }
    };
  },
  "notifications.events.v1"(_raw, emit) {
    notifSubs.add(emit);
    return () => notifSubs.delete(emit);
  },
};

const plugin = {
  id: "dev.lakeport.device-platform",
  methods,
  events: streams,
  streams,
};
export default plugin;
