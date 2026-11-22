/**
 * 2D Canvas Drawing Surface — Web Adapter (`dev.lakeport.media.canvas`)
 * Backs both mounted `<canvas>` native-views and offscreen drawing/PNG snapshots.
 */

const canvases = new Map(); // canvasId -> { canvas, ctx, width, height }

function createCanvasEl(w, h) {
  if (typeof globalThis.document?.createElement === "function") {
    const c = document.createElement("canvas");
    c.width = w;
    c.height = h;
    return c;
  }
  if (typeof globalThis.OffscreenCanvas === "function") {
    return new OffscreenCanvas(w, h);
  }
  return null;
}

function getOrCreateCanvas(canvasId, w, h) {
  let rec = canvases.get(canvasId);
  if (!rec) {
    const canvas = createCanvasEl(w, h);
    if (!canvas) return null;
    const ctx = canvas.getContext("2d");
    if (!ctx) return null;
    rec = { canvas, ctx, width: w, height: h };
    canvases.set(canvasId, rec);
  } else if (rec.width !== w || rec.height !== h) {
    rec.canvas.width = w;
    rec.canvas.height = h;
    rec.width = w;
    rec.height = h;
  }
  return rec;
}

export function executeDrawOps(ctx, ops) {
  for (const op of ops || []) {
    switch (op.op) {
      case "clearRect":
        ctx.clearRect(op.x, op.y, op.w, op.h);
        break;
      case "fillRect":
        ctx.fillRect(op.x, op.y, op.w, op.h);
        break;
      case "strokeRect":
        ctx.strokeRect(op.x, op.y, op.w, op.h);
        break;
      case "fillCircle":
        ctx.beginPath();
        ctx.arc(op.cx, op.cy, op.r, 0, Math.PI * 2);
        ctx.fill();
        break;
      case "strokeCircle":
        ctx.beginPath();
        ctx.arc(op.cx, op.cy, op.r, 0, Math.PI * 2);
        ctx.stroke();
        break;
      case "line":
        ctx.beginPath();
        ctx.moveTo(op.x1, op.y1);
        ctx.lineTo(op.x2, op.y2);
        ctx.stroke();
        break;
      case "fillText":
        ctx.font = `${op.fontSize || 14}px sans-serif`;
        ctx.fillText(String(op.text ?? ""), op.x, op.y);
        break;
      case "setFillColor":
        ctx.fillStyle = String(op.color ?? "#000000");
        break;
      case "setStrokeColor":
        ctx.strokeStyle = String(op.color ?? "#000000");
        break;
      case "setLineWidth":
        ctx.lineWidth = Number(op.width ?? 1);
        break;
      case "setAlpha":
        ctx.globalAlpha = Math.max(0, Math.min(1, Number(op.alpha ?? 1)));
        break;
      case "save":
        ctx.save();
        break;
      case "restore":
        ctx.restore();
        break;
      case "translate":
        ctx.translate(op.dx, op.dy);
        break;
      case "scale":
        ctx.scale(op.sx, op.sy);
        break;
      case "rotate":
        ctx.rotate(op.radians);
        break;
    }
  }
}

export function installCanvas(plugin) {
  const available = () =>
    typeof globalThis.document?.createElement === "function" ||
    typeof globalThis.OffscreenCanvas === "function";

  plugin.methods["canvas.capabilities.v1"] = () =>
    JSON.stringify({
      available: available(),
      backend: typeof globalThis.document !== "undefined" ? "HTMLCanvas2D" : (typeof globalThis.OffscreenCanvas === "function" ? "OffscreenCanvas2D" : "unavailable"),
      snapshotPng: available(),
      maxDimension: 4096,
    });

  plugin.methods["canvas.draw.v1"] = (raw) => {
    const p = JSON.parse(raw);
    if (!p.canvasId || p.width < 1 || p.height < 1 || p.width > 4096 || p.height > 4096) {
      throw Object.assign(new Error("invalid canvas draw args"), { code: 3 });
    }
    const rec = getOrCreateCanvas(p.canvasId, p.width, p.height);
    if (!rec) throw Object.assign(new Error("2D Canvas unavailable"), { code: 4 });
    executeDrawOps(rec.ctx, p.ops);
    return "1";
  };

  plugin.methods["canvas.clear.v1"] = (raw) => {
    const p = JSON.parse(raw);
    const rec = canvases.get(p.canvasId);
    if (rec) rec.ctx.clearRect(0, 0, rec.width, rec.height);
    return "1";
  };

  plugin.methods["canvas.snapshot.v1"] = async (raw) => {
    const p = JSON.parse(raw);
    const rec = canvases.get(p.canvasId);
    if (!rec) throw Object.assign(new Error("unknown canvasId"), { code: 4 });
    let dataBase64 = "";
    if (typeof rec.canvas.toDataURL === "function") {
      const url = rec.canvas.toDataURL("image/png");
      dataBase64 = url.replace(/^data:image\/png;base64,/, "");
    } else if (typeof rec.canvas.convertToBlob === "function") {
      const blob = await rec.canvas.convertToBlob({ type: "image/png" });
      const bytes = new Uint8Array(await blob.arrayBuffer());
      let bin = "";
      for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
      dataBase64 = btoa(bin);
    }
    return JSON.stringify({ mime: "image/png", width: rec.width, height: rec.height, dataBase64 });
  };

  plugin.views = plugin.views || {};
  plugin.views["dev.lakeport.media.canvas"] = {
    create(props) {
      const id = props?.canvasId || props?.id || `canvas-${canvases.size + 1}`;
      const w = Number(props?.width || 300);
      const h = Number(props?.height || 150);
      const rec = getOrCreateCanvas(id, w, h);
      const el = rec?.canvas || document.createElement("canvas");
      el.dataset.lakeportCanvasId = id;
      if (props?.ops) executeDrawOps(el.getContext("2d"), props.ops);
      return el;
    },
    update(el, props) {
      const id = props?.canvasId || el.dataset.lakeportCanvasId;
      if (props?.width && props?.height) {
        el.width = Number(props.width);
        el.height = Number(props.height);
      }
      if (props?.ops) executeDrawOps(el.getContext("2d"), props.ops);
      if (id) canvases.set(id, { canvas: el, ctx: el.getContext("2d"), width: el.width, height: el.height });
    },
    dispose(el) {
      const id = el?.dataset?.lakeportCanvasId;
      if (id) canvases.delete(id);
    },
  };
}
