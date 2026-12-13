import assert from "node:assert/strict";
import { Movie } from "../../web/runtime.mjs";
import { compare } from "../reference.mjs";
import { mat, mul, validPixels } from "../rig-helpers.mjs";

const FALLBACK_KIND = new Map([
  [4, 1], [5, 0], [7, 2], [8, 2], [9, 2], [10, 2], [11, 2], [12, 2],
  [13, 2], [14, 2], [15, 2], [16, 2], [17, 2], [18, 2], [20, 2], [21, 2],
  [23, 0], [24, 2], [25, 2], [26, 2], [31, 2], [32, 0], [37, 3], [38, 3],
  [40, 0], [41, 0], [42, 2], [46, 2], [47, 2], [48, 0], [49, 0], [51, 0], [53, 0],
  [55, 1], [56, 0], [57, 0], [59, 0], [67, 0], [68, 0], [69, 0], [70, 2],
  [79, 2], [80, 2], [81, 2], [82, 2], [83, 2], [84, 2], [85, 2], [86, 2], [87, 2],
  [89, 2], [90, 2], [91, 2], [92, 0], [93, 0], [94, 0], [95, 0], [102, 0],
  [103, 0], [123, 2], [124, 2], [125, 0], [126, 2], [127, 2], [129, 0], [164, 0], [172, 2], [173, 0], [174, 0], [175, 0], [177, 2],
  [178, 0], [179, 0], [180, 0], [181, 0], [182, 2], [183, 2], [184, 2],
  [185, 2], [186, 2], [187, 2], [188, 0], [189, 0], [190, 0], [191, 0],
  [192, 0], [193, 0], [194, 0], [195, 0], [196, 0], [197, 0], [198, 0],
  [236, 0], [296, 0], [363, 2], [364, 0], [365, 0], [372, 2], [373, 2],
]);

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
    while (true) {
      const pKey = readVarUint();
      if (pKey === 0) break;
      const fk = toc.has(pKey) ? toc.get(pKey) : FALLBACK_KIND.get(pKey);
      assert.notEqual(fk, undefined, `unknown field kind for key ${pKey}`);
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
      props.set(pKey, value);
    }
    if (inBoard0 && kind !== 446 && kind !== 447 && kind !== 643) {
      components.push({
        id: components.length,
        kind,
        name: props.get(4) ?? "",
        parent: props.get(5) ?? 0,
        props,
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

function authoredWorld(components, id) {
  let m = [1, 0, 0, 1, 0, 0];
  let at = id;
  while (at > 0) {
    const obj = components[at];
    const x = obj.kind === 41 ? (obj.props.get(90) ?? 0) : (obj.props.get(13) ?? 0);
    const y = obj.kind === 41 ? (obj.props.get(91) ?? 0) : (obj.props.get(14) ?? 0);
    const local = mat(
      x,
      y,
      obj.props.get(15) ?? 0,
      obj.props.get(16) ?? 1,
      obj.props.get(17) ?? 1,
    );
    m = mul(local, m);
    at = obj.parent;
  }
  return m;
}

function near(actual, expected, tol, label) {
  assert.ok(
    Math.abs(actual - expected) <= tol,
    `${label}: expected ${expected} +/- ${tol}, got ${actual}`,
  );
}

function drawIds(pic) {
  return new Set(pic.draws.map((d) => d.id));
}

export async function verify(load) {
  // 1-3. follow_path.riv, follow_path_with_0_opacity.riv, follow_path_path_0_opacity.riv
  for (const file of [
    "follow_path.riv",
    "follow_path_with_0_opacity.riv",
    "follow_path_path_0_opacity.riv",
  ]) {
    const bytes = load(file);
    const components = parseArtboard0(bytes);
    const target = findByName(components, "target");
    const rect = findByName(components, "rect");
    const targetW = authoredWorld(components, target.id);

    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, [], `${file} warnings`);
    m.select(0, -1, -1);
    const pic = m.picture(0, true);
    const rectDraw = pic.draws.find((d) => d.id === rect.id);
    assert.ok(rectDraw, `${file}: missing rect draw`);
    near(rectDraw.transform.x, targetW[4], 0.05, `${file} rect x`);
    near(rectDraw.transform.y, targetW[5], 0.05, `${file} rect y`);
    validPixels(await compare(bytes, { machine: 0, steps: [{ dt: 0 }] }));
  }

  // 4. follow_path_constraint.riv (exact timeline/state-machine cadence from spec)
  {
    const bytes = load("follow_path_constraint.riv");
    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, ["ClockwiseFill"], "follow_path_constraint warnings");
    const steps = [0, 0.047, 0.106, 0.16, 0.314, 0.12, 0.16, 0.273].map((dt) => ({ dt }));
    validPixels(await compare(bytes, { machine: 0, steps }));
  }

  // 5. follow_path_shapes.riv
  {
    const bytes = load("follow_path_shapes.riv");
    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, [], "follow_path_shapes warnings");
    validPixels(
      await compare(bytes, {
        machine: 0,
        steps: [{ dt: 0.1 }, { dt: 0.16 }, { dt: 0.24 }, { dt: 0.32 }, { dt: 0.32 }],
      }),
    );
  }

  // 6. follow_path_solos.riv (FollowPathConstraint + Solo)
  {
    const bytes = load("follow_path_solos.riv");
    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, [], "follow_path_solos warnings");
    validPixels(
      await compare(bytes, {
        machine: 0,
        steps: [{ dt: 0.1 }, { dt: 0.5 }, { dt: 0.8 }, { dt: 0.8 }, { dt: 0.8 }],
      }),
    );
  }

  // 7. solo_test.riv (solo_test.cpp — static active=Blue in file; machine switches Red -> Green -> Blue)
  {
    const bytes = load("solo_test.riv");
    const components = parseArtboard0(bytes);
    const solo = components.find((c) => c.kind === 147);
    const blue = findByName(components, "Blue");
    const green = findByName(components, "Green");
    const red = findByName(components, "Red");
    assert.ok(solo, "solo_test missing Solo");
    assert.equal(solo.props.get(296), blue.id, "solo_test authored active is Blue");

    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, [], "solo_test warnings");

    // State machine: t=0 Red, t=0.5 Green, t=1.0 Blue.
    m.select(0, -1, 0);
    const ids0 = drawIds(m.picture(0));
    assert.ok(!ids0.has(blue.id) && !ids0.has(green.id) && ids0.has(red.id), "solo_test sm t=0 Red");
    const ids1 = drawIds(m.picture(0.5));
    assert.ok(!ids1.has(blue.id) && ids1.has(green.id) && !ids1.has(red.id), "solo_test sm t=0.5 Green");
    const ids2 = drawIds(m.picture(0.5));
    assert.ok(ids2.has(blue.id) && !ids2.has(green.id) && !ids2.has(red.id), "solo_test sm t=1.0 Blue");

    validPixels(
      await compare(bytes, {
        machine: 0,
        steps: [{ dt: 0 }, { dt: 0.5 }, { dt: 0.5 }],
      }),
    );
  }

  // 8. nested_solo.riv
  {
    const bytes = load("nested_solo.riv");
    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, [], "nested_solo warnings");
    validPixels(
      await compare(bytes, {
        machine: 0,
        steps: [{ dt: 0 }, { dt: 0.25 }, { dt: 0.5 }, { dt: 0.5 }],
      }),
    );
  }

  // 9. solos_with_nested_artboards.riv (nested artboard clock freeze while collapsed + switching)
  {
    const bytes = load("solos_with_nested_artboards.riv");
    const m = new Movie(bytes);
    for (const [bi, b] of m.info.boards.entries()) {
      assert.deepEqual(b.warnings, [], `solos_with_nested_artboards board ${bi} warnings`);
    }
    validPixels(
      await compare(bytes, {
        board: 2,
        machine: 0,
        steps: [
          { dt: 0 },
          { dt: 0.3 },
          { dt: 0.2, input: [0, 1] },
          { dt: 0.35 },
          { dt: 0.2, input: [0, 0] },
          { dt: 0.35 },
        ],
      }),
    );
    // Verify pointer up toggles isGreen and switches active nested artboard cleanly.
    m.select(2, -1, 0);
    const pBefore = m.picture(0);
    assert.deepEqual(pBefore.inputs, [0]);
    assert.equal(m.pointer(1, 3), true);
    const pAfter = m.picture(0.1);
    assert.deepEqual(pAfter.inputs, [1]);
  }

  // 10. solos_collapse_tests.riv (all 10 boards: solo in shape, solo in clips, nested solos, solo + constraints)
  {
    const bytes = load("solos_collapse_tests.riv");
    const m = new Movie(bytes);
    for (const [bi, b] of m.info.boards.entries()) {
      assert.deepEqual(b.warnings, [], `solos_collapse_tests board ${bi} warnings`);
    }
    const boardSteps = [
      [0, [{ dt: 0 }, { dt: 1 }, { dt: 1 }, { dt: 1 }]],
      [1, [{ dt: 0 }, { dt: 1 }, { dt: 1 }, { dt: 1 }]],
      [2, [{ dt: 3 }, { dt: 1 }, { dt: 1 }, { dt: 1 }]],
      [3, [{ dt: 0 }, { dt: 1 }, { dt: 1 }, { dt: 1 }]],
      [4, [{ dt: 3 }, { dt: 1 }, { dt: 3 }, { dt: 1 }]],
      [5, [{ dt: 0 }, { dt: 1 }, { dt: 1 }, { dt: 1 }]],
      [6, [{ dt: 5 }, { dt: 1 }, { dt: 1 }, { dt: 1 }]],
      [7, [{ dt: 0 }, { dt: 1 }, { dt: 1 }, { dt: 4 }]],
      [8, [{ dt: 3 }, { dt: 1 }, { dt: 3 }, { dt: 1 }]],
      [9, [{ dt: 0 }, { dt: 1 }, { dt: 1 }, { dt: 1 }]],
    ];
    for (const [bi, steps] of boardSteps) {
      validPixels(await compare(bytes, { board: bi, machine: 0, steps }));
    }
  }

  // 11. hit_test_solos.riv (active option switches cleanly and collapsed shapes do not render)
  {
    const bytes = load("hit_test_solos.riv");
    const m = new Movie(bytes);
    assert.ok(!m.info.boards[0].warnings.includes("Solo"), "hit_test_solos Solo warning");
    validPixels(
      await compare(bytes, {
        machine: 0,
        steps: [{ dt: 0 }, { dt: 1.5 }, { dt: 1.0 }],
      }),
    );
  }
}
