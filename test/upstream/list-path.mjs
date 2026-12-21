// Adapted from rive-app/rive-runtime tests/unit_tests/runtime
// data_binding_test.cpp, "List to path" (MIT). The original assertions and
// license are in the pinned external checkout. The steps after the animation
// are the same edits applied to the reference runtime.
import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";

const straight = (x, y) => [x, y, x, y, x, y];
const rad = (degrees) => degrees * Math.PI / 180;
// Each handle uses an angle in degrees and a distance from the vertex.
const tangent = (x, y, inDegrees, inLength, outDegrees, outLength) => [
  x, y,
  x + inLength * Math.cos(rad(inDegrees)), y + inLength * Math.sin(rad(inDegrees)),
  x + outLength * Math.cos(rad(outDegrees)), y + outLength * Math.sin(rad(outDegrees)),
];
const turning = (x, y, degrees, length) => tangent(x, y, degrees, length, degrees, length);

// Each vertex of the path as [x, y, inX, inY, outX, outY].
function vertices(frame) {
  const draw = frame.draws.find((d) => d.id > 0 && d.paths.length);
  assert.ok(draw, "the shape draws its list path");
  const { segments, closed } = draw.paths[0];
  assert.ok(closed);
  const rows = [straight(...segments[0])];
  for (let i = 1; i < segments.length; i++) {
    const s = segments[i];
    assert.equal(s.length, 6, "every segment of a list path is a cubic");
    const last = i === segments.length - 1;
    const row = last ? rows[0] : straight(s[4], s[5]);
    [rows.at(-1)[4], rows.at(-1)[5]] = [s[0], s[1]];
    [row[2], row[3]] = [s[2], s[3]];
    if (!last) rows.push(row);
  }
  return rows;
}

function near(actual, expected) {
  assert.equal(actual.length, expected.length);
  for (let i = 0; i < actual.length; i++) {
    for (let k = 0; k < 6; k++) {
      const delta = Math.abs(actual[i][k] - expected[i][k]);
      assert.ok(delta < 0.001, `vertex ${i}, value ${k}: ${actual[i][k]} vs ${expected[i][k]}`);
    }
  }
}

export function verifyListPath(load) {
  const m = new Movie(load("list_to_path.riv")), peer = new Movie(load("list_to_path.riv"));
  try {
    m.select(0, -1, 0);
    peer.select(0, -1, 0);
    m.picture(0);
    assert.equal(m.picture(0.016).draws.length, 1, "only the background");
    const add = (index, model, values = {}) => {
      assert.ok(m.vmListInsert("lis", index, model));
      for (const [name, value] of Object.entries(values)) m.vmSetNumber(`lis/${index}/${name}`, value);
    };
    function at(expected) {
      m.picture(0);
      near(vertices(m.picture(0.016)), expected);
    }

    // Create a square with 4 XY vertices.
    const corner = straight(100, 100), right = straight(100, 0), bottom = straight(0, 100);
    const square = [straight(0, 0), right, corner, bottom];
    for (let i = 0; i < 4; i++) add(i, "vertex-x-y", { x: square[i][0], y: square[i][1] });
    at(square);
    assert.deepEqual(m.board.warnings, []);

    // Insert a vertex whose rotation and distance drive both tangents.
    add(2, "vertex-rotation-distance", { x: 200, rotation: 1.5, distance: 20 });
    at([...square.slice(0, 2), turning(200, 0, 1.5, 20), ...square.slice(2)]);

    // Insert a vertex with a rotation and distance of its own on each side.
    add(3, "vertex-detached", { x: 200, y: 100, inRotation: 1, outRotation: 2, inDistance: 10, outDistance: 30 });
    const detached = tangent(200, 100, 1, 10, 2, 30);
    at([...square.slice(0, 2), turning(200, 0, 1.5, 20), detached, ...square.slice(2)]);

    // Insert a vertex with the offsets of each tangent.
    add(4, "vertex-in-out", { x: 100, y: 200, inX: 40, inY: 20, outX: 10, outY: 30 });
    const offsets = [100, 200, 140, 220, 110, 230];
    const before = [...square.slice(0, 2), turning(200, 0, 1.5, 20), detached, offsets, ...square.slice(2)];
    at(before);

    // A model with no vertex symbol writes nothing: it takes the vertex of
    // the position it arrives at, and the path stays the same.
    add(5, "non-vertex");
    assert.equal(m.vmListLength("lis"), 8);
    at(before);

    // A vertex with one value of each pair missing: the offsets that are
    // present give both the angle and the length, over distance and rotation.
    add(4, "vertex-incomplete", { x: 100, y: 300, inDistance: 60, inRotation: -1, outX: 30, inX: -30 });
    const incomplete = [100, 300, 70, 300, 130, 300];
    at([...square.slice(0, 2), turning(200, 0, 1.5, 20), detached, incomplete, offsets, ...square.slice(2)]);

    // A write that does not change a value changes nothing; the others reach
    // their tangent only.
    m.vmSetNumber("lis/4/inX", -30);
    m.vmSetNumber("lis/0/x", 50);
    m.vmSetNumber("lis/2/rotation", 1);
    m.vmSetNumber("lis/3/inDistance", 30);
    m.vmSetNumber("lis/5/outY", 40);
    const moved = straight(50, 0), entered = tangent(200, 100, 1, 30, 2, 30);
    const left = [100, 200, 140, 220, 110, 240];
    at([moved, right, turning(200, 0, 1, 20), entered, incomplete, left, ...square.slice(2)]);

    // A rotation that changes after the offsets takes only the angle back.
    const rotated = angle => tangent(100, 300, angle, 30, 0, 30);
    for (let angle = 0; angle < 360; angle += 6) {
      m.vmSetNumber("lis/4/inRotation", angle);
      m.vmSetNumber("lis/2/rotation", angle);
      m.picture(0.01);
      near(vertices(m.picture(0)), [
        moved, right, turning(200, 0, angle, 20), entered, rotated(angle), left, corner, bottom,
      ]);
    }

    // Remapping writes only the symbols the replacement declares.
    const spin = turning(200, 0, 354, 20);
    const kept = rotated(354);
    assert.ok(m.vmListSwap("lis", 0, 7));
    at([corner, right, spin, entered, kept, left, corner, moved, bottom]);
    assert.ok(m.vmListRemove("lis", 6));
    at([corner, right, spin, entered, kept, left, moved, bottom]);
    assert.ok(m.vmListSwap("lis", 3, 5));
    at([corner, right, spin, left, kept, entered, moved, bottom]);
    m.vmSetNumber("lis/3/outX", -30);
    m.vmSetNumber("lis/3/inY", 40);
    const turned = [100, 200, 140, 240, 70, 240];
    at([corner, right, spin, turned, kept, entered, moved, bottom]);

    // The two XY rows inherit the detached handles at their new positions.
    const carried = tangent(50, 0, 1, 30, 2, 30);
    assert.ok(m.vmListRemove("lis", 1));
    at([corner, spin, turned, incomplete, entered, carried, bottom]);
    const carriedUp = tangent(0, 100, 1, 30, 2, 30);
    assert.ok(m.vmListRemove("lis", 0));
    at([spin, turned, incomplete, entered, carried, carriedUp]);
    const remaining = [spin, turned, incomplete, entered, carried, carriedUp];
    for (let index = remaining.length - 1; index >= 2; index--) {
      assert.ok(m.vmListRemove("lis", index));
      at(remaining.slice(0, index));
    }
    // One vertex is no outline.
    assert.ok(m.vmListRemove("lis", 1));
    assert.equal(m.picture(0.016).draws.length, 1);
    assert.ok(m.vmListRemove("lis", 0));
    assert.equal(m.picture(0.016).draws.length, 1);

    // Reading the frame again and seeking to a time both keep the vertices
    // the last writes left, and another player never sees this list.
    assert.equal(peer.vmListLength("lis"), 0);
    assert.equal(peer.picture().draws.length, 1);
    add(0, "vertex-incomplete", { x: 100, y: 300, inDistance: 60, inX: -30, inRotation: 90 });
    add(1, "vertex-rotation-distance", { x: 200, y: 300, rotation: 30, distance: 20 });
    near(vertices(m.picture(0)), [[100, 300, 70, 300, 100, 300], turning(200, 300, 30, 20)]);
    m.vmSetNumber("lis/0/inRotation", 0);
    const rest = [[100, 300, 130, 300, 100, 300], turning(200, 300, 30, 20)];
    near(vertices(m.picture(0)), rest);
    near(vertices(m.picture()), rest);
    near(vertices(m.picture(1, true)), rest);
    near(vertices(m.picture(0, true)), rest);

    // A new view model starts the path over, with no vertex kept.
    m.resetViewModel();
    assert.equal(m.vmListLength("lis"), 0);
    assert.equal(m.picture().draws.length, 1);
    add(0, "vertex-in-out", { x: 10, y: 20, inX: 4, outY: 6 });
    add(1, "vertex-x-y", { y: 30 });
    near(vertices(m.picture(0)), [[10, 20, 14, 20, 10, 26], straight(0, 30)]);
  } finally {
    m.dispose();
    peer.dispose();
  }
}
