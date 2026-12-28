// Prepares the MoonBit showcase manifest for WebGL2 uploads.
import { mat4 } from "./math.mjs";

export const KIND = { paper: 0, fir: 1, cloud: 2, emissive: 3, sun: 4, mist: 5, bird: 6, water: -1 };

export function prepareManifest(raw) {
  const doc = typeof raw === "string" ? JSON.parse(raw) : raw;
  const materials = doc && doc.materials;
  if (!materials || !Array.isArray(doc.meshes) || !Array.isArray(doc.instances?.firs)) {
    throw new Error("showcase manifest is incomplete");
  }
  const min = [Infinity, Infinity, Infinity];
  const max = [-Infinity, -Infinity, -Infinity];
  const expand = (positions) => {
    for (let i = 0; i < positions.length; i += 3) {
      for (let c = 0; c < 3; c++) {
        const v = positions[i + c];
        if (v < min[c]) min[c] = v;
        if (v > max[c]) max[c] = v;
      }
    }
  };
  const meshes = doc.meshes.map((item) => {
    const id = String(item?.id ?? "");
    const desc = materials[item?.material];
    if (!id || !desc) throw new Error(`showcase manifest has an unknown material for '${id}'`);
    let kind;
    if (id === "water") kind = KIND.water;
    else if (id.startsWith("cloud_")) kind = KIND.cloud;
    else if (id === "bird") kind = KIND.bird;
    else kind = KIND[desc.kind];
    if (kind === undefined || kind === KIND.water && id !== "water") {
      throw new Error(`showcase manifest has an unsupported material kind '${desc.kind}'`);
    }
    if (!Array.isArray(item.positions) || !Array.isArray(item.normals) || !Array.isArray(item.indices) ||
        item.positions.length !== item.normals.length || item.positions.length < 9) {
      throw new Error(`showcase manifest mesh '${id}' is malformed`);
    }
    const positions = new Float32Array(item.positions);
    const normals = new Float32Array(item.normals);
    const indices = new Uint32Array(item.indices);
    let yMin = Infinity, yMax = -Infinity;
    for (let i = 1; i < positions.length; i += 3) {
      if (positions[i] < yMin) yMin = positions[i];
      if (positions[i] > yMax) yMax = positions[i];
    }
    if (kind === KIND.paper) expand(positions);
    return {
      id, kind, slot: desc.slot, emissive: desc.emissive, opacity: desc.opacity,
      positions, normals, indices, yRange: [yMin, yMax],
    };
  });
  const firs = doc.instances.firs;
  for (const f of firs) {
    const x = f.x, y = f.y, z = f.z, w = f.width, h = f.height;
    const ext = [[x - w, y, z - w], [x + w, y + h, z + w]];
    for (const p of ext) for (let c = 0; c < 3; c++) {
      if (p[c] < min[c]) min[c] = p[c];
      if (p[c] > max[c]) max[c] = p[c];
    }
  }
  if (!Number.isFinite(min[0])) throw new Error("showcase manifest has no shadow geometry");
  const center = min.map((v, c) => (v + max[c]) * 0.5);
  const radius = Math.max(4, Math.hypot(...max.map((v, c) => v - min[c])) * 0.55);
  return { meshes, firs, center, radius };
}

export function buildFirInstances(firs) {
  const arr = new Float32Array(Math.max(1, firs.length) * 20);
  for (let i = 0; i < firs.length; i++) {
    const f = firs[i];
    const m = mat4.compose(
      mat4.translate(f.x, f.y, f.z),
      mat4.rotateY(f.rot),
      mat4.scale(f.width, f.height, f.width),
    );
    arr.set(m, i * 20);
    arr[i * 20 + 16] = f.shade;
    arr[i * 20 + 17] = f.phase;
    arr[i * 20 + 19] = 1;
  }
  if (firs.length === 0) {
    arr.set(mat4.identity(), 0);
    arr[19] = 1;
  }
  return arr;
}
