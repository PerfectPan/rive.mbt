// Reads the objects of a pinned file's first artboard up to its first
// animation or state machine. Each property keeps its byte range so a test can
// replace an authored value without re-encoding the file.
import assert from "node:assert/strict";
import { varuints } from "../../tools/artboards/format.mjs";
import { mat, mul } from "../rig-helpers.mjs";

// Field kinds for keys that a file's own property table leaves implicit:
// 0 uint, 1 string, 2 float32, 3 color.
const FALLBACK_KIND = new Map([
  [4, 1], [5, 0], [7, 2], [8, 2], [9, 2], [10, 2], [11, 2], [12, 2],
  [13, 2], [14, 2], [15, 2], [16, 2], [17, 2], [18, 2], [20, 2], [21, 2],
  [23, 0], [24, 2], [25, 2], [26, 2], [31, 2], [32, 0], [37, 3], [38, 3],
  [40, 0], [41, 0], [42, 2], [46, 2], [47, 2], [48, 0], [49, 0], [51, 0],
  [53, 0], [55, 1], [56, 0], [57, 0], [59, 0], [67, 0], [68, 0], [69, 0],
  [70, 2], [79, 2], [80, 2], [81, 2], [82, 2], [83, 2], [84, 2], [85, 2],
  [86, 2], [87, 2], [89, 2], [90, 2], [91, 2], [92, 0], [93, 0], [94, 0],
  [95, 0], [102, 0], [103, 0], [123, 2], [124, 2], [125, 0], [126, 2],
  [127, 2], [128, 0], [129, 0], [164, 0], [172, 2], [173, 0], [174, 0],
  [175, 0], [177, 2], [178, 0], [179, 0], [180, 0], [181, 0], [182, 2],
  [183, 2], [184, 2], [185, 2], [186, 2], [187, 2], [188, 0], [189, 0],
  [190, 0], [191, 0], [192, 0], [193, 0], [194, 0], [195, 0], [196, 0],
  [197, 0], [198, 0], [236, 0], [296, 0], [363, 2], [364, 0], [365, 0],
  [372, 2], [373, 2], [770, 0],
]);

export function parseArtboard0(bytes) {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const decoder = new TextDecoder();
  let pos = 4;
  function readVarUint() {
    let result = 0;
    let shift = 0;
    while (pos < bytes.length) {
      const b = bytes[pos++];
      result += (b & 0x7f) * 2 ** shift;
      if ((b & 0x80) === 0) return result;
      shift += 7;
    }
    throw Error("Unexpected EOF reading varuint");
  }
  assert.equal(readVarUint(), 7, "expected Rive v7");
  readVarUint(); // minor
  readVarUint(); // fileId
  const tocKeys = [];
  while (true) {
    const k = readVarUint();
    if (k === 0) break;
    tocKeys.push(k);
  }
  const toc = new Map();
  let word = 0;
  let bit = 8;
  for (const k of tocKeys) {
    if (bit === 8) {
      word = view.getUint32(pos, true);
      pos += 4;
      bit = 0;
    }
    toc.set(k, (word >>> bit) & 3);
    bit += 2;
  }

  const components = [];
  let inBoard0 = false;
  let componentsEnd = bytes.length;
  while (pos < bytes.length) {
    const recStart = pos;
    const kind = readVarUint();
    if (kind === 1) {
      if (inBoard0) {
        componentsEnd = recStart;
        break;
      }
      inBoard0 = true;
    } else if (inBoard0 && (kind === 31 || kind === 53)) {
      componentsEnd = recStart;
      break;
    }
    const props = new Map();
    let termOffset = pos;
    while (true) {
      const pKey = readVarUint();
      if (pKey === 0) {
        termOffset = pos - 1;
        break;
      }
      const fk = toc.has(pKey) ? toc.get(pKey) : FALLBACK_KIND.get(pKey);
      assert.notEqual(fk, undefined, `unknown field kind for key ${pKey}`);
      const valStart = pos;
      let value;
      if (fk === 0) {
        value = readVarUint();
      } else if (fk === 1) {
        const len = readVarUint();
        value = decoder.decode(bytes.subarray(pos, pos + len));
        pos += len;
      } else if (fk === 2) {
        value = view.getFloat32(pos, true);
        pos += 4;
      } else if (fk === 3) {
        value = view.getUint32(pos, true);
        pos += 4;
      }
      props.set(pKey, { fk, value, valStart, valEnd: pos });
    }
    if (inBoard0 && kind !== 446 && kind !== 447 && kind !== 643) {
      components.push({
        id: components.length,
        kind,
        name: props.get(4)?.value ?? "",
        parent: props.get(5)?.value ?? 0,
        props,
        termOffset,
      });
    }
  }
  return { components, componentsEnd };
}

export function findByName(components, name) {
  const obj = components.find((c) => c.name === name);
  assert.ok(obj, `missing component "${name}"`);
  return obj;
}

export function numProp(obj, key, fallback = 0) {
  return obj.props.has(key) ? obj.props.get(key).value : fallback;
}

export function authoredWorld(components, id) {
  let m = [1, 0, 0, 1, 0, 0];
  let at = id;
  while (at > 0) {
    const obj = components[at];
    let x = numProp(obj, 13);
    let y = numProp(obj, 14);
    if (obj.kind === 41) {
      x = numProp(obj, 90);
      y = numProp(obj, 91);
    } else if (obj.kind === 40) {
      const p = components[obj.parent];
      x = p && (p.kind === 40 || p.kind === 41) ? numProp(p, 89) : 0;
      y = 0;
    }
    const local = mat(x, y, numProp(obj, 15), numProp(obj, 16, 1), numProp(obj, 17, 1));
    m = mul(local, m);
    at = obj.parent;
  }
  return m;
}

export function near(actual, expected, tol, label = "") {
  assert.ok(
    Math.abs(actual - expected) <= tol,
    `${label}: expected ${expected} +/- ${tol}, got ${actual}`,
  );
}

function f32Bytes(value) {
  const buf = new ArrayBuffer(4);
  new DataView(buf).setFloat32(0, value, true);
  return [...new Uint8Array(buf)];
}

// A missing key is inserted before the object's terminator.
export function patchProps(bytes, edits, encode = f32Bytes) {
  const replacements = edits.map(({ obj, key, value }) => {
    const existing = obj.props.get(key);
    const data = encode(value);
    return existing
      ? { start: existing.valStart, end: existing.valEnd, data }
      : { start: obj.termOffset, end: obj.termOffset, data: [...varuints([key]), ...data] };
  });
  replacements.sort((a, b) => a.start - b.start);
  const chunks = [];
  let cursor = 0;
  for (const r of replacements) {
    chunks.push(bytes.subarray(cursor, r.start), Uint8Array.from(r.data));
    cursor = r.end;
  }
  chunks.push(bytes.subarray(cursor));
  const out = new Uint8Array(chunks.reduce((sum, c) => sum + c.length, 0));
  let offset = 0;
  for (const c of chunks) {
    out.set(c, offset);
    offset += c.length;
  }
  return out;
}
