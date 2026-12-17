// Embedded/external image asset store and Canvas 2D rasterizer (plain + mesh).
// Browser-standard APIs only; never performs network fetches.

const MAX_IMAGE_BYTES = 8 * 1024 * 1024;
const MAX_IMAGE_DIM = 8192;
const MAX_IMAGE_PIXELS = 16_777_216;
const MAX_CACHE_PIXELS = 64_000_000;
const MAX_SCRATCH_DIM = 2048;
const MAX_SURFACE_DEPTH = 16;

const pictureStores = new WeakMap();

export function attachStore(picture, store) {
  if (picture && store) pictureStores.set(picture, store);
  return picture;
}

export function resolveStore(picture, explicit) {
  if (explicit) {
    if (explicit instanceof ImageStore) return explicit;
    if (explicit.images instanceof ImageStore) return explicit.images;
    return explicit;
  }
  return picture ? pictureStores.get(picture) : null;
}

// Sniff format and natural dimensions directly from PNG/JPEG/WebP headers
// before handing bytes to any decoder, rejecting oversize pixel bombs early.
export function inspectImageBytes(bytes) {
  if (!(bytes instanceof Uint8Array) || bytes.byteLength < 12) return null;
  if (bytes.byteLength > MAX_IMAGE_BYTES) {
    return { mime: "", width: 0, height: 0, error: "oversize-bytes" };
  }
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);

  // PNG: 8-byte signature + IHDR chunk (width @ 16, height @ 20)
  if (
    bytes.byteLength >= 24 &&
    bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47 &&
    bytes[4] === 0x0d && bytes[5] === 0x0a && bytes[6] === 0x1a && bytes[7] === 0x0a &&
    bytes[12] === 0x49 && bytes[13] === 0x48 && bytes[14] === 0x44 && bytes[15] === 0x52
  ) {
    return { mime: "image/png", width: view.getUint32(16, false), height: view.getUint32(20, false) };
  }

  // JPEG: SOI (FF D8 FF) then scan markers for SOF0..SOF3/SOF5..SOF7/SOF9..SOF11/SOF13..SOF15
  if (bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) {
    let off = 2;
    while (off + 4 <= bytes.byteLength) {
      if (bytes[off] !== 0xff) break;
      while (off < bytes.byteLength && bytes[off] === 0xff) off++;
      if (off >= bytes.byteLength) break;
      const marker = bytes[off++];
      if (marker === 0xd9 || marker === 0xda) break; // EOI / SOS
      if (marker === 0x01 || (marker >= 0xd0 && marker <= 0xd7)) continue;
      if (off + 2 > bytes.byteLength) break;
      const len = view.getUint16(off, false);
      if (len < 2 || off + len > bytes.byteLength) break;
      const isSof =
        (marker >= 0xc0 && marker <= 0xc3) ||
        (marker >= 0xc5 && marker <= 0xc7) ||
        (marker >= 0xc9 && marker <= 0xcb) ||
        (marker >= 0xcd && marker <= 0xcf);
      if (isSof && len >= 7) {
        return {
          mime: "image/jpeg",
          height: view.getUint16(off + 3, false),
          width: view.getUint16(off + 5, false),
        };
      }
      off += len;
    }
    return { mime: "image/jpeg", width: 0, height: 0 };
  }

  // WebP: RIFF....WEBP followed by VP8 / VP8L / VP8X chunk
  if (
    bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46 &&
    bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50
  ) {
    if (bytes.byteLength >= 30 && bytes[12] === 0x56 && bytes[13] === 0x50 && bytes[14] === 0x38) {
      const c = bytes[15];
      if (c === 0x20 && bytes[23] === 0x9d && bytes[24] === 0x01 && bytes[25] === 0x2a) {
        // VP8 lossy
        return {
          mime: "image/webp",
          width: view.getUint16(26, true) & 0x3fff,
          height: view.getUint16(28, true) & 0x3fff,
        };
      }
      if (c === 0x4c && bytes[20] === 0x2f) {
        // VP8L lossless
        const bits = view.getUint32(21, true);
        return {
          mime: "image/webp",
          width: (bits & 0x3fff) + 1,
          height: ((bits >>> 14) & 0x3fff) + 1,
        };
      }
      if (c === 0x58) {
        // VP8X extended
        const w = 1 + (bytes[24] | (bytes[25] << 8) | (bytes[26] << 16));
        const h = 1 + (bytes[27] | (bytes[28] << 8) | (bytes[29] << 16));
        return { mime: "image/webp", width: w, height: h };
      }
    }
    return { mime: "image/webp", width: 0, height: 0 };
  }

  return null;
}

function validDimensions(w, h) {
  return (
    Number.isFinite(w) &&
    Number.isFinite(h) &&
    w > 0 &&
    h > 0 &&
    w <= MAX_IMAGE_DIM &&
    h <= MAX_IMAGE_DIM &&
    w * h <= MAX_IMAGE_PIXELS
  );
}

function sourceSize(img) {
  if (!img) return { w: 0, h: 0 };
  const w = Number(img.naturalWidth || img.width || 0);
  const h = Number(img.naturalHeight || img.height || 0);
  return { w, h };
}

function isDrawableSource(v) {
  if (!v || typeof v !== "object") return false;
  if (v instanceof Uint8Array || v instanceof ArrayBuffer || ArrayBuffer.isView(v)) return false;
  if (typeof Blob !== "undefined" && v instanceof Blob) return false;
  const { w, h } = sourceSize(v);
  return w > 0 && h > 0;
}

function closeOwned(bitmap) {
  if (bitmap && typeof bitmap.close === "function") {
    try {
      bitmap.close();
    } catch {
      // Ignore already-closed ImageBitmap.
    }
  }
}

async function decodeBinary(bytes, mime) {
  // Browser fast path: createImageBitmap avoids DOM Image and object URL churn.
  if (typeof createImageBitmap === "function" && typeof Blob === "function") {
    const blob = new Blob([bytes], { type: mime });
    const bmp = await createImageBitmap(blob);
    return { bitmap: bmp, owned: true };
  }
  // Browser fallback via Blob URL (revoked immediately on load/error).
  if (typeof globalThis.Image === "function") {
    const img = new globalThis.Image();
    if (
      typeof HTMLImageElement === "function" &&
      img instanceof HTMLImageElement &&
      typeof URL?.createObjectURL === "function" &&
      typeof Blob === "function"
    ) {
      const url = URL.createObjectURL(new Blob([bytes], { type: mime }));
      try {
        await new Promise((resolve, reject) => {
          img.onload = () => resolve();
          img.onerror = () => reject(new Error("Image decode failed"));
          img.src = url;
        });
        return { bitmap: img, owned: false };
      } finally {
        URL.revokeObjectURL(url);
      }
    }
    img.src = bytes;
    if (typeof img.decode === "function") {
      await img.decode();
    }
    return { bitmap: img, owned: false };
  }
  throw new Error("No standard image decoder available");
}

export class ImageStore {
  #assets;
  #entries = new Map(); // id -> { state, bitmap, owned, width, height, error, token, promise, external }
  #listeners = new Set();
  #cachedPixels = 0;
  #disposed = false;
  #nextToken = 1;

  constructor(assets = [], readBytes = null, overrides = null) {
    this.#assets = Array.isArray(assets) ? assets : [];
    // Read embedded bytes at most once at load time, preferring host-supplied overrides.
    for (let id = 0; id < this.#assets.length; id++) {
      const info = this.#assets[id];
      if (!info?.image) continue;
      const supplied = this.#lookupOverride(overrides, id, info);
      if (supplied !== undefined && supplied !== null) {
        this.set(id, supplied);
        continue;
      }
      if (info.bytes > 0 && typeof readBytes === "function") {
        const raw = readBytes(id);
        if (raw instanceof Uint8Array && raw.byteLength > 0) {
          this.#startBinaryDecode(id, raw, false);
          continue;
        }
      }
      this.#entries.set(id, {
        state: "missing",
        bitmap: null,
        owned: false,
        width: info.width || 0,
        height: info.height || 0,
        error: "missing",
        token: this.#nextToken++,
        promise: Promise.resolve(null),
        external: false,
      });
    }
  }

  #lookupOverride(overrides, id, info) {
    if (!overrides) return undefined;
    if (typeof overrides === "function") return overrides(info, id);
    if (overrides instanceof Map) return overrides.has(id) ? overrides.get(id) : overrides.get(info.asset_id);
    if (Array.isArray(overrides)) return overrides[id];
    if (typeof overrides === "object") {
      if (Object.prototype.hasOwnProperty.call(overrides, id)) return overrides[id];
      if (info.asset_id != null && Object.prototype.hasOwnProperty.call(overrides, info.asset_id)) {
        return overrides[info.asset_id];
      }
    }
    return undefined;
  }

  #releaseEntry(prev) {
    if (!prev) return;
    if (prev.owned && prev.bitmap) {
      closeOwned(prev.bitmap);
      this.#cachedPixels = Math.max(0, this.#cachedPixels - prev.width * prev.height);
    }
    prev.bitmap = null;
    prev.owned = false;
  }

  #notify(id) {
    if (this.#disposed) return;
    for (const fn of this.#listeners) {
      try {
        fn(id, this);
      } catch {
        // Listener errors must not break decoding of other assets.
      }
    }
  }

  #startBinaryDecode(id, bytes, external) {
    const prev = this.#entries.get(id);
    this.#releaseEntry(prev);
    const token = this.#nextToken++;
    const meta = inspectImageBytes(bytes);
    if (!meta || !meta.mime || meta.error) {
      this.#entries.set(id, {
        state: "error",
        bitmap: null,
        owned: false,
        width: 0,
        height: 0,
        error: meta?.error || "unsupported-format",
        token,
        promise: Promise.resolve(null),
        external,
      });
      this.#notify(id);
      return;
    }
    if ((meta.width > 0 || meta.height > 0) && !validDimensions(meta.width, meta.height)) {
      this.#entries.set(id, {
        state: "error",
        bitmap: null,
        owned: false,
        width: meta.width,
        height: meta.height,
        error: "oversize-dimensions",
        token,
        promise: Promise.resolve(null),
        external,
      });
      this.#notify(id);
      return;
    }
    const entry = {
      state: "loading",
      bitmap: null,
      owned: false,
      width: meta.width || this.#assets[id]?.width || 0,
      height: meta.height || this.#assets[id]?.height || 0,
      error: "",
      token,
      promise: null,
      external,
    };
    this.#entries.set(id, entry);
    entry.promise = decodeBinary(bytes, meta.mime)
      .then(({ bitmap, owned }) => {
        const current = this.#entries.get(id);
        if (this.#disposed || !current || current.token !== token) {
          if (owned) closeOwned(bitmap);
          return null;
        }
        const { w, h } = sourceSize(bitmap);
        if (!validDimensions(w, h) || (owned && this.#cachedPixels + w * h > MAX_CACHE_PIXELS)) {
          if (owned) closeOwned(bitmap);
          current.state = "error";
          current.error = validDimensions(w, h) ? "cache-limit" : "oversize-dimensions";
          this.#notify(id);
          return null;
        }
        current.state = "ready";
        current.bitmap = bitmap;
        current.owned = owned;
        current.width = w;
        current.height = h;
        if (owned) this.#cachedPixels += w * h;
        this.#notify(id);
        return bitmap;
      })
      .catch(() => {
        const current = this.#entries.get(id);
        if (this.#disposed || !current || current.token !== token) return null;
        current.state = "error";
        current.error = "decode-failed";
        this.#notify(id);
        return null;
      });
  }

  set(id, source) {
    if (this.#disposed) return;
    if (!Number.isInteger(id) || id < 0) throw Error("invalid image asset id");
    const prev = this.#entries.get(id);
    if (source === null || source === undefined) {
      this.#releaseEntry(prev);
      this.#entries.set(id, {
        state: "missing",
        bitmap: null,
        owned: false,
        width: this.#assets[id]?.width || 0,
        height: this.#assets[id]?.height || 0,
        error: "missing",
        token: this.#nextToken++,
        promise: Promise.resolve(null),
        external: false,
      });
      this.#notify(id);
      return;
    }
    if (typeof source === "string") {
      throw Error("URL image sources are disabled; pass decoded Image/Canvas or binary bytes");
    }
    if (typeof source?.then === "function") {
      this.#releaseEntry(prev);
      const token = this.#nextToken++;
      const entry = {
        state: "loading",
        bitmap: null,
        owned: false,
        width: this.#assets[id]?.width || 0,
        height: this.#assets[id]?.height || 0,
        error: "",
        token,
        promise: null,
        external: true,
      };
      this.#entries.set(id, entry);
      entry.promise = Promise.resolve(source)
        .then((resolved) => {
          const current = this.#entries.get(id);
          if (this.#disposed || !current || current.token !== token) return null;
          if (resolved === null || resolved === undefined) {
            current.state = "missing";
            current.error = "missing";
            this.#notify(id);
            return null;
          }
          this.set(id, resolved);
          return this.#entries.get(id)?.promise ?? this.#entries.get(id)?.bitmap ?? null;
        })
        .catch(() => {
          const current = this.#entries.get(id);
          if (this.#disposed || !current || current.token !== token) return null;
          current.state = "error";
          current.error = "decode-failed";
          this.#notify(id);
          return null;
        });
      return;
    }
    if (source instanceof ArrayBuffer) {
      this.#startBinaryDecode(id, new Uint8Array(source), true);
      return;
    }
    if (ArrayBuffer.isView(source)) {
      this.#startBinaryDecode(
        id,
        new Uint8Array(source.buffer, source.byteOffset, source.byteLength),
        true,
      );
      return;
    }
    if (typeof Blob !== "undefined" && source instanceof Blob) {
      this.set(id, source.arrayBuffer().then((buf) => new Uint8Array(buf)));
      return;
    }
    if (isDrawableSource(source)) {
      this.#releaseEntry(prev);
      const { w, h } = sourceSize(source);
      const token = this.#nextToken++;
      if (!validDimensions(w, h)) {
        this.#entries.set(id, {
          state: "error",
          bitmap: null,
          owned: false,
          width: w,
          height: h,
          error: "oversize-dimensions",
          token,
          promise: Promise.resolve(null),
          external: true,
        });
        this.#notify(id);
        return;
      }
      this.#entries.set(id, {
        state: "ready",
        bitmap: source,
        owned: false,
        width: w,
        height: h,
        error: "",
        token,
        promise: Promise.resolve(source),
        external: true,
      });
      this.#notify(id);
      return;
    }
    throw Error("unsupported image source");
  }

  get(id) {
    if (this.#disposed) return null;
    const entry = this.#entries.get(id);
    if (!entry || entry.state !== "ready") return null;
    return entry.bitmap;
  }

  status(id) {
    const entry = this.#entries.get(id);
    if (!entry) return { state: "missing", error: "missing", width: 0, height: 0 };
    return {
      state: entry.state,
      error: entry.error,
      width: entry.width,
      height: entry.height,
    };
  }

  issues() {
    const list = [];
    for (const [id, entry] of this.#entries.entries()) {
      if (entry.state === "missing" || entry.state === "error") {
        list.push({
          id,
          name: this.#assets[id]?.name || "",
          state: entry.state,
          error: entry.error,
        });
      }
    }
    return list;
  }

  async ready() {
    if (this.#disposed) return;
    while (!this.#disposed) {
      const pending = [];
      for (const entry of this.#entries.values()) {
        if (entry.state === "loading" && entry.promise) pending.push(entry.promise);
      }
      if (!pending.length) return;
      await Promise.allSettled(pending);
    }
  }

  onUpdate(fn) {
    if (typeof fn !== "function") return () => {};
    this.#listeners.add(fn);
    return () => this.#listeners.delete(fn);
  }

  dispose() {
    if (this.#disposed) return;
    this.#disposed = true;
    this.#nextToken++;
    for (const entry of this.#entries.values()) {
      this.#releaseEntry(entry);
    }
    this.#entries.clear();
    this.#listeners.clear();
    this.#cachedPixels = 0;
  }
}

function getBitmap(store, id) {
  if (!store) return null;
  if (typeof store.get === "function") return store.get(id);
  return store[id] ?? null;
}

function createScratchCanvas(ctx, width, height) {
  try {
    if (typeof OffscreenCanvas === "function") return new OffscreenCanvas(width, height);
    if (typeof document !== "undefined" && document.createElement) {
      const canvas = document.createElement("canvas");
      canvas.width = width;
      canvas.height = height;
      return canvas;
    }
    // Why: a server-side Canvas can create a compatible target without a DOM.
    return new ctx.canvas.constructor(width, height);
  } catch {
    return null;
  }
}

// Why: siblings can share a canvas, but a nested draw must leave its
// parent's partially rendered pixels intact. Bound the stack like the player.
export function drawArtboardSurface(ctx, shape, blendModes, layers, depth, render) {
  const { width, height, mesh, draws } = shape.surface;
  if (depth >= MAX_SURFACE_DEPTH || !draws.length || !mesh.triangles.length ||
      !(width > 0 && height > 0 && Number.isFinite(width) && Number.isFinite(height))) return;
  const scale = Math.min(1, MAX_SCRATCH_DIM / Math.max(width, height));
  const w = Math.min(MAX_SCRATCH_DIM, Math.max(1, Math.ceil(width * scale)));
  const h = Math.min(MAX_SCRATCH_DIM, Math.max(1, Math.ceil(height * scale)));
  const target = layers[depth] ??= createScratchCanvas(ctx, w, h);
  if (!target) return;
  if (target.width !== w) target.width = w;
  if (target.height !== h) target.height = h;
  const child = target.getContext?.("2d");
  if (!child) return;
  child.save();
  child.clearRect(0, 0, w, h);
  child.setTransform(w / width, 0, 0, h / height, 0, 0);
  render(child, draws, depth + 1);
  child.restore();
  drawBitmap(ctx, target, shape.surface, shape.opacity, blendModes);
}

// Why: coincident slice stops can give a visible patch a single texture
// coordinate. Canvas skips zero-width sources. Sample one texel for nearest
// filtering, or a narrow band at the coordinate for linear filtering.
function sampleSpan(start, end, size, linear) {
  if (end > start) return [start * size, (end - start) * size];
  if (!linear) return [Math.min(Math.floor(start * size), size - 1), 1];
  const span = 1 / 256;
  return [Math.max(0, Math.min(size - span, start * size)), span];
}

function isRect(a, b, c, d) {
  return a && b && c && d && a[0] === c[0] && b[0] === d[0] && a[1] === b[1] && c[1] === d[1];
}

// Draw rectangular pairs together. Clipping two triangles separately leaves
// a diagonal seam and their UV transform is singular at coincident stops.
function drawMeshRect(ctx, bitmap, width, height, mesh, i) {
  const { positions, uvs, triangles } = mesh;
  const a = triangles[i], b = triangles[i + 1], c = triangles[i + 2], d = triangles[i + 4];
  if (triangles[i + 3] !== b || triangles[i + 5] !== c ||
      !isRect(positions[a], positions[b], positions[c], positions[d]) ||
      !isRect(uvs[a], uvs[b], uvs[c], uvs[d])) return false;
  const [x, y] = positions[a], [right, bottom] = positions[d];
  const [u, v] = uvs[a], [endU, endV] = uvs[d];
  if (!(right > x && bottom > y && Number.isFinite(right - x) && Number.isFinite(bottom - y) &&
      u >= 0 && v >= 0 && endU >= u && endV >= v && endU <= 1 && endV <= 1)) return false;
  const [sx, sw] = sampleSpan(u, endU, width, ctx.imageSmoothingEnabled);
  const [sy, sh] = sampleSpan(v, endV, height, ctx.imageSmoothingEnabled);
  ctx.drawImage(bitmap, sx, sy, sw, sh, x, y, right - x, bottom - y);
  return true;
}

// Why: two clips along a shared diagonal can leave a translucent seam.
// Draw a full texture mapped to a parallelogram in a single operation.
function drawAffineQuad(ctx, bitmap, width, height, { positions, uvs, triangles }) {
  if (triangles.length !== 6 || uvs?.length !== 4 || positions?.length !== 4) return false;
  const corners = [];
  const faces = [0, 0];
  for (let i = 0; i < 6; ++i) {
    const index = triangles[i];
    const uv = uvs[index], p = positions[index];
    if (!uv || !p || !Number.isFinite(p[0]) || !Number.isFinite(p[1])) return false;
    const [u, v] = uv;
    if ((u !== 0 && u !== 1) || (v !== 0 && v !== 1)) return false;
    const corner = u + 2 * v;
    corners[corner] = p;
    faces[i < 3 ? 0 : 1] |= 1 << corner;
  }
  // The faces cover all four corners and share one of the two diagonals.
  const shared = faces[0] & faces[1];
  if ((faces[0] | faces[1]) !== 0b1111 || (shared !== 0b1001 && shared !== 0b0110)) return false;
  const [[x, y], [x1, y1], [x2, y2], [x3, y3]] = corners;
  if (x + x3 !== x1 + x2 || y + y3 !== y1 + y2) return false;
  const a = x1 - x, b = y1 - y, c = x2 - x, d = y2 - y;
  const area = a * d - b * c;
  if (!Number.isFinite(area) || Math.abs(area) < 1e-6) return false;
  ctx.save();
  ctx.transform(a / width, b / width, c / height, d / height, x, y);
  ctx.drawImage(bitmap, 0, 0, width, height);
  ctx.restore();
  return true;
}

function drawMeshTriangles(ctx, bitmap, imgW, imgH, mesh, deviceExpand) {
  const { positions, uvs, triangles } = mesh;
  if (!positions?.length || !uvs?.length || !triangles?.length) return;
  const ctm = typeof ctx.getTransform === "function" ? ctx.getTransform() : { a: 1, b: 0, c: 0, d: 1 };
  const scale = Math.max(Math.hypot(ctm.a, ctm.b), Math.hypot(ctm.c, ctm.d), 1e-4);
  const expand = deviceExpand > 0 ? deviceExpand / scale : 0;
  for (let i = 0; i + 2 < triangles.length; i += 3) {
    if (i + 5 < triangles.length && drawMeshRect(ctx, bitmap, imgW, imgH, mesh, i)) {
      i += 3;
      continue;
    }
    const i0 = triangles[i];
    const i1 = triangles[i + 1];
    const i2 = triangles[i + 2];
    const p0 = positions[i0], p1 = positions[i1], p2 = positions[i2];
    const uv0 = uvs[i0], uv1 = uvs[i1], uv2 = uvs[i2];
    if (!p0 || !p1 || !p2 || !uv0 || !uv1 || !uv2) continue;

    const x0 = p0[0], y0 = p0[1];
    const x1 = p1[0], y1 = p1[1];
    const x2 = p2[0], y2 = p2[1];
    const s0 = uv0[0] * imgW, t0 = uv0[1] * imgH;
    const s1 = uv1[0] * imgW, t1 = uv1[1] * imgH;
    const s2 = uv2[0] * imgW, t2 = uv2[1] * imgH;
    if (
      !Number.isFinite(x0) || !Number.isFinite(y0) ||
      !Number.isFinite(x1) || !Number.isFinite(y1) ||
      !Number.isFinite(x2) || !Number.isFinite(y2) ||
      !Number.isFinite(s0) || !Number.isFinite(t0) ||
      !Number.isFinite(s1) || !Number.isFinite(t1) ||
      !Number.isFinite(s2) || !Number.isFinite(t2)
    ) continue;

    const dx1 = x1 - x0, dy1 = y1 - y0;
    const dx2 = x2 - x0, dy2 = y2 - y0;
    const area2 = dx1 * dy2 - dx2 * dy1;
    if (!Number.isFinite(area2) || Math.abs(area2) < 1e-6) continue;

    const ds1 = s1 - s0, dt1 = t1 - t0;
    const ds2 = s2 - s0, dt2 = t2 - t0;
    const det = ds1 * dt2 - ds2 * dt1;
    if (!Number.isFinite(det) || Math.abs(det) < 1e-6) continue;

    const a = (dx1 * dt2 - dx2 * dt1) / det;
    const b = (dy1 * dt2 - dy2 * dt1) / det;
    const c = (dx2 * ds1 - dx1 * ds2) / det;
    const d = (dy2 * ds1 - dy1 * ds2) / det;
    const e = x0 - a * s0 - c * t0;
    const f = y0 - b * s0 - d * t0;
    if (
      !Number.isFinite(a) || !Number.isFinite(b) ||
      !Number.isFinite(c) || !Number.isFinite(d) ||
      !Number.isFinite(e) || !Number.isFinite(f)
    ) continue;

    let cx0 = x0, cy0 = y0, cx1 = x1, cy1 = y1, cx2 = x2, cy2 = y2;
    if (expand > 0) {
      const mx = (x0 + x1 + x2) / 3;
      const my = (y0 + y1 + y2) / 3;
      const push = (px, py) => {
        const vx = px - mx, vy = py - my;
        const len = Math.hypot(vx, vy);
        return len > 1e-6 ? [px + (vx / len) * expand, py + (vy / len) * expand] : [px, py];
      };
      [cx0, cy0] = push(x0, y0);
      [cx1, cy1] = push(x1, y1);
      [cx2, cy2] = push(x2, y2);
    }

    ctx.save();
    ctx.beginPath();
    ctx.moveTo(cx0, cy0);
    ctx.lineTo(cx1, cy1);
    ctx.lineTo(cx2, cy2);
    ctx.closePath();
    ctx.clip();
    ctx.transform(a, b, c, d, e, f);
    ctx.drawImage(bitmap, 0, 0, imgW, imgH);
    ctx.restore();
  }
}

export function drawImageNode(ctx, shape, store, blendModes) {
  const info = shape.image;
  if (!info) return;
  const bitmap = getBitmap(store, info.asset);
  if (bitmap) drawBitmap(ctx, bitmap, info, shape.opacity, blendModes);
}

function drawBitmap(ctx, bitmap, info, opacity, blendModes) {
  const { w: imgW, h: imgH } = sourceSize(bitmap);
  if (imgW <= 0 || imgH <= 0) return;

  const prevSmoothing = ctx.imageSmoothingEnabled;
  ctx.imageSmoothingEnabled = info.filter !== 1;
  ctx.globalCompositeOperation = blendModes[info.blend] ?? "source-over";
  ctx.globalAlpha = opacity;

  try {
    if (!info.mesh) {
      ctx.translate(-imgW * info.origin_x, -imgH * info.origin_y);
      ctx.drawImage(bitmap, 0, 0, imgW, imgH);
      return;
    }

    const mesh = info.mesh;
    if (!mesh.triangles?.length || drawAffineQuad(ctx, bitmap, imgW, imgH, mesh)) return;

    // For translucent or special-blend multi-triangle meshes, composite via an
    // offscreen canvas at full alpha so anti-aliased seams never double-blend.
    const needsLayer = (opacity < 1 || info.blend !== 3) && mesh.triangles.length > 3;
    if (needsLayer && ctx.canvas) {
      const cw = Math.min(ctx.canvas.width, MAX_SCRATCH_DIM);
      const ch = Math.min(ctx.canvas.height, MAX_SCRATCH_DIM);
      const scratch = cw > 0 && ch > 0 ? createScratchCanvas(ctx, cw, ch) : null;
      const sctx = scratch?.getContext?.("2d");
      if (sctx) {
        const m = ctx.getTransform();
        const sx = cw / ctx.canvas.width;
        const sy = ch / ctx.canvas.height;
        sctx.setTransform(m.a * sx, m.b * sy, m.c * sx, m.d * sy, m.e * sx, m.f * sy);
        sctx.imageSmoothingEnabled = info.filter !== 1;
        drawMeshTriangles(sctx, bitmap, imgW, imgH, mesh, 0.35);
        ctx.save();
        ctx.setTransform(1, 0, 0, 1, 0, 0);
        ctx.drawImage(scratch, 0, 0, cw, ch, 0, 0, ctx.canvas.width, ctx.canvas.height);
        ctx.restore();
        return;
      }
    }

    drawMeshTriangles(ctx, bitmap, imgW, imgH, mesh, 0.35);
  } finally {
    ctx.imageSmoothingEnabled = prevSmoothing;
  }
}

function pointInTriangle(px, py, x0, y0, x1, y1, x2, y2) {
  const v0x = x2 - x0, v0y = y2 - y0;
  const v1x = x1 - x0, v1y = y1 - y0;
  const v2x = px - x0, v2y = py - y0;
  const dot00 = v0x * v0x + v0y * v0y;
  const dot01 = v0x * v1x + v0y * v1y;
  const dot02 = v0x * v2x + v0y * v2y;
  const dot11 = v1x * v1x + v1y * v1y;
  const dot12 = v1x * v2x + v1y * v2y;
  const denom = dot00 * dot11 - dot01 * dot01;
  if (!Number.isFinite(denom) || Math.abs(denom) < 1e-12) return false;
  const inv = 1 / denom;
  const u = (dot11 * dot02 - dot01 * dot12) * inv;
  const v = (dot00 * dot12 - dot01 * dot02) * inv;
  return u >= 0 && v >= 0 && u + v <= 1;
}

export function hitImageNode(shape, store, x, y) {
  const info = shape.image;
  if (!info) return false;
  const bitmap = getBitmap(store, info.asset);
  if (!bitmap) return false;
  const { w: imgW, h: imgH } = sourceSize(bitmap);
  if (imgW <= 0 || imgH <= 0) return false;

  const { a, b, c, d, x: tx, y: ty } = shape.transform;
  const det = a * d - b * c;
  if (!Number.isFinite(det) || Math.abs(det) < 1e-12) return false;
  const lx = (d * (x - tx) - c * (y - ty)) / det;
  const ly = (-b * (x - tx) + a * (y - ty)) / det;

  if (info.mesh) {
    const { positions, triangles } = info.mesh;
    for (let i = 0; i + 2 < triangles.length; i += 3) {
      const p0 = positions[triangles[i]];
      const p1 = positions[triangles[i + 1]];
      const p2 = positions[triangles[i + 2]];
      if (p0 && p1 && p2 && pointInTriangle(lx, ly, p0[0], p0[1], p1[0], p1[1], p2[0], p2[1])) {
        return true;
      }
    }
    return false;
  }

  const left = -imgW * info.origin_x;
  const top = -imgH * info.origin_y;
  return lx >= left && lx <= left + imgW && ly >= top && ly <= top + imgH;
}
