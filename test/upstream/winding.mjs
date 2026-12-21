import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { compare } from "../reference.mjs";
import { validPixels } from "../rig-helpers.mjs";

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
  [175, 0], [196, 0], [236, 0], [363, 2], [364, 0], [365, 0], [770, 0],
]);

function varuintBytes(n) {
  const out = [];
  let v = n >>> 0;
  do {
    const b = v & 0x7f;
    v >>>= 7;
    out.push(v ? b | 0x80 : b);
  } while (v);
  return out;
}

function parseArtboard0(bytes) {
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
  while (pos < bytes.length) {
    const kind = readVarUint();
    if (kind === 1) {
      if (inBoard0) break;
      inBoard0 = true;
    } else if (inBoard0 && (kind === 31 || kind === 53)) {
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
      if (fk === 0) value = readVarUint();
      else if (fk === 1) {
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
  return components;
}

function findByName(components, name) {
  const obj = components.find((c) => c.name === name);
  assert.ok(obj, `missing component "${name}"`);
  return obj;
}

function patchBoolProp(bytes, obj, key, flag) {
  const existing = obj.props.get(key);
  const valByte = flag ? 1 : 0;
  let start;
  let end;
  let replacement;
  if (existing) {
    start = existing.valStart;
    end = existing.valEnd;
    replacement = Uint8Array.from([valByte]);
  } else {
    start = obj.termOffset;
    end = obj.termOffset;
    replacement = Uint8Array.from([...varuintBytes(key), valByte]);
  }
  const out = new Uint8Array(bytes.length - (end - start) + replacement.length);
  out.set(bytes.subarray(0, start), 0);
  out.set(replacement, start);
  out.set(bytes.subarray(end), start + replacement.length);
  return out;
}

// Mirror clip_test.cpp::contourWindings in y-down screen space: 1 clockwise, -1 counter-clockwise.
function contourWindings(contours) {
  const windings = [];
  for (const c of contours) {
    const pts = c.segments.map((seg) =>
      seg.length === 6 ? [seg[4], seg[5]] : [seg[0], seg[1]],
    );
    if (pts.length > 2) {
      let area = 0;
      for (let i = 0; i < pts.length; i++) {
        const a = pts[i];
        const b = pts[(i + 1) % pts.length];
        area += a[0] * b[1] - b[0] * a[1];
      }
      windings.push(area > 0 ? 1 : -1);
    }
  }
  return windings;
}

function onlyMaskOf(pic, id, label) {
  const draw = pic.draws.find((d) => d.id === id);
  assert.ok(draw, `${label}: missing draw ${id}`);
  assert.equal(draw.masks.length, 1, `${label}: expected 1 mask`);
  return draw.masks[0];
}

export async function verify(load) {
  // 1. clip_test.cpp — clip_clockwise_holes.riv
  {
    const bytes = load("clip_clockwise_holes.riv");
    const components = parseArtboard0(bytes);
    const clippedCw = findByName(components, "clipped_cw");
    const clippedEvenOdd = findByName(components, "clipped_evenodd");
    const clippedMirrored = findByName(components, "clipped_mirrored");
    const cwHole = findByName(components, "cw_hole");

    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, [], "clip_clockwise_holes warnings");
    m.select();
    const pic = m.picture(0, true);

    const cwMask = onlyMaskOf(pic, clippedCw.id, "clipped_cw");
    assert.equal(cwMask.evenodd, false, "clipped_cw not evenodd");
    assert.deepEqual(contourWindings(cwMask.paths), [1, 1, -1, -1], "clipped_cw windings");

    const eoMask = onlyMaskOf(pic, clippedEvenOdd.id, "clipped_evenodd");
    assert.equal(eoMask.evenodd, true, "clipped_evenodd is evenodd");
    assert.deepEqual(contourWindings(eoMask.paths), [1, -1, 1, -1], "clipped_evenodd windings");

    const mirrorMask = onlyMaskOf(pic, clippedMirrored.id, "clipped_mirrored");
    assert.equal(mirrorMask.evenodd, false, "clipped_mirrored not evenodd");
    assert.deepEqual(contourWindings(mirrorMask.paths), [1, -1], "clipped_mirrored windings");
    validPixels(await compare(bytes, { steps: [{}] }));

    // Stop marking cw_hole as a hole (isHole = false): third contour flips from -1 to +1.
    const unholed = patchBoolProp(bytes, cwHole, 770, false);
    const m2 = new Movie(unholed);
    assert.deepEqual(m2.info.boards[0].warnings, [], "clip_clockwise_holes unholed warnings");
    m2.select();
    const pic2 = m2.picture(0, true);
    const cwMask2 = onlyMaskOf(pic2, clippedCw.id, "clipped_cw after isHole=false");
    assert.deepEqual(contourWindings(cwMask2.paths), [1, 1, 1, -1], "clipped_cw unholed windings");
    validPixels(await compare(unholed, { steps: [{}] }));
  }

  // 2. follow_path_constraint.riv (declares fillRule == 2 clockwise)
  {
    const bytes = load("follow_path_constraint.riv");
    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, [], "follow_path_constraint warnings");
    const steps = [0, 0.047, 0.106, 0.16, 0.314, 0.12, 0.16, 0.273].map((dt) => ({ dt }));
    validPixels(await compare(bytes, { machine: 0, steps }));
  }
}
