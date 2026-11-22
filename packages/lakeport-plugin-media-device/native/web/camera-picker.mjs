/**
 * Camera Capture & Multi-File / Photo Picker — Web Adapter (`dev.lakeport.media-device`)
 */

function bytesToBase64(bytes) {
  let bin = "";
  for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
  return btoa(bin);
}

export function installCameraAndPicker(plugin) {
  plugin.methods["camera.capabilities.v1"] = () => {
    const hasCam = typeof globalThis.navigator?.mediaDevices?.getUserMedia === "function" &&
      typeof globalThis.document?.createElement === "function";
    const hasPicker = typeof globalThis.document?.createElement === "function";
    return JSON.stringify({
      cameraCapture: hasCam,
      photoPicker: hasPicker,
      filePicker: hasPicker,
      multiSelect: hasPicker,
      backend: hasPicker ? "WebMediaDevices+FileInput" : "unavailable",
      note: hasPicker ? "Browser getUserMedia + HTMLInputElement(type=file)" : "DOM unavailable",
    });
  };

  plugin.methods["camera.capturePhoto.v1"] = async (raw) => {
    const p = JSON.parse(raw || "{}");
    if (typeof globalThis.navigator?.mediaDevices?.getUserMedia !== "function" ||
        typeof globalThis.document?.createElement !== "function") {
      throw Object.assign(new Error("Camera capture unavailable in this runtime"), { code: 4 });
    }
    const facingMode = p.facing === "front" ? "user" : "environment";
    const quality = Math.max(0.01, Math.min(1, Number(p.quality ?? 85) / 100));
    const stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode }, audio: false });
    try {
      const video = document.createElement("video");
      video.srcObject = stream;
      video.muted = true;
      await video.play();
      const w = Math.min(video.videoWidth || 640, Number(p.maxWidth || 1920));
      const h = Math.min(video.videoHeight || 480, Number(p.maxHeight || 1920));
      const canvas = document.createElement("canvas");
      canvas.width = w;
      canvas.height = h;
      canvas.getContext("2d").drawImage(video, 0, 0, w, h);
      const dataUrl = canvas.toDataURL("image/jpeg", quality);
      const b64 = dataUrl.replace(/^data:image\/jpeg;base64,/, "");
      return JSON.stringify({
        name: "capture.jpg",
        mime: "image/jpeg",
        byteLength: Math.floor((b64.length * 3) / 4),
        width: w,
        height: h,
        dataBase64: b64,
        handle: null,
      });
    } finally {
      stream.getTracks().forEach((t) => t.stop());
    }
  };

  plugin.methods["picker.pickFiles.v1"] = async (raw) => {
    const p = JSON.parse(raw || "{}");
    if (typeof globalThis.document?.createElement !== "function") {
      throw Object.assign(new Error("File picker unavailable in headless JS runtime"), { code: 4 });
    }
    const maxCount = Math.min(50, Math.max(1, Number(p.maxCount || 10)));
    const maxBytes = Math.min(52428800, Math.max(1, Number(p.maxBytesPerFile || 10485760)));
    return new Promise((resolve, reject) => {
      const input = document.createElement("input");
      input.type = "file";
      if (Array.isArray(p.accept) && p.accept.length > 0) input.accept = p.accept.join(",");
      input.multiple = Boolean(p.multiple);
      input.onchange = async () => {
        try {
          const files = Array.from(input.files || []).slice(0, maxCount);
          const out = [];
          for (const f of files) {
            if (f.size > maxBytes) continue;
            const buf = new Uint8Array(await f.arrayBuffer());
            out.push({
              name: f.name,
              mime: f.type || "application/octet-stream",
              byteLength: buf.length,
              width: null,
              height: null,
              dataBase64: bytesToBase64(buf),
              handle: null,
            });
          }
          resolve(JSON.stringify({ files: out }));
        } catch (err) {
          reject(Object.assign(new Error(String(err?.message || err)), { code: 6 }));
        }
      };
      input.oncancel = () => reject(Object.assign(new Error("user cancelled picker"), { code: 5 }));
      input.click();
    });
  };
}
